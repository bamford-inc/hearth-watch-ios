#!/usr/bin/env python3
# Order GCD (FZF follow-up), route A: turn MPVUI 0.10.0's own build recipe into an LGPL one.
# Run on alfred-mac inside a copy of MPVUI at 9f15a49 (never the SwiftPM checkout).
# Changes, each the smallest:
#   mpv: -Dgpl=true -> -Dgpl=false
#   FFmpeg: --enable-gpl dropped; libsmbclient dropped (its --enable- line and its protocol);
#           --enable-version3 kept (gmp, an LGPLv3 library, needs it; GPL does not)
#   lock: features.gpl false; libsmbclient dependency removed; toolchain pin set to this Mac's Xcode
#   validation: the feature profile no longer demands gpl
# [via Ultra, order GCD]
import json, re, subprocess, sys
from pathlib import Path

root = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
b = root / "Build"

def sub(path, old, new, count=1):
    p = b / path
    t = p.read_text()
    n = t.count(old)
    if n != count:
        sys.exit(f"FAIL {path}: expected {count} of {old!r}, found {n}")
    p.write_text(t.replace(old, new))
    print(f"ok {path}: {old!r} -> {new!r}")

sub("Sources/MPVBuildCore/Recipes/MPVRecipe.swift", '"-Dgpl=true",', '"-Dgpl=false",')
sub("Sources/MPVBuildCore/Recipes/NativeRecipe.swift", '            "--enable-gpl",\n', '')
sub("Sources/MPVBuildCore/Recipes/NativeRecipe.swift", '            "libuavs3d",\n            "libsmbclient"\n', '            "libuavs3d"\n')
sub("Sources/MPVBuildCore/Recipes/NativeRecipe.swift", '            "--enable-protocol=libsmbclient",\n', '')
sub("Sources/MPVBuildCore/Model.swift", "apple.features.gpl && apple.features.libraryOnly", "!apple.features.gpl && apple.features.libraryOnly")

lock = b / "Inputs.lock.json"
d = json.loads(lock.read_text())
a = d["apple"]
a["features"]["gpl"] = False
before = len(a["dependencies"])
a["dependencies"] = [x for x in a["dependencies"] if x["id"] != "libsmbclient"]
assert len(a["dependencies"]) == before - 1
for x in a["dependencies"]:
    if isinstance(x.get("consumers"), list) and "libsmbclient" in x["consumers"]:
        x["consumers"] = [c for c in x["consumers"] if c != "libsmbclient"]

def run(*cmd):
    return subprocess.run(cmd, capture_output=True, text=True, check=True).stdout.strip()

xv = run("xcodebuild", "-version").splitlines()
x = a["toolchain"]["xcode"]
x["version"] = xv[0].split()[1]
x["build"] = xv[1].split()[-1]
x["clang"] = run("/usr/bin/clang", "--version").splitlines()[0]
x["swift"] = subprocess.run(["/usr/bin/swiftc", "--version"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout.splitlines()[0]  # combined, as the tool reads it
for sdk in list(a["toolchain"]["sdks"]):  # every SDK the lock names, read from this Xcode
    try:
        a["toolchain"]["sdks"][sdk] = {
            "build": run("xcrun", "--sdk", sdk, "--show-sdk-build-version"),
            "version": run("xcrun", "--sdk", sdk, "--show-sdk-version"),
        }
    except subprocess.CalledProcessError:
        print("skip sdk", sdk)
lock.write_text(json.dumps(d, indent=2, sort_keys=True) + "\n")
print("ok Inputs.lock.json: gpl false, libsmbclient out, xcode", x["version"], x["build"])

# The tool's PATH puts /usr/bin (Python 3.9) where Meson 1.12 wants 3.10+; this Mac has Homebrew's
# python3.13 but no python3 link. A shim folder beside the copy goes first, the Mac's Homebrew untouched.
shim = root.parent / "shim"
shim.mkdir(exist_ok=True)
link = shim / "python3"
if not link.exists():
    link.symlink_to("/opt/homebrew/bin/python3.13")
sub("Sources/MPVBuildCore/CLI.swift", ":/opt/homebrew/bin:/usr/local/bin:/usr/b", f":{shim}:/opt/homebrew/bin:/usr/local/bin:/usr/b")
# The locked ninja 1.13.2 wheel (sha256 fd82e26c...) carries its binary as ninja-1.13.2.data/scripts/ninja.
sub("Sources/MPVBuildCore/Bootstrap.swift", '"ninja/data/bin/ninja"', '"ninja-1.13.2.data/scripts/ninja"')
# That wheel's binary reports its Kitware build string; the lock records the bare version.
d = json.loads(lock.read_text())
d["apple"]["toolchain"]["tools"]["ninja"] = "1.13.2.git.kitware.jobserver-pipe-1"
lock.write_text(json.dumps(d, indent=2, sort_keys=True) + "\n")
print("ok Inputs.lock.json: ninja 1.13.2.git.kitware.jobserver-pipe-1")
