#!/bin/bash
#: Usage: bash scripts/pipeline/update_coverage_matrix.sh [smelly.txt] [deleted.txt]   (shortcut: matrix)
#: Generates benchmarks for smelly methods (via generate_benchmark.sh), removes them for
#: deleted methods, and updates runs/<sut>/state/coverage-matrix.csv.
#:
#: Run after: source sut.env   (SUT_SRC_ROOT; default app/src/main/java no longer exists)
#:
#: Commands:
#:   matrix                                   # all smelly + deleted methods
#:   METHOD='load(ClassLoader,Map)' matrix    # only that method (deleted ones skipped)
#:   matrix my_smelly.txt my_deleted.txt      # custom input files
#:
#: Defaults: runs/<sut>/2-smells/smelly_methods.txt, runs/<sut>/1-detect/deleted_methods.txt
set -euo pipefail

# -h / --help prints the "#:" block above and exits.
source "$(dirname "$0")/../lib/help.sh"
maybe_show_help "${1:-}"

# update_coverage_matrix.sh
# Processes smelly (added/modified) and deleted methods against the coverage matrix.
#
# Usage:
#   update_coverage_matrix.sh [smelly_file] [deleted_file]
#
#   smelly_file  : lines in "java_file | method" format  (default: runs/<sut>/2-smells/smelly_methods.txt)
#   deleted_file : lines in FQN format                   (default: runs/<sut>/1-detect/deleted_methods.txt)
#
# METHOD: optional exact method signature from smelly_file, e.g. "load(ClassLoader,Map)".
#         Only that method is processed, and deleted methods are skipped.
#
# MODIFIED uses atomic backup-then-swap to preserve old state on generation failure.
# Each method gets its own benchmark file: ${CLASS_NAME}Benchmark_${method}.java

METHOD="$(echo "${METHOD:-}" | xargs)"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# SUT paths (SUT_SRC_ROOT, SUT_DATA_DIR) come from suts/<name>.env.
source "${SCRIPT_DIR}/../lib/sut_config.sh"
load_sut || exit 1
source "${SCRIPT_DIR}/../lib/log.sh"   # screen log (LOG_LEVEL=quiet|normal|debug, NO_COLOR=1)
SMELLY_FILE="${1:-${SUT_SMELLS_DIR}/smelly_methods.txt}"
DELETED_FILE="${2:-${SUT_DETECT_DIR}/deleted_methods.txt}"
MATRIX="${SUT_DATA_DIR}/coverage-matrix.csv"
mkdir -p "${SUT_DATA_DIR}"
source "${SCRIPT_DIR}/../lib/bench_naming.sh"

# Restore stored benchmarks first (fresh SUT clone has none); generate_benchmark.sh skips its own pull.
source "${SCRIPT_DIR}/../lib/bench_store.sh"
bench_store_pull
export BENCH_STORE_PULLED=1

# Counters for the final summary.
N_ADDED=0 N_KEPT=0 N_DELETED=0 N_DONE=0
FAILED_METHODS=()

# ---------------------------------------------------------------------------
# Parsing helpers
# ---------------------------------------------------------------------------

# Parse "java_file | method | type" entry → echo "java_file|method|type" (no spaces)
# type field is optional for backward compatibility; defaults to empty string
parse_filter_entry() {
    local entry="$1"
    local java_file method type
    java_file="$(echo "$entry" | cut -d'|' -f1 | xargs)"
    method="$(echo "$entry"   | cut -d'|' -f2 | xargs)"
    type="$(echo "$entry"     | cut -d'|' -f3 | xargs)"
    echo "${java_file}|${method}|${type}"
}

# Parse an AST entry → echo "java_file|method_id" (split_method_entry in lib/bench_naming.sh):
#   com/pipeline/demo/Calculator.add(int)       → .../Calculator.java|add(int)
#   com/pipeline/demo/Calculator$Op.<init>(int) → .../Calculator.java|Op.<init>(int)
parse_fqn_entry() {
    local parsed
    parsed="$(split_method_entry "$1")"
    echo "${SUT_SRC_ROOT}/${parsed%%|*}.java|${parsed#*|}"
}

# Benchmark class name derived from production class name and method name.
# $2 is sanitized via sanitize_method_id() (scripts/lib/bench_naming.sh) —
# the same function generate_benchmark.sh uses for BENCH_CLASS — so overload
# identifiers like "compute(int,int)" produce the same
# "...Benchmark_compute_int_int" name here as the file actually written,
# instead of an unsanitized "...Benchmark_compute(int,int)" that never
# matches (Update-3 item 8).
bench_class_for() {
    local java_file="$1"
    local method="$2"
    local class_name method_safe
    class_name="$(basename "$java_file" .java)"
    method_safe="$(sanitize_method_id "$method")"
    echo "${class_name}Benchmark_${method_safe}"
}

