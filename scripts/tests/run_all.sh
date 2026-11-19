#!/bin/bash
# Runs every scripts/tests/test_*.sh; exits non-zero if any fails.
cd "$(dirname "$0")" || exit 1
set -o pipefail; rc=0
for t in test_*.sh; do bash "$t" | tail -1 || rc=1; done
exit $rc
