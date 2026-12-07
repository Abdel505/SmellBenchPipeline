#!/bin/bash
#: Usage: bash scripts/pipeline/lookup_benchmark.sh <fqn> | <java_file> <method_id> | --changed   (shortcut: lookup)
#: Prints the benchmark class(es) tracked in runs/<sut>/state/coverage-matrix.csv for a method.
#: Exit 0 = found, 1 = not found.
#:
#: Commands:
#:   lookup 'net.bytebuddy.dynamic.loading.ClassLoadingStrategy.opened()'
#:   lookup <ClassLoadingStrategy.java> 'load(ClassLoader,Map)'
#:   lookup --changed     # benchmarks of the methods changed in the last detect
#:                        # (runs/<sut>/1-detect/{added,modified}_methods.txt), one per line
set -euo pipefail

# -h / --help prints the "#:" block above and exits.
source "$(dirname "$0")/../lib/help.sh"
maybe_show_help "${1:-}"

# lookup_benchmark.sh
# Query the coverage matrix for a given production method.
#
# <method> may be a bare name ("add") or the parameter-qualified identifier
# produced by the AST pipeline — "methodName(paramType1,paramType2)" using
# erased types, comma-separated, no spaces (e.g. "add(int,String)",
# "getJavaVersion()" for zero-arg methods). Quote it to protect the parens
# from the shell. This disambiguates overloaded methods, which would
# otherwise collide on a single coverage-matrix entry.
#
# Usage:
#   lookup_benchmark.sh <fqn>
#   lookup_benchmark.sh <java_file> <method>
#
# Examples:
#   lookup_benchmark.sh 'com.pipeline.demo.Calculator.add(int,String)'
#   lookup_benchmark.sh app/src/main/java/com/pipeline/demo/Calculator.java 'add(int,String)'
#
# Output:
#   One benchmark class name per line, or nothing if not found.
# Exit code:
#   0 — found (≥1 result)
#   1 — not found

# SUT paths (SUT_DATA_DIR, SUT_SRC_ROOT) come from suts/<name>.env.
source "$(dirname "$0")/../lib/sut_config.sh"
load_sut || exit 2
MATRIX="${SUT_DATA_DIR}/coverage-matrix.csv"

# The FQN branch below must build the same java_file path that
# update_coverage_matrix.sh stored in the matrix (SUT_SRC_ROOT/…), or lookups never match.

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >&2; }

if [[ $# -eq 0 ]]; then
    echo "Usage: $0 <fqn>  OR  $0 <java_file> <method>  OR  $0 --changed" >&2
    exit 2
fi

# ---------------------------------------------------------------------------
# --changed: the benchmarks of every method changed in the last detect run
# ---------------------------------------------------------------------------
# Used by CI to benchmark only what the analysed commit touched. Matrix rows hold the
# source file as an absolute path (a Windows one when written locally, a Linux one in
# CI), so rows are matched on the package path below .../main/java/ plus the method id.
if [[ "$1" == "--changed" ]]; then
    source "$(dirname "$0")/../lib/bench_naming.sh"
    [[ -f "$MATRIX" ]] || exit 1
    declare -A CHANGED=()
    for list in "${SUT_DETECT_DIR}/added_methods.txt" "${SUT_DETECT_DIR}/modified_methods.txt"; do
        [[ -f "$list" ]] || continue
        while IFS= read -r entry || [[ -n "$entry" ]]; do
            entry="${entry%$'\r'}"
            [[ -n "$entry" ]] && CHANGED["$(split_method_entry "$entry")"]=1
        done < "$list"
    done
    declare -A SEEN=()
    found=1
    while IFS='|' read -r java_file method bench _ || [[ -n "$java_file" ]]; do
        bench="${bench//[[:space:]]/}"
        [[ -z "$bench" || "$java_file" != */main/java/* ]] && continue
        key="$(matrix_path_key "$java_file")"; key="${key%.java}|${method}"
        if [[ -n "${CHANGED[$key]+x}" && -z "${SEEN[$bench]+x}" ]]; then
            SEEN["$bench"]=1; echo "$bench"; found=0
        fi
    done < "$MATRIX"
    exit "$found"
fi

# ---------------------------------------------------------------------------
# Resolve java_file and method from args
# ---------------------------------------------------------------------------

if [[ $# -ge 2 ]]; then
    # Direct: java_file + method
    JAVA_FILE="$1"
    METHOD="$2"
    source "$(dirname "$0")/../lib/bench_naming.sh"   # matrix_rows
else
    # FQN: com.pipeline.demo.Calculator.add(int,String), also with a nested class
    # (com.pipeline.demo.Calculator$Op.apply(int)) or a constructor (...Calculator.<init>(int)).
    # split_method_entry (lib/bench_naming.sh) finds the source file and the method id the
    # matrix uses; erased parameter types never contain a ".", so the split is unambiguous.
    source "$(dirname "$0")/../lib/bench_naming.sh"
    PARSED="$(split_method_entry "$1")"
    METHOD="${PARSED#*|}"
    JAVA_FILE="${SUT_SRC_ROOT}/${PARSED%%|*}.java"
fi

# ---------------------------------------------------------------------------
# Query matrix
# ---------------------------------------------------------------------------

if [[ ! -f "$MATRIX" ]]; then
    log "Matrix not found: ${MATRIX}"
    exit 1
fi

# matrix_rows (lib/bench_naming.sh): package path + method id, so a row written on
# another machine (local Windows run vs CI) matches too.
RESULTS="$(matrix_rows "$MATRIX" "$JAVA_FILE" "$METHOD" | cut -d'|' -f3 | tr -d ' \r' || true)"

if [[ -z "$RESULTS" ]]; then
    log "Not found in matrix: ${JAVA_FILE} :: ${METHOD}"
    exit 1
fi

echo "$RESULTS"
