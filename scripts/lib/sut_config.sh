# load_sut [name] — load suts/<name>.env and export the SUT_* variables every script uses.
# Name priority: argument > $SUT > $SUT_NAME (already loaded) > byte-buddy.
# Derived (absolute) paths: SUT_GIT_DIR, SUT_SRC_ROOT, SUT_DATA_DIR, SUT_BENCH_STORE, SUT_REPORTS_DIR, SUT_OUTPUT_DIR.

# Pipeline root; pwd -W gives C:/... on Git Bash so Windows Python/Java can open the paths.
_SC_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && { pwd -W 2>/dev/null || pwd; })"

load_sut() {
  local name="${1:-${SUT:-${SUT_NAME:-byte-buddy}}}"
  local cfg="${_SC_ROOT}/suts/${name}.env"
  if [[ ! -f "$cfg" ]]; then
    echo "[sut_config] unknown SUT '${name}'; available: $(ls "${_SC_ROOT}/suts" 2>/dev/null | sed -n 's/\.env$//p' | tr '\n' ' ')" >&2
    return 1
  fi

  # Reset every config value so a previous SUT's settings never leak into this one.
  SUT_REPO_URL=""; SUT_BRANCH=""; SUT_MODULE=""; SUT_BENCH_MODULE=""; SUT_BUILD_TOOL=""
  SUT_BUILD_CMD=""; SUT_CLASSES_DIR=""; SUT_BENCH_HELPER_PKG=""
  unset -f sut_extra_cp 2>/dev/null
  # shellcheck source=/dev/null
  source "$cfg"
  # The file name is the SUT's identity (a copied config may still carry the old SUT_NAME).
  [[ "${SUT_NAME:-}" == "$name" ]] || echo "[sut_config] note: ${cfg##*/} says SUT_NAME=${SUT_NAME:-<unset>}; using '${name}'" >&2
  SUT_NAME="$name"

  local src="${SUT_MODULE:+${SUT_MODULE}/}src/main/java"
  export SUT_NAME SUT_REPO_URL SUT_BRANCH SUT_MODULE SUT_BENCH_MODULE \
         SUT_BUILD_TOOL SUT_BUILD_CMD SUT_CLASSES_DIR SUT_BENCH_HELPER_PKG
  export SUT_GIT_DIR="${_SC_ROOT}/sut/${SUT_NAME}"
  export SUT_SRC_STRIP="${src}/"
  export SUT_SRC_FILTER="${src}.*\.java\$"
  export SUT_SRC_ROOT="${SUT_GIT_DIR}/${src}"
  export SUT_DATA_DIR="${_SC_ROOT}/data/${SUT_NAME}"
  export SUT_BENCH_STORE="${_SC_ROOT}/benchmarks/${SUT_NAME}"
  export SUT_REPORTS_DIR="${_SC_ROOT}/bench-reports/${SUT_NAME}"
  export SUT_OUTPUT_DIR="${_SC_ROOT}/pipeline-output/${SUT_NAME}"   # files passed between steps

  # Warn only: CI loads the config *before* cloning (it needs SUT_REPO_URL to clone).
  [[ -d "$SUT_GIT_DIR" ]] || echo "[sut_config] note: ${SUT_GIT_DIR} not cloned yet (run: addsut ${SUT_REPO_URL})" >&2
  return 0
}
