#!/bin/bash
# Tests for load_sut (scripts/lib/sut_config.sh).
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
source scripts/lib/sut_config.sh

# Explicit owner/repo name -> byte-buddy values.
( unset SUT SUT_NAME
  load_sut raphw/byte-buddy
  assert_eq 0 $? "load_sut raphw/byte-buddy returns 0"
  assert_eq raphw/byte-buddy "$SUT_NAME" "SUT_NAME is owner/repo"
  assert_eq raphw__byte-buddy "$SUT_SLUG" "SUT_SLUG has no slash"
  assert_eq "byte-buddy-dep/src/main/java/" "$SUT_SRC_STRIP" "SUT_SRC_STRIP"
  assert_eq 'byte-buddy-dep/src/main/java.*\.java$' "$SUT_SRC_FILTER" "SUT_SRC_FILTER"
  assert_contains "$SUT_GIT_DIR" "/sut/raphw/byte-buddy" "SUT_GIT_DIR"
  assert_contains "$SUT_SRC_ROOT" "/sut/raphw/byte-buddy/byte-buddy-dep/src/main/java" "SUT_SRC_ROOT"
  assert_contains "$SUT_RUN_DIR" "/runs/raphw/byte-buddy" "SUT_RUN_DIR"
  assert_contains "$SUT_DATA_DIR" "/runs/raphw/byte-buddy/state" "SUT_DATA_DIR"
  assert_contains "$SUT_BENCH_STORE" "/runs/raphw/byte-buddy/benchmarks" "SUT_BENCH_STORE"
  assert_contains "$SUT_DETECT_DIR" "/runs/raphw/byte-buddy/1-detect" "SUT_DETECT_DIR"
  assert_contains "$SUT_SMELLS_DIR" "/runs/raphw/byte-buddy/2-smells" "SUT_SMELLS_DIR"
  assert_contains "$SUT_GEN_DIR" "/runs/raphw/byte-buddy/3-generate" "SUT_GEN_DIR"
  assert_contains "$SUT_REPORTS_DIR" "/runs/raphw/byte-buddy/4-reports" "SUT_REPORTS_DIR"
  assert_contains "$SUT_LOG_DIR" "/runs/raphw/byte-buddy/logs" "SUT_LOG_DIR"
  assert_eq byte-buddy-benchmark "$SUT_BENCH_MODULE" "SUT_BENCH_MODULE"
  finish ) || exit 1

# No name, no SUT -> default raphw/byte-buddy.
( unset SUT SUT_NAME; load_sut; assert_eq raphw/byte-buddy "$SUT_NAME" "default SUT"; finish ) || exit 1

# SUT env var selects the config; a unique short repo name resolves to owner/repo.
( SUT=gson; unset SUT_NAME; load_sut 2>/dev/null; assert_eq google/gson "$SUT_NAME" "unique short name -> owner/repo"; finish ) || exit 1
( SUT=google/gson; unset SUT_NAME; load_sut 2>/dev/null; assert_eq google/gson "$SUT_NAME" "SUT env var (owner/repo)"; finish ) || exit 1

# The same repo name under two owners is ambiguous: ask for owner/repo.
( unset SUT SUT_NAME
  trap 'rm -rf suts/zz-own1 suts/zz-own2' EXIT
  mkdir -p suts/zz-own1 suts/zz-own2; echo SUT_BUILD_TOOL=none | tee suts/zz-own1/zz-dup.env > suts/zz-own2/zz-dup.env
  out="$(load_sut zz-dup 2>&1)"; rc=$?
  assert_eq 1 "$rc" "ambiguous short name fails"
  assert_contains "$out" "ambiguous" "ambiguous message"
  assert_contains "$out" "zz-own1/zz-dup" "lists the candidates"
  load_sut zz-own2/zz-dup 2>/dev/null; assert_eq zz-own2/zz-dup "$SUT_NAME" "owner/repo picks one"
  assert_contains "$SUT_DATA_DIR" "/runs/zz-own2/zz-dup/state" "data dir nests owner/repo"
  finish ) || exit 1

# Unknown name -> exit 1 with a clear message, nothing exported.
( unset SUT SUT_NAME
  out="$(load_sut nope 2>&1)"; rc=$?
  assert_eq 1 "$rc" "unknown SUT exit code"
  assert_contains "$out" "unknown SUT 'nope'" "unknown SUT message"
  assert_contains "$out" "byte-buddy" "lists available SUTs"
  finish ) || exit 1

# Copied config whose SUT_NAME wasn't edited: the file name wins, data goes to runs/<file name>/.
# Switching SUTs in one shell: values the new config leaves out are cleared, not inherited.
( unset SUT SUT_NAME
  trap 'rm -f suts/zz-copy.env suts/zz-bare.env' EXIT
  sed 's#^SUT_NAME=.*#SUT_NAME=raphw/byte-buddy#' suts/raphw/byte-buddy.env > suts/zz-copy.env
  printf '%s
' "SUT_BUILD_TOOL=none" > suts/zz-bare.env
  load_sut zz-copy 2>/dev/null
  assert_eq zz-copy "$SUT_NAME" "file name wins over SUT_NAME inside the file"
  assert_contains "$SUT_DATA_DIR" "/runs/zz-copy/state" "data dir follows the file name"
  load_sut raphw/byte-buddy 2>/dev/null; load_sut zz-bare 2>/dev/null
  assert_eq "" "$SUT_REPO_URL" "SUT_REPO_URL not inherited from previous SUT"
  assert_eq "" "$SUT_BRANCH" "SUT_BRANCH not inherited from previous SUT"
  assert_eq "" "$(declare -F sut_extra_cp)" "sut_extra_cp not inherited"
  finish ) || exit 1
