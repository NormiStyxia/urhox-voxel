#!/bin/zsh
# Run the fixed-step rig assertions alongside the regular entry on a supported local Runtime.
set -eu
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
mkdir -p "$ROOT/.tmp"
OUT=$(mktemp -d "$ROOT/.tmp/dragon-check.XXXXXX")
"${MAKER:-taptap-maker}" preview validate --target-dir "$ROOT" --mode validate --entry ruins_main.lua \
  --validate-test ruins/tests/DragonAnimationTest.lua --validate-frames 600 --validate-timeout 200 \
  --validate-spike-threshold 5000 --nosound --output-dir "$OUT" --json > "$OUT/cli.json"
python3 - "$OUT/cli.json" <<'PYTHON'
import json, sys
with open(sys.argv[1]) as result:
    report = json.load(result)["report"]
print(report["test_result"], report["test_assertions"])
if report["test_result"] != "PASSED" or report["test_assertions"]["passed"] < 1 or report["test_assertions"]["failed"]:
    sys.exit(1)
PYTHON
