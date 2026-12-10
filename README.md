# Ramsha

**Send anything to your phone with one key. No cloud, works with LocalSend.**

> Ramsha is in **public beta**. It works day to day, but expect rough edges. Please use **Report a Problem…** in the app (or open an issue) when something breaks.

Select files in Finder, press **⌃⌘P**, and they're on your phone. Ramsha is a small Mac menu bar app that sends to the free [LocalSend](https://localsend.org) app on Android or iPhone, over your own Wi-Fi.

<!-- Demo GIF goes here: press ⌃⌘P in Finder → phone buzzes -->

## What only Ramsha does

- **One key to *your* phone.** No app to open and no device list to pick from. Your phone is remembered and recognized by its encryption key, so another device can't pretend to be it.
- **A waiting list.** Phone asleep or LocalSend closed? Sends wait, then go by themselves when the phone is back.
- **Send Again.** Your last sends are one click away in the menu bar.
- **Smaller photos and videos.** Optional: big photos become high-quality JPEGs (location and date kept) and big videos become 720p.

## Every way to send

| From | How |
| --- | --- |
| Finder | Select files, press **⌃⌘P** (or right-click → Quick Actions → Send to My Phone) |
| Anywhere | **⌃⌘V** sends your clipboard: text, a link, an image or copied files |
| Browser | **⌃⌘L** sends the open tab (Safari, Chrome, Edge, Brave, Arc) |
| Any app | Selected text → right-click → Services → **Send Text to My Phone** |
| Share menu | **Send to My Phone** in Photos, Safari, Preview and more |
| Scripts | `open "ramsha://text?value=Hello"`, `ramsha://send?path=…`, `ramsha://clipboard`, `ramsha://tab` |

Folders are sent as one zip file. With several saved devices you can pick one, or send to all at once.

## Phone → Mac

Send from LocalSend on your phone to the Mac:

- Files from **your own** phone save to Downloads without a prompt.
- Text from your phone lands straight on the Mac clipboard.
- Anything from other devices asks first.
- Transfers are encrypted, and recent ones are listed in the menu bar.

## Install

Needs macOS 13 or later. Paste this in Terminal:

```bash
curl -fsSL https://hasanalqaisi.github.io/ramsha/install.sh | bash
```

Ramsha installs to `~/Applications`, starts in the menu bar, and updates itself (it checks once a day; you can turn that off in Settings).

Then set it up in a minute:

1. Install [LocalSend](https://localsend.org/download) on your phone, then open it (same Wi-Fi, Encryption on).
2. Open Ramsha and either click **This Is My Phone** or **scan the QR code** with your phone's camera.
3. Press **Show Me**, then **⌃⌘P**, and watch your phone.

To uninstall:

```bash
curl -fsSL https://hasanalqaisi.github.io/ramsha/uninstall.sh | bash
```

## Something not working?

Click the gear in Ramsha's window → **Report a Problem…**. You'll see exactly what gets attached (versions and Ramsha's log, with names, addresses and file names hidden) before it opens a GitHub issue.

## Build from source

Needs macOS 13+ and Xcode.

```bash
./scripts/install.sh
```

This builds `~/Applications/Ramsha.app` from your checkout, adds the Finder Quick Actions and the Share extension, and starts Ramsha. Releasing is described in [RELEASING.md](RELEASING.md).

## How it works

Ramsha speaks the [LocalSend v2 protocol](https://github.com/localsend/protocol) directly:

- **Discovery:** multicast discovery, with fallback to an address you type.
- **Sending:** HTTPS with a pinned key for saved devices.
- **Receiving:** HTTPS with a self-signed certificate.

## Privacy

Your files and text go straight from your Mac to your phone over your own Wi-Fi. Ramsha has no account, no server and no tracking. The only time it goes online is the daily update check, which downloads the update feed from GitHub and sends nothing about you or your files.

## License

[MIT](LICENSE). Ramsha works with LocalSend but isn't made by or affiliated with the LocalSend project.
