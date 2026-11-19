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
