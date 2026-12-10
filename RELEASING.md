# Releasing Ramsha

Ramsha ships without a paid Apple Developer ID. Users install it with a one-line command, and it updates itself with [Sparkle](https://sparkle-project.org). Two keys make that safe, and both live only on the release Mac.

## The two keys (back them up)

| Key | Where | What it does | If you lose it |
| --- | --- | --- | --- |
| **Ramsha Code Signing** certificate | login keychain, backup in `~/.ramsha-signing/ramsha-signing.p12` (password in `p12-password.txt` next to it) | Signs every build. macOS keeps Ramsha's permissions across updates only while the certificate stays the same. The installer refuses builds that aren't signed with it. | Users must reinstall with the command, and macOS asks for permissions again. |
| **Sparkle update key** (EdDSA) | login keychain, account `ramsha`; backup in `~/.ramsha-signing/sparkle-private-key.txt` | Signs each update. Installed copies of Ramsha only accept updates signed with it (the public half is `SUPublicEDKey` in `Resources/Info.plist`). | Existing users can never be updated again. They'd have to reinstall by hand. |

Copy `~/.ramsha-signing` to a password manager or an encrypted drive. Never commit it.

To restore on a new Mac:

```bash
security import ramsha-signing.p12 -k ~/Library/Keychains/login.keychain-db -P "$(cat p12-password.txt)" -T /usr/bin/codesign
.build/sparkle-tools/<version>/bin/generate_keys --account ramsha -f sparkle-private-key.txt
```

## Making a release

1. Bump `VERSION` (e.g. `1.0.1`) and commit. The build number comes from the `BUILD` file at the repo root.
2. Run:

   ```bash
   scripts/release.sh --notes "Faster discovery
   Fixed the Share menu on macOS 15"
   ```

   This builds a universal app (Apple Silicon + Intel), signs it, zips it into `dist/Ramsha.zip`, signs the zip for Sparkle and adds the release to `docs/appcast.xml`.
3. When you're happy, revert `docs/appcast.xml` (`git checkout -- docs/appcast.xml`) and run it again with `--publish`. That tags `v<version>`, creates the GitHub release with `Ramsha.zip`, increments `BUILD`, and commits and pushes `BUILD` and the feed. Users get the update at their next daily check.

## Where things are served

GitHub Pages serves `docs/` at `https://hasanalqaisi.github.io/ramsha/`:

- `install.sh`: the one-line installer. It downloads `releases/latest/download/Ramsha.zip`.
- `uninstall.sh`: removes Ramsha and everything it added.
- `appcast.xml`: the update feed (`SUFeedURL` in `Resources/Info.plist`).

If the repository or domain changes, update `REPO` in `scripts/release.sh`, the URLs in `docs/install.sh` and `docs/uninstall.sh`, `SUFeedURL`, and `Diagnostics.issuesURL` in `Sources/Ramsha/Diagnostics.swift`.

## Testing an update locally

```bash
scripts/install.sh                         # installs the current version
# bump VERSION, commit, then:
scripts/release.sh --local                 # dist/appcast.xml + dist/v<version>/Ramsha.zip
(cd dist && python3 -m http.server 8765)   # in another terminal
defaults write app.tryramsha.ramsha Ramsha.feedURL http://localhost:8765/appcast.xml
# In Ramsha: gear menu → Check for Updates…
defaults delete app.tryramsha.ramsha Ramsha.feedURL   # afterwards
```

Testing the installer against a local zip:

```bash
RAMSHA_ZIP_URL=http://localhost:8765/v<version>/Ramsha.zip bash docs/install.sh
```

## Logs

```bash
log stream --predicate 'subsystem == "app.tryramsha.ramsha"' --info
```

Users send the same log with **Report a Problem…**.
