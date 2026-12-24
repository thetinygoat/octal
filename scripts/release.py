#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Builds, signs, notarizes and packages an Octal release. Nothing leaves this
Mac except the notarization upload to Apple, unless --publish or --tap is given.

  uv run scripts/release.py 0.1.0            build dist/Octal-0.1.0.dmg
  uv run scripts/release.py 0.1.0 --no-wait  the same, but return while Apple is still
                                             notarizing; rerun to check again
  uv run scripts/release.py 0.1.0 --publish  publish exactly that file: push the branch
                                             and tag, create the GitHub release, and point
                                             the Homebrew cask at it
  uv run scripts/release.py 0.1.0 --tap      point the Homebrew cask at a release that is
                                             already published

Needs: a Developer ID Application certificate for TEAM, the NOTARY_PROFILE
notarytool keychain profile, xcodegen, create-dmg, and to publish, a clean git
checkout of REPO and gh with push access to it and to TAP.
"""

import argparse
import base64
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

TEAM = "DP5STKBRSS"
IDENTIFIER = "dev.thetinygoat.octal"
REPO = "thetinygoat/octal"
# Flow's profile. It belongs to the same team, so Octal needs no credentials of its own.
NOTARY_PROFILE = "flow-notary"
TAP = "thetinygoat/homebrew-tap"
CASK = "octal"
CASK_PATH = f"Casks/{CASK}.rb"

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / ".build" / "release"
DIST = ROOT / "dist"
APP = BUILD / "Build" / "Products" / "Release" / "Octal.app"
HELPER = APP / "Contents" / "Helpers" / "OctalHelper"


class ReleaseError(Exception):
    pass


def step(message):
    print(f"\n==> {message}", flush=True)


def run(*args, check=True, capture=False, quiet=False):
    """quiet keeps the command's output off the terminal, unless it fails,
    when its error output is part of the error."""
    result = subprocess.run(
        [str(arg) for arg in args],
        cwd=ROOT,
        text=True,
        stdout=subprocess.PIPE if capture or quiet else None,
        stderr=subprocess.PIPE if quiet else None,
    )
    if check and result.returncode != 0:
        message = f"{args[0]} failed (exit {result.returncode}): {' '.join(map(str, args))}"
        if quiet and result.stderr and result.stderr.strip():
            message += "\n" + result.stderr.strip()
        raise ReleaseError(message)
    return result


def output(*args):
    return run(*args, capture=True).stdout.strip()


def succeeds(*args):
    return run(*args, check=False, quiet=True).returncode == 0


# --- Decisions, kept free of side effects ---


VERSION = re.compile(r"\d+\.\d+\.\d+")


def tag_action(tag, tag_commit, head, pushed):
    """A tag that was never pushed can follow HEAD when a failed build is
    fixed and rerun; a pushed tag is never moved."""
    if tag_commit is None:
        return "create"
    if tag_commit == head:
        return "keep"
    if pushed:
        raise ReleaseError(f"{tag} is already pushed at another commit")
    return "move"


def notarization_result(text):
    """Apple's verdict and submission id, or ("unknown", None) when notarytool
    gave no readable answer."""
    try:
        data = json.loads(text)
        return data.get("status", "unknown"), data.get("id")
    except (json.JSONDecodeError, AttributeError):
        return "unknown", None


def can_resume(state, version, tag_commit, in_git=True):
    """A build in dist/ is picked up again only if it is this version, built
    from the commit the tag still points at. Outside a git checkout there is
    no tag, and the version alone decides."""
    if not state or state.get("version") != version:
        return False
    if in_git:
        return tag_commit is not None and state.get("commit") == tag_commit
    return state.get("commit") is None


def developer_id(find_identity_output, team):
    match = re.search(rf'"(Developer ID Application: .*\({team}\))"', find_identity_output)
    return match.group(1) if match else None


def requirement(identifier):
    """The same rule the app and its helper apply to each other over XPC."""
    return f'anchor apple generic and certificate leaf[subject.OU] = "{TEAM}" and identifier "{identifier}"'


def cask(version, sha256):
    """The whole cask, rewritten on every release, so it is changed here and
    never by hand in the tap.

    Uninstall only quits the app. Homebrew runs the uninstall steps on every
    upgrade too, so removing the helper there would mean setting Octal up
    again after each one, and a step that needs the app fails outright once
    someone has deleted it by hand. The helper stays registered and idle; the
    app repairs a stale registration when it next runs.

    Zap asks the app to unregister the helper. It goes through the shell so a
    missing app is skipped instead of being an error. Stopping the helper by
    its launchd label instead would leave macOS listing it as enabled."""
    return f'''cask "{CASK}" do
  version "{version}"
  sha256 "{sha256}"

  url "https://github.com/{REPO}/releases/download/v#{{version}}/Octal-#{{version}}.dmg"
  name "Octal"
  desc "Keep local agents working with the MacBook lid closed"
  homepage "https://github.com/{REPO}"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "Octal.app"

  uninstall quit: "{IDENTIFIER}"

  zap script: {{
        executable:   "/bin/sh",
        args:         ["-c", "[ -x '#{{appdir}}/Octal.app/Contents/MacOS/Octal' ] && " \\
                             "'#{{appdir}}/Octal.app/Contents/MacOS/Octal' --unregister-helper; true"],
        must_succeed: false,
      }},
      trash:  "~/Library/Preferences/{IDENTIFIER}.plist"
end
'''


def asset_sha256(digest):
    algorithm, _, value = (digest or "").partition(":")
    if algorithm != "sha256" or not re.fullmatch(r"[0-9a-f]{64}", value):
        raise ReleaseError(f"GitHub gave no sha256 for the DMG (got {digest!r})")
    return value


# --- Steps ---


class Release:
    def __init__(self, version):
        self.version = version
        self.tag = f"v{version}"
        self.dmg = DIST / f"Octal-{version}.dmg"
        self.state_file = DIST / "release.json"

    def state(self):
        try:
            return json.loads(self.state_file.read_text())
        except (OSError, json.JSONDecodeError):
            return None

    def save_state(self, **fields):
        self.state_file.write_text(json.dumps({**(self.state() or {}), **fields}, indent=2) + "\n")

    def in_git(self):
        return succeeds("git", "rev-parse", "--is-inside-work-tree")

    def release_exists(self):
        return succeeds("gh", "release", "view", self.tag, "--repo", REPO)

    def tag_commit(self):
        result = run("git", "rev-parse", "-q", "--verify", f"refs/tags/{self.tag}^{{commit}}", check=False, quiet=True)
        return result.stdout.strip() if result.returncode == 0 else None

    def head(self):
        return output("git", "rev-parse", "HEAD")

    def prepare_tag(self):
        commit = self.tag_commit()
        pushed = commit is not None and succeeds("git", "ls-remote", "--exit-code", "--tags", "origin", f"refs/tags/{self.tag}")
        action = tag_action(self.tag, commit, self.head(), pushed)
        if action == "create":
            run("git", "tag", "-a", self.tag, "-m", f"Octal {self.version}")
            print(f"tagged HEAD as {self.tag} (local only until --publish)")
        elif action == "move":
            run("git", "tag", "-f", "-a", self.tag, "-m", f"Octal {self.version}", quiet=True)
            print(f"moved the unpublished tag {self.tag} to HEAD")

    def require_clean_tree(self):
        if output("git", "status", "--porcelain"):
            raise ReleaseError("commit or stash your changes first")

    def check(self):
        step("Checking the tree and tools")
        git = self.in_git()
        if git:
            self.require_clean_tree()
        else:
            print("not a git checkout: this build can be installed, but not published")
        identity = developer_id(output("security", "find-identity", "-v", "-p", "codesigning"), TEAM)
        if not identity:
            raise ReleaseError(f"no Developer ID Application certificate for team {TEAM}")
        if not shutil.which("xcodegen"):
            raise ReleaseError("xcodegen not found (brew install xcodegen)")
        if not shutil.which("create-dmg"):
            raise ReleaseError("create-dmg not found (npm install --global create-dmg)")
        # It loads a native module built for one Node version, and fails to
        # start under another. Better to learn that before the build.
        if not succeeds("create-dmg", "--version"):
            raise ReleaseError("create-dmg does not start under this Node version; reinstall it, "
                               "or run this script under the Node it was installed with")
        try:
            run("xcrun", "notarytool", "history", "--keychain-profile", NOTARY_PROFILE, quiet=True)
        except ReleaseError as error:
            raise ReleaseError(f"notarytool profile {NOTARY_PROFILE} is missing or unusable: {error}")
        if git and self.release_exists():
            raise ReleaseError(f"release {self.tag} already exists on GitHub; published releases are never replaced")
        step("Running the tests")
        run(ROOT / "scripts" / "test", "--signed")
        if git:
            # The build and tag are of what is committed.
            self.require_clean_tree()
            self.prepare_tag()
        print(f"signing as: {identity}")
        return identity

    def build(self):
        step("Building Release")
        shutil.rmtree(BUILD, ignore_errors=True)
        shutil.rmtree(DIST, ignore_errors=True)
        DIST.mkdir(parents=True)
        run("xcodegen", "generate", "--quiet")
        run("xcodebuild", "-project", "Octal.xcodeproj", "-scheme", "Octal", "-configuration", "Release",
            "-destination", "generic/platform=macOS", "-derivedDataPath", BUILD,
            f"MARKETING_VERSION={self.version}", "build", "-quiet")
        plist = APP / "Contents" / "Info.plist"
        built = output("/usr/libexec/PlistBuddy", "-c", "Print :CFBundleShortVersionString", plist)
        number = output("/usr/libexec/PlistBuddy", "-c", "Print :CFBundleVersion", plist)
        if built != self.version:
            raise ReleaseError(f"the app says {built}, expected {self.version}")
        print(f"Octal {built} ({number})")

    def verify(self):
        """Xcode signs the app and the helper it embeds. This checks what
        notarization and the helper's own peer check will each require."""
        step("Checking the signatures")
        for code, identifier in ((HELPER, f"{IDENTIFIER}.helper"), (APP, IDENTIFIER)):
            run("codesign", "--verify", "--strict", f"-R={requirement(identifier)}", code)
            details = run("codesign", "-dvv", code, quiet=True).stderr
            if "Timestamp=" not in details:
                raise ReleaseError(f"{code.name} has no secure timestamp, which notarization rejects")
            if not re.search(r"flags=.*runtime", details):
                raise ReleaseError(f"{code.name} lacks the hardened runtime, which notarization rejects")
            entitlements = run("codesign", "-d", "--entitlements", "-", code, quiet=True).stdout
            if "get-task-allow" in entitlements:
                raise ReleaseError(f"{code.name} carries get-task-allow, which notarization rejects")
        run("codesign", "--verify", "--deep", "--strict", APP)
        run("plutil", "-lint", APP / "Contents" / "Library" / "LaunchDaemons" / f"{IDENTIFIER}.helper.plist", quiet=True)

    def package(self, identity):
        step("Packaging")
        run("create-dmg", APP, DIST, "--overwrite", f"--identity={identity}", quiet=True)
        (DIST / f"Octal {self.version}.dmg").rename(self.dmg)
        print(self.dmg)

    def notarize(self, wait):
        """The submission id is saved before waiting, so a wait cut short by
        sleep or a lost connection resumes on the next run; Apple carries on
        with the submission either way. Without waiting, Apple is asked once
        and False means it is still working."""
        step("Notarizing (usually minutes)")
        submission = (self.state() or {}).get("submission")
        if submission:
            print(f"resuming submission {submission}")
        else:
            submitted = run("xcrun", "notarytool", "submit", self.dmg, "--keychain-profile", NOTARY_PROFILE,
                            "--output-format", "json", capture=True, check=False)
            submission = notarization_result(submitted.stdout)[1]
            if not submission:
                raise ReleaseError("notarytool did not accept the upload")
            self.save_state(submission=submission)
            print(f"submitted {submission}")
        if wait:
            print(f"waiting for Apple; if this stops, rerun: uv run scripts/release.py {self.version}")
        answer = run("xcrun", "notarytool", "wait" if wait else "info", submission,
                     "--keychain-profile", NOTARY_PROFILE, "--output-format", "json", capture=True, check=False)
        report = DIST / "notarization.json"
        report.write_text(answer.stdout)
        status = notarization_result(answer.stdout)[0]
        if status == "In Progress" and not wait:
            return False
        if status == "unknown":
            raise ReleaseError(f"lost track of submission {submission} while waiting; "
                               f"rerun uv run scripts/release.py {self.version} to keep waiting")
        if status != "Accepted":
            log = DIST / "notarization-log.json"
            run("xcrun", "notarytool", "log", submission, "--keychain-profile", NOTARY_PROFILE, log, check=False)
            self.state_file.unlink(missing_ok=True)
            raise ReleaseError(f"notarization {status}; see {report} and {log}")
        run("xcrun", "stapler", "staple", self.dmg)
        run("spctl", "--assess", "--type", "open", "--context", "context:primary-signature", self.dmg)
        print("notarized and stapled")
        return True

    def make(self, wait=True):
        git = self.in_git()
        state = self.state()
        if can_resume(state, self.version, self.tag_commit() if git else None, git) and self.dmg.exists():
            if git and self.release_exists():
                raise ReleaseError(f"release {self.tag} already exists on GitHub")
            step(f"Resuming the {self.version} build in dist/")
        else:
            identity = self.check()
            self.build()
            self.verify()
            self.package(identity)
            self.save_state(version=self.version, commit=self.tag_commit() if git else None)
        if not self.notarize(wait):
            step(f"Apple is still notarizing. Check again with: uv run scripts/release.py {self.version} --no-wait")
            return
        if git:
            step(f"Done. Review dist/, then run: uv run scripts/release.py {self.version} --publish")
        else:
            step(f"Done: {self.dmg}")

    def can_push_to_tap(self):
        result = run("gh", "api", f"repos/{TAP}", "--jq", ".permissions.push", capture=True, check=False)
        return result.stdout.strip() == "true"

    def published_cask(self):
        """The cask's text and blob sha in the tap, or (None, None) before the
        first release that has one."""
        result = subprocess.run(["gh", "api", f"repos/{TAP}/contents/{CASK_PATH}"],
                                cwd=ROOT, text=True, capture_output=True)
        if result.returncode != 0:
            if "HTTP 404" in result.stderr:
                return None, None
            raise ReleaseError(f"could not read {CASK_PATH} from {TAP}: {result.stderr.strip()}")
        try:
            data = json.loads(result.stdout)
            return base64.b64decode(data["content"]).decode(), data["sha"]
        except (ValueError, KeyError, TypeError) as error:
            raise ReleaseError(f"could not read {CASK_PATH} from {TAP}: {error!r}")

    def published_sha256(self):
        """GitHub hashes the DMG as it is uploaded, so this is the checksum of
        exactly what Homebrew will download."""
        result = run("gh", "api", f"repos/{REPO}/releases/tags/{self.tag}",
                     "--jq", f'.assets[] | select(.name == "{self.dmg.name}") | .digest',
                     capture=True, check=False)
        if result.returncode != 0:
            raise ReleaseError(f"could not read the assets of {self.tag}")
        return asset_sha256(result.stdout.strip())

    def update_tap(self):
        step(f"Pointing the Homebrew cask at {self.tag}")
        text = cask(self.version, self.published_sha256())
        published, blob = self.published_cask()
        if published == text:
            print(f"{TAP} already has {self.version}")
            return
        body = {"message": f"{CASK} {self.version}", "content": base64.b64encode(text.encode()).decode()}
        if blob:
            body["sha"] = blob
        result = subprocess.run(["gh", "api", "--method", "PUT", f"repos/{TAP}/contents/{CASK_PATH}", "--input", "-"],
                                cwd=ROOT, text=True, input=json.dumps(body), capture_output=True)
        if result.returncode != 0:
            raise ReleaseError(f"could not write {CASK_PATH} to {TAP}: {result.stderr.strip()}")
        print(f"https://github.com/{TAP}/blob/HEAD/{CASK_PATH}")

    def tap(self):
        if not self.release_exists():
            raise ReleaseError(f"publish {self.tag} first")
        if not self.can_push_to_tap():
            raise ReleaseError(f"gh cannot push to {TAP}")
        self.update_tap()

    def publish(self):
        step(f"Publishing {self.tag}")
        if not self.in_git():
            raise ReleaseError(f"publishing needs a git checkout of {REPO}")
        if not self.dmg.exists():
            raise ReleaseError(f"build the release first: uv run scripts/release.py {self.version}")
        if self.release_exists():
            raise ReleaseError(f"release {self.tag} already exists on GitHub")
        tag_commit = self.tag_commit()
        if tag_commit is None or not can_resume(self.state(), self.version, tag_commit):
            raise ReleaseError(f"dist/ was not built from {self.tag}; build the release again")
        if not succeeds("git", "merge-base", "--is-ancestor", tag_commit, "HEAD"):
            raise ReleaseError(f"{self.tag} is not on the current branch")
        if not succeeds("xcrun", "stapler", "validate", self.dmg):
            raise ReleaseError(f"{self.dmg} is not notarized")
        if not self.can_push_to_tap():
            raise ReleaseError(f"gh cannot push to {TAP}")
        branch = output("git", "branch", "--show-current")
        if not branch:
            raise ReleaseError("check out the branch being released")
        run("git", "push", "origin", branch, self.tag)
        run("gh", "release", "create", self.tag, self.dmg, "--repo", REPO,
            "--title", f"Octal {self.version}", "--generate-notes")
        print(f"published https://github.com/{REPO}/releases/tag/{self.tag}")
        try:
            self.update_tap()
        except ReleaseError as error:
            raise ReleaseError(f"{self.tag} is published, but the cask was not updated ({error}); "
                               f"retry with: uv run scripts/release.py {self.version} --tap")


def main():
    parser = argparse.ArgumentParser(description="Build, or publish, an Octal release.")
    parser.add_argument("version", help="X.Y.Z")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--publish", action="store_true", help="publish the release already built in dist/")
    action.add_argument("--tap", action="store_true", help="point the Homebrew cask at the published release")
    action.add_argument("--no-wait", action="store_true", help="return while Apple is still notarizing")
    args = parser.parse_args()
    if not VERSION.fullmatch(args.version):
        parser.error("version must be X.Y.Z")

    os.environ.setdefault("DEVELOPER_DIR", "/Applications/Xcode.app/Contents/Developer")
    sys.stdout.reconfigure(line_buffering=True)
    release = Release(args.version)
    try:
        if args.publish:
            release.publish()
        elif args.tap:
            release.tap()
        else:
            release.make(wait=not args.no_wait)
    except ReleaseError as error:
        sys.exit(f"error: {error}")


if __name__ == "__main__":
    main()