# Physical path of the benchmark file for a given production file and method.
# Benchmarks live in the benchmark module but in the production class's own
# package (bench_dir_for in scripts/lib/bench_naming.sh) — the same helper
# generate_benchmark.sh uses for TARGET, so the two can't disagree.
bench_file_for() {
    local java_file="$1"
    local method="$2"
    local class_name method_safe
    class_name="$(basename "$java_file" .java)"
    method_safe="$(sanitize_method_id "$method")"
    echo "$(bench_dir_for "$java_file")/${class_name}Benchmark_${method_safe}.java"
}

# Look up benchmark_class from matrix; prints nothing if not found.
# matrix_rows (lib/bench_naming.sh) matches on the package path + method id, so a row
# written on another machine (local Windows run vs CI) is found too.
lookup_matrix() {
    local java_file="$1"
    local method="$2"
    matrix_rows "$MATRIX" "$java_file" "$method" | cut -d'|' -f3 | tr -d ' \r' || true
}

# in_matrix <java_file> <method id> — true if the method already has a row.
in_matrix() { [[ -n "$(matrix_rows "$MATRIX" "$1" "$2")" ]]; }

# ---------------------------------------------------------------------------
# CRUD handlers
# ---------------------------------------------------------------------------

handle_added() {
    local java_file="$1"
    local method="$2"

    # Idempotency: if already in matrix treat as modified
    if in_matrix "$java_file" "$method"; then
        log_warn "already in the matrix — handled as MODIFIED"
        handle_modified "$java_file" "$method"
        return
    fi

    local bench_class bench_file
    bench_class="$(bench_class_for "$java_file" "$method")"
    bench_file="$(bench_file_for "$java_file" "$method")"

    if bash "${SCRIPT_DIR}/generate_benchmark.sh" "$java_file" "$method"; then
        echo "${java_file}|${method}|${bench_class}|" >> "$MATRIX"
        N_ADDED=$((N_ADDED + 1))
        log_info "matrix row added: ${bench_class}"
    else
        FAILED_METHODS+=("$(basename "$java_file" .java) :: ${method}")
        log_info "no matrix row added (generation failed)"
        return 1
    fi
}

handle_modified() {
    local java_file="$1"
    local method="$2"

    local old_bench_class
    old_bench_class="$(lookup_matrix "$java_file" "$method")"

    if [[ -z "$old_bench_class" ]]; then
        log_warn "not in the matrix — handled as ADDED"
        handle_added "$java_file" "$method"
        return
    fi

    N_KEPT=$((N_KEPT + 1))
    log_info "kept: already has ${old_bench_class}"
}

