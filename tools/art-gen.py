#!/usr/bin/env python3
"""Generate the exercise art through Codex, one pose per call.

    python3 tools/art-gen.py "incline barbell"   # one pose, overwrites
    python3 tools/art-gen.py --all [--jobs 3]    # every pose with no PNG yet

Reads the style block and the poses from `tools/art-prompts.md` and attaches
`tools/art/own/master.png` as the only reference. The rules are in that file.
"""
import argparse
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROMPTS = ROOT / "tools" / "art-prompts.md"
OWN = ROOT / "tools" / "art" / "own"
MASTER = OWN / "master.png"
# Where Codex's built-in image tool really writes. Its sandbox sometimes fails
# to copy the file out (`bwrap: Operation not permitted`), so the newest one
# here is the fallback.
GENERATED = Path.home() / ".codex" / "generated_images"


def slug(machine: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", machine.lower()).strip("-")


def load() -> tuple[str, dict[str, str]]:
    text = PROMPTS.read_text()
    style = re.search(r"```style\n(.*?)\n```", text, re.S).group(1)
    poses = {name: " ".join(body.split()) for name, body in re.findall(
        r"^\d+\. \*\*(.+?)\*\* - (.*?)(?=\n\d+\. \*\*|\n#|\Z)", text, re.S | re.M)}
    return style, poses


def prompt(style: str, name: str, pose: str, out: Path) -> str:
    pose = pose.replace("The person's", "His").replace("the person's", "his")
    pose = pose.replace("The person", "The man").replace("the person", "the man")
    pose = re.sub(r"\btheir\b", "his", re.sub(r"\bthem\b", "him", pose))
    return (f"Use your image generation tool to make ONE new image, passing the attached "
            f"master model sheet to the image tool as the reference image. Then save it "
            f"as a PNG at exactly this path: {out}\n"
            f"Do not edit any other file. The ONLY reference image allowed is the "
            f"attached master sheet.\n\nImage prompt:\n{style}\n\n"
            f"THE EXERCISE: {name}. {pose}\n")


def newest_since(start: float) -> Path | None:
    files = [p for p in GENERATED.rglob("*.png") if p.stat().st_mtime >= start]
    return max(files, key=lambda p: p.stat().st_mtime) if files else None


def run(style: str, name: str, pose: str) -> str:
    out = OWN / f"{slug(name)}.png"
    log = ROOT / ".build" / "art-gen" / f"{slug(name)}.log"
    log.parent.mkdir(parents=True, exist_ok=True)
    out.unlink(missing_ok=True)
    start = time.time()
    with log.open("w") as f:
        subprocess.run(["codex", "exec", "--skip-git-repo-check", "-i", str(MASTER), "-"],
                       input=prompt(style, name, pose, out), text=True, cwd=ROOT,
                       stdout=f, stderr=subprocess.STDOUT, timeout=900)
    if not out.exists():
        # With parallel jobs this could be a sibling's image, hence the warning.
        found = newest_since(start)
        if found is None:
            return f"FAILED {name} (see {log})"
        out.write_bytes(found.read_bytes())
        return f"ok {name} (copied from {found.name}; check it is this pose)"
    return f"ok {name}"


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("names", nargs="*")
    parser.add_argument("--all", action="store_true")
    parser.add_argument("--jobs", type=int, default=1)
    args = parser.parse_args()
    style, poses = load()
    names = [n for n in poses if not (OWN / f"{slug(n)}.png").exists()] if args.all else args.names
    unknown = [n for n in names if n not in poses]
    if unknown or not names:
        sys.exit(f"unknown: {unknown}" if unknown else "nothing to do")
    with ThreadPoolExecutor(args.jobs) as pool:
        for line in pool.map(lambda n: run(style, n, poses[n]), names):
            print(line, flush=True)


if __name__ == "__main__":
    main()
