#!/bin/bash
# Keep the tool's exit status and surface diagnostics in the Checks API.
set -euo pipefail
log=$(mktemp)
trap 'rm -f "$log"' EXIT
if "$@" 2>&1 | tee "$log"; then
  grep -E 'Executed [0-9]+ tests|BUILD SUCCEEDED' "$log" | tail -1 | sed 's/^/::notice::/' || true
else
  status=$?
  python3 - "$log" <<'PY'
import re, sys
with open(sys.argv[1], errors="replace") as log:
    lines = log.read().splitlines()
errors = list(dict.fromkeys(l for l in lines if re.search(r'error:|failed:|fatal error|Assertion failed|XCTAssert', l, re.I)))
for line in (errors[:10] or lines[-8:]):
    print("::error::" + line[:1200].replace("%", "%25").replace("\r", "%0D"))
PY
  exit "$status"
fi
