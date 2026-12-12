#!/bin/bash
# generate_benchmark.sh with METHOD='<method id>' and no arguments takes the file from
# 1-detect/applicability-targets.json. Every case stops before the LLM call (no API key set).
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
unset SUT SUT_NAME

NAME=zz-test-genm
trap 'rm -rf "sut/${NAME}" "suts/${NAME}.env" "runs/${NAME}"' EXIT
mkdir -p "sut/${NAME}/src/main/java/p" "runs/${NAME}/1-detect"
cat > "suts/${NAME}.env" <<CFG
SUT_NAME=${NAME}
SUT_REPO_URL=https://example.invalid/${NAME}
SUT_BRANCH=main
SUT_MODULE=
SUT_BENCH_MODULE=
SUT_BUILD_TOOL=none
SUT_BUILD_CMD=
SUT_CLASSES_DIR=target/classes
CFG
A="$PWD/sut/${NAME}/src/main/java/p/A.java"; B="$PWD/sut/${NAME}/src/main/java/p/B.java"
echo 'package p; class A {}' > "$A"; echo 'package p; class B {}' > "$B"

# genbench without .env secrets and without an API key: it stops at the key check.
gb() { (cd "$PWD" && SUT=${NAME} BENCH_API_KEY= LLM_API_KEY= BENCH_STORE_PULLED=1 NO_COLOR=1 \
          bash scripts/pipeline/generate_benchmark.sh "$@" 2>&1); }
noenv() { [[ -f .env ]] && mv .env .env.test-bak; "$@"; local rc=$?; [[ -f .env.test-bak ]] && mv .env.test-bak .env; return $rc; }

out="$(METHOD='f()' noenv gb)"
assert_contains "$out" "run detect first" "no applicability-targets.json → run detect first"

python - "$A" "$B" "runs/${NAME}/1-detect/applicability-targets.json" <<'EOF'
import json, sys
a, b, dst = sys.argv[1:4]
json.dump({a: {"methods": ["f()", "g(int)", "g(String)"]}, b: {"methods": ["f()", "h()"]}}, open(dst, "w"))
EOF

out="$(METHOD='h()' noenv gb)"
assert_contains "$out" "→ B.java :: h()" "exact id → its file"
assert_contains "$out" "BENCH_API_KEY or LLM_API_KEY is required" "goes on to generation"

out="$(METHOD='h' noenv gb)"
assert_contains "$out" "→ B.java :: h()" "bare name → the one method with that name"

out="$(METHOD='g' noenv gb)"
assert_contains "$out" "matches 2 methods" "bare name of an overload → ambiguous"
assert_contains "$out" "'g(String)'" "lists the exact ids"

out="$(METHOD='f()' noenv gb)"
assert_contains "$out" "matches 2 methods" "same id in two files → ambiguous"
assert_contains "$out" "B.java" "lists the files"

out="$(METHOD='nope()' noenv gb)"
assert_contains "$out" "is not a changed method of this commit" "unknown id → error"

out="$(METHOD='nope()' noenv gb "$A" 'f()')"
assert_contains "$out" "BENCH_API_KEY or LLM_API_KEY is required" "explicit arguments win over METHOD (matrix)"
assert_eq "" "$(grep -F 'not a changed method' <<< "$out")" "METHOD ignored when arguments are given"

finish
