#!/bin/bash
#: Usage: SUT=<name> bash scripts/ci_load_sut.sh      (GitHub Actions step)
#: Loads suts/<name>.env, appends every SUT_* variable to $GITHUB_ENV so later steps see them,
#: and clones the SUT (SUT_REPO_URL @ SUT_BRANCH, depth 2 for detect's HEAD~1..HEAD) if missing.
set -euo pipefail
source "$(dirname "$0")/lib/help.sh"
maybe_show_help "${1:-}"

source "$(dirname "$0")/lib/sut_config.sh"
load_sut "${SUT:-byte-buddy}" 2>/dev/null || { load_sut "${SUT:-byte-buddy}"; exit 1; }

: "${GITHUB_ENV:?GITHUB_ENV is not set (run inside GitHub Actions, or set it to a file)}"
env | grep '^SUT_' | sort >> "$GITHUB_ENV"
echo "[ci_load_sut] SUT=${SUT_NAME} (${SUT_REPO_URL} @ ${SUT_BRANCH})"

if [[ -d "${SUT_GIT_DIR}/.git" ]]; then
  echo "[ci_load_sut] ${SUT_GIT_DIR} already cloned"
else
  git clone -q --depth 2 --branch "${SUT_BRANCH}" "${SUT_REPO_URL}" "${SUT_GIT_DIR}"
  echo "[ci_load_sut] Cloned into ${SUT_GIT_DIR}"
fi
