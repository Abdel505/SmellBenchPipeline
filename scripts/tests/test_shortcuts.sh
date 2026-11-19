#!/bin/bash
# Shortcuts use the loaded SUT's branch and source folder, not byte-buddy's.
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
unset SUT SUT_NAME

NAME=zz-test-t5
trap 'rm -f "suts/${NAME}.env"' EXIT
printf '%s\n' "SUT_NAME=${NAME}" "SUT_REPO_URL=https://example.invalid/x" "SUT_BRANCH=main" "SUT_MODULE=core" \
  "SUT_BENCH_MODULE=core" "SUT_BUILD_TOOL=maven" "SUT_CLASSES_DIR=core/target/classes" \
  "SUT_BENCH_HELPER_PKG=org.example.benchmark" > "suts/${NAME}.env"

source scripts/lib/sut_config.sh
load_sut "${NAME}" 2>/dev/null
source shortcuts.env
git() { echo "git $*"; }   # stub: record the arguments instead of running git

assert_contains "$(commits 1)" "log --oneline -1 main -- core/src/main/java" "commits uses SUT_BRANCH + SUT_SRC_STRIP"
assert_contains "$(latest)" "checkout main" "latest uses SUT_BRANCH"

out="$(suts)"
assert_contains "$out" "byte-buddy" "suts lists byte-buddy"
assert_contains "$out" "* ${NAME}" "suts marks the active SUT"
assert_eq function "$(type -t addsut)" "addsut shortcut exists"
assert_contains "$(pipehelp)" "addsut <git-url>" "pipehelp lists addsut"

finish
