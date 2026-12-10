# Product

<!-- impeccable:product-schema 1 -->

## Platform

macos

Native macOS app (SwiftUI + AppKit), menu bar resident. Not in the schema's list (web, ios, android, adaptive); follow Apple's macOS Human Interface Guidelines.

## Users

Everyday Mac users with a phone (Android especially, which has no AirDrop with the Mac; iPhone owners too) who move files, photos, links and text from the Mac to their phone many times a day. LocalSend works for them but takes too many clicks: open the app, pick the device, every time.

## Product Purpose

Ramsha sends anything from the Mac to "My Phone" in one keystroke, over the local Wi-Fi, through the free LocalSend app on the phone. It also receives from the phone. Success: the user stops thinking about how to get something onto their phone.

## Positioning

The phone is remembered and recognized by its encryption key, so there is no app to open and no device list to choose from. Sends that can't go now wait in a list and go by themselves when the phone is back. Neighbouring tools (LocalSend's own Mac app, AirDrop alternatives) make you open them and pick a device every time.

## Operating Context

- Lives in the menu bar; the main window is small (380 pt wide), floating, opened for setup or for choosing files.
- Most sending happens without any Ramsha window: ⌃⌘P in Finder, ⌃⌘V clipboard, ⌃⌘L browser tab, Share menu, Services, `ramsha://` links. A progress bubble (HUD) shows the result.
- The menu bar panel holds: device switcher (several saved devices, or all at once), Send Clipboard / Browser Tab / Choose Files, waiting list, Recent (Send Again), Received (from the phone), settings toggles, Quit.
- Setup: find the phone on the network or pair via QR code; LocalSend must be open on the phone with Encryption on.

## Capabilities and Constraints

- LocalSend v2 protocol; HTTPS with pinned keys for saved devices.
- Optional: shrink large photos/videos, zip folders, auto-accept files and auto-copy text from own devices, open at login.
- Phone must be on the same Wi-Fi with LocalSend open; on iPhone, LocalSend stops listening soon after it is backgrounded.
- macOS 13+.
- Undecided: distribution (free one-line install + Sparkle planned), license, paid Developer ID.

## Brand Commitments

- Name: Ramsha, رمشة, Arabic for a blink, as in في رمشة عين ("in the blink of an eye"): that's how long sending should take you (one shortcut), whatever the transfer itself takes. Bundle id `app.tryramsha.ramsha`.
- Current app icon and navy colour are not binding; the user is open to a new look as long as the features stay.
- Voice: plain, short, friendly; says what happens ("Waiting for your phone…", "It worked! Check your phone."). Not affiliated with LocalSend and must say so where it matters.

## Evidence on Hand

- README.md, docs/index.html, docs/launch-posts.md (drafts, not published).
- No users, testimonials, metrics or press yet. Do not invent any.

## Product Principles

1. One key beats one click: the best send needs no window at all.
2. The phone is "mine": remembered, trusted, never chosen from a list again.
3. Never lose a send: if it can't go now, it waits and goes later.
4. Stay on the Wi-Fi: no cloud, no account, nothing to sign up for.
5. Quiet until needed: a menu bar utility should feel small and calm.
