#!/bin/bash
# detect/collect take the SUT from suts/<name>.env when sut.env wasn't sourced (as in CI).
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
unset SUT SUT_NAME SUT_GIT_DIR SUT_SRC_ROOT SUT_SRC_FILTER SUT_SRC_STRIP

NAME=zz-test-t7
TMP="$(mktemp -d)"
# detect/collect write only into pipeline-output/<sut>/, so the real SUTs' outputs are never touched.
# Snapshot the other SUTs' folders to prove it.
before="$(find pipeline-output -path "pipeline-output/${NAME}" -prune -o -type f -print 2>/dev/null | sort | xargs -r md5sum 2>/dev/null)"
trap 'rm -rf "$TMP" "pipeline-output/${NAME}" "sut/${NAME}" "suts/${NAME}.env" "data/${NAME}" "benchmarks/${NAME}" "bench-reports/${NAME}"' EXIT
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
assert_contains "$(cat pipeline-output/${NAME}/applicability-targets.json 2>/dev/null)" "return a * 2" "collect writes into pipeline-output/<sut>/"
assert_eq yes "$([[ -f pipeline-output/${NAME}/changed_files.txt ]] && echo yes)" "detect writes into pipeline-output/<sut>/"
after="$(find pipeline-output -path "pipeline-output/${NAME}" -prune -o -type f -print 2>/dev/null | sort | xargs -r md5sum 2>/dev/null)"
assert_eq "$before" "$after" "other SUTs' pipeline-output untouched"

# AST_BASE_REV also picks the old commit of the changed-file list (compare <new> <old>).
# History: c1 = App.java, c2 = + Foo.java, c3 = README only (HEAD).
S="sut/${NAME}"; G=(git -C "$S" -c user.name=t -c user.email=t@t)
git init -q "$S"; "${G[@]}" add -A; "${G[@]}" commit -qm c1; C1="$(git -C "$S" rev-parse HEAD)"
echo 'package org.acme; public class Foo { int one() { return 1; } }' > "$S/core/src/main/java/org/acme/Foo.java"
"${G[@]}" add -A; "${G[@]}" commit -qm c2
echo readme > "$S/README"; "${G[@]}" add -A; "${G[@]}" commit -qm c3

SUT=${NAME} bash scripts/detect_changed_methods.sh >/dev/null 2>&1
assert_eq "" "$(cat pipeline-output/${NAME}/changed_files.txt)" "default HEAD~1..HEAD: README-only commit, no Java files"
SUT=${NAME} AST_BASE_REV="$C1" bash scripts/detect_changed_methods.sh >/dev/null 2>&1
assert_contains "$(cat pipeline-output/${NAME}/changed_files.txt)" "org/acme/Foo.java" "AST_BASE_REV=c1: c1..HEAD lists Foo.java"

finish
