#!/bin/bash
#: Usage: bash scripts/lookup_benchmark.sh <fqn> | <java_file> <method_id>   (shortcut: lookup)
#: Prints the benchmark class(es) tracked in data/coverage-matrix.csv for a method.
#: Exit 0 = found, 1 = not found.
#:
#: Commands:
#:   lookup 'net.bytebuddy.dynamic.loading.ClassLoadingStrategy.opened()'
#:   lookup <ClassLoadingStrategy.java> 'load(ClassLoader,Map)'
set -euo pipefail

# -h / --help prints the "#:" block above and exits.
source "$(dirname "$0")/lib/help.sh"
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
source "$(dirname "$0")/lib/sut_config.sh"
load_sut || exit 2
MATRIX="${SUT_DATA_DIR}/coverage-matrix.csv"

# The FQN branch below must build the same java_file path that
# update_coverage_matrix.sh stored in the matrix (SUT_SRC_ROOT/…), or lookups never match.

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >&2; }

if [[ $# -eq 0 ]]; then
    echo "Usage: $0 <fqn>  OR  $0 <java_file> <method>" >&2
    exit 2
fi

# ---------------------------------------------------------------------------
# Resolve java_file and method from args
# ---------------------------------------------------------------------------

if [[ $# -ge 2 ]]; then
    # Direct: java_file + method
    JAVA_FILE="$1"
    METHOD="$2"
else
    # FQN: com.pipeline.demo.Calculator.add(int,String), also with a nested class
    # (com.pipeline.demo.Calculator$Op.apply(int)) or a constructor (...Calculator.<init>(int)).
    # split_method_entry (lib/bench_naming.sh) finds the source file and the method id the
    # matrix uses; erased parameter types never contain a ".", so the split is unambiguous.
    source "$(dirname "$0")/lib/bench_naming.sh"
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

# Fixed-string match — parens/commas in the qualified identifier are literal
# here (grep -F), not regex metacharacters, so no escaping is needed.
RESULTS="$(grep -F "${JAVA_FILE}|${METHOD}|" "$MATRIX" | cut -d'|' -f3 | tr -d ' ' || true)"

if [[ -z "$RESULTS" ]]; then
    log "Not found in matrix: ${JAVA_FILE} :: ${METHOD}"
    exit 1
fi

echo "$RESULTS"
