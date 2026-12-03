#!/bin/bash
# changed_benchmarks.sh: only the microbenchmarks of methods changed in this run, matched on
# the package path (the matrix may hold absolute paths from another machine).
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
unset SUT SUT_NAME

N=zz-test-changed
trap 'rm -rf "suts/${N}.env" "data/${N}" "pipeline-output/${N}"' EXIT
printf '%s\n' "SUT_NAME=${N}" "SUT_REPO_URL=https://example.invalid/x" "SUT_BRANCH=main" \
  "SUT_MODULE=core" "SUT_BENCH_MODULE=bench" "SUT_BUILD_TOOL=none" "SUT_CLASSES_DIR=core/classes" > "suts/${N}.env"
mkdir -p "data/${N}" "pipeline-output/${N}"
OUT="pipeline-output/${N}"
run() { SUT=$N bash scripts/changed_benchmarks.sh 2>&1; }

# Matrix rows written on two machines (Windows and a CI runner), CRLF line endings.
printf '%s\r\n' \
  'C:/Users/me/proj/sut/x/core/src/main/java/org/acme/Foo.java|run(int)|FooBenchmark_run_int|' \
  '/home/runner/work/x/sut/x/core/src/main/java/org/acme/Foo.java|Bar.go()|FooBenchmark_Bar_go|' \
  '/home/runner/work/x/sut/x/core/src/main/java/org/acme/Baz.java|stop()|BazBenchmark_stop|' \
  > "data/${N}/coverage-matrix.csv"

: > "$OUT/added_methods.txt"; : > "$OUT/modified_methods.txt"
assert_eq "" "$(run)" "no changed methods → nothing"

printf '%s\n' 'org/acme/Other.x()' > "$OUT/modified_methods.txt"
assert_eq "" "$(run)" "changed method without a microbenchmark → nothing"

printf '%s\r\n' 'org/acme/Foo.run(int)' > "$OUT/modified_methods.txt"
assert_eq "FooBenchmark_run_int" "$(run)" "modified method, matrix row with a Windows path"

printf '%s\n' 'org/acme/Foo$Bar.go()' > "$OUT/added_methods.txt"
assert_eq $'FooBenchmark_run_int\nFooBenchmark_Bar_go' "$(run)" "added nested-class method too (one line each)"

printf '%s\n' 'org/acme/Foo.run(String)' > "$OUT/modified_methods.txt"; : > "$OUT/added_methods.txt"
assert_eq "" "$(run)" "other overload of a benchmarked method → nothing"

rm -f "data/${N}/coverage-matrix.csv"
assert_eq "" "$(run)" "no matrix → nothing"
finish
