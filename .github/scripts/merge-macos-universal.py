"""Merge two native, already tested macOS package trees without changing slices."""

import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


MACHO_64 = b"\xcf\xfa\xed\xfe"


def is_macho(path):
    with path.open("rb") as stream:
        return stream.read(4) == MACHO_64


def lipo(*args):
    subprocess.run(["xcrun", "lipo", *args], check=True)


def merge(arm, intel, dest):
    arm_entries = {p.relative_to(arm) for p in arm.rglob("*")}
    intel_entries = {p.relative_to(intel) for p in intel.rglob("*")}
    if arm_entries != intel_entries:
        raise ValueError(
            f"Different package layouts: arm64-only={sorted(arm_entries - intel_entries)}, "
            f"x86_64-only={sorted(intel_entries - arm_entries)}"
        )

    shutil.copytree(arm, dest, symlinks=True)
    merged = 0
    with tempfile.TemporaryDirectory() as tmp:
        for rel in sorted(arm_entries):
            a, b, output = arm / rel, intel / rel, dest / rel
            if a.is_symlink() or b.is_symlink():
                if not (a.is_symlink() and b.is_symlink() and os.readlink(a) == os.readlink(b)):
                    raise ValueError(f"Different symbolic links: {rel}")
            elif a.is_dir() and b.is_dir():
                continue
            elif not (a.is_file() and b.is_file()):
                raise ValueError(f"Different entry types: {rel}")
            elif is_macho(a) and is_macho(b):
                lipo(str(a), "-verify_arch", "arm64")
                lipo(str(b), "-verify_arch", "x86_64")
                lipo("-create", str(a), str(b), "-output", str(output))
                lipo(str(output), "-verify_arch", "arm64", "x86_64")
                for arch, original in (("arm64", a), ("x86_64", b)):
                    thin = Path(tmp) / arch
                    lipo(str(output), "-thin", arch, "-output", str(thin))
                    if thin.read_bytes() != original.read_bytes():
                        raise ValueError(f"Merged {arch} slice differs from tested binary: {rel}")
                shutil.copymode(a, output)
                merged += 1
                print(f"Merged {rel}", flush=True)
            elif is_macho(a) or is_macho(b) or a.read_bytes() != b.read_bytes():
                raise ValueError(f"Different non-Mach-O files: {rel}")

    if not merged:
        raise ValueError("The packages contained no Mach-O binaries")


if __name__ == "__main__":
    merge(*(Path(arg) for arg in sys.argv[1:]))
