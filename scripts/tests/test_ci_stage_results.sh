#!/bin/bash
# ci_stage_results.sh stages only the per-SUT result paths that exist (a new SUT has none yet).
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
SCRIPT="$PWD/scripts/ci_stage_results.sh"
R="$(mktemp -d)"; trap 'rm -rf "$R"' EXIT
git -C "$R" init -q && mkdir -p "$R/data/newsut" "$R/pipeline-output/newsut" "$R/pipeline-output/othersut"
echo 'a|b|c' > "$R/data/newsut/coverage-matrix.csv"; echo x > "$R/pipeline-output/newsut/added_methods.txt"; echo y > "$R/pipeline-output/othersut/added_methods.txt"
# No best-result.json, no benchmarks/newsut/, no bench-reports/newsut/ yet.

out="$(cd "$R" && SUT_NAME=newsut bash "$SCRIPT" 2>&1)"; rc=$?
assert_eq 0 "$rc" "missing paths don't fail the step"
staged="$(git -C "$R" diff --cached --name-only)"
assert_contains "$staged" "data/newsut/coverage-matrix.csv" "existing matrix staged"
assert_contains "$staged" "pipeline-output/newsut/added_methods.txt" "this SUT's pipeline-output staged"
assert_eq no "$(grep -q othersut <<<"$staged" && echo yes || echo no)" "other SUT's pipeline-output not staged"
finish
