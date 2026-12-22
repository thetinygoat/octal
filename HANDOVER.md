# Octal handover for Claude

**22 December 2026 · Phase 3 implemented · Notarized release build installed**

Octal is a Swift macOS menu bar utility for keeping local agents working with a MacBook lid closed, including on battery without an external monitor. The agent stays in its existing app. Octal needs no access to conversations, credentials or terminal processes. The intended release is a Developer ID–signed, notarized DMG for direct download.

**Start here.** Run `scripts/test` from the project root. The highest-value next check is a supervised one-minute session through the **current menu bar UI**. The successful closed-lid timer test used the earlier signed terminal client. The current UI has been tested through onboarding and settings. Keep the user's installed copy and power settings intact during routine development.

## Current machine and project

- The working directory is `~/Code/octal`, a checkout of `github.com/thetinygoat/octal`.
- At handover, the notarized release `/Applications/Octal.app` and its approved helper were running, and the debug build had been removed. The installed bundle passed deep signature verification. **Stay Awake was off**, `SleepDisabled` was 0 and the recovery marker was absent. Recheck before assuming the state is unchanged.
- Xcode 27.2 and XcodeGen 2.49 were used on Apple silicon. The deployment target is macOS 14. Hardware evidence covers one MacBook on macOS 27.2.1.
- [README.md](README.md) covers usage, setup and recovery. [PLAN.md](PLAN.md) records design intent. [Hardware observations](docs/hardware.md) explain the choice of power controls. The Phase 1 harness and the Phase 2 terminal client were retired.

## Product decisions to preserve

- Keep the interface small, with no Dock icon or main window. **Stay Awake** runs indefinitely. **Stay Awake For** offers 30 minutes, 1, 2 or 4 hours and a custom range of 1 minute to 24 hours.
- Both modes share one persistent **Stop at Low Battery or When Hot** checkmark in the menu, on by default. The code still calls it protections. It replaces the original Auto mode. Settings only sets the low battery level, 20% by default. Unchecking it bypasses the battery and thermal cutoffs. Timers, ownership checks and crash recovery stay active.
- The user wanted animated onboarding. The [animation](docs/onboarding.gif) illustrates the icon moving into Background App Activity. macOS adds the row during registration. The user enables its switch if prompted. **Open at Login** is a separate setting. Setup advances after the helper responds.
- The user prefers the menu bar coil at the left edge of the status icons. Its stable AppKit autosave name is `Octal`. macOS controls placement. Command-drag can reposition it. Exact placement after the last update was unverified.
- Display sleep and password enforcement are separate. Octal leaves the password grace period preference alone. Never promise immediate authentication on reopening.

## Code map

| Files | Responsibility |
| --- | --- |
| [AppDelegate](Sources/App/AppDelegate.swift), [Settings](Sources/App/Settings.swift), [Preferences](Sources/App/Preferences.swift) | AppKit status item and menu, SwiftUI windows, saved choices |
| [Onboarding](Sources/App/Onboarding.swift), [Artwork](Sources/App/Artwork.swift), [Badge](Sources/App/Badge.swift) | Three-step walkthrough, animations and Reduce Motion support |
| [Model](Sources/App/Model.swift), [Client](Sources/App/Client.swift) | Service registration, UI state, heartbeat and long-lived XPC connection |
| [Protocol](Sources/Shared/Protocol.swift), [Readings](Sources/Shared/Readings.swift) | Signing requirements, requests, snapshots, battery and thermal data |
| [Helper entry point](Sources/Helper/main.swift), [Server](Sources/Helper/Server.swift), [daemon template](Resources/Daemon.plist) | Root launch daemon, signed listener, per-connection ownership and serial queue |
| [Controller](Sources/Helper/Controller.swift), [MacPower](Sources/Helper/MacPower.swift) | Session rules, recovery, fixed power commands and readback |
| [Tests](Tests/main.swift), [project.yml](project.yml) | Standalone tests and XcodeGen build definition |

