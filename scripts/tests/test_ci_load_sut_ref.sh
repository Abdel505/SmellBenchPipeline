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
finish
