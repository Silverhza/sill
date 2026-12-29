"""Apply connection captions to the temporary iOS project."""
from pathlib import Path
import sys


def hook(text, old, new):
    if text.count(old) != 1:
        raise SystemExit(f"Review iOS route display after an upstream change: {old!r}")
    return text.replace(old, new)


def stage(app):
    bridge = app / "SillTailscale.swift"
    staged = Path(__file__).resolve().parents[2] / ".build/tailscale/source/iOSClient"
    if app.resolve() != staged.resolve() or not bridge.is_file():
        raise SystemExit("Run after Tailscale staging in the disposable iOS project")
    client = app / "StreamClient.swift"
    field = "    var pathMonitor: NWPathMonitor?"
    client.write_text(hook(client.read_text(), field, field + "\n    @Published var sillLANDisplay = SillLANDisplay()"))
    remote = app / "StreamClient+Remote.swift"
    text = remote.read_text()
    anchor = "self.sillWiFiChanged(path)"
    remote.write_text(hook(text, anchor, anchor + "\n                self.sillLANDisplay = SillLANDisplay(path: path)"))

    source = app / "ContentView.swift"
    initial = "struct ConnectScreen: View {"
    text = hook(source.read_text(), initial, initial + """
    @AppStorage(TailscaleRoute.preference) var sillDisplayEnabled = false""")
    text = hook(text, "trailing: mac.word,", "trailing: sillRowWord(mac),")
    text = hook(text, "if let word = mac.word {", "if let word = sillRowWord(mac) {")
    if "MacTitles.Copy.spoken" in text:
        original = r'return mac.route == .remote ? String(localized: "\(name), Remote")'
        text = hook(text, original, r'return mac.route == .remote ? name + ", " + (sillRowWord(mac) ?? "")')
    else:
        original = r'mac.route == .remote ? "\(mac.name), Remote"'
        text = hook(text, original, 'mac.route == .remote ? mac.name + ", " + (sillRowWord(mac) ?? "")')
    hint = "    private func rowHint(_ mac: FoundMac) -> String {\n        mac.route"
    text = hook(text, hint, """    private func rowHint(_ mac: FoundMac) -> String {
        if sillDisplayEnabled, client.sillPreference(mac) != nil { return "" }
        return mac.route""")
    source.write_text(text)

    # Keep the gear icon, target, action and VoiceOver label. Its caption is
    # visible with the window strip and never takes width from thumbnails.
    for name in ("StreamScreen.swift", "PortraitStreamScreen.swift"):
        source = app / name
        text = source.read_text()
        marker = 'symbol: "gearshape", label: '
        label = 'String(localized: "Settings")' if marker + 'String(' in text else '"Settings"'
        text = hook(text, marker + label, marker + 'client.sillActivePath ?? ' + label)
        action = "action: { setSettings(!settingsOpen, true) })"
        source.write_text(hook(text, action, action + '\n            .accessibilityValue(client.sillActivePath ?? "")'))
    strip = app / "CreaseStripView.swift"
    if strip.is_file():
        old = 'button(word, "gearshape", lit: settingsOpen, room,'
        strip.write_text(hook(strip.read_text(), old, old.replace("button(word", "button(client.sillActivePath ?? word")))

    panel = app / "HostSettingsPanel.swift"
    old = 'r.phrase.replacingOccurrences(of: " ",'
    text = hook(panel.read_text(), old, 'client.sillPathPhrase(r).replacingOccurrences(of: " ",')
    text = hook(text, r'Connected \(r.phrase).', r'Connected \(client.sillPathPhrase(r)).')
    if "remoteRoute?.phrase ?? client.route?.word" in text:
        text = hook(text, "remoteRoute?.phrase ?? client.route?.word",
                    "remoteRoute.map { client.sillPathPhrase($0) } ?? client.route?.word")
    panel.write_text(text)
    stats = app / "StatsOverlay.swift"
    if stats.is_file():
        old = ('f.route = String(localized: "Remote", comment: "How a device reaches the Mac: a remote connection")\n'
               '            f.remoteHow = remote.phrase')
        stats.write_text(hook(stats.read_text(), old, 'f.route = client.sillActivePath ?? remote.phrase'))
    swift = Path(__file__).with_name("RouteDisplay.swift")
    bridge.write_text(bridge.read_text() + "\n" + swift.read_text())


if __name__ == "__main__":
    stage(Path(sys.argv[1]))
