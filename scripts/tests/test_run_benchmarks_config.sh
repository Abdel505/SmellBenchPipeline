#!/bin/bash
# run-benchmarks.sh reads build/classpath settings from suts/<name>.env and fails fast on bad paths.
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
unset SUT SUT_NAME

# Temporary fake SUT: no build (SUT_BUILD_TOOL=none), classes dir that doesn't exist.
NAME=zz-test-t3
trap 'rm -rf "sut/${NAME}" "suts/${NAME}.env" "data/${NAME}" "benchmarks/${NAME}" "bench-reports/${NAME}"' EXIT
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

out="$(SUT=${NAME} RUN_AMBER=0 bash scripts/run-benchmarks.sh SomeBenchmark 2>&1)"; rc=$?
assert_eq 1 "$rc" "exits 1 on missing classes dir"
assert_contains "$out" "SUT_CLASSES_DIR not found:" "names the bad setting"
assert_contains "$out" "suts/${NAME}.env" "points to the config file"
assert_eq "" "$(grep -F 'Compiling benchmarks' <<< "$out")" "stops before javac"

finish
