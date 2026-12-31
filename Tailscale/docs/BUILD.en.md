# Building and releasing Sill with Tailscale

[简体中文](https://github.com/Silverhza/sill/blob/main/Tailscale/README.md) · **English** · [繁體中文](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.zh-Hant.md) · [日本語](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.ja.md) · [한국어](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.ko.md)

[Downloads, IPA sources, installation and pairing](README.en.md) · [Run GitHub Actions](https://github.com/Silverhza/sill/actions/workflows/sill-tailscale.yml)

## Tracking upstream

[main](https://github.com/Silverhza/sill/tree/main) follows upstream Nightly. [ios-stable](https://github.com/Silverhza/sill/tree/ios-stable) retains its original name and now carries stable builds for both platforms. Each branch pins an upstream tag and commit in `Tailscale/upstream`. Make integration changes in `main:Tailscale/` and run `both` manually to rebuild both channels.

- Checks are scheduled at minutes 7, 22, 37 and 52 of each hour. GitHub may delay them. Stable follows published `vX.Y.Z` releases, catching up one version per scheduled run in ascending order. Nightly reads the commit ID from the [upstream release notes](https://github.com/Saffsanity/sill/releases/tag/nightly) and checks the rolling tag against it at build time. A nightly replaced between checks can be missed.
- `release.py` selects the release and checks the packages, checksums and feeds. It skips complete releases when the upstream revision is unchanged. Manual runs always rebuild the latest selected release. If GitHub pauses the schedule after prolonged inactivity, re-enable the workflow in Actions.
- `merge.sh` keeps the integration directory, the fork homepage in `.github/README.md` and the destination branch’s workflows. It checks every other tracked file against upstream in a disposable checkout. Direct edits to upstream files, a moved tag or changes to an integration point stop the build.
- After the read-only build job succeeds, the publishing job reproduces the tested Git tree and verifies its ID. It pushes a sync commit with the upstream commit as a parent when the tree has changed. The publishing job never runs the built apps. The default GitHub Actions token is sufficient. No Tailscale key or Apple signing certificate is required.
- `publish.py` checks both bundle identifiers, versions, build numbers, channels, revisions and checksums, then verifies the hashes GitHub reports. Each stable release retains its `ios-vX.Y.Z` tag. Nightly updates the rolling `ios-nightly` prerelease. Actions also retains the packages and checksums for 90 days.
- The iOS build number is the number of commits reachable from the upstream revision plus the offset in `Tailscale/ios-build-offset`, currently 2. Increment the offset to ship an iOS fix against the same upstream commit. For a manual release built locally, reuse the previous Mac package only if all Mac build inputs are unchanged.
- `feed.py` derives the version and privacy descriptions from the IPA and includes both LiveContainer’s `buildNumber` and AltStore’s `buildVersion`. Each release includes a JSON source. After verification, the workflow updates the matching source and Mac release data together on the separate [feeds branch](https://github.com/Silverhza/sill/tree/feeds). Stable and Nightly have separate IPA sources. Some clients require a manual refresh and installation.

## Keeping changes separate

The upstream `Sources/`, `iOSClient/`, `Package.swift`, packaging scripts and root README stay intact. Building the upstream project directly produces the original app. The integration scripts work on copies in `.build/`.

| Component | Responsibility |
| --- | --- |
| `Bridge/` | Both apps link [tsnet](https://tailscale.com/docs/features/tsnet) as a static Go library. iOS initiates connections. Only the Mac host accepts inbound connections. No system VPN is created. Sill still handles TLS, certificate pinning and pairing. |
| `prepare.py` and `SillTailscale.swift` | Add the iOS settings, sign-in and connection handling. When enabled, Sill resolves remote candidates in `100.64.0.0/10`, `fd7a:115c:a1e0::/48` and `*.ts.net` only through the authorized peer list. Each connection uses a one-time loopback port. Sill can try another candidate if the connection fails. |
| `Tailscale/iOS/` | Integrates address selection and automatic reconnection on iOS while preserving Sill’s pairing, certificate pinning and retry limits. |
| `Mac/` and `mac-project.py` | Manage Mac settings, the node lifecycle and SwiftPM linking. Forwarding from this node’s tailnet addresses to the same port on `127.0.0.1` is allowed only after Sill enables Remote Access and binds the port. Turning off access or changing ports revokes the old permission. Sill includes the node addresses during pairing and in signed address updates. |
| `Tailscale/Updates/` | Manage the Mac update picker, checks and per-channel caches. Only the expected release tag, status and ZIP path under `Silverhza/sill` qualify. When the API rate limit is reached, Sill checks `mac-stable.json` or `mac-nightly.json` on the repo’s `feeds` branch with the same validation rules. Git tree IDs identify new builds of the same version. The upstream installer requires the author’s signature. This directory includes a separate, optional local signing tool. |

The public Mac ZIP remains available for manual installation. It carries an ad hoc signature and has no Apple notarization. To sign locally, install Sill at `/Applications/Sill.app` and [create an Apple Development certificate in Xcode](https://developer.apple.com/documentation/xcode/sharing-your-teams-signing-certificates) on this Mac. Skip creation if you already have a valid certificate and its matching private key. No key export or upload is required.

**Sill Settings → General → Local Signing** shows the signing status, certificate and expiration date. **How to Get a Certificate** opens the guide. Use **Sign & Restart** for the installed public build even if no update is available. Use **Update & Restart** for updates, including channel switches. Confirm the certificate once. Later updates reuse it while the certificate and key remain available and valid. Replacing the app manually from the public ZIP changes the signature.

Sill checks the ZIP against GitHub’s SHA-256 digest and signs the app locally. Your private key stays on your Mac. The update replaces only the app, preserving your settings, pairings and Tailscale data. The installer keeps a temporary copy for recovery if installation fails and leaves no backup ZIP. macOS may request permissions or Keychain access when you first change signing identities or again later.

This fork’s **Nightly** build omits the Sill Camera system extension. Signing with a personal certificate cannot restore it. Virtual game controllers also require Apple’s [Virtual HID](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.hid.virtual.device) entitlement. Stable 0.7.0 predates both features.

Allow Sill to access the Local Network on iOS. With built-in Tailscale enabled, a normal connection to a saved Mac prioritizes Bonjour and LAN addresses on the current Wi-Fi subnet over the last successful Tailscale address. **Wi-Fi first** and **Tailscale first** in the Mac list describe dial order. **Node online** indicates availability. Once streaming starts, the gear button in the window picker and the connection details in session settings show the active route.

Sill tries Tailscale if the LAN is unreachable. If Wi-Fi drops during a stream, Sill automatically tries to reconnect using an available Tailscale address. Video and audio may pause briefly. When Wi-Fi returns, Sill keeps the stream running over Tailscale while it checks a trusted Bonjour listing or a same-subnet IPv4 address from the Mac’s signed address list. Sill switches back automatically only after verifying the same Mac. An active file transfer may defer the switch. **Connect Remotely** prioritizes the saved Tailscale address and keeps the remote connection on the current Wi-Fi network. Automatic return to the LAN resumes after the device leaves and rejoins Wi-Fi.

For Mac builds only, `MacProxy/prepare.py` extracts the pinned Tailscale module into `.build/ts-mac/`, checks the version and the DERP client source file’s SHA-256, then patches the copy. Go selects it via `-modfile`. Review the integration points and hash whenever you upgrade Tailscale. Only DERP relay connections use the proxy. The entire setup, including HTTP CONNECT and TLS, has a 3-second timeout. If setup fails, the node connects directly to the relay. If a proxied connection drops and the client reconnects within 5 seconds of setup, it also tries one direct connection. Subsequent connections retry the proxy. Applying settings reconnects the node. Peer-to-peer UDP, system proxy settings and iOS networking stay unchanged.

Sign-in state is excluded from system backups. The Mac stores it under `~/Library/Application Support/SillTsnet-Mac/` and iOS uses the app’s private directory. When updating Go dependencies, review `NetstackDialTCP` and listener behavior and rerun the tests.

## Local builds

Use an Apple silicon Mac with Xcode 27.1 or a newer compatible version, Python 3 and Go 1.27.4 or newer. Clone the full Git history, switch to the intended branch and run the following commands from the repository root.

```bash
Tailscale/Tests/run.sh
Tailscale/Mac/test.sh
Tailscale/Updates/test.sh
(cd Tailscale/Bridge && go test -race -tags=ts_omit_logtail ./...)
python3 -m unittest discover -s Tailscale/Tests -p 'test_*.py'
Tailscale/build.sh
Tailscale/mac-build.sh
```

Find the IPA, universal Mac ZIP and checksums in `.build/tailscale/`. The tests use a local control service and real tsnet nodes without a personal account. Find an iOS simulator with `xcrun simctl list devices available` and run `Tailscale/Tests/Simulator/run.sh <UDID>` to test local authorization, IPv4, IPv6, MagicDNS, TLS 1.3, certificate pinning and restarts. End-to-end streaming requires two real devices with the necessary permissions.
