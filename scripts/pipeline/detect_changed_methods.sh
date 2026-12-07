#!/bin/bash
#: Usage: bash scripts/pipeline/detect_changed_methods.sh            (shortcut: detect)
#: Diffs the SUT's HEAD~1..HEAD (or AST_BASE_REV..HEAD) and lists changed methods ->
#: Two chosen commits: compare <new> <old>  (= go <new> + AST_BASE_REV=<old> detect + collect)
#:   runs/<sut>/1-detect/{added,modified,deleted}_methods.txt
#:
#: Run after: source sut.env   (points SUT_GIT_DIR/SUT_SRC_* at the loaded SUT, e.g. raphw/byte-buddy)
#:
#: Commands:
#:   detect                 # diff the currently checked-out SUT commit vs its parent
#:   go <hash> && detect    # check out another SUT commit first, then diff it
#:
#: Env: SUT_GIT_DIR  SUT_SRC_FILTER  SUT_SRC_STRIP  SUT_SRC_ROOT   (set by sut.env)
set -euo pipefail

# -h / --help prints the "#:" block above and exits.
source "$(dirname "$0")/../lib/help.sh"
maybe_show_help "${1:-}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# SUT configuration (SUT_GIT_DIR, SUT_SRC_FILTER, SUT_SRC_STRIP, SUT_SRC_ROOT) from suts/<name>.env.
source "$(dirname "$0")/../lib/sut_config.sh"
load_sut || exit 1
source "$(dirname "$0")/../lib/log.sh"   # screen log (LOG_LEVEL=quiet|normal|debug, NO_COLOR=1)
mkdir -p "${SUT_DETECT_DIR}" "${SUT_LOG_DIR}"

log_head "detect · ${SUT_NAME} · ${AST_BASE_REV:-HEAD~1}..HEAD"
log_info "SUT_GIT_DIR=${SUT_GIT_DIR}"
log_info "source : ${SUT_SRC_STRIP:-${SUT_SRC_ROOT}}"

# Detect changed Java source files between the old commit (AST_BASE_REV, default HEAD~1) and HEAD.
# The same AST_BASE_REV is the old side of the method comparison below (shortcut: compare <new> <old>).
git -C "${SUT_GIT_DIR}" diff "${AST_BASE_REV:-HEAD~1}" HEAD --name-only \
  | grep -E "${SUT_SRC_FILTER}" \
  > "${SUT_DETECT_DIR}/changed_files.txt" || true

if [[ ! -s "${SUT_DETECT_DIR}/changed_files.txt" ]]; then
  log_ok "no Java source changes — nothing to analyse"
  # Ensure empty output files exist so downstream scripts don't fail
  : > "${SUT_DETECT_DIR}/added_methods.txt"
  : > "${SUT_DETECT_DIR}/modified_methods.txt"
  : > "${SUT_DETECT_DIR}/deleted_methods.txt"
  exit 0
fi

log_info "changed: $(grep -c . "${SUT_DETECT_DIR}/changed_files.txt") Java file(s)"
while IFS= read -r f; do if [[ -n "$f" ]]; then log_info "  ${f#"${SUT_SRC_STRIP}"}"; fi; done < "${SUT_DETECT_DIR}/changed_files.txt"

# AST analysis: produces added/modified/deleted_methods.txt in runs/<sut>/1-detect/

# Transform paths: strip SUT source prefix and ".java" extension
# e.g. byte-buddy-dep/src/main/java/net/bytebuddy/ClassFileVersion.java → net/bytebuddy/ClassFileVersion
sed "s|${SUT_SRC_STRIP}||; s|\.java\$||" \
    "${SUT_DETECT_DIR}/changed_files.txt" \
    > "${SUT_DETECT_DIR}/changed_classes.txt"

# ast-generator.jar (source: tools/ast-generator/) writes added/modified/deleted_methods.txt
# entries as "<class path>[$Inner].<name>(<Type1,Type2>)": erased simple types, no spaces,
# "[]" for arrays and varargs, "<init>" for constructors, "$" for nested classes, e.g.
#   net/bytebuddy/ClassFileVersion.getJavaVersion()
#   net/bytebuddy/ClassFileVersion$VersionLocator$Resolved.<init>(ClassFileVersion)
# Comment-only changes are not reported. The entries pass through unmodified.
#
# It runs from the SUT root. AST_PATH_PREFIX picks the module's source root, so a
# multi-module SUT is analysed one module at a time; AST_OUT_DIR writes straight into
# runs/<sut>/1-detect/. The versions compared default to HEAD^ (AST_BASE_REV) and the
# files on disk (AST_HEAD_REV unset); export either one to compare other revisions.
run_ast() {
  cd "${SUT_GIT_DIR}"
  AST_PATH_PREFIX="${SUT_SRC_STRIP}" AST_OUT_DIR="${SUT_DETECT_DIR}" \
    java -jar "${ROOT_DIR}/tools/jars/ast-generator.jar" "${SUT_DETECT_DIR}/changed_classes.txt"
}
run_step "AST analysis" "${SUT_LOG_DIR}/ast-generator.log" run_ast

count() { [[ -f "$1" ]] || { echo 0; return; }; grep -c . "$1" || true; }
log_ok "Done in $(fmt_secs $((SECONDS - LOG_START))) — $(count "${SUT_DETECT_DIR}/added_methods.txt") added · $(count "${SUT_DETECT_DIR}/modified_methods.txt") modified · $(count "${SUT_DETECT_DIR}/deleted_methods.txt") deleted"
echo "           $(dim "lists: $(rel "${SUT_DETECT_DIR}")/{added,modified,deleted}_methods.txt")"
