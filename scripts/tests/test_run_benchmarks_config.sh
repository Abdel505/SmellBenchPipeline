#!/bin/bash
# run_benchmarks.sh reads build/classpath settings from suts/<name>.env and fails fast on bad paths.
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
unset SUT SUT_NAME

# Temporary fake SUT: no build (SUT_BUILD_TOOL=none), classes dir that doesn't exist.
NAME=zz-test-t3
trap 'rm -rf "sut/${NAME}" "suts/${NAME}.env" "runs/${NAME}"' EXIT
mkdir -p "sut/${NAME}/bench/src/main/java"
cat > "suts/${NAME}.env" <<CFG
SUT_NAME=${NAME}
SUT_REPO_URL=https://example.invalid/${NAME}
SUT_BRANCH=main
SUT_MODULE=
SUT_BENCH_MODULE=bench
SUT_BUILD_TOOL=none
SUT_BUILD_CMD=
SUT_CLASSES_DIR=missing/dir
SUT_BENCH_HELPER_PKG=org.example.benchmark
CFG

out="$(SUT=${NAME} RUN_AMBER=0 bash scripts/pipeline/run_benchmarks.sh SomeBenchmark 2>&1)"; rc=$?
assert_eq 1 "$rc" "exits 1 on missing classes dir"
assert_contains "$out" "SUT_CLASSES_DIR not found:" "names the bad setting"
assert_contains "$out" "suts/${NAME}.env" "points to the config file"
assert_eq "" "$(grep -F 'compile benchmarks' <<< "$out")" "stops before javac"

# --- METHOD='<method id>' picks that method's benchmark class (same METHOD as smells / matrix) ---
rb() { SUT=${NAME} RUN_AMBER=0 bash scripts/pipeline/run_benchmarks.sh "$@" 2>&1; }
mkdir -p "runs/${NAME}/state" "sut/${NAME}/bench/src/main/java/p" "runs/${NAME}/benchmarks/q"
printf '%s\n' "/x/src/main/java/p/Foo.java|run(int)|FooBenchmark_run_int|" > "runs/${NAME}/state/coverage-matrix.csv"
out="$(METHOD='run(int)' rb)"
assert_contains "$out" "benchmarks: FooBenchmark_run_int (from METHOD='run(int)')" "METHOD: class from the matrix row"
echo "class BarBenchmark_get {}" > "sut/${NAME}/bench/src/main/java/p/BarBenchmark_get.java"
out="$(METHOD='get()' rb)"
assert_contains "$out" "benchmarks: BarBenchmark_get (from METHOD='get()')" "METHOD: class from the generated file (no matrix row)"
echo "class BazBenchmark_get {}" > "runs/${NAME}/benchmarks/q/BazBenchmark_get.java"
out="$(METHOD='get()' rb)"; rc=$?
assert_eq 1 "$rc" "METHOD matching two classes stops"
assert_contains "$out" "runbench BazBenchmark_get" "lists the matches to run by name"
out="$(METHOD='nope()' rb)"; rc=$?
assert_eq 1 "$rc" "METHOD without a benchmark stops"
assert_contains "$out" "METHOD='nope()' matrix" "says to generate it with matrix"
out="$(METHOD='FooBenchmark_run_int' rb)"
assert_contains "$out" "benchmarks: FooBenchmark_run_int (from METHOD" "METHOD may be the bench class itself"
out="$(METHOD='run(int)' rb SomeBenchmark)"; rc=$?
assert_eq 1 "$rc" "METHOD plus a regex argument stops"
assert_contains "$out" "not both" "explains the conflict"

# --- a benchmark left by a failed genbench stops runbench before the build ---
GL="runs/${NAME}/3-generate/generation-logs/ZBenchmark_z"
mkdir -p "$GL" "sut/${NAME}/bench/src/main/java/p"
echo 'class ZBenchmark_z { broken' > "$GL/original.java"
cp "$GL/original.java" "sut/${NAME}/bench/src/main/java/p/ZBenchmark_z.java"
printf '[{"bench_class": "ZBenchmark_z", "method_id": "z()", "status": "ERROR", "logs": "%s"}]' "$GL" \
  > "runs/${NAME}/3-generate/riepilogo.json"
out="$(rb SomeBenchmark)"; rc=$?
assert_eq 1 "$rc" "failed genbench output → exit 1"
assert_contains "$out" "left by a failed genbench" "names the problem"
assert_contains "$out" "rm \"sut/${NAME}/bench/src/main/java/p/ZBenchmark_z.java\"" "prints the file to remove"
assert_contains "$out" "METHOD='z()' genbench" "says how to regenerate"
echo 'class ZBenchmark_z {}' > "sut/${NAME}/bench/src/main/java/p/ZBenchmark_z.java"   # an older good copy
out="$(rb SomeBenchmark)"
assert_eq "" "$(grep -F 'failed genbench' <<< "$out")" "a file that differs from the failed output is kept"
rm -rf "runs/${NAME}/3-generate" "sut/${NAME}/bench/src/main/java/p"

finish
