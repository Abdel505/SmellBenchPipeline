#!/bin/bash
#: Usage: SUT_NAME=<name> bash scripts/ci_stage_results.sh      (GitHub Actions commit step)
#: Stages the durable results of one SUT. Paths that don't exist yet (e.g. a new SUT's first
#: run, with no baseline or benchmarks) are skipped instead of failing "git add". Never "git add .".
set -euo pipefail
: "${SUT_NAME:?SUT_NAME is not set}"
for p in "data/${SUT_NAME}/coverage-matrix.csv" "data/${SUT_NAME}/best-result.json" \
         "benchmarks/${SUT_NAME}/" "bench-reports/${SUT_NAME}/" "pipeline-output/${SUT_NAME}/"; do
  if [[ -e "$p" ]]; then git add -- "$p"; else echo "[ci_stage_results] skip (not created yet): $p"; fi
done
