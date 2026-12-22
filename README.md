# Octal

Octal is a macOS menu bar app that keeps local agents working with the lid closed. [Hardware notes](docs/hardware.md) cover the original experiments. See [the plan](PLAN.md) for remaining release work.

## Set up Octal

1. Open Octal from Applications and choose **Get Started** and **Set Up Helper**.
2. If macOS requests approval, go to **System Settings → General → Login Items → Background App Activity**. Turn on Octal (Octal Debug for development builds). Older versions call this section **Allow in Background**. macOS adds the row automatically. Leave Open at Login unchanged.
3. Octal advances when the signed helper responds. Click **Done** and look for the Octal coil in the menu bar. To replay the walkthrough, open **Settings → Replay Onboarding**.

To move Octal to the start of the status icons, hold **Command** and drag the coil left along the menu bar. macOS remembers the position.

![Octal’s background approval animation](docs/onboarding.gif)

## Keep working with the lid closed

Choose **Stay Awake** or **Stay Awake For**. Select 30 minutes, 1 hour, 2 hours, 4 hours or a custom duration between 1 minute and 24 hours. Wait for the coil to fill before closing the lid. Choose **Stop** to end early. Quitting Octal also ends the session.

**Stop at Low Battery or When Hot** starts checked in the menu. Both modes stop at the low battery level (20% by default) or serious thermal pressure. Settings lets you change the level. Unchecking the item disables these cutoffs until you check it again. The timer and crash recovery remain active. Keep your Mac on a ventilated surface and stop Octal before putting it in a bag.

## Build and check

Use macOS with Xcode and XcodeGen. The project targets macOS 14 and later. The tested hardware is one Apple silicon Mac on macOS 27.2.1. The debug build uses the Apple Development identity for the team specified in `project.yml` and `Sources/Shared/Protocol.swift`.

```sh
scripts/test
scripts/test --signed
scripts/build
```

The first command runs controller tests with a simulated clock, hardware and recovery record. The signed suite additionally exercises a real anonymous XPC listener with matching and mismatched signatures. Both keep the power settings untouched. The build script generates the Xcode project and verifies the app and embedded helper. It doesn't register anything.

`uv run scripts/release.py 0.1.0` runs the signed tests, builds the universal Developer ID app, packages `dist/Octal-0.1.0.dmg` with `create-dmg`, submits it to Apple for notarization and staples the ticket. It reuses the `flow-notary` notarytool keychain profile from Flow, which belongs to the same team. Add `--no-wait` to return while Apple is still working, then rerun to check. From a clean git checkout, `--publish` pushes the branch and tag, creates the GitHub release and writes the `octal` cask to the Homebrew tap. `--tap` repeats only the cask step.

## Supervised integration test

Use a fresh build in Applications. Before replacing an existing build, end any session, use **Settings → Remove** to unregister the helper and quit Octal. Run the new build from Applications and follow onboarding. The debug app is at `.build/Xcode/Build/Products/Debug/Octal Debug.app` after building.

Run `scripts/observe` from the repository to record 100 seconds of lid, display, power and recovery state under `runs/`. Choose **Stay Awake For → Custom** and set one minute. Close the lid on a ventilated desk for about 80 seconds. Reopen it and compare the trace with the power log. Confirm the timer expired, SleepDisabled returned to 0 and the recovery marker disappeared. The observer pauses during actual system sleep.

## How the helper works

- The app registers a bundled launch daemon using SMAppService. The daemon and client check each other's signing identifiers and Apple team. Debug and release have separate identifiers. Only the active console user can start work. A second connection cannot renew or stop someone else's session.
- The daemon serializes requests and monitors once a second while active. A zero duration means no timer. Renewals must arrive within 90 seconds. Expiry, disconnect, user changes and termination end the session independently of the battery and thermal setting. The app normally renews every 10 seconds.
- The helper refuses to start on a closed lid, ambiguous sleep flag or preexisting override. It creates a root-only marker in `/private/var/db` before writing, verifies each change, and retries failed restoration every five seconds. Startup reconciles a leftover record before accepting new sessions. Only a verified off baseline can be overridden.
- The prototype uses the Phase 1 battery registry readings. With protections enabled, it stops on serious or critical thermal pressure, at the battery reserve while running on battery or not charging, or if readings are missing. The helper polls once per second while active.
- With a closed lid and a single confirmed internal display, the helper asks the display to sleep. After restoring the override it requests system sleep only for an owned session with the same active user and a fresh closed-lid and display check. A startup repair never forces sleep.

## Recovery

If the helper reports recovery pending, leave it enabled and check `pmset -g`. Inspect the debug marker at `/private/var/db/dev.thetinygoat.octal.debug.helper.restore`. If Octal's override remains stuck at 1 after stopping the client, confirm another utility did not set it and run `sudo /usr/bin/pmset -a disablesleep 0` in Terminal. Verify the flag and helper status again. Never reset all power preferences. The global setting has no per-app ownership metadata. An identical change made by another utility may be indistinguishable.

## Phase 2 hardware test

On December 21, 2026 the earlier signed debug client connected to the system daemon on battery. The observer first saw the enabled override and root-owned marker at 17:23:29. At 17:23:58 the lid was closed and the internal display asleep. At 17:24:03 the screen was locked and Codex ran the controller tests. The override and marker cleared by 17:24:13. The power log recorded Software Sleep at 17:24:18 and lid wake at 17:26:45. The daemon reported timer expiry. The temporary installation was unregistered and removed from Applications.

The final changes to first-registration messaging and recovery retries were verified by rebuilding and running the signed test suite. The physical timer run preceded those changes. Reboot, forced daemon failure, external displays, charger changes and long-duration work still need live testing.
