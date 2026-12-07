#!/bin/bash
# Shortcuts use the loaded SUT's branch and source folder, not byte-buddy's.
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
unset SUT SUT_NAME

NAME=zz-test-t5
trap 'rm -rf "suts/${NAME}.env" "sut/${NAME}"' EXIT
printf '%s\n' "SUT_NAME=${NAME}" "SUT_REPO_URL=https://example.invalid/x" "SUT_BRANCH=main" "SUT_MODULE=core" \
  "SUT_BENCH_MODULE=core" "SUT_BUILD_TOOL=maven" "SUT_CLASSES_DIR=core/target/classes" \
  "SUT_BENCH_HELPER_PKG=org.example.benchmark" > "suts/${NAME}.env"

source scripts/lib/sut_config.sh
load_sut "${NAME}" 2>/dev/null
source shortcuts.env
git() { echo "git $*"; }   # stub: record the arguments instead of running git

assert_contains "$(commits 1)" "log --oneline -1 main -- core/src/main/java" "commits uses SUT_BRANCH + SUT_SRC_STRIP"
assert_contains "$(latest)" "checkout main" "latest uses SUT_BRANCH"

out="$(suts)"
assert_contains "$out" "byte-buddy" "suts lists byte-buddy"
assert_contains "$out" "* ${NAME}" "suts marks the active SUT"
assert_eq function "$(type -t addsut)" "addsut shortcut exists"
assert_contains "$(pipehelp)" "addsut <git-url>" "pipehelp lists addsut"

assert_eq "" "$(type -t setfork)" "setfork removed (use addsut <fork-url>)"

# compare <new> <old>: go <new>, then detect old..new, then collect. go itself is unchanged.
assert_contains "$(go def456)" "checkout --detach def456" "go unchanged: only checks out"
unset AST_BASE_REV
# Stub: record which pipeline script runs, with the AST_BASE_REV it sees. FAIL_SCRIPT makes one fail.
_pipe() { echo "run $2 AST_BASE_REV=${AST_BASE_REV:-<unset>}"; [[ "$2" != "${FAIL_SCRIPT:-}" ]]; }
out="$(compare def456 abc123)"
assert_contains "$out" "checkout --detach def456" "compare checks out the new commit"
assert_contains "$out" "run scripts/pipeline/detect_changed_methods.sh AST_BASE_REV=abc123" "compare detects old..new"
assert_contains "$out" "run scripts/pipeline/collect_applicability_targets.sh" "compare then collects"
assert_eq 1 "$(grep -c collect_applicability_targets <<< "$out")" "compare collects only once"
compare def456 abc123 >/dev/null
assert_eq "<unset>" "${AST_BASE_REV:-<unset>}" "AST_BASE_REV not left set in the shell"
out="$(compare def456 2>&1)"; rc=$?
assert_eq 1 "$rc" "compare needs both commits"
assert_contains "$out" "usage: compare <new> <old>" "compare usage"
out="$(git() { return 1; }; compare bad abc123 2>&1)"
assert_eq "" "$(grep -E 'detect|collect' <<< "$out")" "failed checkout: no detect/collect"

# detect alone = detect + collect; a failed detect does not collect.
out="$(detect)"
assert_contains "$out" "run scripts/pipeline/detect_changed_methods.sh AST_BASE_REV=<unset>" "detect runs detect (HEAD~1..HEAD)"
assert_contains "$out" "run scripts/pipeline/collect_applicability_targets.sh" "detect then collects"
out="$(FAIL_SCRIPT=scripts/pipeline/detect_changed_methods.sh detect)"
assert_eq "" "$(grep collect_applicability_targets <<< "$out")" "failed detect: no collect"

# smells = smells + filter; a failed check or a LIST_* mode does not filter.
out="$(smells)"
assert_contains "$out" "run tools/smell-checker/smell_applicability_checker.py" "smells runs the checker"
assert_contains "$out" "run scripts/pipeline/filter_methods.sh" "smells then filters"
out="$(FAIL_SCRIPT=tools/smell-checker/smell_applicability_checker.py smells)"
assert_eq "" "$(grep filter_methods_2 <<< "$out")" "failed smells: no filter"
assert_eq "" "$(LIST_METHODS=1 smells | grep filter_methods_2)" "LIST_METHODS: no filter"
assert_eq "" "$(LIST_TEMPLATES=true smells | grep filter_methods_2)" "LIST_TEMPLATES: no filter"
assert_contains "$(METHOD='x()' smells)" "run scripts/pipeline/filter_methods.sh" "METHOD=… smells still filters"
unset -f _pipe; source shortcuts.env   # restore the real _pipe for the tests below
assert_contains "$(pipehelp)" "compare <new> <old>" "pipehelp lists compare"

# setmodule: a fake SUT with modules core, api, bench; the config keeps comments + custom code.
mkdir -p "sut/${NAME}/core/src/main/java" "sut/${NAME}/api/src/main/java" "sut/${NAME}/bench/src/main/java"
CFG="suts/${NAME}.env"
sed -i 's|^SUT_BUILD_CMD=.*||' "$CFG"   # missing line: setmodule must add it
sed -i "s|^SUT_MODULE=core|SUT_MODULE=core   # production code|" "$CFG"
printf '%s\n' 'sut_extra_cp() { echo keep-me; }' >> "$CFG"
load_sut "${NAME}" 2>/dev/null

out="$(setmodule)"
assert_contains "$out" "* core" "setmodule lists modules, * = current"
assert_contains "$out" "  api" "setmodule lists the other modules"

out="$(setmodule nope 2>&1)"; rc=$?
assert_eq 1 "$rc" "unknown module fails"
assert_contains "$(cat "$CFG")" "SUT_MODULE=core" "unknown module leaves the config unchanged"

setmodule api/ --bench bench >/dev/null 2>&1; rc=$?
assert_eq 0 "$rc" "setmodule api succeeds"
cfg_txt="$(cat "$CFG")"
assert_contains "$cfg_txt" "SUT_MODULE='api'   # production code" "module set, trailing comment kept"
assert_contains "$cfg_txt" "SUT_BUILD_CMD='-q -pl api -am compile'" "maven build command (missing line added)"
assert_contains "$cfg_txt" "SUT_CLASSES_DIR='api/target/classes'" "maven classes dir"
assert_contains "$cfg_txt" "SUT_BENCH_MODULE='bench'" "--bench sets the benchmark module"
assert_contains "$cfg_txt" "sut_extra_cp() { echo keep-me; }" "custom functions kept"
assert_eq "api" "$SUT_MODULE" "config reloaded in this shell"
assert_contains "$SUT_SRC_ROOT" "sut/${NAME}/api/src/main/java" "derived source root follows the module"

sed -i 's|^SUT_BUILD_TOOL=.*|SUT_BUILD_TOOL=gradle|' "$CFG"; load_sut "${NAME}" 2>/dev/null
setmodule core >/dev/null 2>&1
cfg_txt="$(cat "$CFG")"
assert_contains "$cfg_txt" "SUT_BUILD_CMD='-q :core:compileJava'" "gradle build command"
assert_contains "$cfg_txt" "SUT_CLASSES_DIR='core/build/classes/java/main'" "gradle classes dir"
assert_contains "$cfg_txt" "SUT_BENCH_MODULE='bench'" "bench module unchanged without --bench"
assert_contains "$(pipehelp)" "setmodule" "pipehelp lists setmodule"

finish
