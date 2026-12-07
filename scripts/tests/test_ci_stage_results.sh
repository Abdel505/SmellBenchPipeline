#!/bin/bash
# ci_stage_results.sh stages only the per-SUT result paths that exist (a new SUT has none yet).
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
SCRIPT="$PWD/scripts/ci_stage_results.sh"
R="$(mktemp -d)"; trap 'rm -rf "$R"' EXIT
git -C "$R" init -q && mkdir -p "$R/runs/newsut/state" "$R/runs/newsut/1-detect" "$R/runs/othersut/1-detect"
echo 'a|b|c' > "$R/runs/newsut/state/coverage-matrix.csv"; echo x > "$R/runs/newsut/1-detect/added_methods.txt"; echo y > "$R/runs/othersut/1-detect/added_methods.txt"
# No best-result.json, no benchmarks/, no 4-reports/ yet.

out="$(cd "$R" && SUT_NAME=newsut bash "$SCRIPT" 2>&1)"; rc=$?
assert_eq 0 "$rc" "missing paths don't fail the step"
staged="$(git -C "$R" diff --cached --name-only)"
assert_contains "$staged" "runs/newsut/state/coverage-matrix.csv" "existing matrix staged"
assert_contains "$staged" "runs/newsut/1-detect/added_methods.txt" "this SUT's stage output staged"
assert_eq no "$(grep -q othersut <<<"$staged" && echo yes || echo no)" "other SUT's output not staged"
finish
