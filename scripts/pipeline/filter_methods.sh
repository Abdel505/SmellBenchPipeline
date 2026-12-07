#!/bin/bash
#: Usage: bash scripts/pipeline/filter_methods.sh                  (shortcut: filter)
#: Splits runs/<sut>/2-smells/applicability-results.json into
#:   runs/<sut>/2-smells/smelly_methods.txt  (>=1 smell family applies)
#:   runs/<sut>/2-smells/clean_methods.txt   (no smell family applies)
#:
#: Commands:
#:   filter                 # run after: smells
set -euo pipefail

# -h / --help prints the "#:" block above and exits.
source "$(dirname "$0")/../lib/help.sh"
maybe_show_help "${1:-}"

# filter_methods.sh
# Reads applicability check results from runs/<sut>/2-smells/applicability-results.json
# (written by smell_applicability_checker.py) and splits methods into
# smelly_methods.txt / clean_methods.txt based on the "applicable_families" field.
#
# Usage:
#   python3 tools/smell-checker/smell_applicability_checker.py
#   bash scripts/pipeline/filter_methods.sh
#
# Inputs:
#   runs/<sut>/2-smells/applicability-results.json — written by smell_applicability_checker.py
# Outputs:
#   runs/<sut>/2-smells/smelly_methods.txt  — methods with at least one applicable family
#   runs/<sut>/2-smells/clean_methods.txt   — methods with no applicable family

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "${ROOT_DIR}/scripts/lib/sut_config.sh"
load_sut || exit 1
source "$(dirname "$0")/../lib/log.sh"   # screen log (LOG_LEVEL=quiet|normal|debug, NO_COLOR=1)

APPLICABILITY_JSON="${SUT_SMELLS_DIR}/applicability-results.json"
ADDED_METHODS="${SUT_DETECT_DIR}/added_methods.txt"
MODIFIED_METHODS="${SUT_DETECT_DIR}/modified_methods.txt"
SMELLY_OUT="${SUT_SMELLS_DIR}/smelly_methods.txt"
CLEAN_OUT="${SUT_SMELLS_DIR}/clean_methods.txt"

FILTER_LOG="${SUT_LOG_DIR}/filter.log"

mkdir -p "${SUT_SMELLS_DIR}" "${SUT_LOG_DIR}"

# ---------------------------------------------------------------------------
# Split smelly / clean from applicability-results.json
# ---------------------------------------------------------------------------

log_head "filter · ${SUT_NAME}"
log_info "input  : $(rel "$APPLICABILITY_JSON")"

if [[ ! -f "$APPLICABILITY_JSON" ]]; then
    log_err "input not found: $(rel "$APPLICABILITY_JSON") — run smell_applicability_checker.py first."
    exit 1
fi

_TMPPY="$(mktemp filter_methods_2_XXXXX.py)"
trap 'rm -f "$_TMPPY"' EXIT
cat > "$_TMPPY" << 'PYEOF'
import json, sys
from pathlib import Path

smelly_out       = sys.argv[1]
clean_out        = sys.argv[2]
applicability_in = sys.argv[3]
added_in         = sys.argv[4]
modified_in      = sys.argv[5]

def load_set(path):
    try:
        lines = Path(path).read_text(encoding="utf-8").splitlines()
        return {l.strip() for l in lines if l.strip()}
    except FileNotFoundError:
        return set()

def to_slash_dot_key(file_path, method_sig):
    # Convert "app/src/main/java/com/pipeline/demo/Foo.java" + "bar"
    #      to "com/pipeline/demo/Foo.bar" (slash/dot format used in added/modified files)
    #
    # method_sig may be a bare name ("bar") or the parameter-qualified
    # identifier produced by the AST pipeline — "bar(paramType1,paramType2)"
    # (erased types, comma-separated, no spaces; e.g. "bar()" for zero-arg
    # methods). It's appended verbatim/opaquely here, so this key naturally
    # matches the added/modified_methods.txt entries written by
    # ast-generator.jar, keeping overloaded methods distinct instead of
    # colliding on a single key.
    #
    # A method id for a member of a nested class carries the nested class
    # names ("Bar.run(int)", "Bar$Baz.<init>()"); the AST entry joins them to
    # the file's class with "$": "com/x/Foo$Bar.run(int)". Constructors are
    # "<init>". Same rule as method_entry_key in scripts/lib/bench_naming.sh.
    p = file_path.replace("\\", "/")
    if "/main/java/" in p:
        p = p.split("/main/java/", 1)[1]
    if p.endswith(".java"):
        p = p[:-5]
    joiner = "$" if "." in method_sig.split("(", 1)[0] else "."
    return f"{p}{joiner}{method_sig}"

added_set    = load_set(added_in)
modified_set = load_set(modified_in)

data = json.loads(Path(applicability_in).read_text(encoding="utf-8"))
if not isinstance(data, list):
    data = [data]

smelly, clean = [], []

for entry in data:
    if not isinstance(entry, dict):
        continue
    file_path  = entry.get("file_path", "").strip()
    method_sig = entry.get("method_signature", "").strip()
    if not file_path or not method_sig:
        continue

    # Skip entries where the LLM check itself failed — verdict is unknown.
    if entry.get("check_failed", False):
        print(f"  [SKIP] {file_path} :: {method_sig} — check_failed, excluded from both outputs", file=sys.stderr)
        continue

    # Resolve change type by cross-referencing added/modified lists.
    key = to_slash_dot_key(file_path, method_sig)
    if key in added_set:
        change_type = "added"
    elif key in modified_set:
        change_type = "modified"
    else:
        change_type = "unknown"

    # A method is smelly if applicable_families[] is non-empty.
    has_applicable = bool(entry.get("applicable_families", []))

    line = f"{file_path} | {method_sig} | {change_type}"
    if has_applicable:
        smelly.append(line)
    else:
        clean.append(line)

Path(smelly_out).write_text("\n".join(smelly) + ("\n" if smelly else ""), encoding="utf-8")
Path(clean_out).write_text("\n".join(clean)  + ("\n" if clean  else ""), encoding="utf-8")

print(f"smelly={len(smelly)} clean={len(clean)}")
PYEOF

# Per-method notes ("[SKIP] ... check_failed") go to filter.log and are shown as warnings.
log_quiet_run "$FILTER_LOG" python "$_TMPPY" "$SMELLY_OUT" "$CLEAN_OUT" "$APPLICABILITY_JSON" "$ADDED_METHODS" "$MODIFIED_METHODS" \
    || { log_err "filter failed → $(rel "$FILTER_LOG")"; log_tail "$FILTER_LOG"; exit 1; }
if [[ "${LOG_LEVEL}" != debug ]]; then
    while IFS= read -r line; do
        line="${line%$'\r'}"; line="${line#*\[SKIP\] }"
        log_warn "skipped ${line//${SUT_GIT_DIR}\//}"
    done < <(grep -F '[SKIP]' "$FILTER_LOG" || true)
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------

SMELLY_COUNT=$(wc -l < "$SMELLY_OUT" | tr -d ' ')
CLEAN_COUNT=$(wc -l  < "$CLEAN_OUT"  | tr -d ' ')

log_ok "Done in $(fmt_secs $((SECONDS - LOG_START))) — ${SMELLY_COUNT} smelly · ${CLEAN_COUNT} clean"
echo "           $(dim "smelly: $(rel "$SMELLY_OUT")")"
echo "           $(dim "clean : $(rel "$CLEAN_OUT")")"
if [[ "$SMELLY_COUNT" -eq 0 ]]; then
    log_info "no smelly methods — benchmark generation will be skipped"
fi
