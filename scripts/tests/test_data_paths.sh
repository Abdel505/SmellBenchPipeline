#!/bin/bash
# Per-SUT data folders: matrix, baseline, benchmark store and reports live under <dir>/<SUT_NAME>/.
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
unset SUT SUT_NAME

assert_eq yes "$([[ -s data/byte-buddy/coverage-matrix.csv ]] && echo yes)" "matrix moved to data/byte-buddy/"
assert_eq yes "$([[ -s data/byte-buddy/best-result.json ]] && echo yes)" "baseline moved to data/byte-buddy/"
assert_eq no  "$([[ -e data/coverage-matrix.csv ]] && echo yes || echo no)" "no matrix left at the old path"

# lookup finds the benchmark through the per-SUT matrix (still holding absolute C:/ paths, task 6b).
out="$(bash scripts/lookup_benchmark.sh 'net.bytebuddy.dynamic.loading.ClassLoadingStrategy.opened()' 2>&1)"
assert_eq ClassLoadingStrategyBenchmark_opened "$out" "lookup via per-SUT matrix"

# bench_store_pull restores every stored benchmark from benchmarks/byte-buddy/.
want="$(find benchmarks/byte-buddy -name '*.java' 2>/dev/null | wc -l | tr -d ' ')"
assert_eq yes "$([[ "${want:-0}" -gt 0 ]] && echo yes)" "benchmarks/byte-buddy/ has files"
out="$(bash -c 'source scripts/lib/bench_store.sh && bench_store_pull' 2>&1)"
assert_contains "$out" "Restored ${want} file(s) from benchmarks/byte-buddy" "bench_store_pull from per-SUT store"

finish
