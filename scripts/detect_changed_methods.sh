#!/bin/bash
#: Usage: bash scripts/detect_changed_methods.sh            (shortcut: detect)
#: Diffs the SUT's HEAD~1..HEAD (or AST_BASE_REV..HEAD) and lists changed methods ->
#: Two chosen commits: compare <new> <old>  (= go <new> + AST_BASE_REV=<old> detect + collect)
#:   pipeline-output/<sut>/{added,modified,deleted}_methods.txt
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
source "$(dirname "$0")/lib/help.sh"
maybe_show_help "${1:-}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# SUT configuration (SUT_GIT_DIR, SUT_SRC_FILTER, SUT_SRC_STRIP, SUT_SRC_ROOT) from suts/<name>.env.
source "$(dirname "$0")/lib/sut_config.sh"
load_sut || exit 1
mkdir -p "${SUT_OUTPUT_DIR}"

echo "[detect_changed_methods] Detecting changed Java source files..."
echo "[detect_changed_methods] SUT_GIT_DIR=${SUT_GIT_DIR}"
echo "[detect_changed_methods] SUT_SRC_ROOT=${SUT_SRC_ROOT}"

# Detect changed Java source files between the old commit (AST_BASE_REV, default HEAD~1) and HEAD.
# The same AST_BASE_REV is the old side of the method comparison below (shortcut: compare <new> <old>).
git -C "${SUT_GIT_DIR}" diff "${AST_BASE_REV:-HEAD~1}" HEAD --name-only \
  | grep -E "${SUT_SRC_FILTER}" \
  > "${SUT_OUTPUT_DIR}/changed_files.txt" || true

if [[ ! -s "${SUT_OUTPUT_DIR}/changed_files.txt" ]]; then
  echo "[detect_changed_methods] No Java source changes detected."
  # Ensure empty output files exist so downstream scripts don't fail
  : > "${SUT_OUTPUT_DIR}/added_methods.txt"
  : > "${SUT_OUTPUT_DIR}/modified_methods.txt"
  : > "${SUT_OUTPUT_DIR}/deleted_methods.txt"
  exit 0
fi

echo "[detect_changed_methods] Changed files:"
cat "${SUT_OUTPUT_DIR}/changed_files.txt"

# AST analysis: produces added/modified/deleted_methods.txt in pipeline-output/<sut>/
echo "[detect_changed_methods] Running AST analysis..."

# Transform paths: strip SUT source prefix and ".java" extension
# e.g. byte-buddy-dep/src/main/java/net/bytebuddy/ClassFileVersion.java → net/bytebuddy/ClassFileVersion
sed "s|${SUT_SRC_STRIP}||; s|\.java\$||" \
    "${SUT_OUTPUT_DIR}/changed_files.txt" \
    > "${SUT_OUTPUT_DIR}/changed_classes.txt"

# ast-generator.jar (source: tools/ast-generator/) writes added/modified/deleted_methods.txt
# entries as "<class path>[$Inner].<name>(<Type1,Type2>)": erased simple types, no spaces,
# "[]" for arrays and varargs, "<init>" for constructors, "$" for nested classes, e.g.
#   net/bytebuddy/ClassFileVersion.getJavaVersion()
#   net/bytebuddy/ClassFileVersion$VersionLocator$Resolved.<init>(ClassFileVersion)
# Comment-only changes are not reported. The entries pass through unmodified.
#
# It runs from the SUT root. AST_PATH_PREFIX picks the module's source root, so a
# multi-module SUT is analysed one module at a time; AST_OUT_DIR writes straight into
# pipeline-output/<sut>/. The versions compared default to HEAD^ (AST_BASE_REV) and the
# files on disk (AST_HEAD_REV unset); export either one to compare other revisions.
(
  cd "${SUT_GIT_DIR}"
  AST_PATH_PREFIX="${SUT_SRC_STRIP}" AST_OUT_DIR="${SUT_OUTPUT_DIR}" \
    java -jar "${ROOT_DIR}/libs/ast-generator.jar" "${SUT_OUTPUT_DIR}/changed_classes.txt"
)

echo "[detect_changed_methods] Done."
[[ -f "${SUT_OUTPUT_DIR}/added_methods.txt" ]]    && echo "  added:    $(wc -l < "${SUT_OUTPUT_DIR}/added_methods.txt") methods"
[[ -f "${SUT_OUTPUT_DIR}/modified_methods.txt" ]] && echo "  modified: $(wc -l < "${SUT_OUTPUT_DIR}/modified_methods.txt") methods"
[[ -f "${SUT_OUTPUT_DIR}/deleted_methods.txt" ]]  && echo "  deleted:  $(wc -l < "${SUT_OUTPUT_DIR}/deleted_methods.txt") methods"
