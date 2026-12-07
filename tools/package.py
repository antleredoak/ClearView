# SPDX-License-Identifier: MIT
"""Builds the game package: <package-as>-<version>.zip with one <package-as>/ folder in it.

What goes in: every file of the addon except what .pkgmeta's "ignore" lists and anything whose name starts with a dot
(.git, .github, .luacheckrc ...). The same files the CurseForge packager would take.

The zip holds the same entries for the same files: in name order, one fixed date, the same permissions. (The
compressed bytes may differ between machines with different zlib builds; the files unzipped are the same.)

Usage:  python3 tools/package.py [--addon .] [--out dist]     writes dist/ClearView-1.1.0.zip, prints its path
        python3 tools/package.py --version                     prints the .toc's version and nothing else
"""
import argparse, pathlib, re, sys, zipfile

parser = argparse.ArgumentParser()
parser.add_argument("--addon", default=".")
parser.add_argument("--out", default="dist")
parser.add_argument("--version", action="store_true", help="print the version and stop")
args = parser.parse_args()

ADDON = pathlib.Path(args.addon).resolve()
tocs = sorted(ADDON.glob("*.toc"))
if len(tocs) != 1:
    sys.exit(f"expected one .toc file in {ADDON}, found {len(tocs)}")
match = re.search(r"^## Version:\s*(\S+)\s*$", tocs[0].read_text(encoding="utf-8"), re.M)
if not match:
    sys.exit(f"{tocs[0].name} has no '## Version:' line")
VERSION = match.group(1)
if args.version:
    print(VERSION)
    sys.exit(0)


def read_pkgmeta(path):
    """The two keys this project's .pkgmeta uses: package-as and the ignore list."""
    name, ignore, in_ignore = tocs[0].stem, [], False
    if not path.exists():
        return name, ignore
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if not line.startswith((" ", "\t", "-")):
            in_ignore = line.split(":", 1)[0].strip() == "ignore"
            if line.startswith("package-as:"):
                name = line.split(":", 1)[1].strip()
        elif in_ignore and line.strip().startswith("- "):
            ignore.append(line.strip()[2:].strip().strip("/"))
    return name, ignore


NAME, IGNORE = read_pkgmeta(ADDON / ".pkgmeta")


def wanted(rel):
    parts = rel.parts
    if any(p.startswith(".") for p in parts) or any(p == "__pycache__" for p in parts):
        return False
    text = rel.as_posix()
    return not any(text == i or text.startswith(i + "/") for i in IGNORE)


files = sorted(p.relative_to(ADDON) for p in ADDON.rglob("*") if p.is_file() and wanted(p.relative_to(ADDON)))
if not any(f.suffix == ".toc" for f in files):
    sys.exit("the package would have no .toc")

out = pathlib.Path(args.out)
out.mkdir(parents=True, exist_ok=True)
zip_path = out / f"{NAME}-{VERSION}.zip"
with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for rel in files:
        info = zipfile.ZipInfo(f"{NAME}/{rel.as_posix()}", date_time=(2026, 1, 1, 0, 0, 0))
        info.external_attr = 0o644 << 16
        info.compress_type = zipfile.ZIP_DEFLATED
        z.writestr(info, (ADDON / rel).read_bytes())
print(zip_path)
