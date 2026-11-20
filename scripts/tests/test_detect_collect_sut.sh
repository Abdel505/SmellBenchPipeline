#!/bin/bash
# detect/collect take the SUT from suts/<name>.env when sut.env wasn't sourced (as in CI).
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
unset SUT SUT_NAME SUT_GIT_DIR SUT_SRC_ROOT SUT_SRC_FILTER SUT_SRC_STRIP

NAME=zz-test-t7
TMP="$(mktemp -d)"
# detect/collect write into pipeline-output/: back the whole folder up (tracked AND untracked
# files) and put it back exactly as it was, so the user's real outputs are never touched.
mkdir -p "$TMP/po-backup" && cp -a pipeline-output/. "$TMP/po-backup/" 2>/dev/null
restore() { rm -rf pipeline-output && mkdir -p pipeline-output && cp -a "$TMP/po-backup/." pipeline-output/; }
trap 'restore; rm -rf "$TMP" "sut/${NAME}" "suts/${NAME}.env" "data/${NAME}" "benchmarks/${NAME}" "bench-reports/${NAME}"' EXIT
mkdir -p "sut/${NAME}/core/src/main/java/org/acme"
printf '%s\n' 'package org.acme;' 'public class App {' '    public int twice(int a) { return a * 2; }' '}' \
  > "sut/${NAME}/core/src/main/java/org/acme/App.java"
printf '%s\n' "SUT_NAME=${NAME}" "SUT_REPO_URL=https://example.invalid/x" "SUT_BRANCH=main" "SUT_MODULE=core" \
  "SUT_BENCH_MODULE=core" "SUT_BUILD_TOOL=none" "SUT_CLASSES_DIR=core/classes" \
  "SUT_BENCH_HELPER_PKG=org.acme.benchmark" > "suts/${NAME}.env"

out="$(SUT=${NAME} bash scripts/detect_changed_methods.sh 2>&1)"
assert_contains "$out" "SUT_GIT_DIR=" "detect prints its SUT"
assert_contains "$out" "/sut/${NAME}" "detect uses the selected SUT"

echo "org/acme/App.twice(int)" > "$TMP/added.txt"; : > "$TMP/modified.txt"; : > "$TMP/deleted.txt"
SUT=${NAME} METHOD_SCOPE=both bash scripts/collect_applicability_targets.sh "$TMP/added.txt" "$TMP/modified.txt" "$TMP/deleted.txt" >/dev/null 2>&1
assert_contains "$(cat pipeline-output/applicability-targets.json 2>/dev/null)" "return a * 2" "collect reads source from the selected SUT"

finish
