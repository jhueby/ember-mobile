#!/usr/bin/env python3
"""Prepend/replace a version entry in altstore-source.json.

Called by the release workflow after the .ipa is built. AltStore & SideStore
read the per-app `versions` array (newest first); the newest entry is what they
offer to install/update.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import sys


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--source", required=True, help="path to altstore-source.json")
    p.add_argument("--version", required=True)
    p.add_argument("--build", required=True)
    p.add_argument("--size", required=True, type=int, help="ipa size in bytes")
    p.add_argument("--download-url", required=True)
    p.add_argument("--min-os", default="16.0")
    p.add_argument("--notes", default=None)
    a = p.parse_args()

    with open(a.source, "r", encoding="utf-8") as f:
        src = json.load(f)

    if not src.get("apps"):
        print("error: source manifest has no apps[]", file=sys.stderr)
        return 1

    entry = {
        "version": a.version,
        "buildVersion": a.build,
        "date": dt.date.today().isoformat(),
        "localizedDescription": a.notes or f"{src['apps'][0].get('name', 'App')} {a.version}.",
        "downloadURL": a.download_url,
        "size": a.size,
        "minOSVersion": a.min_os,
    }

    app = src["apps"][0]
    versions = [v for v in app.get("versions", []) if v.get("version") != a.version]
    versions.insert(0, entry)
    app["versions"] = versions

    # Mirror the newest version onto the legacy top-level fields some older
    # AltStore clients still read, so the source works across versions.
    app["version"] = entry["version"]
    app["versionDate"] = entry["date"]
    app["versionDescription"] = entry["localizedDescription"]
    app["downloadURL"] = entry["downloadURL"]
    app["size"] = entry["size"]
    app["minOSVersion"] = entry["minOSVersion"]

    with open(a.source, "w", encoding="utf-8", newline="\n") as f:
        json.dump(src, f, indent=2, ensure_ascii=False)
        f.write("\n")

    print(f"updated {a.source}: v{a.version} (build {a.build}, {a.size} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
