#!/usr/bin/env python3
"""Build the browser replay engine used by docs/demo.html.

The browser glue lives in src/examples/browser (excluded from the published module
by .moonignore). This script compiles it to JavaScript and copies the single ES
module to docs/engine/moonlens.js; that directory is ignored by git and rebuilt
by the Docs workflow, so no build product is committed.
"""

import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENGINE = ROOT / "docs" / "engine"
PRODUCED = ROOT / "_build" / "js" / "release" / "build" / "examples" / "browser" / "browser.js"
EXPORTS = ("sample_inputs", "replay_all")


def main() -> int:
    command = ["moon", "build", "--target", "js", "--release", "src/examples/browser"]
    print(" ".join(command))
    result = subprocess.run(command, cwd=ROOT)
    if result.returncode != 0:
        print("moon build failed", file=sys.stderr)
        return result.returncode
    if not PRODUCED.exists():
        print(f"missing build output: {PRODUCED}", file=sys.stderr)
        return 1
    source = PRODUCED.read_text(encoding="utf-8")
    missing = [name for name in EXPORTS if name not in source]
    if missing:
        print(f"engine is missing exports: {', '.join(missing)}", file=sys.stderr)
        return 1
    ENGINE.mkdir(parents=True, exist_ok=True)
    target = ENGINE / "moonlens.js"
    shutil.copyfile(PRODUCED, target)
    shutil.copyfile(PRODUCED.with_suffix(".d.ts"), ENGINE / "moonlens.d.ts")
    print(f"engine written to {target.relative_to(ROOT)} ({target.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
