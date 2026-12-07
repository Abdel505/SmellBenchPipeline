#!/bin/bash
# Per-SUT data folders: matrix, baseline, benchmark store and reports live under <dir>/<SUT_NAME>/.
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
unset SUT SUT_NAME

assert_eq yes "$([[ -s runs/raphw/byte-buddy/state/coverage-matrix.csv ]] && echo yes)" "matrix in runs/raphw/byte-buddy/state/"
assert_eq yes "$([[ -s runs/raphw/byte-buddy/state/best-result.json ]] && echo yes)" "baseline in runs/raphw/byte-buddy/state/"
assert_eq no  "$([[ -e data/raphw/byte-buddy/coverage-matrix.csv ]] && echo yes || echo no)" "no matrix left at the old path"

# lookup finds the benchmark through the per-SUT matrix (still holding absolute C:/ paths, task 6b).
out="$(bash scripts/pipeline/lookup_benchmark.sh 'net.bytebuddy.dynamic.loading.ClassLoadingStrategy.opened()' 2>&1)"
assert_eq ClassLoadingStrategyBenchmark_opened "$out" "lookup via per-SUT matrix"

# bench_store_pull restores every stored benchmark from runs/raphw/byte-buddy/benchmarks/.
want="$(find runs/raphw/byte-buddy/benchmarks -name '*.java' 2>/dev/null | wc -l | tr -d ' ')"
assert_eq yes "$([[ "${want:-0}" -gt 0 ]] && echo yes)" "runs/raphw/byte-buddy/benchmarks/ has files"
out="$(bash -c 'source scripts/lib/bench_store.sh && bench_store_pull' 2>&1)"
assert_contains "$out" "Restored ${want} file(s) from runs/raphw/byte-buddy/benchmarks" "bench_store_pull from per-SUT store"

# --- Task 4: benchmark module + helper package come from the SUT config ---
NAME=zz-test-t4
trap 'rm -rf "sut/${NAME}" "suts/${NAME}.env" "runs/${NAME}" "${TMPF:-}"' EXIT
mkdir -p "sut/${NAME}/other-bench" "runs/${NAME}/benchmarks/org/example"
git -C "sut/${NAME}" init -q
echo 'class X {}' > "runs/${NAME}/benchmarks/org/example/XBenchmark_a.java"
printf '%s\n' "SUT_NAME=${NAME}" "SUT_REPO_URL=https://example.invalid/x" "SUT_BRANCH=main" "SUT_MODULE=core" \
  "SUT_BENCH_MODULE=other-bench" "SUT_BUILD_TOOL=none" "SUT_CLASSES_DIR=core/classes" \
  "SUT_BENCH_HELPER_PKG=org.example.benchmark" > "suts/${NAME}.env"

out="$(SUT=${NAME} bash -c 'source scripts/lib/bench_store.sh && bench_store_pull' 2>&1)"
assert_contains "$out" "Restored 1 file(s) from runs/${NAME}/benchmarks" "pull from fake SUT store"
assert_eq yes "$([[ -f sut/${NAME}/other-bench/src/main/java/org/example/XBenchmark_a.java ]] && echo yes)" "pulled into SUT_BENCH_MODULE"

dir="$(SUT=${NAME} bash -c 'source scripts/lib/bench_naming.sh && bench_dir_for sut/'"${NAME}"'/core/src/main/java/org/example/Foo.java')"
assert_contains "$dir" "sut/${NAME}/other-bench/src/main/java/org/example" "bench_dir_for uses SUT_BENCH_MODULE"

# --- lookup --changed: benchmarks of the methods changed in the last detect (CI job 2) ---
mkdir -p "runs/${NAME}/state" "runs/${NAME}/1-detect" "runs/${NAME}/2-smells"
trap 'rm -rf "sut/${NAME}" "suts/${NAME}.env" "runs/${NAME}" "${TMPF:-}"' EXIT
# Rows written on Windows and in CI (different absolute paths); one unchanged method.
printf '%s\n' \
  "C:/Users/x/sut/${NAME}/core/src/main/java/org/example/Foo.java|run(int)|FooBenchmark_run_int|" \
  "/home/runner/work/sut/${NAME}/core/src/main/java/org/example/Foo.java|Inner.go()|FooBenchmark_Inner_go|" \
  "/home/runner/work/sut/${NAME}/core/src/main/java/org/example/Bar.java|stay()|BarBenchmark_stay|" \
  > "runs/${NAME}/state/coverage-matrix.csv"
printf '%s\n' 'org/example/Foo.run(int)' > "runs/${NAME}/1-detect/modified_methods.txt"
printf '%s\n' 'org/example/Foo$Inner.go()' > "runs/${NAME}/1-detect/added_methods.txt"
out="$(SUT=${NAME} bash scripts/pipeline/lookup_benchmark.sh --changed 2>&1)"; rc=$?
assert_eq 0 "$rc" "--changed finds benchmarks"
assert_eq $'FooBenchmark_run_int\nFooBenchmark_Inner_go' "$out" "--changed: changed methods only, Windows and CI paths alike"
: > "runs/${NAME}/1-detect/modified_methods.txt"; : > "runs/${NAME}/1-detect/added_methods.txt"
out="$(SUT=${NAME} bash scripts/pipeline/lookup_benchmark.sh --changed 2>&1)"; rc=$?
assert_eq 1 "$rc" "--changed with no changed method → exit 1"
assert_eq "" "$out" "--changed with no changed method → no output"

# --- Matrix rows match across machines: a row written on Windows, the method seen in CI ---
CI_FOO="/home/runner/work/sut/${NAME}/core/src/main/java/org/example/Foo.java"
out="$(SUT=${NAME} bash scripts/pipeline/lookup_benchmark.sh "$CI_FOO" 'run(int)' 2>&1)"
assert_eq "FooBenchmark_run_int" "$out" "lookup: CI path finds the row written on Windows"

# matrix: the method already has a microbenchmark (Windows row) → MODIFIED, kept, nothing generated.
printf '%s\n' "${CI_FOO} | run(int) | modified" > "runs/${NAME}/2-smells/smelly_methods.txt"
: > "runs/${NAME}/1-detect/deleted_methods.txt"
before="$(cat "runs/${NAME}/state/coverage-matrix.csv")"
out="$(SUT=${NAME} NO_COLOR=1 bash scripts/pipeline/update_coverage_matrix.sh 2>&1)"; rc=$?
assert_eq 0 "$rc" "matrix: existing microbenchmark → no failure (nothing generated)"
assert_contains "$out" "MODIFIED  Foo :: run(int)" "matrix: Windows row recognised in CI (MODIFIED, not ADDED)"
assert_contains "$out" "kept: already has FooBenchmark_run_int" "matrix: the microbenchmark is kept"
assert_eq "$before" "$(cat "runs/${NAME}/state/coverage-matrix.csv")" "matrix: no duplicate row added"

# matrix: a deleted method removes its row, whatever machine wrote it.
: > "runs/${NAME}/2-smells/smelly_methods.txt"
printf '%s\n' 'org/example/Foo.run(int)' > "runs/${NAME}/1-detect/deleted_methods.txt"
SUT=${NAME} NO_COLOR=1 bash scripts/pipeline/update_coverage_matrix.sh >/dev/null 2>&1
assert_eq "" "$(grep -F 'run(int)' "runs/${NAME}/state/coverage-matrix.csv")" "matrix: deleted method's Windows row removed"
assert_eq 2 "$(grep -c . "runs/${NAME}/state/coverage-matrix.csv")" "matrix: the other rows are kept"

finish
