# Octal

Octal keeps local work running through a closed MacBook lid, even on battery with no external display. Start a session from the menu bar before closing the lid. The agent runs in its existing terminal or app. Octal needs no access to agent conversations, credentials or processes.

## 1. Prove closed-lid operation first

The [Phase 1 hardware results](docs/hardware.md) cover the battery path on macOS 27.2.1. The plain override kept work running but left the display awake. Clearing the flag alone did not trigger prompt sleep. The successful test requested display sleep on closure and system sleep after verified restoration, with fresh lid and display checks before each request.

Start with a supervised, time-limited test on an Apple silicon MacBook. Use a ventilated desk, never a bag. Record a timestamp every few seconds from a separate process and compare gaps with the macOS sleep log. Test a real agent run as well. A successful command alone proves very little.

- Establish the baseline with ordinary sleep settings. Test the public IOKit idle assertion as a control.
- Before any write, verify that the current sleep setting is readable and sleep is enabled. Prepare an independent timed rollback. Test the system-wide `pmset -a disablesleep 1` override, then restore the original setting and verify it.
- Repeat with the lid closed on power, on battery, and while unplugging and reconnecting power. Check display power, screen locking, network activity and agent progress.
- End the session with the lid still closed. Measure whether and when macOS sleeps. Repeat with the lid open and with an external display. Check whether the Apple menu Sleep action still works during a session.

**Release gate.** Demonstrate uninterrupted work and reliable cleanup on each supported configuration. If restoring the setting leaves a closed, undocked Mac running, resolve that before shipping. Evaluate a targeted sleep request only after a fresh lid and display check. Avoid forcing an open or docked Mac to sleep.

## 2. Keep the menu small

Phase 3 uses a native AppKit status item and menu with SwiftUI settings, duration picker and animated onboarding. The app starts with Keep Awake off, has no Dock icon and honors Reduce Motion. See [setup and usage](README.md).

| Menu action | Behavior |
| --- | --- |
| Stay Awake | Keep working until stopped. While either wake option is active, change this item to Stop and verify restoration when selected. |
| Stay Awake For | Offer 30 minutes, 1 hour, 2 hours, 4 hours and a custom duration. |
| ✓ Stop at Low Battery or When Hot | Checked by default. Apply the battery and thermal cutoffs to both wake options. Remember the choice across launches. |
| Settings | Set the low battery level, manage the helper and access recovery instructions. |
| Quit | End the session before exiting. |

Show one status line with the current mode and remaining time if applicable. Show battery level and heat only while active. Distinguish waiting for approval, active, off and recovery needed. When Octal stopped by itself, keep the reason in the status line after wake, for example “Off · stopped at low battery.” No automatic restart after a safety stop.

## 3. Put safety and restoration in the helper

Phase 2 introduced the [signed helper and supervised test procedure](README.md). The 45-second battery test verified XPC, continuous work through lid closure, display sleep, timer expiry and cleanup. The temporary test client was retired in Phase 3. Failure injection covers simulated crashes and retries. Live crash, reboot and power-transition checks remain open.

[Apple’s public idle assertion](https://developer.apple.com/documentation/iokit/kiopmassertiontypepreventuseridlesystemsleep) allows lid-close sleep. Use it for an optional open-lid mode only. For closed-lid sessions, isolate `pmset` behind a small Swift helper. [Apple’s implementation](https://github.com/apple-oss-distributions/PowerManagement/blob/main/pmset/pmset.m) treats `disablesleep` as system-wide. It is absent from the local manual and can outlive Octal. Treat compatibility as something to test on each macOS release.

- Register a bundled launch daemon through [SMAppService](https://developer.apple.com/documentation/servicemanagement/smappservice) on first use. Explain the need for admin approval. Use [signature-checked XPC](https://developer.apple.com/documentation/foundation/nsxpclistener/setconnectioncodesigningrequirement(_:)) and limit control to the active user. Accept only start, renew, stop, status and protection updates. The helper owns fixed command paths and arguments.
- Read the baseline before starting. If another tool already disabled sleep or the value is ambiguous, refuse the session and explain why. Save recovery state in a root-owned file before changing the setting. Read it back after each change. Never reset all power preferences or fight another utility.
- Give the app a short renewable session. Always stop on disconnect, missed renewals, logout or expiry. Enforce enabled protections in the helper even if the UI hangs. Bound command execution time. Configure launchd to restart the helper after failure and reconcile unfinished changes at startup before accepting another session.
- Clear the recovery record only after verified restoration. If restoration fails, retry, show a persistent warning and provide manual recovery steps. Restore before updating or removing the helper. Test unexpected removal separately. A global flag has no ownership token, so identical changes by another app cannot always be distinguished.

### Protections

Apply changes immediately, including during a timed run. When re-enabled, check current readings immediately. When unchecked, skip the rules below. Timer expiry, manual stop, sleep restoration and crash recovery always work independently of this setting.

| Input | Decision |
| --- | --- |
| [Internal battery](https://developer.apple.com/documentation/iokit/1523868-iopsnotificationcreaterunloopsou) at or below 20% while discharging | Refuse to start or end the session. Make the reserve configurable. Recheck on power changes. |
| [macOS thermal state](https://developer.apple.com/documentation/foundation/processinfo/thermalstate-swift.enum) is serious or critical | Refuse to start or end immediately, even on mains power. Use system thermal pressure instead of estimating a CPU temperature in degrees. |
| A required reading is unavailable or stale | Retry briefly, then release the override if still unknown. |

Read inputs at startup, subscribe to changes and periodically recheck during a session. Use simulated readings to test hot and low-battery paths. These safeguards cannot make enclosed operation safe. Follow [Apple’s ventilation guidance](https://support.apple.com/en-us/102336).

## 4. Build, verify and distribute

1. Use Flow’s XcodeGen layout with `project.yml`, `Sources/`, `Resources/`, `Tests/` and `scripts/`. Use `dev.thetinygoat.octal` and separate debug identities. Start with Flow’s macOS 14 deployment target, then narrow the supported range to tested versions. Sign helper integration builds with a real development identity.
2. Unit-test the decision rules and recovery logic with a fake clock, power source, thermal state and command runner. Verify the default checkmark, saved preference and live changes for both wake options. Confirm that disabling protections leaves timers and recovery intact. Test threshold crossings, competing settings, readback failures and a crash between each pair of writes.
3. Exercise the signed app on hardware. Kill the UI and helper separately, simulate a hang, reboot mid-session, revoke approval, and test update and removal. Confirm the original sleep behavior returns. Keep hardware-changing tests out of the default suite.
4. Adapt Flow’s release script. Sign the helper and app with Developer ID and hardened runtime. Create and sign `Octal-<version>.dmg`, [notarize and staple it](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow), verify Gatekeeper and test a clean install from the downloaded DMG. Publish separately to GitHub Releases. Defer Sparkle until helper replacement is tested.
