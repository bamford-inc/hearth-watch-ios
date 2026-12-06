# Hearth/MPVUI: the player package, with the LGPL engine

A copy of MPVUI 0.10.0 (github.com/LePips/MPVUI, tag commit 9f15a49d, MIT, `LICENSE` and each file's header kept), held here so Hearth Watch links an mpv and FFmpeg built without their GPL parts and without libsmbclient (order GCD, 2026-12-04, the owner's ruling 2026-12-03 "3", ledger A0560 and A0561). [via Ultra]

- `Sources/` and `LICENSE`: MPVUI's, unchanged.
- `Package.swift`: MPVUI's, with its one binary target named `Libmpv-LGPL` at `Libmpv.xcframework` (upstream: `Libmpv-GPL`, a download) and its two test targets left out (the copy carries no tests).
- `Recipe/recipe_lgpl.py` and `Recipe/recipe.diff`: the change to MPVUI's own build recipe (`Build/`, its patches kept) that built the engine: mpv `-Dgpl=false`; FFmpeg without `--enable-gpl` (`--enable-version3` kept, gmp needs it); libsmbclient out; the recipe's toolchain pin moved to the build Mac's Xcode 27.2, a python3 shim for Meson, the locked ninja wheel's real binary path.
- `Libmpv.xcframework`: not committed. `lay_engine.sh` copies it from the build on alfred-mac and refuses it unless both binaries match `Libmpv.sha256` and read `-Dgpl=true` 0 times and `libsmbclient` 0 times.
- Licence: mpv LGPL-2.1-or-later, FFmpeg LGPL-3.0-or-later; a separate dynamic framework inside the app, so it can be replaced. The About page names it (`Hearth/Notices/make_notices.py`).
