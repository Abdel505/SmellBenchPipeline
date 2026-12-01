#!/bin/bash
# ci_stage_results.sh save|restore: save the SUT state to the fork's results branch, restore it on the next run.
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
N=zz-ci-results
TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP" "data/$N" "benchmarks/$N" "bench-reports/$N" "pipeline-output/$N"; }
trap cleanup EXIT
R="$TMP/fork.git"; git init -q --bare "$R"
run() { SUT_NAME=$N RESULTS_REMOTE="$R" bash scripts/ci_stage_results.sh "$@" 2>&1; }

out="$(run restore)"; rc=$?
assert_eq 0 "$rc" "restore with no branch yet is not an error"
assert_contains "$out" "first run" "explains the first run"

mkdir -p "data/$N" "benchmarks/$N/p" "pipeline-output/$N"
echo '{"b":1}' > "data/$N/best-result.json"; echo 'm|x|B' > "data/$N/coverage-matrix.csv"
echo 'class B {}' > "benchmarks/$N/p/B.java"; echo tmp > "pipeline-output/$N/added_methods.txt"
echo raw > "data/$N/jmh-result.json"                       # not durable state: must not be saved
out="$(run save)"; rc=$?
assert_eq 0 "$rc" "save creates the branch"
files="$(git -C "$R" ls-tree -r --name-only smellbench-results)"
assert_contains "$files" "data/$N/best-result.json" "baseline saved"
assert_contains "$files" "benchmarks/$N/p/B.java" "benchmarks saved"
assert_eq no "$(grep -q jmh-result <<<"$files" && echo yes || echo no)" "raw jmh-result not saved"
assert_contains "$(git -C "$R" log -1 --format=%s smellbench-results)" "[skip ci]" "commit is [skip ci]"

out="$(run save)"
assert_contains "$out" "nothing changed" "no empty commits"

# Next run: the pipeline checkout has an old baseline; restore brings back the saved one.
echo '{"b":0}' > "data/$N/best-result.json"; rm -rf "benchmarks/$N"
out="$(run restore)"; rc=$?
assert_eq 0 "$rc" "restore succeeds"
assert_eq '{"b":1}' "$(cat "data/$N/best-result.json")" "baseline restored"
assert_eq yes "$([[ -f benchmarks/$N/p/B.java ]] && echo yes)" "benchmarks restored"

# A removed benchmark is removed from the branch too (the folder is replaced, not merged).
rm "benchmarks/$N/p/B.java"; echo 'class C {}' > "benchmarks/$N/p/C.java"
run save >/dev/null
files="$(git -C "$R" ls-tree -r --name-only smellbench-results)"
assert_contains "$files" "benchmarks/$N/p/C.java" "new benchmark saved"
assert_eq no "$(grep -q 'B.java' <<<"$files" && echo yes || echo no)" "deleted benchmark gone from branch"
finish
