# Sill with built-in Tailscale

[简体中文](https://github.com/Silverhza/sill#readme) · **English** · [繁體中文](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.zh-Hant.md) · [日本語](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.ja.md) · [한국어](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.ko.md)

Connect to your Mac from an iPhone or iPad. This unofficial [Sill](https://github.com/Saffsanity/sill) fork runs Tailscale inside both apps. **You can keep using your system VPN and skip the separate Tailscale app.** The feature is off by default and handles only Sill’s remote connections.

## Downloads

| Channel | iPhone / iPad | Universal Mac app | IPA source | Release notes |
| --- | --- | --- | --- | --- |
| Stable | [Unsigned IPA](https://github.com/Silverhza/sill/releases/latest/download/Sill-Tailscale-unsigned.ipa) | [Download ZIP](https://github.com/Silverhza/sill/releases/latest/download/Sill-Tailscale-macOS.zip) | [stable.json](https://raw.githubusercontent.com/Silverhza/sill/feeds/stable.json) | [Stable](https://github.com/Silverhza/sill/releases/latest) |
| Nightly | [Unsigned IPA](https://github.com/Silverhza/sill/releases/download/ios-nightly/Sill-Tailscale-nightly-unsigned.ipa) | [Download ZIP](https://github.com/Silverhza/sill/releases/download/ios-nightly/Sill-Tailscale-macOS-nightly.zip) | [nightly.json](https://raw.githubusercontent.com/Silverhza/sill/feeds/nightly.json) | [Nightly](https://github.com/Silverhza/sill/releases/tag/ios-nightly) |

Requires iOS or iPadOS 17 or later and macOS 14 or later. The Mac app runs on Apple silicon and Intel. Each [release](https://github.com/Silverhza/sill/releases) includes SHA-256 checksums. Start with Stable and use the same channel on both devices.

### LiveContainer and other clients that read AltStore sources

In LiveContainer, open **Sources → +** and paste one of the URLs below. Some versions require enabling the Sources add-on first. Refresh the source, check the version and build number, then tap Install.

**Stable**

```text
https://raw.githubusercontent.com/Silverhza/sill/feeds/stable.json
```

**Nightly**

```text
https://raw.githubusercontent.com/Silverhza/sill/feeds/nightly.json
```

Stable and Nightly have separate IPA sources. Changing the update channel on your Mac leaves your iOS subscription unchanged. If an update is missing, refresh the selected source manually and check the build number.

To switch channels, disable the old source before adding the new one. Both apps use the same bundle identifier, so installing one can replace the other. Sign the IPA yourself for a direct device installation. Extensions such as widgets need their own signatures. App Groups depend on your certificate and installation method. Running in a container can limit extensions, background activity and access to system permissions.

### Installing and updating on Mac

Extract the ZIP, quit the old app and move `Sill.app` into Applications. This build has an ad hoc signature and has not been notarized by Apple. macOS may ask you to confirm opening it in System Settings → Privacy & Security. You may need to grant Screen Recording and Accessibility access again after an update. This build omits the Sill Camera system extension and some features that require special Apple entitlements.

Go to **Sill Settings → General → Update channel** to switch between Stable and Nightly. Sill starts on the channel you installed, then remembers your selection. Enable automatic checks to query `Silverhza/sill` once a day, or click **Check Now**. Most users can continue downloading the ZIP and replacing the app manually. You can switch from a newer Nightly to an older Stable release.

**Optional local signing** requires Sill at `/Applications/Sill.app` and a valid Apple Development code signing certificate with its private key on this Mac. When an update is available, including after a channel switch, open **Sill Settings → General** and click **Update & Restart**. The first time you do this from a public build, confirm the certificate. For later updates, click the same button. As long as that certificate and key remain valid and available, Sill reuses them without asking you to choose again. Replacing the app manually from the public ZIP changes the signature.

Sill checks the ZIP against GitHub’s SHA-256 digest and signs the app locally. Your private key stays on your Mac. The update replaces only the app, preserving your settings, pairings and Tailscale data. The installer keeps a temporary copy for recovery if installation fails and leaves no backup ZIP. macOS may request permissions or Keychain access when you first change signing identities or again later.

## First connection

1. On Mac, enable Remote Access in **Sill Settings → Remote Access**. Turn on **Use Tailscale in Sill** and sign in through your browser. Wait for your address and listening port to appear. You can leave Internet Access off and skip router port forwarding.
2. On iPhone or iPad, tap **Tailscale** on the connection screen, turn it on and sign in to the same tailnet. If your network requires approval, ask the administrator to approve `sill-mac` and `sill-ios` and allow the iOS node to reach the Mac’s remote port, TCP 7455 by default.
3. Scan the pairing code in Sill. For manual pairing, enter the Mac’s Tailscale IP address or full `*.ts.net` name, its port and the pairing code. If an existing pairing has only a LAN address, reconnect on your LAN once to pick up the new addresses.
4. Allow Sill to access the Local Network on your iPhone or iPad, then tap the paired Mac. To test remote access on the same LAN, press and hold the Mac and choose **Connect Remotely**.

### Switching between Wi-Fi and Tailscale

With built-in Tailscale enabled on iOS, tap a saved Mac to try the LAN first, even if your last session used Tailscale. Sill looks for the Mac via Bonjour or tries a LAN address on your current Wi-Fi subnet. If the Mac is unreachable on the LAN, Sill tries its available Tailscale addresses.

- **Before you connect**, labels such as **Wi-Fi first** and **Tailscale first** in the Mac list show which route Sill will try first. **Node online** means Tailscale is available.
- **While streaming**, the gear button in the window picker shows the current route, such as Wi-Fi or Tailscale. You can also check the connection details in the session settings.
- **When you leave Wi-Fi**, Sill automatically tries to reconnect over Tailscale if the LAN connection drops and Tailscale is available. Video and audio may pause briefly.
- **When you rejoin Wi-Fi**, Sill tries a trusted Bonjour listing or an IPv4 address on the same subnet from the Mac’s signed address list. The stream switches back to Wi-Fi once Sill verifies the same Mac. If verification fails, the stream stays on Tailscale. A file transfer may delay the switch until it finishes.

**Connect Remotely** tries the Mac’s saved Tailscale address first. To let you test remote access, Sill keeps that connection while you stay on the current Wi-Fi network. Once you leave and rejoin Wi-Fi, Sill can switch back to the LAN automatically.

Each app runs its own Tailscale node. Quitting Sill stops that node. Turning off Tailscale keeps your sign-in. To revoke a node, clear its local identity and remove it from the [Tailscale admin console](https://login.tailscale.com/admin/machines).

### DERP relay proxy on Mac

When you enable the Mac’s built-in Tailscale node, Sill tries to reach DERP relay servers through Clash at `127.0.0.1:7897` by default. In **Sill Settings → Remote Access → Tailscale**, you can turn the proxy off or change the host and port. Use an HTTP or mixed port that accepts plain HTTP CONNECT. Enter only the hostname or IP address, without a URL scheme. Proxy authentication is unsupported. Clicking **Apply** reconnects the Mac node and may interrupt a stream.

Only DERP connections use this proxy. Direct UDP connections between devices, system proxy settings and iOS are unaffected. If the proxy connection fails, Sill connects directly to the relay and tries the proxy again on the next DERP connection. The status shows the most recent DERP connection. Your current stream may use a different route.

## Following upstream releases

[GitHub Actions](https://github.com/Silverhza/sill/actions/workflows/sill-tailscale.yml) is scheduled to check for stable releases and rolling nightlies every 15 minutes. Each channel syncs, tests, builds and publishes independently from the exact upstream release commit. GitHub scheduling and Mac runner availability can delay builds. To start a manual build on `main`, select `stable`, `nightly` or `both`.

[Build and integration guide](BUILD.en.md) · [Original Sill README](https://github.com/Silverhza/sill/blob/main/README.md) · [Apache 2.0 license](https://github.com/Silverhza/sill/blob/main/LICENSE)
