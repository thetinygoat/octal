# Hardware observations

Mac16,8 running macOS 27.2.1 (26B131), December 21, 2026. Times below are local. Battery controls started at 90%, nominal thermal pressure and no external display. An existing caffeinate process held idle assertions throughout the controls. We left it running to preserve the user's environment.

| Run | First closed sample | System sleep event | Longest gap |
| --- | --- | --- | --- |
| Baseline on battery | 15:50:14 | 15:50:18, Clamshell Sleep | 84.79 s |
| IOKit idle assertion on battery | 15:54:42 | 15:54:47, Clamshell Sleep | 23.24 s |

The display reported asleep when the lid closed. The system then stopped scheduling the probe in both tests. The second test used a verified PreventUserIdleSystemSleep assertion with a two-minute timeout that was still active at lid close and through sleep entry. The earlier 15:52 attempt expired too soon to count. Both completed tests ended with SleepDisabled at 0.

The system-wide section in `pmset -g` did not list SleepDisabled at baseline. The live IOPMrootDomain property explicitly reported No. The experiment uses that property rather than inferring state from missing output.

## Plain override on battery

The live flag changed to 1 at 15:56:45. The lid was first observed closed at 15:57:08. All 23 closed samples during the active interval showed the internal display as awake. The guard tests and Swift type-check ran from this Codex session between 15:57:13 and 15:57:17 while the lid was closed.

The flag returned to 0 at 15:57:32 with the lid still closed. Samples continued through 15:58:16, at least 44 seconds after verified restoration, with the display still reported awake. No heartbeat gap exceeded 1.01 seconds. Restoration alone did not cause prompt sleep in this configuration. An existing display assertion may affect this result.

## Managed override

The probe first reported a closed lid at 16:00:43 and a sleeping built-in display by 16:00:44 after requesting display sleep. At 16:00:57 and 16:01:01 the session registry reported the screen locked. Codex ran Swift type-checking, ShellCheck and all six simulated guard cases from 16:00:50 to 16:00:53 with the lid closed and the display asleep.

There were 37 closed-lid samples on battery during the active interval. The longest gap between samples during that interval was 1.10 seconds. The guard cleared SleepDisabled by 16:01:21. The probe rechecked the lid and built-in display and requested system sleep. The power log shows Software Sleep at 16:01:26 and a lid wake at 16:03:43. The flag was still 0 after wake.

For the helper prototype, treat display sleep, keeping the system awake, and putting it back to sleep as separate operations. Verify restoration before requesting sleep. Avoid forcing sleep when the lid is open, an external display is present, the user has changed the setting, or state is unclear. Screen lock follows the user's settings. The observation here does not establish a lock guarantee on other Macs.

## Scope and remaining checks

Both the live registry and `pmset -g` confirmed normal sleep was enabled after the tests. The latter now lists an explicit SleepDisabled value of 0 where the original entry was absent. The existing caffeinate process was left alone. The plain override's event window was extracted separately from the power log because the runner did not save it during that test.

These short runs establish feasibility on one Mac on battery. They do not establish unattended reliability. The probe uses a separate shell guard for the experiment. A production helper still needs recovery across crashes and restarts. Validate long runs, other hardware and OS releases, AC and power transitions, the external-display case, and Apple menu Sleep before release.
