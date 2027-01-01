#!/usr/bin/env python3
"""Build flashable Liuhua防格机模块 zip with embedded SHA256 manifest."""
import hashlib
import os
import shutil
import stat
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = "/sdcard/Download/DSH-Go"
BASE = ["module.prop", "customize.sh", "post-fs-data.sh", "service.sh",
        "sepolicy.rule", "guard.sh"]
import glob as _glob
BASE += sorted(os.path.relpath(f, ROOT) for f in _glob.glob(os.path.join(ROOT, "system/bin/*")))

VERSION = None
for line in open(os.path.join(ROOT, "module.prop"), encoding="utf-8"):
    if line.startswith("version="):
        VERSION = line.strip().split("=", 1)[1]
assert VERSION
ZIP_PATH = os.path.join(OUT_DIR, f"Liuhua防格机-v{VERSION}.zip")
LOCAL_ZIP = os.path.join(ROOT, f"Liuhua防格机-v{VERSION}.zip")

for rel in BASE:
    if not rel.endswith(".sh"):
        continue
    r = subprocess.run(["sh", "-n", os.path.join(ROOT, rel)], capture_output=True, text=True)
    if r.returncode != 0:
        print(f"[FAIL] syntax {rel}: {r.stderr.strip()}")
        sys.exit(1)
print("[PASS] shell syntax")

r = subprocess.run(["sh", os.path.join(ROOT, "service.sh"), "selftest"],
                   capture_output=True, text=True)
print(r.stdout.strip())
if r.returncode != 0:
    sys.exit(1)
print("[PASS] selftest")

sums = [f"{hashlib.sha256(open(os.path.join(ROOT, r), 'rb').read()).hexdigest()}  {r}"
        for r in BASE]
manifest = "\n".join(sums) + "\n"
open(os.path.join(ROOT, "MANIFEST.sha256"), "w").write(manifest)

os.makedirs(OUT_DIR, exist_ok=True)
with zipfile.ZipFile(LOCAL_ZIP, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for rel in BASE + ["MANIFEST.sha256"]:
        zi = zipfile.ZipInfo(rel)
        zi.compress_type = zipfile.ZIP_DEFLATED
        zi.external_attr = (stat.S_IFREG | (0o755 if (rel.endswith(".sh") or rel.startswith("system/bin/")) else 0o644)) << 16
        zi.date_time = (2027, 1, 1, 0, 0, 0)
        z.writestr(zi, open(os.path.join(ROOT, rel), "rb").read())

shutil.copyfile(LOCAL_ZIP, ZIP_PATH)
with zipfile.ZipFile(ZIP_PATH) as z:
    assert z.testzip() is None
    print(f"[PASS] {ZIP_PATH} ({os.path.getsize(ZIP_PATH)} bytes, {len(z.namelist())} entries)")

chk = subprocess.run(["sha256sum", "-c", "MANIFEST.sha256"], cwd=ROOT,
                     capture_output=True, text=True)
if chk.returncode != 0:
    print(chk.stdout, chk.stderr)
    sys.exit(1)
print("[PASS] manifest verification")
