#!/bin/bash
#: Usage: bash scripts/detect_changed_methods.sh            (shortcut: detect)
#: Diffs the SUT's HEAD~1..HEAD and lists changed methods ->
#:   pipeline-output/<sut>/{added,modified,deleted}_methods.txt
#:
#: Run after: source sut.env   (points SUT_GIT_DIR/SUT_SRC_* at byte-buddy)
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

# Detect changed Java source files in latest commit
git -C "${SUT_GIT_DIR}" diff HEAD~1 HEAD --name-only \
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

# AST jar resolves .java files relative to its working directory — run from SUT_SRC_ROOT
#
# ast-generator.jar writes added/modified/deleted_methods.txt entries as
# "className.methodName(paramType1,paramType2)" (erased types, comma-separated,
# no spaces; e.g. "className.getJavaVersion()" for zero-arg methods) — this
# script passes that output straight through unmodified, so overloaded
# methods (same name, different params) stay distinct all the way downstream.
pushd "${SUT_SRC_ROOT}" > /dev/null
java -jar "${ROOT_DIR}/libs/ast-generator.jar" \
     "${SUT_OUTPUT_DIR}/changed_classes.txt"
popd > /dev/null

# Move output files from SUT_SRC_ROOT into pipeline-output/<sut>/
mv -f "${SUT_SRC_ROOT}/added_methods.txt"    "${SUT_OUTPUT_DIR}/added_methods.txt"
mv -f "${SUT_SRC_ROOT}/modified_methods.txt" "${SUT_OUTPUT_DIR}/modified_methods.txt"
mv -f "${SUT_SRC_ROOT}/deleted_methods.txt"  "${SUT_OUTPUT_DIR}/deleted_methods.txt"

echo "[detect_changed_methods] Done."
[[ -f "${SUT_OUTPUT_DIR}/added_methods.txt" ]]    && echo "  added:    $(wc -l < "${SUT_OUTPUT_DIR}/added_methods.txt") methods"
[[ -f "${SUT_OUTPUT_DIR}/modified_methods.txt" ]] && echo "  modified: $(wc -l < "${SUT_OUTPUT_DIR}/modified_methods.txt") methods"
[[ -f "${SUT_OUTPUT_DIR}/deleted_methods.txt" ]]  && echo "  deleted:  $(wc -l < "${SUT_OUTPUT_DIR}/deleted_methods.txt") methods"
