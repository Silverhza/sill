#!/usr/bin/env python3
"""Connect the fork's release catalog to Sill's existing UI and check timer."""
from pathlib import Path
import sys


def replace(text, old, new, count=1):
    if text.count(old) != count:
        raise SystemExit(f"Upstream Mac update hook changed: {old!r}")
    return text.replace(old, new)


def region(text, first, last, new):
    if text.count(first) != 1 or text.count(last) != 1 or text.index(first) >= text.index(last):
        raise SystemExit(f"Upstream Mac update hook changed: {first!r} … {last!r}")
    return text[:text.index(first)] + new + text[text.index(last) + len(last):]


def prepare(root):
    here = Path(__file__).resolve().parent
    app = root / "Sources" / "SillMenuBar"
    if app.samefile(here.parents[1] / "Sources" / "SillMenuBar"):
        raise SystemExit("Pass a disposable staging tree, not the source checkout")

    # Never invoke the upstream installer or read its automatic-install settings.
    # Its signature and Developer ID requirements stay unchanged.
    model = app / "AppModel.swift"
    edits = {model: replace(model.read_text(),
                            "AppUpdater(bundled: Self.bundled, accessGroup: Self.entitledKeychainAccessGroup())",
                            "AppUpdater(bundled: false, accessGroup: nil)")}
    hold = "        updater.hold = { [weak self] on in self?.coordinator?.holdNewSessions(on) ?? 0 }"
    edits[model] = replace(edits[model], hold, hold + """
        updates.localUpdate.available = { [weak updater] in
            guard let updater else { return false }
            return !updater.checkerUsesTestValues() && !updater.pairing() && updater.devices().isEmpty
        }
        updates.localUpdate.hold = updater.hold""")
    delegate = app / "AppDelegate.swift"
    wait = "        if AppUpdater.waitForOtherSill(then: { [weak self] in self?.finishLaunching() }) { return }"
    edits[delegate] = replace(delegate.read_text(), wait,
                              wait.replace("AppUpdater.waitForOtherSill", "LocalSwap.waitForPrevious") + "\n" + wait)
    settings = app / "SettingsPanes.swift"
    edits[settings] = region(settings.read_text(), "UpdatesSection(pane: model.updates.pane,",
                             "cancel: { model.updater.cancelUpdate() }))",
                             "ForkUpdatesSection(checker: model.updates, automatic: $settings.updateCheck)")

    # Retain the check schedule, network limits, error handling and menu hooks.
    checker = app / "UpdateChecker.swift"
    text = replace(checker.read_text(), "private(set) var stored: UpdatePolicy.Stored",
                   "private(set) var catalog: ForkCatalog\n    let localUpdate = LocalUpdate()")
    text = region(text, "let d = defaults\n        stored = UpdatePolicy.Stored(",
                  "latestSigned: d.object(forKey: UpdatePolicy.Stored.signedKey) as? Bool)",
                  "catalog = ForkCatalog(defaults: defaults)")
    text = replace(text, "UpdatePolicy.latest(stored: stored, anyReleaseURL: configuration.testFeed)",
                   "catalog.release?.offer")
    text = replace(text, "UpdatePolicy.offer(stored: stored, running: running, anyReleaseURL: configuration.testFeed)",
                   "catalog.update(for: running)")
    text = replace(text, "lastCheck: stored.lastCheck", "lastCheck: catalog.lastCheck", 2)
    # A synthetic upstream test must never contact GitHub, even if its local
    # fixture was provided. The fork tests consume in-memory listings instead.
    text = replace(text, "configuration.testPattern && !configuration.testFeed", "configuration.testPattern")
    text = region(text, "var request = URLRequest(url: configuration.feed)",
                  'request.setValue(etag, forHTTPHeaderField: "If-None-Match")\n        }',
                  "let channel = catalog.channel")
    text = replace(text, "let answer = await Self.fetch(request, session: session)",
                   "let answer = await channel.check { await Self.fetch(URLRequest(url: $0), session: session) }")
    text = region(text, "let (outcome, next) = UpdatePolicy.interpret(", "save(next)\n        }",
                  "let outcome = catalog.receive(answer, running: running, now: now)")
    # Only switch between requests. A slow answer cannot populate the wrong channel.
    edits[checker] = region(text, "    private func save(_ s: UpdatePolicy.Stored) {",
                            "        set(s.latestSigned, UpdatePolicy.Stored.signedKey)\n    }", """
    func freshRelease(_ channel: ForkChannel) async -> ForkRelease? {
        let answer = await channel.check { await Self.fetch(URLRequest(url: $0), session: self.session) }
        guard case .http(200, let data, _, _) = answer else { return nil }
        return ForkRelease(data, channel: channel)
    }

    func selectChannel(_ channel: ForkChannel) {
        guard !inFlight, !localUpdate.busy, channel != catalog.channel else { return }
        localUpdate.message = nil
        catalog.select(channel)
        result = nil
        retryAt = nil
        checkNow()
    }""")
    for name in ("UpdatePolicy", "UpdateInstallPolicy", "AppUpdater", "DebugHooks"):
        path = app / (name + ".swift")
        edits[path] = path.read_text().replace("Saffsanity/sill", "Silverhza/sill").replace(
            "Silverhza/sill/releases/tags/nightly", "Silverhza/sill/releases/tags/ios-nightly")
    # Refuse GitHub redirects, including repository moves.
    policy = app / "UpdatePolicy.swift"
    edits[policy] = replace(edits[policy], 'url.scheme == "https" && url.host == "api.github.com"', "false")
    for name in ("ForkUpdates", "LocalArchive", "LocalSignature", "LocalInstall", "SigningSettings"):
        target = app / (name + ".swift")
        if target.exists():
            raise SystemExit(f"Refusing to overwrite {target}")
        edits[target] = (here / target.name).read_text()
    for path, content in edits.items():
        path.write_text(content)


if __name__ == "__main__":
    prepare(Path(sys.argv[1]).resolve())
