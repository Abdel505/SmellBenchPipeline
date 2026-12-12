#!/bin/bash
#: Usage: bash scripts/experiments/record.sh <injected|clean|snapshot|restore>   (shortcut: record)
#: Smell-injection experiment: keeps the result of the runbench run just before, without touching
#: the SUT's baseline (state/best-result.json, state/coverage-matrix.csv, benchmarks/, 4-reports/).
#: record never runs JMH itself — run METHOD='<id>' runbench first, with the same settings both times.
#:
#: Commands:
#:   record injected   # smell in, after: METHOD='<id>' runbench
#:                     #   saves that result → experiments/<sha>-injected.json, the generated
#:                     #   benchmark → <sha>.bench/, whether smells detected the family → <sha>.inject.json
#:   record clean      # smell out (git checkout -- .), after: METHOD='<id>' runbench
#:                     #   saves that result → <sha>-clean.json, compares → <sha>-compare.json,
#:                     #   rebuilds results.csv (warns if the JMH settings differ from the injected run)
#:   Both refuse a jmh-result.json older than the code (runbench forgotten) and restore the baseline.
#:   record snapshot   # save the baseline (pick does it) · record restore  # put it back, drop the snapshot
#:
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
}

# The generated benchmark file(s) of BENCH_CLASS in the SUT (untracked), relative to the SUT root.
bench_files() {
  git -C "${SUT_GIT_DIR}" ls-files --others --exclude-standard -- ":(glob)${BENCH_SRC}/**/${BENCH_CLASS}.java"
}

# save_result <label>: keep this benchmark's entries of the runbench run just before
# (state/jmh-result.json), then restore the baseline. The result must be newer than the target
# file: inject and git checkout -- . rewrite it, so an older result is from before (runbench forgotten).
save_result() {
  local label="$1" out="${EXP}/${SHORT}-$1.json" src="${SUT_DATA_DIR}/jmh-result.json" n
  log_head "record ${label} · ${SHORT} · ${BENCH_CLASS}"
  [[ -f "$src" ]] || { log_err "no $(rel "$src") — run first: runbench ${BENCH_CLASS}"; exit 1; }
  if [[ ! "$src" -nt "${SUT_GIT_DIR}/${FILE}" ]]; then
    log_err "$(rel "$src") is older than the ${label} code — run first: runbench ${BENCH_CLASS}"; exit 1
  fi
  n="$(python - "$src" "$out" "${BENCH_CLASS}" <<'PYEOF'
import json, sys
src, dst, cls = sys.argv[1:4]
data = json.load(open(src, encoding="utf-8-sig"))
keep = [e for e in data if f".{cls}." in e.get("benchmark", "")]
if keep:
    json.dump(keep, open(dst, "w", encoding="utf-8"), indent=2)
print(len(keep))
PYEOF
)"
  restore_paths || true   # runbench updated best-result / matrix / reports
  if [[ "$n" == 0 ]]; then
    log_err "no result of ${BENCH_CLASS} in $(rel "$src") — run: runbench ${BENCH_CLASS}"
    exit 1
  fi
  log_ok "saved → $(rel "$out") (${n} benchmark method(s)) · baseline restored"
}

# same_config: warn when the clean run used other JMH settings than the injected run.
same_config() {
  python - "${EXP}/${SHORT}-injected.json" "${EXP}/${SHORT}-clean.json" <<'PYEOF' || true
import json, sys
keys = ("forks", "warmupIterations", "warmupTime", "measurementIterations", "measurementTime")
a, b = (json.load(open(p, encoding="utf-8"))[0] for p in sys.argv[1:3])
diff = [f"{k} {a.get(k)} vs {b.get(k)}" for k in keys if a.get(k) != b.get(k)]
if diff:
    print("  ⚠ injected and clean runs used different JMH settings: " + ", ".join(diff), file=sys.stderr)
PYEOF
}

case "$MODE" in
  snapshot) snapshot ;;

  restore)
    restore_paths && rm -rf "$SNAP" && log_ok "baseline restored, snapshot removed" ;;

  injected)
    need_target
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
    save_result injected
    log_info "next: git -C \"\$SUT_GIT_DIR\" checkout -- . → METHOD='${METHOD_ID}' runbench → record clean"
    ;;

  clean)
    need_target
    if [[ -n "$(git -C "${SUT_GIT_DIR}" status --porcelain --untracked-files=no)" ]]; then
      log_err "the SUT still has modified files — remove the smell first: git -C \"\$SUT_GIT_DIR\" checkout -- ."; exit 1
    fi
    [[ -f "${EXP}/${SHORT}-injected.json" ]] || { log_err "no ${SHORT}-injected.json — run record injected first"; exit 1; }
    save_result clean
    same_config
    # Done with this commit: drop the snapshot and the generated benchmark from the SUT checkout
    # (a copy stays in <sha>.bench/), so neither leaks into the next commit or the bench store.
    rm -rf "$SNAP"
    while IFS= read -r f; do [[ -n "$f" ]] && rm -f "${SUT_GIT_DIR}/$f"; done <<< "$(bench_files)"
    python "${ROOT_DIR}/scripts/experiments/compare.py" compare "$SHORT"
    ;;

  *) echo "usage: record <injected|clean|snapshot|restore>   (record -h)" >&2; exit 1 ;;
esac