## Power and recovery rules

1. A session belongs to one XPC connection from the active console user. Both peers check signing identity. The app usually renews every 10 seconds. A 90-second missed-renewal deadline catches a hung client. Disconnect, console user change, expiry and shutdown trigger restoration.
2. Start only with the lid open and a verified off baseline. Create a root-owned marker before changing the system-wide `pmset` flag. The debug marker is `/private/var/db/dev.thetinygoat.octal.debug.helper.restore`. Read back the actual `IOPMrootDomain` flag. An absent line in `pmset -g` is ambiguous.
3. The public idle assertion allowed lid-close sleep in testing. The undocumented `disablesleep` override kept work running but left the display awake. The helper separately requests display sleep on closure.
4. Restore and verify the flag before clearing the marker. Retry failures every five seconds. When only marker deletion failed, retry only deletion. Startup repairs interrupted changes without forcing sleep. The global flag cannot distinguish identical changes by another utility.
5. Clearing the override alone left the closed Mac running for at least 44 seconds. For an owned session with the same console user, request system sleep after restoration. Both display and system sleep requests require a fresh closed-lid check, the expected flag and exactly one built-in display.

## Build and test

Run from the project root. These commands do not register the helper or change sleep settings.

```sh
scripts/test
scripts/test --signed
scripts/build
```

The last signed run passed **25 checks** covering 3 preference cases, 19 controller cases and 3 anonymous XPC checks. The signed suite includes the unsigned tests. The build script regenerates the ignored Xcode project and verifies the signed arm64 debug bundle at `.build/Xcode/Build/Products/Debug/Octal Debug.app`. Edit `project.yml` for project changes. Debug and release identifiers are `dev.thetinygoat.octal.debug` and `dev.thetinygoat.octal`, each with a `.helper` suffix for the daemon. Keep signing requirements in sync with the build scripts.

For a replacement build, stop any active session, verify restoration, unregister via **Settings → Remove**, quit and replace the bundle in Applications. Re-run onboarding. A registration error can accompany a successful request for approval. Check `SMAppService.status` before reporting failure. If recovery is pending, keep the helper available and follow [recovery instructions](README.md#recovery).

## Remaining work in priority order

1. **Verify the menu path.** With the user present on a ventilated desk, run `scripts/observe`, choose a one-minute custom timer and close the lid for about 80 seconds. Compare `runs/` samples with sleep events. Verify agent progress, display sleep, expiry, a cleared flag, no marker and actual system sleep. The earlier daemon test logged sleep five seconds after restoration.
2. **Finish protection monitoring.** Current code polls once per second. It treats unplugged or connected-but-not-charging as draining and stops immediately on missing readings. Test charging limits and power transitions. Consider power and thermal notifications with periodic rechecks and a bounded retry for transient missing data. Simulate heat and low battery.
3. **Exercise failure paths on hardware.** Cover app and helper crashes separately, a hung client, reboot, revoked approval, upgrades, removal, long runs, external displays and manual Sleep. Existing failure tests use simulated hardware and records. Check that the UI reports recovery failures clearly.
4. **Prepare distribution.** `scripts/release.py`, modelled on Flow's, builds the universal Developer ID app with the hardened runtime and secure timestamps, packages a signed DMG with `create-dmg`, then notarizes and staples it using Flow's `flow-notary` notarytool keychain profile. `--publish` creates the GitHub release and updates the `octal` cask in `thetinygoat/homebrew-tap`, but it needs a git checkout of `thetinygoat/octal`, which did not exist when this was written. Nothing has been published. Test a clean install from the DMG. `create-dmg` fails to start under Node 26; run the script with `fnm exec --using=v24.24.0` until it is reinstalled. Flow's release workflow is a reference. The sibling `../flow` checkout was absent at handover. Defer automatic updates until helper replacement is verified.
