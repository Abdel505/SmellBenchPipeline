#!/bin/bash
# add_sut.sh: clone a repo into sut/<name>, detect its settings, write suts/<name>.env.
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
unset SUT SUT_NAME

TMP="$(mktemp -d)"
NAMES=(zz-acme-single zz-acme-multi zz-acme-gradle zz-acme-jpms zz-acme-space zz-acme-gnest)
cleanup() { rm -rf "$TMP"; for n in "${NAMES[@]}"; do rm -rf "sut/$n" "suts/$n.env" "data/$n" "benchmarks/$n" "bench-reports/$n" "pipeline-output/$n"; done; }
trap cleanup EXIT

# make_repo <name> <branch> <build file> <module dirs...>  ("." = root module)
make_repo() {
  local d="$TMP/$1" br="$2" build="$3"; shift 3
  mkdir -p "$d"; touch "$d/$build"
  for m in "$@"; do mkdir -p "$d/$m/src/main/java/org/acme"; echo 'class App {}' > "$d/$m/src/main/java/org/acme/App.java"; done
  git -C "$d" init -q -b "$br" && git -C "$d" add -A && git -C "$d" -c user.name=t -c user.email=t@t commit -qm init
}
cfg() { ( source "suts/$1.env"; eval "echo \"\${$2}\"" ); }   # read one value from a generated config

make_repo zz-acme-single trunk pom.xml .
out="$(bash scripts/add_sut.sh "$TMP/zz-acme-single" 2>&1)"; rc=$?
assert_eq 0 "$rc" "single-module repo accepted"
assert_eq yes "$([[ -d sut/zz-acme-single/.git ]] && echo yes)" "cloned into sut/<name>"
assert_eq maven "$(cfg zz-acme-single SUT_BUILD_TOOL)" "maven detected"
assert_eq "" "$(cfg zz-acme-single SUT_MODULE)" "root module = empty SUT_MODULE"
assert_eq trunk "$(cfg zz-acme-single SUT_BRANCH)" "default branch detected"
assert_eq target/classes "$(cfg zz-acme-single SUT_CLASSES_DIR)" "maven classes dir"
assert_eq org.acme.benchmark "$(cfg zz-acme-single SUT_BENCH_HELPER_PKG)" "helper package from top package"
assert_eq yes "$([[ -d data/zz-acme-single && -d benchmarks/zz-acme-single && -d pipeline-output/zz-acme-single ]] && echo yes)" "per-SUT folders created"
assert_contains "$out" "SUT=zz-acme-single source sut.env" "prints the next step"

out="$(bash scripts/add_sut.sh "$TMP/zz-acme-single" 2>&1)"; rc=$?
assert_eq 2 "$rc" "existing config refused without --force"

make_repo zz-acme-multi main pom.xml a b
out="$(bash scripts/add_sut.sh "$TMP/zz-acme-multi" 2>&1)"; rc=$?
assert_eq 2 "$rc" "multi-module without --module exits 2"
assert_contains "$out" "multiple modules found" "explains why"
assert_contains "$out" "  a" "lists module a"
assert_contains "$out" "  b" "lists module b"
assert_eq no "$([[ -f suts/zz-acme-multi.env ]] && echo yes || echo no)" "no config written on exit 2"

out="$(bash scripts/add_sut.sh "$TMP/zz-acme-multi" --module a 2>&1)"; rc=$?
assert_eq 0 "$rc" "--module a accepted"
assert_eq a "$(cfg zz-acme-multi SUT_MODULE)" "SUT_MODULE=a"
assert_eq a/target/classes "$(cfg zz-acme-multi SUT_CLASSES_DIR)" "module classes dir"

make_repo zz-acme-gradle main build.gradle .
bash scripts/add_sut.sh "$TMP/zz-acme-gradle" >/dev/null 2>&1
assert_eq gradle "$(cfg zz-acme-gradle SUT_BUILD_TOOL)" "gradle detected"
assert_eq build/classes/java/main "$(cfg zz-acme-gradle SUT_CLASSES_DIR)" "gradle classes dir"

# module-info.java at the source root must not stop the top-package search (e.g. gson).
make_repo zz-acme-jpms main pom.xml .
echo 'module acme {}' > "$TMP/zz-acme-jpms/src/main/java/module-info.java"
git -C "$TMP/zz-acme-jpms" add -A && git -C "$TMP/zz-acme-jpms" -c user.name=t -c user.email=t@t commit -qm jpms
bash scripts/add_sut.sh "$TMP/zz-acme-jpms" >/dev/null 2>&1
assert_eq org.acme.benchmark "$(cfg zz-acme-jpms SUT_BENCH_HELPER_PKG)" "module-info.java ignored for top package"

# Values with spaces / shell characters are written quoted, so the config sources cleanly.
mkdir -p "$TMP/my repo & co"
make_repo "my repo & co/zz-acme-space" main pom.xml .
bash scripts/add_sut.sh "$TMP/my repo & co/zz-acme-space" zz-acme-space >/dev/null 2>&1
assert_eq "$TMP/my repo & co/zz-acme-space" "$(cfg zz-acme-space SUT_REPO_URL)" "URL with spaces and & kept verbatim"

# Nested Gradle module: task path uses ':' between folders (libs/core -> :libs:core).
make_repo zz-acme-gnest main build.gradle libs/core libs/util
bash scripts/add_sut.sh "$TMP/zz-acme-gnest" --module libs/core >/dev/null 2>&1
assert_eq "-q :libs:core:compileJava" "$(cfg zz-acme-gnest SUT_BUILD_CMD)" "nested gradle task path"

# The generated config loads cleanly.
assert_eq zz-acme-gradle "$(bash -c 'source scripts/lib/sut_config.sh && load_sut zz-acme-gradle && echo $SUT_NAME' 2>/dev/null)" "load_sut reads the new config"

finish
