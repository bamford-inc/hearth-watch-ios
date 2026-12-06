#!/usr/bin/python3
#
# Swiftfin is subject to the terms of the Mozilla Public
# License, v2.0. If a copy of the MPL was not distributed with this
# file, you can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (c) 2026 Jellyfin & Jellyfin Contributors
#
# Hearth/Notices/make_notices.py: the About page's notices, made at build time (order 2026-12-03-2105-FZG)
# [via Ultra]. Ours, MPL-2.0. Run by the iOS target's build phase "Write Hearth Notices" on every build, archive
# included. It reads the pins the build resolves (Package.resolved), finds each package's checkout in the build's
# SourcePackages, refuses a checkout that is not at its pin, and writes HearthNotices.json into the app's resources:
# one notice per pin with the licence file read from that checkout (and its NOTICE file, where one exists), then the
# three things inside the build that are not pins of their own: the playback engine's notices (the Libmpv
# xcframework's SOURCE_NOTICES.txt), the Google Cast framework's terms and bundled notices, and the app's own licence.
# A pin with no licence file says so in plain words and nothing kinder. Any failure fails the build, so the page
# cannot fall behind the build.
#
#   python3 make_notices.py                    (inside an Xcode build phase: paths from the build's environment)
#   python3 make_notices.py --source-packages <dir> --out <file>   (by hand, for a check)
#

import json
import os
import plistlib
import subprocess
import sys

NL = chr(10)


def fail(msg):
    print("error: Hearth notices: " + msg)
    sys.exit(1)


def arg(name):
    if name in sys.argv:
        i = sys.argv.index(name)
        if i + 1 < len(sys.argv):
            return sys.argv[i + 1]
    return None


SRCROOT = os.environ.get("SRCROOT") or os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
RESOLVED = os.path.join(SRCROOT, "Swiftfin.xcodeproj", "project.xcworkspace", "xcshareddata", "swiftpm", "Package.resolved")


def source_packages():
    given = arg("--source-packages")
    if given:
        return given
    tries = []
    for var in ("BUILD_DIR", "BUILD_ROOT", "OBJROOT"):
        v = os.environ.get(var, "")
        if "/Build/" in v:
            tries.append(v.split("/Build/")[0] + "/SourcePackages")
    for t in tries:
        if os.path.isdir(os.path.join(t, "checkouts")):
            return t
    fail("no SourcePackages folder beside the build (tried " + ", ".join(tries or ["nothing"]) + ")")


def out_path():
    given = arg("--out")
    if given:
        return given
    tb = os.environ.get("TARGET_BUILD_DIR")
    res = os.environ.get("UNLOCALIZED_RESOURCES_FOLDER_PATH")
    if not tb or not res:
        fail("TARGET_BUILD_DIR or UNLOCALIZED_RESOURCES_FOLDER_PATH is not set")
    return os.path.join(tb, res, "HearthNotices.json")


def read_text(path):
    with open(path, "rb") as f:
        return f.read().decode("utf-8", errors="replace").replace(chr(13) + NL, NL).strip()


def licence_name(text):
    t = " ".join(text.split())
    if "Mozilla Public License Version 2.0" in t or "Mozilla Public License, version 2.0" in t:
        return "MPL-2.0"
    if "Apache License" in t and "Version 2.0" in t:
        return "Apache-2.0"
    if "Permission is hereby granted, free of charge" in t:
        return "MIT"
    if "Redistribution and use in source and binary forms" in t:
        if "Neither the name" in t or "names of its contributors" in t or "3. " in t:
            return "BSD-3-Clause"
        return "BSD-2-Clause"
    if "GNU GENERAL PUBLIC LICENSE" in t.upper() and "Version 3" in t:
        return "GPL-3.0"
    return "See the text"


LICENCE_FILES = ("LICENSE", "LICENSE.md", "LICENSE.txt", "LICENCE", "LICENCE.md", "license", "license.md", "License.md",
                 "License.txt", "COPYING", "COPYING.md")
NOTICE_FILES = ("NOTICE", "NOTICE.txt", "NOTICE.md")


def first_file(folder, names):
    have = os.listdir(folder)
    for n in names:
        if n in have:
            return n
    return None


def pin_version(state):
    if state.get("version"):
        return state["version"]
    if state.get("branch"):
        return "branch " + state["branch"]
    return state.get("revision", "")[:10]


def checkout_for(checkouts, pin):
    by_lower = {n.lower(): n for n in os.listdir(checkouts)}
    loc = pin.get("location", "").rstrip("/")
    leaf = loc.split("/")[-1]
    if leaf.endswith(".git"):
        leaf = leaf[:-4]
    for key in (leaf.lower(), pin["identity"].lower()):
        if key in by_lower:
            return os.path.join(checkouts, by_lower[key])
    return None


