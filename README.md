<p align="center">
  <img src="assets/icon.svg" width="96" height="96" alt="Octal icon">
</p>

<h1 align="center">Octal</h1>

<p align="center">Keep local agents working with the MacBook lid closed.</p>

<p align="center">
  <a href="https://thetinygoat.dev/octal/">Website</a>
  ·
  <a href="https://github.com/thetinygoat/octal/releases/latest">Download</a>
</p>

Octal is a free, open-source menu bar app for macOS 14 and later that keeps your Mac awake with the lid closed, so AI coding agents and long builds keep running, even on battery and without an external monitor. Start an agent, choose **Stay Awake**, close the lid and walk away. The display turns off and the work carries on.

Your agent stays in whatever app it already runs in. Octal doesn't read conversations, credentials or terminal sessions.

## Install

Octal needs macOS 14 or later.

```sh
brew install --cask thetinygoat/tap/octal
```

Or download the latest DMG from [Releases](https://github.com/thetinygoat/octal/releases/latest), open it and drag Octal to Applications.

## Set up

1. Open Octal from Applications and click **Get Started**, then **Set Up Helper**.
2. If macOS asks for approval, open **System Settings → General → Login Items & Extensions** and switch on Octal under **Background App Activity**.
3. Click **Done**.

Octal now sits in your menu bar as a small coil. To move it, hold **Command** and drag it along the menu bar.

## Use

Click the coil and choose one of these:

- **Stay Awake** keeps your Mac awake until you stop it.
- **Stay Awake For** keeps it awake for 30 minutes, 1, 2 or 4 hours, or a custom time up to 24 hours.

Wait for the coil to fill in, then close the lid.

To end early, open the lid and choose **Stop**. Quitting Octal ends it too. If the lid is still closed when Octal stops, your Mac goes to sleep.

## Low battery and heat

**Stop at Low Battery or When Hot** is checked in the menu by default. While it's checked, Octal lets your Mac sleep when the battery gets low or your Mac gets too hot. Low means 20% unless you change it in **Settings**.

Uncheck it and Octal keeps going until you stop it or the timer ends. A closed Mac sheds heat poorly, so keep it on a hard surface and stop Octal before putting it in a bag.

## If your Mac won't sleep

Octal puts normal sleep back whenever it stops. If your Mac still won't sleep, check that no other app is keeping it awake, then run this in Terminal:

```sh
sudo /usr/bin/pmset -a disablesleep 0
```

## Uninstall

Open **Settings**, click **Uninstall…**, then quit Octal and move it to the Trash. With Homebrew, `brew uninstall --cask octal` does the same.

## FAQ

### Does Octal work on battery without a monitor?

Yes. Octal keeps your Mac awake after you close the lid, even on battery and without an external monitor. The display turns off and the work continues.

### How long can Octal keep my Mac awake?

**Stay Awake** keeps your Mac awake until you stop it. **Stay Awake For** runs for 30 minutes, 1, 2 or 4 hours, or a custom time up to 24 hours. If **Stop at Low Battery or When Hot** is checked, Octal can end the session earlier when the battery is low or the Mac is too hot.

### What happens if the battery is low or the Mac gets hot?

**Stop at Low Battery or When Hot** is checked by default. While it is checked, Octal lets your Mac sleep when the battery is low or the Mac gets too hot. Low means 20% unless you change it in **Settings**. Uncheck it and Octal keeps going until you stop it or the timer ends.

A closed Mac sheds heat poorly, so keep it on a hard surface and stop Octal before putting it in a bag.

### Does Octal read my agent's conversations?

No. Your agent stays in whatever app it already runs in. Octal doesn't read conversations, credentials or terminal sessions.

### How do I stop or uninstall Octal?

To stop a session, open the lid and choose **Stop**, or quit Octal. If the lid is still closed when Octal stops, your Mac goes to sleep.

To uninstall, open **Settings**, click **Uninstall…**, then quit Octal and move it to the Trash. With Homebrew, `brew uninstall --cask octal` does the same.

## Related tools

- [Gossip](https://thetinygoat.dev/gossip/): a message board that lets Claude Code, Codex and OpenCode talk to each other across sessions and machines.
- [Flow](https://getflowterm.app/): a native Mac terminal built on Ghostty, with a workspace per project and notifications when a coding agent needs you.

## License

MIT. See [LICENSE](LICENSE).
