#!/bin/bash
#: Usage: bash scripts/experiments/record.sh <injected|clean|snapshot|restore> [jmh_regex]   (shortcut: record)
#: Smell-injection experiment: runs the picked benchmark and keeps its result, without touching
#: the SUT's baseline (state/best-result.json, state/coverage-matrix.csv, benchmarks/, 4-reports/).
#:
#: Commands:
#:   record injected   # smell in (patch applied): run the benchmark → experiments/<sha>-injected.json
#:                     #   also saves the generated benchmark → experiments/<sha>.bench/
#:                     #   and whether smells detected the family → <sha>.inject.json
#:   record clean      # smell out (git checkout -- .): same benchmark → <sha>-clean.json, then
#:                     #   compares → <sha>-compare.json, rebuilds results.csv, restores the baseline
#:   record snapshot   # save the baseline (pick does it) · record restore  # put it back, drop the snapshot
#:
#: [jmh_regex] defaults to the picked bench class (<sha>.target.json). RUN_AMBER defaults to 0;
#: JMH_FORKS / JMH_*_ITER / JMH_*_TIME as for runbench — use the same values for both runs.
#: EXPERIMENT_DIR overrides runs/<sut>/experiments (CI writes to experiments/ci).
set -euo pipefail

source "$(dirname "$0")/../lib/help.sh"
maybe_show_help "${1:-}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "${ROOT_DIR}/scripts/lib/sut_config.sh"
load_sut || exit 1
source "${ROOT_DIR}/scripts/lib/log.sh"

MODE="${1:-}"
EXP="${EXPERIMENT_DIR:-${SUT_RUN_DIR}/experiments}"
export EXPERIMENT_DIR="${EXP}"
SNAP="${SUT_LOG_DIR}/experiment-snapshot"
# The SUT's baseline, relative to runs/<sut>/. runbench/genbench write them; the experiment must not.
BASE_PATHS=("state/best-result.json" "state/coverage-matrix.csv" "benchmarks" "4-reports")
BENCH_SRC="${SUT_BENCH_MODULE:+${SUT_BENCH_MODULE}/}src/main/java"   # relative to the SUT root

[[ -d "${SUT_GIT_DIR}/.git" ]] || { log_err "SUT not cloned: ${SUT_GIT_DIR}"; exit 1; }
FULL_SHA="$(git -C "${SUT_GIT_DIR}" rev-parse HEAD)"
SHORT="${FULL_SHA:0:7}"

# --- baseline snapshot -------------------------------------------------------
snapshot() {
  if [[ -d "$SNAP" ]]; then
    local c; c="$(cat "$SNAP/commit" 2>/dev/null || echo '?')"
    if [[ "$c" != "$SHORT" ]]; then
      log_warn "baseline snapshot of ${c} kept (an unfinished experiment) — 'record restore' resets it"
    else
      log_info "baseline snapshot kept ($(rel "$SNAP"))"
    fi
    return 0
  fi
  mkdir -p "$SNAP"; : > "$SNAP/.paths"
  local p
  for p in "${BASE_PATHS[@]}"; do
    [[ -e "${SUT_RUN_DIR}/$p" ]] || continue
    mkdir -p "$SNAP/$(dirname "$p")"; cp -R "${SUT_RUN_DIR}/$p" "$SNAP/$p"
    echo "$p" >> "$SNAP/.paths"
  done
  echo "$SHORT" > "$SNAP/commit"
  log_ok "baseline snapshot → $(rel "$SNAP")"
}

# Put the baseline back as it was at the snapshot (paths created since are removed).
restore_paths() {
  [[ -d "$SNAP" ]] || { log_warn "no baseline snapshot — nothing to restore (run pick first)"; return 1; }
  local p
  for p in "${BASE_PATHS[@]}"; do
    rm -rf "${SUT_RUN_DIR:?}/$p"
    if grep -qxF "$p" "$SNAP/.paths"; then
      mkdir -p "${SUT_RUN_DIR}/$(dirname "$p")"; cp -R "$SNAP/$p" "${SUT_RUN_DIR}/$p"
    fi
  done
}