def packages(sp):
    try:
        with open(RESOLVED, "rb") as f:
            resolved = json.load(f)
    except Exception as e:
        fail("Package.resolved unreadable: " + str(e))
    pins = resolved.get("pins") or resolved.get("object", {}).get("pins") or []
    if not pins:
        fail("Package.resolved holds no pins")
    checkouts = os.path.join(sp, "checkouts")
    rows = []
    for pin in sorted(pins, key=lambda p: p["identity"]):
        state = pin.get("state", {})
        rev = state.get("revision", "")
        folder = checkout_for(checkouts, pin)
        if not folder:
            fail("no checkout for " + pin["identity"])
        head = subprocess.run(["git", "-C", folder, "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
        if head != rev:
            fail(pin["identity"] + " is checked out at " + head[:10] + ", not at its pin " + rev[:10])
        lf = first_file(folder, LICENCE_FILES)
        if lf:
            text = read_text(os.path.join(folder, lf))
            name = licence_name(text)
            nf = first_file(folder, NOTICE_FILES)
            if nf:
                text = text + NL + NL + "----- " + nf + " -----" + NL + NL + read_text(os.path.join(folder, nf))
        else:
            name = "No licence file at this pin"
            text = ("The package's source at " + pin_version(state) + " (revision " + rev[:10] + ") carries no licence "
                    "file. Its author has not given one at this pin; this page says so rather than guess.")
            lf = "-"
        rows.append({
            "id": "pkg." + pin["identity"],
            "kind": "package",
            "name": pin["identity"],
            "version": pin_version(state),
            "revision": rev[:10],
            "licence": name,
            "file": lf,
            "text": text,
        })
    return len(pins), rows


def find_one(root, rel_tail):
    for dirpath, dirnames, filenames in os.walk(root):
        p = os.path.join(dirpath, os.path.basename(rel_tail))
        if p.endswith(rel_tail) and os.path.isfile(p):
            return p
    return None


def inside(sp):
    rows = []
    art = os.path.join(sp, "artifacts")
    # Order GCD: the engine is the LGPL build laid in Hearth/MPVUI (lay_engine.sh), not a downloaded artifact.
    mpvui = os.path.join(SRCROOT, "Hearth", "MPVUI")
    engine = os.path.join(mpvui, "Libmpv.xcframework", "SOURCE_NOTICES.txt")
    if not os.path.isfile(engine):
        fail("the engine's SOURCE_NOTICES.txt is not in Hearth/MPVUI/Libmpv.xcframework (run Hearth/MPVUI/lay_engine.sh)")
    recipe = os.path.join(os.path.dirname(engine), "RECIPE_LICENSE")
    text = ("The playback engine (Libmpv.framework, from the binary target Libmpv-LGPL in Hearth/MPVUI) is mpv and "
            "FFmpeg built by MPVUI 0.10.0's own recipe without their GPL parts and without Samba's client: mpv with "
            "-Dgpl=false, under the GNU Lesser General Public License, version 2.1 or later, and FFmpeg without "
            "--enable-gpl, under the GNU Lesser General Public License, version 3 or later. It is a separate dynamic "
            "framework inside the app. Its source, recipe and patches are named below; the change to the recipe is "
            "Hearth/MPVUI/Recipe in this app's source." + NL + NL + read_text(engine))
    if os.path.isfile(recipe):
        text += NL + NL + "----- RECIPE_LICENSE (the build recipe) -----" + NL + NL + read_text(recipe)
    rows.append({"id": "inside.engine", "kind": "inside", "name": "Playback engine (mpv and FFmpeg)",
                 "version": "Libmpv-LGPL", "revision": "", "licence": "LGPL-2.1-or-later (mpv), LGPL-3.0-or-later (FFmpeg)",
                 "file": "SOURCE_NOTICES.txt", "text": text})
    rows.append({"id": "inside.mpvui", "kind": "inside", "name": "MPVUI", "version": "0.10.0", "revision": "9f15a49dfa",
                 "licence": licence_name(read_text(os.path.join(mpvui, "LICENSE"))), "file": "LICENSE",
                 "text": "MPVUI 0.10.0 (github.com/LePips/MPVUI), held in this app's source as Hearth/MPVUI." + NL + NL
                 + read_text(os.path.join(mpvui, "LICENSE"))})

    index = find_one(art, os.path.join("GoogleCastDynamicBinary", "OpenSourceLicenses", "oss_licenses_index.plist"))
    if not index:
        fail("the Google Cast framework's notices are not among the build's artifacts")
    with open(index, "rb") as f:
        entries = plistlib.load(f)
    with open(os.path.join(os.path.dirname(index), "oss_licenses.bin"), "rb") as f:
        blob = f.read()
    parts = ["The Google Cast framework is Google's, used under the Google Cast SDK Additional Developer Terms of "
             "Service. Casting is off in this app; the framework ships inside it. The open source notices Google "
             "bundles with the framework follow."]
    for e in sorted(entries, key=lambda e: e["name"].lower()):
        body = blob[e["offset"]:e["offset"] + e["size"]].decode("utf-8", errors="replace").strip()
        parts.append("----- " + e["name"] + " -----" + NL + NL + body)
    rows.append({"id": "inside.googlecast", "kind": "inside", "name": "Google Cast framework", "version": "",
                 "revision": "", "licence": "Google's terms", "file": "oss_licenses.bin",
                 "text": (NL + NL).join(parts)})

    own = os.path.join(SRCROOT, "LICENSE.md")
    if not os.path.isfile(own):
        fail("the app's own LICENSE.md is missing")
    rows.append({"id": "inside.app", "kind": "inside", "name": "Hearth Watch and Swiftfin", "version": "", "revision": "",
                 "licence": licence_name(read_text(own)), "file": "LICENSE.md",
                 "text": "This app is a fork of Swiftfin. Its own files are under the Mozilla Public License 2.0."
                         + NL + NL + read_text(own)})
    return rows


def main():
    sp = source_packages()
    pins, rows = packages(sp)
    if len(rows) != pins:
        fail("%d notices for %d pins" % (len(rows), pins))
    rows += inside(sp)
    out = out_path()
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w", encoding="utf-8") as f:
        json.dump({"pins": pins, "notices": rows}, f, ensure_ascii=False, indent=1)
    print("Hearth notices: %d pins, %d notices, written %s" % (pins, len(rows), out))


main()
