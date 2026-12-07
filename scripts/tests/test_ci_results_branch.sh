#!/bin/bash
# ci_stage_results.sh save|restore: save the SUT state to the fork's results branch, restore it on the next run.
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
N=zz-ci-results
S="runs/$N"
TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP" "runs/$N"; }
trap cleanup EXIT
R="$TMP/fork.git"; git init -q --bare "$R"
run() { SUT_NAME=$N RESULTS_REMOTE="$R" bash scripts/ci_stage_results.sh "$@" 2>&1; }

out="$(run restore)"; rc=$?
assert_eq 0 "$rc" "restore with no branch yet is not an error"
assert_contains "$out" "first run" "explains the first run"

mkdir -p "$S/state" "$S/benchmarks/p" "$S/1-detect" "$S/logs"
echo '{"b":1}' > "$S/state/best-result.json"; echo 'm|x|B' > "$S/state/coverage-matrix.csv"
echo 'class B {}' > "$S/benchmarks/p/B.java"; echo tmp > "$S/1-detect/added_methods.txt"
echo raw > "$S/state/jmh-result.json"                      # not durable state: must not be saved
echo log > "$S/logs/collect.log"                           # logs are not saved either
out="$(run save)"; rc=$?
assert_eq 0 "$rc" "save creates the branch"
files="$(git -C "$R" ls-tree -r --name-only smellbench-results)"
assert_contains "$files" "$S/state/best-result.json" "baseline saved"
assert_contains "$files" "$S/benchmarks/p/B.java" "benchmarks saved"
assert_contains "$files" "$S/1-detect/added_methods.txt" "stage output saved"
assert_eq no "$(grep -q jmh-result <<<"$files" && echo yes || echo no)" "raw jmh-result not saved"
assert_eq no "$(grep -q '/logs/' <<<"$files" && echo yes || echo no)" "logs not saved"
assert_contains "$(git -C "$R" log -1 --format=%s smellbench-results)" "[skip ci]" "commit is [skip ci]"

out="$(run save)"
assert_contains "$out" "nothing changed" "no empty commits"

# Next run: the pipeline checkout has an old baseline; restore brings back the saved one.
echo '{"b":0}' > "$S/state/best-result.json"; rm -rf "$S/benchmarks"
out="$(run restore)"; rc=$?
assert_eq 0 "$rc" "restore succeeds"
assert_eq '{"b":1}' "$(cat "$S/state/best-result.json")" "baseline restored"
assert_eq yes "$([[ -f $S/benchmarks/p/B.java ]] && echo yes)" "benchmarks restored"

# A removed benchmark is removed from the branch too (the folder is replaced, not merged).
rm "$S/benchmarks/p/B.java"; echo 'class C {}' > "$S/benchmarks/p/C.java"
run save >/dev/null
files="$(git -C "$R" ls-tree -r --name-only smellbench-results)"
assert_contains "$files" "$S/benchmarks/p/C.java" "new benchmark saved"
assert_eq no "$(grep -q 'B.java' <<<"$files" && echo yes || echo no)" "deleted benchmark gone from branch"

# A results branch still in the old layout (data/, benchmarks/, bench-reports/, pipeline-output/):
# restore reads the old paths, the next save moves the branch to runs/<sut>/ only.
R="$TMP/old.git"; git init -q --bare "$R"
O="$TMP/old"; git init -q "$O"
mkdir -p "$O/data/$N" "$O/benchmarks/$N/p" "$O/bench-reports/$N/standard" "$O/pipeline-output/$N"
echo '{"b":7}' > "$O/data/$N/best-result.json"; echo 'm|y|D' > "$O/data/$N/coverage-matrix.csv"
echo 'class D {}' > "$O/benchmarks/$N/p/D.java"; echo '<html>' > "$O/bench-reports/$N/standard/d.html"
echo old > "$O/pipeline-output/$N/added_methods.txt"
git -C "$O" add -A && git -C "$O" -c user.name=t -c user.email=t@t commit -qm old \
  && git -C "$O" push -q "$R" HEAD:refs/heads/smellbench-results
rm -rf "runs/$N"
out="$(run restore)"; rc=$?
assert_eq 0 "$rc" "restore from an old-layout branch succeeds"
assert_eq '{"b":7}' "$(cat "$S/state/best-result.json" 2>/dev/null)" "old baseline restored into state/"
assert_eq 'm|y|D' "$(cat "$S/state/coverage-matrix.csv" 2>/dev/null)" "old matrix restored into state/"
assert_eq yes "$([[ -f $S/benchmarks/p/D.java ]] && echo yes)" "old benchmarks restored"
assert_eq yes "$([[ -f $S/4-reports/standard/d.html ]] && echo yes)" "old reports restored into 4-reports/"
assert_contains "$out" "from old path" "says it used the old layout"
run save >/dev/null
files="$(git -C "$R" ls-tree -r --name-only smellbench-results)"
assert_contains "$files" "$S/state/best-result.json" "save writes the new layout"
assert_eq no "$(grep -qE '^(data|benchmarks|bench-reports|pipeline-output)/' <<<"$files" && echo yes || echo no)" "old-layout paths gone after save"
finish