# --- target ------------------------------------------------------------------
TARGET="${EXP}/${SHORT}.target.json"
tfield() { python -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8"))[sys.argv[2]])' "$TARGET" "$1"; }

need_target() {
  [[ -f "$TARGET" ]] || { log_err "no $(rel "$TARGET") — run pick on this commit first"; exit 1; }
  FILE="$(tfield file)"; METHOD_ID="$(tfield method_id)"; BENCH_CLASS="$(tfield bench_class)"
  REGEX="${1:-${BENCH_CLASS}}"
}

# The generated benchmark file(s) of BENCH_CLASS in the SUT (untracked), relative to the SUT root.
bench_files() {
  git -C "${SUT_GIT_DIR}" ls-files --others --exclude-standard -- ":(glob)${BENCH_SRC}/**/${BENCH_CLASS}.java"
}

# run_bench <label>: runbench on REGEX, keep only this benchmark's results, restore the baseline.
run_bench() {
  local label="$1" out="${EXP}/${SHORT}-$1.json" rc=0
  log_head "record ${label} · ${SHORT} · ${REGEX}"
  RUN_AMBER="${RUN_AMBER:-0}" bash "${ROOT_DIR}/scripts/pipeline/run_benchmarks.sh" "${REGEX}" || rc=$?
  restore_paths || true   # always: runbench updated best-result / reports
  (( rc == 0 )) || { log_err "runbench failed (rc=${rc}) — baseline restored; nothing saved"; exit 1; }
  local n
  n="$(python - "${SUT_DATA_DIR}/jmh-result.json" "$out" "${BENCH_CLASS}" <<'PYEOF'
import json, sys
src, dst, cls = sys.argv[1:4]
data = json.load(open(src, encoding="utf-8-sig"))
keep = [e for e in data if f".{cls}." in e.get("benchmark", "")]
if keep:
    json.dump(keep, open(dst, "w", encoding="utf-8"), indent=2)
print(len(keep))
PYEOF
)"
  if [[ "$n" == 0 ]]; then
    log_err "no result of ${BENCH_CLASS} in $(rel "${SUT_DATA_DIR}/jmh-result.json") — did the regex match?"
    exit 1
  fi
  log_ok "saved → $(rel "$out") (${n} benchmark method(s)) · baseline restored"
}

case "$MODE" in
  snapshot) snapshot ;;

  restore)
    restore_paths && rm -rf "$SNAP" && log_ok "baseline restored, snapshot removed" ;;

  injected)
    need_target "${2:-}"
    if git -C "${SUT_GIT_DIR}" diff --quiet -- "$FILE"; then
      log_err "${FILE} is unchanged — inject first (or git apply ${SHORT}.patch)"; exit 1
    fi
    [[ -f "${EXP}/${SHORT}.patch" ]] || log_warn "no ${SHORT}.patch yet — save it: git -C \"\$SUT_GIT_DIR\" diff > $(rel "${EXP}/${SHORT}.patch")"
    snapshot   # normally done by pick; kept if it exists
    # Keep the generated benchmark next to the patch: the clean run and CI replays reuse it.
    files="$(bench_files)"
    if [[ -n "$files" ]]; then
      rm -rf "${EXP}/${SHORT}.bench"
      while IFS= read -r f; do
        r="${f#"${BENCH_SRC}"/}"; mkdir -p "${EXP}/${SHORT}.bench/$(dirname "$r")"
        cp "${SUT_GIT_DIR}/$f" "${EXP}/${SHORT}.bench/$r"
      done <<< "$files"
      log_info "benchmark → $(rel "${EXP}/${SHORT}.bench")"
    elif [[ -d "${EXP}/${SHORT}.bench" ]]; then
      cp -R "${EXP}/${SHORT}.bench/." "${SUT_GIT_DIR}/${BENCH_SRC}/"
      log_info "benchmark restored from $(rel "${EXP}/${SHORT}.bench")"
    else
      log_err "no generated ${BENCH_CLASS}.java in the SUT — run genbench first"; exit 1
    fi
    python "${ROOT_DIR}/scripts/experiments/compare.py" detect "$SHORT"
    run_bench injected
    log_info "next: git -C \"\$SUT_GIT_DIR\" checkout -- . → record clean"
    ;;

  clean)
    need_target "${2:-}"
    if [[ -n "$(git -C "${SUT_GIT_DIR}" status --porcelain --untracked-files=no)" ]]; then
      log_err "the SUT still has modified files — remove the smell first: git -C \"\$SUT_GIT_DIR\" checkout -- ."; exit 1
    fi
    [[ -f "${EXP}/${SHORT}-injected.json" ]] || { log_err "no ${SHORT}-injected.json — run record injected first"; exit 1; }
    if [[ -z "$(bench_files)" ]]; then
      [[ -d "${EXP}/${SHORT}.bench" ]] || { log_err "benchmark ${BENCH_CLASS} missing (no ${SHORT}.bench/)"; exit 1; }
      cp -R "${EXP}/${SHORT}.bench/." "${SUT_GIT_DIR}/${BENCH_SRC}/"
    fi
    run_bench clean
    # Done with this commit: drop the snapshot and the generated benchmark from the SUT checkout
    # (a copy stays in <sha>.bench/), so neither leaks into the next commit or the bench store.
    rm -rf "$SNAP"
    while IFS= read -r f; do [[ -n "$f" ]] && rm -f "${SUT_GIT_DIR}/$f"; done <<< "$(bench_files)"
    python "${ROOT_DIR}/scripts/experiments/compare.py" compare "$SHORT"
    ;;

  *) echo "usage: record <injected|clean|snapshot|restore> [jmh_regex]   (record -h)" >&2; exit 1 ;;
esac
