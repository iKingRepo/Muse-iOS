#!/usr/bin/env python3
"""Build rootless arm64, roothide arm64e and rootful iphoneos-arm debs."""
from __future__ import annotations
import os
import shutil
import subprocess
import sys
from pathlib import Path


VARIANTS = [
    # key, control arch, package root prefix, postinst prefix, label
    ("rootless", "iphoneos-arm64", "var/jb", "/var/jb", "rootless arm64"),
    ("roothide", "iphoneos-arm64e", "var/jb", "/var/jb", "roothide arm64e"),
    ("rootful", "iphoneos-arm", "", "", "rootful arm"),
]


def main() -> None:
    if len(sys.argv) != 4:
        raise SystemExit("usage: build_deb.py <tweak-out> <dist> <version>")
    src = Path(sys.argv[1]).resolve()
    dist = Path(sys.argv[2]).resolve()
    version = sys.argv[3]
    here = Path(__file__).resolve().parent

    required = [
        src / "MuseFloating.dylib",
        src / "MuseFloating.plist",
        src / "geckoview.js",
        src / "actors" / "MuseProfileParent.sys.mjs",
        src / "actors" / "MuseProfileChild.sys.mjs",
    ]
    patcher = here.parent / "tweak" / "patch_gecko_cookie_event.py"
    for item in required:
        if not item.is_file():
            raise SystemExit(f"missing build input: {item}")

    dist.mkdir(parents=True, exist_ok=True)
    for key, arch, root_prefix, postinst_prefix, label in VARIANTS:
        stage = dist / f".stage-{key}"
        if stage.exists():
            shutil.rmtree(stage)
        base = stage / root_prefix if root_prefix else stage
        tweak_dir = base / "usr/lib/TweakInject"
        gecko_dir = base / "usr/lib/muse-plugin-gecko"
        actors_dir = gecko_dir / "actors"
        debian_dir = stage / "DEBIAN"
        for d in (tweak_dir, actors_dir, debian_dir):
            d.mkdir(parents=True, exist_ok=True)

        shutil.copy2(src / "MuseFloating.dylib", tweak_dir / "MuseFloating.dylib")
        shutil.copy2(src / "MuseFloating.plist", tweak_dir / "MuseFloating.plist")
        shutil.copy2(src / "geckoview.js", gecko_dir / "geckoview.js")
        shutil.copy2(patcher, gecko_dir / "patch_gecko_cookie_event.py")
        for actor in ("MuseProfileParent.sys.mjs", "MuseProfileChild.sys.mjs"):
            shutil.copy2(src / "actors" / actor, actors_dir / actor)

        control = (here / "control.in").read_text()
        size = sum(p.stat().st_size for p in stage.rglob("*") if p.is_file())
        env_suffix = {
            "iphoneos-arm": ".rootful",
            "iphoneos-arm64": ".rootless",
            "iphoneos-arm64e": ".roothide",
        }.get(arch, "")
        depiction = (
            "https://ikingrepo.github.io/AITweak/depiction/"
            f"com.ikingrepo.musefloating{env_suffix}.json"
        )
        control = (
            control.replace("@VERSION@", version)
            .replace("@ARCH@", arch)
            .replace("@LABEL@", label)
            .replace("@SIZE@", str(max(1, size // 1024)))
            .replace("@SILEODEPICTION@", depiction)
        )
        (debian_dir / "control").write_text(control)

        postinst = (here / "postinst").read_text().replace("@PREFIX@", postinst_prefix)
        (debian_dir / "postinst").write_text(postinst)
        shutil.copy2(here / "postrm", debian_dir / "postrm")
        for script in ("postinst", "postrm"):
            os.chmod(debian_dir / script, 0o755)

        os.chmod(tweak_dir / "MuseFloating.dylib", 0o755)
        for p in (
            tweak_dir / "MuseFloating.plist",
            gecko_dir / "geckoview.js",
            actors_dir / "MuseProfileParent.sys.mjs",
            actors_dir / "MuseProfileChild.sys.mjs",
            gecko_dir / "patch_gecko_cookie_event.py",
        ):
            os.chmod(p, 0o644)

        out = dist / f"com.ikingrepo.musefloating_{version}_{arch}.deb"
        subprocess.run(
            ["dpkg-deb", "--build", str(stage), str(out)],
            check=True,
        )
        shutil.rmtree(stage)
        print(f"built {out} ({out.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
