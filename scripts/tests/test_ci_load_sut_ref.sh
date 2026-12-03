#!/bin/bash
# ci_load_sut.sh with SUT_REPO + SUT_REF (Option A): clone the given repo at exactly that commit + parent.
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
unset SUT_NAME SUT_REPO SUT_REF

N=zz-ci-ref
TMP="$(mktemp -d)"; ENVF="$TMP/github_env"
cleanup() { rm -rf "$TMP" "sut/$N" "suts/$N.env"; }
trap cleanup EXIT

# A "fork" with 3 commits; we ask for the middle one (not the branch head).
F="$TMP/fork"; git init -q -b master "$F"
for i in 1 2 3; do echo "$i" > "$F/f.txt"; git -C "$F" add -A; git -C "$F" -c user.name=t -c user.email=t@t commit -qm "c$i"; done
git -C "$F" config uploadpack.allowAnySHA1InWant true     # GitHub allows fetch-by-SHA; local repos need this
MID="$(git -C "$F" rev-parse HEAD~1)"; FIRST="$(git -C "$F" rev-parse HEAD~2)"
printf 'SUT_NAME=%s\nSUT_REPO_URL=https://example.invalid/upstream\nSUT_BRANCH=master\nSUT_MODULE=\n' "$N" > "suts/$N.env"

out="$(SUT=$N SUT_REPO="$F" SUT_REF="$MID" GITHUB_ENV="$ENVF" bash scripts/ci_load_sut.sh 2>&1)"; rc=$?
assert_eq 0 "$rc" "clone at SUT_REF succeeds"
assert_eq "$MID" "$(git -C "sut/$N" rev-parse HEAD 2>/dev/null)" "HEAD is exactly SUT_REF, not the branch head"
assert_eq "$FIRST" "$(git -C "sut/$N" rev-parse HEAD~1 2>/dev/null)" "parent fetched (detect diffs HEAD~1..HEAD)"
env_txt="$(cat "$ENVF")"
assert_contains "$env_txt" "SUT_REPO_URL=$F" "SUT_REPO overrides the config's URL"
assert_contains "$env_txt" "SUT_REF=$MID" "SUT_REF exported to later steps"
assert_contains "$out" "@ $MID" "log names the commit"

# owner/repo form becomes a GitHub URL (already cloned → no network).
: > "$ENVF"
SUT=$N SUT_REPO=someone/fork GITHUB_ENV="$ENVF" bash scripts/ci_load_sut.sh >/dev/null 2>&1
assert_contains "$(cat "$ENVF")" "SUT_REPO_URL=https://github.com/someone/fork" "owner/repo → GitHub URL"

# SUT_BASE_REF (= compare <new> <old>): an older commit than the parent is fetched too.
for i in 4 5 6; do echo "$i" > "$F/f.txt"; git -C "$F" add -A; git -C "$F" -c user.name=t -c user.email=t@t commit -qm "c$i"; done
HEAD6="$(git -C "$F" rev-parse HEAD)"; C1="$FIRST"
git -C "$F" branch old-line "$C1"
base_run() {   # <base ref> — fresh clone of HEAD6 with that base; prints the exported SUT_BASE_SHA
  rm -rf "sut/$N"; : > "$ENVF"
  SUT=$N SUT_REPO="$F" SUT_REF="$HEAD6" SUT_BASE_REF="$1" GITHUB_ENV="$ENVF" bash scripts/ci_load_sut.sh >/dev/null 2>&1
  echo $? > "$TMP/base_rc"   # $(base_run …) is a subshell: pass the exit code through a file
  sed -n 's/^SUT_BASE_SHA=//p' "$ENVF"
}
assert_eq "$C1" "$(base_run "$C1")" "base by full SHA → SUT_BASE_SHA"
assert_eq "$C1" "$(git -C "sut/$N" rev-parse --verify -q "$C1^{commit}")" "base commit is in the clone (detect can diff it)"
assert_eq "$C1" "$(base_run "${C1:0:9}")" "base by short SHA (history deepened until found)"
assert_eq "$C1" "$(base_run old-line)" "base by branch name"
out="$(base_run 0000000deadbeef)"
assert_eq "1" "$(cat "$TMP/base_rc")" "unknown base commit fails the step"
assert_eq "" "$out" "no SUT_BASE_SHA for an unknown base"
assert_eq "" "$(base_run "")" "no base_ref → no SUT_BASE_SHA (detect uses the parent)"

# SUT_REF as a short SHA (typed in the Run workflow form): found on SUT_BRANCH, with its parent.
rm -rf "sut/$N"; : > "$ENVF"
SUT=$N SUT_REPO="$F" SUT_REF="${MID:0:9}" SUT_BASE_REF="${C1:0:9}" GITHUB_ENV="$ENVF" bash scripts/ci_load_sut.sh >/dev/null 2>&1
assert_eq 0 "$?" "short SUT_REF + short base succeed"
assert_eq "$MID" "$(git -C "sut/$N" rev-parse HEAD 2>/dev/null)" "short SUT_REF → HEAD is that commit"
assert_eq "$FIRST" "$(git -C "sut/$N" rev-parse HEAD~1 2>/dev/null)" "short SUT_REF → its parent is fetched too"
assert_contains "$(cat "$ENVF")" "SUT_BASE_SHA=$C1" "short base with short SUT_REF"
rm -rf "sut/$N"
SUT=$N SUT_REPO="$F" SUT_REF="abcdef123" GITHUB_ENV="$ENVF" bash scripts/ci_load_sut.sh >/dev/null 2>&1
assert_eq 1 "$?" "unknown short SUT_REF fails clearly"

# Short SUT_REF + a short base outside the first fetch window: the history is deepened
# from the checked-out commit's FULL SHA (a short one is refused, as on GitHub).
rm -rf "sut/$N"; : > "$ENVF"
SUT=$N SUT_REPO="$F" SUT_REF="${HEAD6:0:9}" SUT_BASE_REF="${C1:0:9}" SUT_FETCH_DEPTH=2 GITHUB_ENV="$ENVF" \
  bash scripts/ci_load_sut.sh >/dev/null 2>&1
assert_eq 0 "$?" "base beyond the fetch window is found by deepening"
assert_contains "$(cat "$ENVF")" "SUT_BASE_SHA=$C1" "deepened base exported"
finish
