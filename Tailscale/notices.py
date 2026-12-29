#!/usr/bin/env python3
"""Collect notices for the Go packages linked into the Apple platform bridge."""

import os
from pathlib import Path
import re
import subprocess
import sys


def go(*args):
    return subprocess.check_output(
        ["go", *args], cwd=Path(__file__).resolve().parent / "Bridge",
        env=dict(os.environ, GOOS=os.getenv("GOOS", "ios"), GOARCH="arm64", CGO_ENABLED="1"),
        text=True,
    ).splitlines()


def dependencies():
    goroot, version = go("env", "GOROOT", "GOVERSION")
    # Read notices from the linked source. A local copy of a pinned module
    # still carries the upstream name and version (the Mac DERP adapter).
    template = ('{{if .Standard}}{{.Dir}}{{else if not .Module.Main}}{{.Dir}}'
                '{{$m := .Module}}{{with or .Module.Replace .Module}}'
                r'{{printf "\t%s\t" .Dir}}{{if .Version}}{{.Path}}@{{.Version}}'
                '{{else}}{{$m.Path}}@{{$m.Version}}{{end}}{{end}}{{end}}')
    modules = {}
    for line in go("list", "-mod=readonly", "-deps", "-f", template, "."):
        if not line:
            continue
        directory, root, name = line.split("\t") if "\t" in line else (line, goroot, version)
        # Subpackages can carry their own license (e.g. compress/zstd/internal/xxhash).
        root = Path(root)
        folders = modules.setdefault((name, root), {root})
        for part in Path(directory).relative_to(root).parts:
            root = root / part
            folders.add(root)
    return modules


def render():
    sections = ["Third-party notices for Sill’s embedded Tailscale client"]
    notice = re.compile(r"(?:licen[cs]e|copying|copyright|patents|notice)(?:[._-].+)?", re.I)
    for (name, root), folders in sorted(dependencies().items()):
        files = {p.relative_to(root): p for folder in folders for p in folder.iterdir()
                 if notice.fullmatch(p.name) and p.suffix != ".go" and p.is_file()}
        # Homebrew places the Go license one level above GOROOT.
        if root.name == "libexec" and name.startswith("go1.") and (root.parent / "LICENSE").is_file():
            files[Path("LICENSE")] = root.parent / "LICENSE"
        if not any(p.name.lower().startswith(("licen", "copying")) for p in files):
            raise SystemExit(f"No license found for {name}")
        sections.append(f"{'=' * 72}\n{name}")
        for relative, path in sorted(files.items()):
            sections.append(f"{relative}\n\n{path.read_text(encoding='utf-8').strip()}")
    return "\n\n".join(sections) + "\n"


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 Tailscale/notices.py OUTPUT")
    Path(sys.argv[1]).write_text(render(), encoding="utf-8")
