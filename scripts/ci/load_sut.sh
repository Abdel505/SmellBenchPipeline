#!/bin/bash
#: Usage: SUT=<name> [SUT_REPO=<owner/repo|url>] [SUT_REF=<sha>] bash scripts/ci/load_sut.sh   (GitHub Actions step)
#: Loads suts/<name>.env, appends every SUT_* variable to $GITHUB_ENV so later steps see them,
#: and clones the SUT (SUT_REPO_URL @ SUT_BRANCH, depth 2 for detect's HEAD~1..HEAD) if missing.
#: Option A (a SUT fork calls the workflow): SUT_REPO replaces the config's SUT_REPO_URL, and
#: SUT_REF pins the exact pushed commit (fetched with its parent) instead of the branch head.
#: SUT_BASE_REF (optional) is the old commit to compare with instead of the parent (fetched
#: too, exported as SUT_BASE_SHA): the CI form of `compare <new> <old>`.
set -euo pipefail
source "$(dirname "$0")/../lib/help.sh"
maybe_show_help "${1:-}"

source "$(dirname "$0")/../lib/sut_config.sh"
load_sut "${SUT:-raphw/byte-buddy}" 2>/dev/null || { load_sut "${SUT:-raphw/byte-buddy}"; exit 1; }

# owner/repo → GitHub URL; anything else (a URL or a local path) is used as is.
if [[ -n "${SUT_REPO:-}" ]]; then
  if [[ "$SUT_REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ && ! -e "$SUT_REPO" ]]; then
    SUT_REPO_URL="https://github.com/${SUT_REPO}"
  else
    SUT_REPO_URL="$SUT_REPO"
  fi
  export SUT_REPO_URL
fi
[[ -n "${SUT_REF:-}" ]] && export SUT_REF

: "${GITHUB_ENV:?GITHUB_ENV is not set (run inside GitHub Actions, or set it to a file)}"
env | grep '^SUT_' | sort >> "$GITHUB_ENV"
echo "[ci_load_sut] SUT=${SUT_NAME} (${SUT_REPO_URL} @ ${SUT_REF:-${SUT_BRANCH}})"

if [[ -n "${SUT_REF:-}" ]]; then
  # Fetch-by-SHA (GitHub allows it): the pushed commit + its parent, nothing else.
  # init (not clone) also works when sut/<name>/ already holds a few tracked pipeline files.
  if [[ ! -d "${SUT_GIT_DIR}/.git" ]]; then
    git init -q "${SUT_GIT_DIR}"
    git -C "${SUT_GIT_DIR}" remote add origin "${SUT_REPO_URL}"
    force=(-f)
  else
    git -C "${SUT_GIT_DIR}" remote set-url origin "${SUT_REPO_URL}"
    force=()   # an existing (local) clone: never throw away its changes
  fi
  if git -C "${SUT_GIT_DIR}" fetch -q --depth 2 origin "${SUT_REF}" 2>/dev/null; then
    target="$(git -C "${SUT_GIT_DIR}" rev-parse FETCH_HEAD)"
  else
    # GitHub fetches only a full SHA or a branch/tag name, not a short SHA (e.g. one typed
    # in the Run workflow form). Fetch the SUT branch and deepen it until the commit and
    # its parent (detect diffs HEAD~1..HEAD) are in the clone.
    target=""
    git -C "${SUT_GIT_DIR}" fetch -q --depth "${SUT_FETCH_DEPTH:-50}" origin "${SUT_BRANCH}" || true
    for _ in $(seq 1 30); do
      if git -C "${SUT_GIT_DIR}" rev-parse --verify -q "${SUT_REF}~1^{commit}" >/dev/null; then
        target="$(git -C "${SUT_GIT_DIR}" rev-parse --verify "${SUT_REF}^{commit}")"
        break
      fi
      git -C "${SUT_GIT_DIR}" fetch -q --deepen=200 origin "${SUT_BRANCH}" || break
    done
    if [[ -z "$target" ]]; then
      echo "[ci_load_sut] ERROR: commit '${SUT_REF}' not found on ${SUT_BRANCH} of ${SUT_REPO_URL} (a commit on another branch needs its full SHA)" >&2
      exit 1
    fi
  fi
  git -C "${SUT_GIT_DIR}" checkout -q "${force[@]}" --detach "$target"
  echo "[ci_load_sut] Checked out ${SUT_REF} (${target}) into ${SUT_GIT_DIR}"
  DEEPEN_REF="$target"   # full SHA: GitHub refuses a short one in fetch
elif [[ -d "${SUT_GIT_DIR}/.git" ]]; then
  echo "[ci_load_sut] ${SUT_GIT_DIR} already cloned"
else
  git clone -q --depth 2 --branch "${SUT_BRANCH}" "${SUT_REPO_URL}" "${SUT_GIT_DIR}"
  echo "[ci_load_sut] Cloned into ${SUT_GIT_DIR}"
fi

# SUT_BASE_REF (optional, like a local `compare <new> <old>`): the old commit to compare
# with instead of the parent. It must be in the clone, so fetch it. GitHub fetches a full
# SHA or a branch/tag name directly; a short SHA is found by deepening the history.
# Exported as SUT_BASE_SHA (full SHA); the Detect step passes it on as AST_BASE_REV.
if [[ -n "${SUT_BASE_REF:-}" ]]; then
  base_sha=""
  if git -C "${SUT_GIT_DIR}" fetch -q --depth 1 origin "${SUT_BASE_REF}" 2>/dev/null; then
    base_sha="$(git -C "${SUT_GIT_DIR}" rev-parse FETCH_HEAD)"
  else
    # Deepen from the checked-out commit (its full SHA), or from the branch in a plain clone.
    for _ in $(seq 1 30); do
      base_sha="$(git -C "${SUT_GIT_DIR}" rev-parse --verify -q "${SUT_BASE_REF}^{commit}" || true)"
      [[ -n "$base_sha" ]] && break
      git -C "${SUT_GIT_DIR}" fetch -q --deepen=200 origin "${DEEPEN_REF:-${SUT_BRANCH}}" || break
    done
  fi
  if [[ -z "$base_sha" ]]; then
    echo "[ci_load_sut] ERROR: base commit '${SUT_BASE_REF}' not found in ${SUT_REPO_URL} (use a full SHA, branch or tag)" >&2
    exit 1
  fi
  echo "SUT_BASE_SHA=${base_sha}" >> "$GITHUB_ENV"
  echo "[ci_load_sut] Base commit for the comparison: ${base_sha} (from '${SUT_BASE_REF}')"
fi
