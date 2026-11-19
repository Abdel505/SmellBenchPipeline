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

# --- Task 4: benchmark module + helper package come from the SUT config ---
NAME=zz-test-t4
trap 'rm -rf "sut/${NAME}" "suts/${NAME}.env" "data/${NAME}" "benchmarks/${NAME}" "bench-reports/${NAME}" "${TMPF:-}"' EXIT
mkdir -p "sut/${NAME}/other-bench" "benchmarks/${NAME}/org/example"
git -C "sut/${NAME}" init -q
echo 'class X {}' > "benchmarks/${NAME}/org/example/XBenchmark_a.java"
printf '%s\n' "SUT_NAME=${NAME}" "SUT_REPO_URL=https://example.invalid/x" "SUT_BRANCH=main" "SUT_MODULE=core" \
  "SUT_BENCH_MODULE=other-bench" "SUT_BUILD_TOOL=none" "SUT_CLASSES_DIR=core/classes" \
  "SUT_BENCH_HELPER_PKG=org.example.benchmark" > "suts/${NAME}.env"

out="$(SUT=${NAME} bash -c 'source scripts/lib/bench_store.sh && bench_store_pull' 2>&1)"
assert_contains "$out" "Restored 1 file(s) from benchmarks/${NAME}" "pull from fake SUT store"
assert_eq yes "$([[ -f sut/${NAME}/other-bench/src/main/java/org/example/XBenchmark_a.java ]] && echo yes)" "pulled into SUT_BENCH_MODULE"

dir="$(SUT=${NAME} bash -c 'source scripts/lib/bench_naming.sh && bench_dir_for sut/'"${NAME}"'/core/src/main/java/org/example/Foo.java')"
assert_contains "$dir" "sut/${NAME}/other-bench/src/main/java/org/example" "bench_dir_for uses SUT_BENCH_MODULE"

# PrivateAccessFixer writes the helper from the given package, not net.bytebuddy.
TMPF="$(mktemp -d)"; F="${TMPF}/FooBenchmark.java"
printf '%s\n' 'class FooBenchmark {' '    void setup() { Object o = new Bar(); }' '}' > "$F"
echo "[ERROR] ${F}:[2,31] Bar() has private access in org.x.Bar" | java scripts/lib/PrivateAccessFixer.java "$F" org.example.benchmark >/dev/null
assert_contains "$(cat "$F")" "org.example.benchmark.BenchAccess.newInstance(Bar.class)" "fixer uses SUT_BENCH_HELPER_PKG"

finish
