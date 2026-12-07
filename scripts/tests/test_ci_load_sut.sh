#!/bin/bash
# ci_load_sut.sh: load suts/$SUT.env, export SUT_* to $GITHUB_ENV, clone the SUT if missing.
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
unset SUT_NAME

ENVF="$(mktemp)"; trap 'rm -f "$ENVF"' EXIT
out="$(SUT=raphw/byte-buddy GITHUB_ENV="$ENVF" bash scripts/ci_load_sut.sh 2>&1)"; rc=$?
assert_eq 0 "$rc" "byte-buddy loads"
env_txt="$(cat "$ENVF")"
assert_contains "$env_txt" "SUT_NAME=raphw/byte-buddy" "SUT_NAME exported"
assert_contains "$env_txt" "SUT_SLUG=raphw__byte-buddy" "SUT_SLUG exported for artifact names"
assert_contains "$env_txt" "/runs/raphw/byte-buddy/state" "SUT_DATA_DIR exported"
assert_contains "$env_txt" 'SUT_SRC_FILTER=byte-buddy-dep/src/main/java.*\.java$' "SUT_SRC_FILTER exported verbatim"
assert_contains "$out" "already cloned" "existing clone is reused"

out="$(SUT=nope GITHUB_ENV="$ENVF" bash scripts/ci_load_sut.sh 2>&1)"; rc=$?
assert_eq 1 "$rc" "unknown SUT fails the step"
assert_contains "$out" "unknown SUT 'nope'" "unknown SUT message"

finish
