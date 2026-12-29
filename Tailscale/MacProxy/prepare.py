"""Stage the pinned Go module for Mac builds only. Never edit Go's shared cache."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import zipfile


def stage():
    overlay = Path(__file__).resolve().parent
    bridge = overlay.parent / "Bridge"
    work = overlay.parent.parent / ".build/ts-mac"
    deps = work / "deps"
    module = json.loads(subprocess.check_output(
        ["go", "mod", "download", "-json", "tailscale.com"], cwd=bridge))
    if module["Version"] != "v1.106.8":
        raise SystemExit("Review the Mac DERP adapter before updating Tailscale")
    if deps.exists():
        shutil.rmtree(deps)
    with zipfile.ZipFile(module["Zip"]) as archive:
        archive.extractall(deps)
    source = deps / ("tailscale.com@" + module["Version"])
    client = source / "derp/derphttp/derphttp_client.go"
    if hashlib.sha256(client.read_bytes()).hexdigest() != "ce665c8d06151cb9b259d9ba345fd583d88fd4eeadd9c43742ab6988bf65545e":
        raise SystemExit("Review the changed upstream DERP client before building")
    text = client.read_text()

    def replace(before, after):
        nonlocal text
        if text.count(before) != 1:
            raise SystemExit(f"Unexpected DERP hook: {before!r}")
        text = text.replace(before, after)

    # Only wrap real DERP connections. Netcheck's DialRegionTLS uses dialNode
    # without a route and keeps the original proxy selection.
    replace("func (c *Client) connectLocked(", "func (c *Client) sillConnectOnce(")
    replace("// connectLocked does one attempt", "// sillConnectOnce does one attempt")
    replace("\twebsocket    bool", "\tsillProxyStarted time.Time // guarded by mu\n\twebsocket    bool")
    replace("if buildfeatures.HasUseProxy {\n\t\tif proxyFromEnv,",
            """if route, pinned := ctx.Value(sillRouteKey{}).(sillRoute); pinned {
        if route.proxy != nil {
            return c.dialNodeUsingProxy(ctx, n, route.proxy)
        }
    } else if buildfeatures.HasUseProxy {
        if proxyFromEnv,""")
    # No implicit proxy credentials for a user-entered HTTP CONNECT endpoint.
    replace("if buildfeatures.HasUseProxy {\n\t\tif getAuthHeader,",
            "if buildfeatures.HasUseProxy && ctx.Value(sillRouteKey{}) == nil {\n\t\tif getAuthHeader,")
    # Context cancellation after success must not close the established tunnel
    # when both channels are ready before the watcher is scheduled.
    replace("case <-ctx.Done():\n\t\t\tproxyConn.Close()",
            """case <-ctx.Done():
            select {
            case <-done:
            default:
                proxyConn.Close()
            }""")
    client.write_bytes(subprocess.check_output(["gofmt"], input=text.encode()))
    shutil.copyfile(overlay / "sill_proxy.go", client.with_name("sill_proxy.go"))
    # Go resolves relative replace paths against the original module root.
    module_path = "../../.build/ts-mac/deps/" + source.name
    (work / "derp.mod").write_text((bridge / "go.mod").read_text() +
                                   f"\nreplace tailscale.com => {module_path}\n")
    shutil.copyfile(bridge / "go.sum", work / "derp.sum")


if __name__ == "__main__":
    stage()
