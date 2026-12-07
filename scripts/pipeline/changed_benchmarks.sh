#!/bin/bash
#: Usage: bash scripts/pipeline/changed_benchmarks.sh            (CI: job 2 of build.yml)
#: Prints the microbenchmark class of every method changed in this run (added or modified,
#: from detect) that has a row in the coverage matrix, one per line, nothing if none.
#: Methods without a microbenchmark (clean, or generation failed) are left out.
#:
#: Rows are matched on the package path ("net/x/Foo.java") and the method id, not on the
#: absolute path the matrix stores: rows written on another machine (a local Windows run
#: or another CI runner) still match.
#:
#: Run after: source sut.env   (or SUT=<name>)
set -euo pipefail
source "$(dirname "$0")/../lib/help.sh"
maybe_show_help "${1:-}"

source "$(dirname "$0")/../lib/sut_config.sh"
load_sut || exit 2
source "$(dirname "$0")/../lib/bench_naming.sh"   # split_method_entry

MATRIX="${SUT_DATA_DIR}/coverage-matrix.csv"
[[ -s "$MATRIX" ]] || exit 0

# "net/x/Foo|run(int)" keys of the changed methods (the AST entry format, see bench_naming.sh).
declare -A CHANGED=()
for list in "${SUT_DETECT_DIR}/added_methods.txt" "${SUT_DETECT_DIR}/modified_methods.txt"; do
  [[ -f "$list" ]] || continue
  while IFS= read -r entry || [[ -n "$entry" ]]; do
    entry="${entry%$'\r'}"
    [[ -n "$entry" ]] || continue
    CHANGED["$(split_method_entry "$entry")"]=1
  done < "$list"
done
(( ${#CHANGED[@]} )) || exit 0

# Matrix rows: <java_file>|<method id>|<benchmark class>|
declare -A SEEN=()
while IFS='|' read -r java_file method bench _ || [[ -n "${java_file:-}" ]]; do
  bench="${bench//[[:space:]]/}"
  [[ -n "$bench" ]] || continue
  java_file="${java_file//\\//}"
  class_path="${java_file##*/main/java/}"; class_path="${class_path%.java}"
  if [[ -n "${CHANGED["${class_path}|${method}"]+x}" && -z "${SEEN[$bench]+x}" ]]; then
    SEEN["$bench"]=1
    echo "$bench"
  fi
done < "$MATRIX"
