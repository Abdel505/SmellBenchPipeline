# load_sut [name] — load suts/<name>.env and export the SUT_* variables every script uses.
# A SUT's name is its GitHub owner/repo (e.g. raphw/byte-buddy → suts/raphw/byte-buddy.env,
# sut/raphw/byte-buddy/, runs/raphw/byte-buddy/ ...). A short name (byte-buddy) also works when
# exactly one owner has a repo with that name.
# Name priority: argument > $SUT > $SUT_NAME (already loaded) > raphw/byte-buddy.
# Derived (absolute) paths: SUT_GIT_DIR, SUT_SRC_ROOT, SUT_RUN_DIR and its parts SUT_DATA_DIR,
# SUT_BENCH_STORE, SUT_DETECT_DIR, SUT_SMELLS_DIR, SUT_GEN_DIR, SUT_REPORTS_DIR, SUT_LOG_DIR.
# SUT_SLUG = the name with "/" → "__", for places that allow no "/" (e.g. CI artifact names).

# Pipeline root; pwd -W gives C:/... on Git Bash so Windows Python/Java can open the paths.
_SC_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && { pwd -W 2>/dev/null || pwd; })"

# list_suts: every configured SUT name, one per line (owner/repo, plus any flat legacy name).
list_suts() {
  (cd "${_SC_ROOT}/suts" 2>/dev/null && ls -1 *.env */*.env 2>/dev/null | sed 's/\.env$//' | sort)
}

# resolve_sut <name>: print the configured name for <name> (owner/repo, or a short repo name
# that matches exactly one owner). Returns 1 when nothing matches, 2 when the name is ambiguous.
resolve_sut() {
  local name="$1" matches
  [[ -f "${_SC_ROOT}/suts/${name}.env" ]] && { echo "$name"; return 0; }
  [[ "$name" == */* ]] && return 1
  matches="$(list_suts | grep -xE "[^/]+/${name//./\\.}" || true)"
  [[ -n "$matches" ]] || return 1
  [[ "$(wc -l <<< "$matches")" -eq 1 ]] || return 2
  echo "$matches"
}

load_sut() {
  local name="${1:-${SUT:-${SUT_NAME:-raphw/byte-buddy}}}" resolved rc
  # "&& rc=0 || rc=$?" keeps a "set -e" caller (ci_load_sut.sh) alive to print the message below.
  resolved="$(resolve_sut "$name")" && rc=0 || rc=$?
  if (( rc == 2 )); then
    echo "[sut_config] '${name}' is ambiguous; use owner/repo: $(list_suts | grep -E "/${name}\$" | tr '\n' ' ')" >&2
    return 1
  elif (( rc != 0 )); then
    echo "[sut_config] unknown SUT '${name}'; available: $(list_suts | tr '\n' ' ')" >&2
    return 1
  fi
  name="$resolved"
  local cfg="${_SC_ROOT}/suts/${name}.env"

  # Reset every config value so a previous SUT's settings never leak into this one.
  SUT_REPO_URL=""; SUT_BRANCH=""; SUT_MODULE=""; SUT_BENCH_MODULE=""; SUT_BUILD_TOOL=""
  SUT_BUILD_CMD=""; SUT_CLASSES_DIR=""; SUT_BENCH_HELPER_PKG=""
  unset -f sut_extra_cp 2>/dev/null
  # shellcheck source=/dev/null
  source "$cfg"
  # The file name is the SUT's identity (a copied config may still carry the old SUT_NAME).
  [[ "${SUT_NAME:-}" == "$name" ]] || echo "[sut_config] note: suts/${name}.env says SUT_NAME=${SUT_NAME:-<unset>}; using '${name}'" >&2
  SUT_NAME="$name"
  export SUT_SLUG="${SUT_NAME//\//__}"

  local src="${SUT_MODULE:+${SUT_MODULE}/}src/main/java"
  export SUT_NAME SUT_REPO_URL SUT_BRANCH SUT_MODULE SUT_BENCH_MODULE \
         SUT_BUILD_TOOL SUT_BUILD_CMD SUT_CLASSES_DIR SUT_BENCH_HELPER_PKG
  export SUT_GIT_DIR="${_SC_ROOT}/sut/${SUT_NAME}"
  export SUT_SRC_STRIP="${src}/"
  export SUT_SRC_FILTER="${src}.*\.java\$"
  export SUT_SRC_ROOT="${SUT_GIT_DIR}/${src}"
  # Everything the pipeline writes for this SUT lives under runs/<owner>/<repo>/.
  export SUT_RUN_DIR="${_SC_ROOT}/runs/${SUT_NAME}"
  export SUT_DATA_DIR="${SUT_RUN_DIR}/state"            # kept: coverage-matrix.csv, best-result.json (+ jmh-result.json)
  export SUT_BENCH_STORE="${SUT_RUN_DIR}/benchmarks"    # kept: generated JMH classes
  export SUT_DETECT_DIR="${SUT_RUN_DIR}/1-detect"       # per run: changed methods + applicability-targets.json
  export SUT_SMELLS_DIR="${SUT_RUN_DIR}/2-smells"       # per run: LLM verdicts, smelly/clean lists
  export SUT_GEN_DIR="${SUT_RUN_DIR}/3-generate"        # per run: riepilogo.json, generation-logs/, rejected-benchmarks/
  export SUT_REPORTS_DIR="${SUT_RUN_DIR}/4-reports"     # per run: standard/ and amber/ reports + dashboards
  export SUT_LOG_DIR="${SUT_RUN_DIR}/logs"              # git-ignored: step logs

  # Warn only: CI loads the config *before* cloning (it needs SUT_REPO_URL to clone).
  [[ -d "$SUT_GIT_DIR" ]] || echo "[sut_config] note: ${SUT_GIT_DIR} not cloned yet (run: addsut ${SUT_REPO_URL})" >&2
  return 0
}
