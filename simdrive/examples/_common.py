"""Shared setup for the simdrive examples.

Each example needs a bootable CP/M disk and an altair8800.ini.  Rather than
commit an 8MB image into the repo, we copy one into a throwaway ``_work/``
directory at run time.  Point ``SIMDRIVE_DSK`` at any bootable image to use a
different disk/controller (and adjust the ini below to match).
"""

import os
import shutil

HERE = os.path.dirname(os.path.abspath(__file__))
SIMDRIVE = os.path.dirname(HERE)

# Make `import simdrive` / `import vt100` work when running these scripts.
import sys
sys.path.insert(0, SIMDRIVE)

# Default disk: the mkcpm 8MB serial-drive image. This repo lives under
# AltairGit/ alongside cpm22/, so the image is two levels up from simdrive/
# (simdrive -> repo -> AltairGit). Override with SIMDRIVE_DSK for any other disk.
DEFAULT_DSK = os.path.normpath(os.path.join(
    SIMDRIVE, "..", "..", "cpm22", "mkcpm", "CPM22-8MB-56K-SIM.DSK"))

INI = """\
set throttle 50K/1
attach dsk0 CPM22-8MB-56K-SIM.DSK
boot dsk0
"""


def prep_workdir(name):
    """Create examples/_work/<name>/ with a fresh disk + ini; return its path."""
    src = os.environ.get("SIMDRIVE_DSK", DEFAULT_DSK)
    if not os.path.exists(src):
        raise SystemExit(
            f"No CP/M disk found at {src}.\n"
            f"Set SIMDRIVE_DSK=/path/to/bootable.DSK and retry.")
    work = os.path.join(HERE, "_work", name)
    os.makedirs(work, exist_ok=True)
    shutil.copy(src, os.path.join(work, "CPM22-8MB-56K-SIM.DSK"))
    with open(os.path.join(work, "altair8800.ini"), "w") as f:
        f.write(INI)
    return work
