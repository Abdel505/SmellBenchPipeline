#!/bin/bash
#: Usage: bash scripts/experiments/replay.sh <sha>   (shortcut: replay; CI: experiment.yml)
#: Re-runs one finished commit of the smell-injection experiment from its saved inputs, without
#: any LLM: <sha>.target.json, <sha>.patch and the benchmark in <sha>.bench/ (from
#: runs/<sut>/experiments/, or REPLAY_SOURCE). Results go to EXPERIMENT_DIR (default
#: runs/<sut>/experiments/replay/; CI uses experiments/ci/), so the original results stay.
#: The SUT must already be checked out at <sha> (go <sha> locally; load_sut.sh in CI).
#:
#: Steps: copy inputs → git apply patch → runbench → record injected → git checkout -- . → runbench → record clean
#: (record only saves results; replay runs the benchmark, plain JMH unless RUN_AMBER=1)
set -euo pipefail

source "$(dirname "$0")/../lib/help.sh"
maybe_show_help "${1:-}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "${ROOT_DIR}/scripts/lib/sut_config.sh"
load_sut || exit 1
source "${ROOT_DIR}/scripts/lib/log.sh"

WANT="${1:?usage: replay.sh <sha>}"
SRC="${REPLAY_SOURCE:-${SUT_RUN_DIR}/experiments}"
export EXPERIMENT_DIR="${EXPERIMENT_DIR:-${SUT_RUN_DIR}/experiments/replay}"
HEAD_SHA="$(git -C "${SUT_GIT_DIR}" rev-parse HEAD)"
SHORT="${HEAD_SHA:0:7}"

log_head "replay · ${SUT_NAME} · ${SHORT} → $(rel "${EXPERIMENT_DIR}")"
[[ "${HEAD_SHA}" == "${WANT}"* ]] || { log_err "the SUT is at ${SHORT}, not ${WANT} — go ${WANT} first"; exit 1; }
for f in "${SHORT}.target.json" "${SHORT}.patch"; do
  [[ -f "${SRC}/$f" ]] || { log_err "missing input $(rel "${SRC}/$f")"; exit 1; }
done
[[ -d "${SRC}/${SHORT}.bench" ]] || { log_err "missing benchmark $(rel "${SRC}/${SHORT}.bench")"; exit 1; }
if [[ -n "$(git -C "${SUT_GIT_DIR}" status --porcelain --untracked-files=no)" ]]; then
  log_err "the SUT has modified files — git -C \"\$SUT_GIT_DIR\" checkout -- . first"; exit 1
fi

# Inputs (never the old results) into the output folder; record reads them from there.
mkdir -p "${EXPERIMENT_DIR}"
if [[ "$(cd "$SRC" && pwd)" != "$(cd "$EXPERIMENT_DIR" && pwd)" ]]; then
  cp "${SRC}/${SHORT}.target.json" "${SRC}/${SHORT}.patch" "${EXPERIMENT_DIR}/"
  [[ -f "${SRC}/${SHORT}.inject.json" ]] && cp "${SRC}/${SHORT}.inject.json" "${EXPERIMENT_DIR}/"
  rm -rf "${EXPERIMENT_DIR}/${SHORT}.bench"; cp -R "${SRC}/${SHORT}.bench" "${EXPERIMENT_DIR}/"
fi

BENCH_CLASS="$(python -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["bench_class"])' \
  "${EXPERIMENT_DIR}/${SHORT}.target.json")"
# bench: run the benchmark class (same mode both times); a failed run puts the baseline back.
bench() {
  METHOD="" RUN_AMBER="${RUN_AMBER:-0}" bash "${ROOT_DIR}/scripts/pipeline/run_benchmarks.sh" "${BENCH_CLASS}" \
    || { log_err "runbench failed — baseline restored"; bash "${ROOT_DIR}/scripts/experiments/record.sh" restore || true; exit 1; }
}

bash "${ROOT_DIR}/scripts/experiments/record.sh" snapshot
step_begin "apply ${SHORT}.patch"
git -C "${SUT_GIT_DIR}" apply --whitespace=nowarn "${EXPERIMENT_DIR}/${SHORT}.patch"
step_ok
# The benchmark is only in <sha>.bench/ here: put it in the SUT before running it.
cp -R "${EXPERIMENT_DIR}/${SHORT}.bench/." "${SUT_GIT_DIR}/${SUT_BENCH_MODULE:+${SUT_BENCH_MODULE}/}src/main/java/"
bench
bash "${ROOT_DIR}/scripts/experiments/record.sh" injected
git -C "${SUT_GIT_DIR}" checkout -q -- .
log_info "smell removed (git checkout -- .)"
bench
bash "${ROOT_DIR}/scripts/experiments/record.sh" clean