handle_deleted() {
    local java_file="$1"
    local method="$2"

    log_head "DELETED  $(basename "$java_file" .java) :: ${method}"

    local old_bench_class
    old_bench_class="$(lookup_matrix "$java_file" "$method")"

    if [[ -z "$old_bench_class" ]]; then
        log_warn "not in the matrix — nothing to delete"
        return 0
    fi

    # Remove benchmark file
    local bench_file
    bench_file="$(bench_file_for "$java_file" "$method")"
    if [[ -f "$bench_file" ]]; then
        rm -f "$bench_file"
        log_info "deleted $(rel "$bench_file")"
    else
        log_warn "benchmark file not found: $(rel "$bench_file")"
    fi

    # Remove matrix row
    matrix_rows "$MATRIX" "$java_file" "$method" --others > "${MATRIX}.tmp"
    mv "${MATRIX}.tmp" "$MATRIX"
    N_DELETED=$((N_DELETED + 1))
    log_info "matrix row removed: ${old_bench_class}"

    # Remove from best-result.json (persistent — not overwritten by next run)
    local best_file="${SUT_DATA_DIR}/best-result.json"
    if [[ -f "$best_file" ]]; then
        # JMH names results "<benchmark package>.<class>.<method>", and the
        # benchmark package is the production package (bench_package_for).
        local package_path
        package_path="$(bench_package_for "$java_file")"
        jq --arg bench "${package_path}.${old_bench_class}." \
           '[.[] | select(.benchmark | startswith($bench) | not)]' \
           "$best_file" > "${best_file}.tmp" \
        && mv "${best_file}.tmp" "$best_file"
        log_info "removed ${old_bench_class} from best-result.json"
    fi
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

# count_lines <file> — non-empty lines, 0 when the file is missing.
count_lines() { [[ -f "$1" ]] || { echo 0; return; }; grep -c . "$1" || true; }
N_SMELLY="$(count_lines "$SMELLY_FILE")"
log_head "matrix · ${SUT_NAME}"
log_info "smelly : $(rel "$SMELLY_FILE") (${N_SMELLY})"
log_info "deleted: $(rel "$DELETED_FILE") ($(count_lines "$DELETED_FILE"))"
log_info "matrix : $(rel "$MATRIX")"

# Fail before touching anything if METHOD is not in the smelly file
if [[ -n "$METHOD" ]]; then
    log_info "method : ${METHOD} (only this one)"
    N_SMELLY=1
    method_found=0
    if [[ -f "$SMELLY_FILE" ]]; then
        while IFS= read -r line <&3 || [[ -n "$line" ]]; do
            [[ -z "$line" ]] && continue
            parsed="$(parse_filter_entry "$line")"
            if [[ "$(echo "$parsed" | cut -d'|' -f2)" == "$METHOD" ]]; then
                method_found=1
                break
            fi
        done 3< "$SMELLY_FILE"
    fi
    if [[ $method_found -eq 0 ]]; then
        log_err "METHOD '${METHOD}' not found in $(rel "$SMELLY_FILE") — use the exact signature from that file."
        exit 1
    fi
fi

ERRORS=0

# --- Step 1: build a set of deleted java_file|method keys ---
# These come from the AST deleted_methods.txt (FQN format).
# We process them first so they cannot be re-added by the smelly loop.
declare -A DELETED_SET

if [[ -n "$METHOD" ]]; then
    log_info "METHOD is set — deleted methods skipped"
elif [[ -f "$DELETED_FILE" && -s "$DELETED_FILE" ]]; then
    while IFS= read -r line <&3 || [[ -n "$line" ]]; do
        [[ -z "$line" ]] && continue
        parsed="$(parse_fqn_entry "$line")"
        java_file="$(echo "$parsed" | cut -d'|' -f1)"
        method="$(echo "$parsed"   | cut -d'|' -f2)"
        DELETED_SET["$parsed"]=1
        handle_deleted "$java_file" "$method" || ERRORS=$((ERRORS + 1))
    done 3< "$DELETED_FILE"
else
    : # no deleted methods
fi

# --- Step 2: process smelly (added/modified) methods ---
# Each method now has its own benchmark file, so we can process each method
# independently with no overwrite risk.
if [[ -f "$SMELLY_FILE" && -s "$SMELLY_FILE" ]]; then

    while IFS= read -r line <&3 || [[ -n "$line" ]]; do
        [[ -z "$line" ]] && continue
        parsed="$(parse_filter_entry "$line")"
        java_file="$(echo "$parsed" | cut -d'|' -f1)"
        method="$(echo "$parsed"   | cut -d'|' -f2)"
        key="${java_file}|${method}"

        [[ -n "$METHOD" && "$method" != "$METHOD" ]] && continue

        if [[ -n "${DELETED_SET[$key]+_}" ]]; then
            log_info "skip ${method}: deleted in this change"
            continue
        fi

        N_DONE=$((N_DONE + 1))
        if in_matrix "$java_file" "$method"; then
            log_head "[${N_DONE}/${N_SMELLY}] MODIFIED  $(basename "$java_file" .java) :: ${method}"
            handle_modified "$java_file" "$method" || ERRORS=$((ERRORS + 1))
        else
            log_head "[${N_DONE}/${N_SMELLY}] ADDED  $(basename "$java_file" .java) :: ${method}"
            handle_added "$java_file" "$method" || ERRORS=$((ERRORS + 1))
        fi
    done 3< "$SMELLY_FILE"
else
    log_info "no smelly methods — nothing to generate"
fi

# Save adds/deletes back to runs/<sut>/benchmarks/ (tracked).
bench_store_push

SUMMARY="Done in $(fmt_secs $((SECONDS - LOG_START))) — ${N_ADDED} added · ${N_KEPT} kept · ${N_DELETED} deleted · ${ERRORS} failed"
echo
if (( ERRORS == 0 )); then
    log_ok "$SUMMARY"
else
    log_err "$SUMMARY"
    for m in "${FAILED_METHODS[@]}"; do echo "           failed: $m"; done
    echo "           $(dim "details: $(rel "${SUT_GEN_DIR}/riepilogo.json")")"
fi
[[ $ERRORS -eq 0 ]]
