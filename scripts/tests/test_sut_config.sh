#!/bin/bash
# Tests for load_sut (scripts/lib/sut_config.sh).
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
source scripts/lib/sut_config.sh

# Explicit name -> byte-buddy values, same as the old hardcoded sut.env.
( unset SUT SUT_NAME
  load_sut byte-buddy
  assert_eq 0 $? "load_sut byte-buddy returns 0"
  assert_eq byte-buddy "$SUT_NAME" "SUT_NAME"
  assert_eq "byte-buddy-dep/src/main/java/" "$SUT_SRC_STRIP" "SUT_SRC_STRIP"
  assert_eq 'byte-buddy-dep/src/main/java.*\.java$' "$SUT_SRC_FILTER" "SUT_SRC_FILTER"
  assert_contains "$SUT_GIT_DIR" "/sut/byte-buddy" "SUT_GIT_DIR"
  assert_contains "$SUT_SRC_ROOT" "/sut/byte-buddy/byte-buddy-dep/src/main/java" "SUT_SRC_ROOT"
  assert_contains "$SUT_DATA_DIR" "/data/byte-buddy" "SUT_DATA_DIR"
  assert_contains "$SUT_BENCH_STORE" "/benchmarks/byte-buddy" "SUT_BENCH_STORE"
  assert_contains "$SUT_REPORTS_DIR" "/bench-reports/byte-buddy" "SUT_REPORTS_DIR"
  assert_contains "$SUT_OUTPUT_DIR" "/pipeline-output/byte-buddy" "SUT_OUTPUT_DIR"
  assert_eq byte-buddy-benchmark "$SUT_BENCH_MODULE" "SUT_BENCH_MODULE"
  finish ) || exit 1

# No name, no SUT -> default byte-buddy.
( unset SUT SUT_NAME; load_sut; assert_eq byte-buddy "$SUT_NAME" "default SUT"; finish ) || exit 1

# SUT env var selects the config.
( SUT=byte-buddy; unset SUT_NAME; load_sut; assert_eq byte-buddy "$SUT_NAME" "SUT env var"; finish ) || exit 1

# Unknown name -> exit 1 with a clear message, nothing exported.
( unset SUT SUT_NAME
  out="$(load_sut nope 2>&1)"; rc=$?
  assert_eq 1 "$rc" "unknown SUT exit code"
  assert_contains "$out" "unknown SUT 'nope'" "unknown SUT message"
  assert_contains "$out" "byte-buddy" "lists available SUTs"
  finish ) || exit 1

# Copied config whose SUT_NAME wasn't edited: the file name wins, data goes to data/<file name>/.
# Switching SUTs in one shell: values the new config leaves out are cleared, not inherited.
( unset SUT SUT_NAME
  trap 'rm -f suts/zz-copy.env suts/zz-bare.env' EXIT
  sed 's/^SUT_NAME=.*/SUT_NAME=byte-buddy/' suts/byte-buddy.env > suts/zz-copy.env
  printf '%s
' "SUT_BUILD_TOOL=none" > suts/zz-bare.env
  load_sut zz-copy 2>/dev/null
  assert_eq zz-copy "$SUT_NAME" "file name wins over SUT_NAME inside the file"
  assert_contains "$SUT_DATA_DIR" "/data/zz-copy" "data dir follows the file name"
  load_sut byte-buddy 2>/dev/null; load_sut zz-bare 2>/dev/null
  assert_eq "" "$SUT_REPO_URL" "SUT_REPO_URL not inherited from previous SUT"
  assert_eq "" "$SUT_BRANCH" "SUT_BRANCH not inherited from previous SUT"
  assert_eq "" "$(declare -F sut_extra_cp)" "sut_extra_cp not inherited"
  finish ) || exit 1
