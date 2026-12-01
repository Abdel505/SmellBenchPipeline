#!/bin/bash
#: Usage: bash scripts/run-benchmarks.sh [jmh_regex]                   (shortcut: runbench)
#: Builds SUT + benchmarks, runs JMH, compares vs data/best-result.json, writes a dashboard.
#: No regex = all benchmarks in data/coverage-matrix.csv.
#:
#: Commands:
#:   RUN_AMBER=0 runbench                                            # all matrix benchmarks, plain JMH
#:   RUN_AMBER=0 runbench ClassLoadingStrategyBenchmark_opened       # one benchmark class
#:   RUN_AMBER=0 runbench 'ClassLoadingStrategyBenchmark_(opened|with_Factory)'
#:   RUN_AMBER=0 JMH_FORKS=1 JMH_WARMUP_ITER=1 JMH_MEASURE_ITER=2 runbench <regex>   # quick smoke test
#:   RUN_AMBER=0 JMH_FORKS=3 JMH_MEASURE_ITER=10 CONFIG_OVERRIDE=1 runbench <regex>  # new baseline
#:   runbench <regex>                                                # AMBER mode (server on :5001)
#:
#: Env: RUN_AMBER=1 (default, needs AMBER server) | 0
#:      JMH_FORKS=5  JMH_WARMUP_ITER=3  JMH_WARMUP_TIME=1s  JMH_MEASURE_ITER=5  JMH_MEASURE_TIME=1s
#:      (the 4 warmup/measure vars are rejected when RUN_AMBER=1)
#:      AMBER_MODEL=oscnn  AMBER_HOST=localhost  AMBER_PORT=5001  AMBER_TIMEOUT=1m  AMBER_VERBOSE=NORMAL
#:      AMBER_JMH_EXTRA="-p x=1"  CONFIG_OVERRIDE=1 (accept a forks/iterations change as baseline)
set -euo pipefail

# -h / --help prints the "#:" block above and exits.
source "$(dirname "$0")/lib/help.sh"
maybe_show_help "${1:-}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# SUT paths + per-SUT data/report folders come from suts/<name>.env.
source "$(dirname "$0")/lib/sut_config.sh"
load_sut || exit 1
BENCH_REPORTS="${SUT_REPORTS_DIR}"
OUTFILE="${SUT_DATA_DIR}/jmh-result.json"
BEST_FILE="${SUT_DATA_DIR}/best-result.json"
mkdir -p "${SUT_DATA_DIR}"
export RUN_AMBER="${RUN_AMBER:-1}"

# --- Pin a Gradle-8.8-compatible JDK ---
# Gradle 8.8's embedded Kotlin DSL compiler can't parse version strings from JDKs
# newer than it was built for -- it fails with "IllegalArgumentException: <version>"
# before any task runs, on whatever `java` happens to be first on JAVA_HOME/PATH.
# Pin a known-compatible JDK (17-21) instead of depending on the machine's default.
pin_compatible_jdk() {
  local major
  major="$(java -version 2>&1 | sed -n '1s/^[^"]*"\([0-9]*\).*/\1/p')"
  if [[ -z "${major}" || "${major}" -le 22 ]]; then
    return 0
  fi

  local candidates=("${JAVA_HOME_21_X64:-}" "${JAVA_HOME_17_X64:-}")
  shopt -s nullglob
  candidates+=(/c/Program\ Files/Java/jdk-21* /c/Program\ Files/Java/jdk-17* \
               /c/Program\ Files/Eclipse\ Adoptium/jdk-21* /c/Program\ Files/Eclipse\ Adoptium/jdk-17*)
  shopt -u nullglob

  for candidate in "${candidates[@]}"; do
    if [[ -n "${candidate}" && -x "${candidate}/bin/java" ]]; then
      export JAVA_HOME="${candidate}"
      export PATH="${JAVA_HOME}/bin:${PATH}"
      echo "[run-benchmarks] Active JDK was ${major} (unsupported by Gradle 8.8) -- switched JAVA_HOME to ${JAVA_HOME}" >&2
      return 0
    fi
  done

  echo "[run-benchmarks] ERROR: active JDK is ${major}, which Gradle 8.8 cannot run on, and no compatible JDK (17 or 21) was found on this machine." >&2
  echo "[run-benchmarks]   Install a JDK 17-21 and set JAVA_HOME to it before rerunning." >&2
  exit 1
}
pin_compatible_jdk

# --- Reject conflicting iteration/time overrides when RUN_AMBER=1 ---
# app/build.gradle.kts hardcodes -wi 500 -w 100ms -i 100 -r 100ms whenever RUN_AMBER=1
# (AMBER's steady-state detector decides the real iteration counts at runtime), so these
# vars are silently ignored in that mode. Fail fast instead of letting the caller believe
# they took effect.
if [[ "${RUN_AMBER}" == "1" ]]; then
  AMBER_FIXED_VARS=(JMH_WARMUP_ITER JMH_WARMUP_TIME JMH_MEASURE_ITER JMH_MEASURE_TIME)
  CONFLICTING_VARS=()
  for v in "${AMBER_FIXED_VARS[@]}"; do
    if [[ -v "${v}" ]]; then
      CONFLICTING_VARS+=("${v}=${!v}")
    fi
  done
  if [[ ${#CONFLICTING_VARS[@]} -gt 0 ]]; then
    echo "[run-benchmarks] ERROR: RUN_AMBER=1 hardcodes warmup/measurement iterations and time" >&2
    echo "[run-benchmarks]   (-wi 500 -w 100ms -i 100 -r 100ms in app/build.gradle.kts) -- these" >&2
    echo "[run-benchmarks]   env vars have no effect in AMBER mode and were unexpectedly set:" >&2
    for cv in "${CONFLICTING_VARS[@]}"; do
      echo "[run-benchmarks]     ${cv}" >&2
    done
    echo "[run-benchmarks]   Unset them, run with RUN_AMBER=0, or use AMBER_JMH_EXTRA to override JMH flags directly." >&2
    exit 1
  fi
fi

if [[ "${RUN_AMBER}" == "1" ]]; then
  RUN_DIR="${BENCH_REPORTS}/amber"
else
  RUN_DIR="${BENCH_REPORTS}/standard"
fi

# --- Parse args ---
# Optional first arg: JMH regex filter (AMBER_INCLUDE).
FILTER_ARG="${1:-}"
ENV_INCLUDE="${AMBER_INCLUDE:-}"

# Optional: filter to a specific benchmark. Pass as first arg or via env var AMBER_INCLUDE.
# JMH treats this as a regex matched against "ClassName.methodName".
# Example: RUN_AMBER=1 bash scripts/run-benchmarks.sh CalculatorBenchmark_buildMultiples
#
# No-arg case: instead of leaving the filter empty (which JMH treats as "run everything"),
# default to only the benchmarks tracked in data/coverage-matrix.csv. See
# Docs/SmellBenchPipline_docs/coverage-matrix-default-filter-tasks.md.
AMBER_INCLUDE_LABEL=""
if [[ -n "${FILTER_ARG}" || -n "${ENV_INCLUDE}" ]]; then
  export AMBER_INCLUDE="${FILTER_ARG:-${ENV_INCLUDE}}"
else
  MATRIX_FOR_FILTER="${SUT_DATA_DIR}/coverage-matrix.csv"
  DERIVED_INCLUDE=""
  if [[ -f "${MATRIX_FOR_FILTER}" && -s "${MATRIX_FOR_FILTER}" ]]; then
    DERIVED_INCLUDE="$(awk -F'|' '
      {
        cls = $3
        gsub(/^[ \t]+|[ \t]+$/, "", cls)
        gsub(/\(/, "_", cls)
        gsub(/,/, "_", cls)
        gsub(/\)/, "", cls)
        if (cls != "" && !(cls in seen)) { seen[cls] = 1; list = (list == "" ? cls : list "|" cls) }
      }
      END { print list }
    ' "${MATRIX_FOR_FILTER}")"
  fi
  if [[ -n "${DERIVED_INCLUDE}" ]]; then
    export AMBER_INCLUDE="${DERIVED_INCLUDE}"
    MATRIX_COUNT="$(awk -F'|' '{print NF}' <<< "${DERIVED_INCLUDE}")"
    AMBER_INCLUDE_LABEL="coverage-matrix (${MATRIX_COUNT} benchmarks)"
  else
    # Matrix missing/empty -- fall back to running all benchmarks (pre-existing default).
    export AMBER_INCLUDE=""
  fi
fi

# Optional: extra ad-hoc JMH flags appended at the end of the JMH args list.
# Example: AMBER_JMH_EXTRA="-p count=10" to override @Param values at runtime.
# Example: AMBER_JMH_EXTRA="-p count=10 -p base=5" for multiple params.
export AMBER_JMH_EXTRA="${AMBER_JMH_EXTRA:-}"

# Optional: force a config-mismatched slot to rebaseline instead of being refused.
# One-time transition flag -- see Docs/SmellBenchPipline_docs/Update-3-tasks.md task 5.
export CONFIG_OVERRIDE="${CONFIG_OVERRIDE:-0}"

mkdir -p "${ROOT_DIR}/data" "${RUN_DIR}"

# Pre-flight: verify AMBER server is reachable when RUN_AMBER=1
if [[ "${RUN_AMBER}" == "1" ]]; then
  AMBER_HOST="${AMBER_HOST:-localhost}"
  AMBER_PORT="${AMBER_PORT:-5001}"
  echo "[run-benchmarks] Checking AMBER server at ${AMBER_HOST}:${AMBER_PORT}..."
  if ! curl -sf --connect-timeout 3 "http://${AMBER_HOST}:${AMBER_PORT}/" > /dev/null 2>&1; then
    echo "[run-benchmarks] ERROR: AMBER server not reachable at ${AMBER_HOST}:${AMBER_PORT}" >&2
    echo "[run-benchmarks] Start it with: cd AMBER/jpt_service && source venv/bin/activate && python service.py" >&2
    exit 1
  fi
  echo "[run-benchmarks] AMBER server is up."
fi

cd "${ROOT_DIR}"

echo "[run-benchmarks] Running JMH benchmarks (mvnw + javac + org.openjdk.jmh.Main)..."
echo "[run-benchmarks] RUN_AMBER=${RUN_AMBER} (set RUN_AMBER=1 to enable AMBER server flags)"
echo "[run-benchmarks] AMBER_INCLUDE=${AMBER_INCLUDE_LABEL:-${AMBER_INCLUDE:-<all benchmarks>}}"

# --- Pre-run Configuration Consistency guard ---
# forks/measurementIterations are global CLI flags in app/build.gradle.kts's jmhRun task --
# uniform across every benchmark in this run, not per-benchmark. Mirror those same defaults
# here and compare the intended config against best-result.json BEFORE paying for the JMH
# run, so a mismatch aborts early instead of only being caught afterward. See
# Docs/SmellBenchPipline_docs/Update-3-tasks.md task 5 and the pre-run-config-check-tasks.md follow-up.
INTENDED_FORKS="${JMH_FORKS:-5}"
if [[ "${RUN_AMBER}" == "1" ]]; then
  INTENDED_MEASURE_ITER="100"
else
  INTENDED_MEASURE_ITER="${JMH_MEASURE_ITER:-5}"
fi

ORIGINAL_INCLUDE="${AMBER_INCLUDE:-}"

PRECHECK_JSON="$(python "${ROOT_DIR}/tools/bootstrap/config_guard.py" \
  --pre-check "${BEST_FILE}" "${INTENDED_FORKS}" "${INTENDED_MEASURE_ITER}" "${CONFIG_OVERRIDE}" "${ORIGINAL_INCLUDE}")"

# One line per blocked benchmark: "<full benchmark id>\t<best forks>\t<curr forks>\t<best mi>\t<curr mi>"
BLOCKED_INFO="$(python - "${PRECHECK_JSON}" <<'PYEOF'
import json, sys

for v in json.loads(sys.argv[1]):
    if v["verdict"] == "CONFIG_MISMATCH":
        b, bf, cf = v["benchmark"], v["best_forks"], v["curr_forks"]
        bmi, cmi = v["best_measurementIterations"], v["curr_measurementIterations"]
        print(f"{b}\t{bf}\t{cf}\t{bmi}\t{cmi}")
PYEOF
)"

if [[ -n "${BLOCKED_INFO}" ]]; then
  BLOCKED_NAMES=()
  while IFS=$'\t' read -r name bf cf bmi cmi; do
    [[ -z "${name}" ]] && continue
    BLOCKED_NAMES+=("${name}")
    echo "[run-benchmarks] WARN: skipping ${name} due to config mismatch (forks ${bf}->${cf}, measurementIterations ${bmi}->${cmi}). Set CONFIG_OVERRIDE=1 to rebaseline." >&2
  done <<< "${BLOCKED_INFO}"

  if [[ -z "${ORIGINAL_INCLUDE}" ]]; then
    echo "[run-benchmarks] ERROR: config mismatch on an unfiltered run -- no explicit benchmark list to narrow. Set CONFIG_OVERRIDE=1 to rebaseline, or pass an explicit AMBER_INCLUDE filter." >&2
    exit 1
  fi

  BLOCKED_JOINED="$(IFS='|'; echo "${BLOCKED_NAMES[*]}")"
  NARROWED="$(python "${ROOT_DIR}/tools/bootstrap/config_guard.py" --narrow "${ORIGINAL_INCLUDE}" "${BLOCKED_JOINED}")"

  if [[ -z "${NARROWED}" ]]; then
    echo "[run-benchmarks] ERROR: every benchmark in scope has a config mismatch -- nothing left to run." >&2
    exit 1
  fi

  export AMBER_INCLUDE="${NARROWED}"
  AMBER_INCLUDE_LABEL="${NARROWED} (skipped ${#BLOCKED_NAMES[@]} mismatched)"
  echo "[run-benchmarks] Proceeding, AMBER_INCLUDE=${AMBER_INCLUDE_LABEL}"
fi

# --- Build + run JMH directly (replaces the deleted app/ Gradle jmhRun task) ---
# Everything SUT-specific comes from suts/<name>.env (loaded above by load_sut).
SUT_DIR="${SUT_GIT_DIR}"
BENCH_SRC="${SUT_DIR}/${SUT_BENCH_MODULE:+${SUT_BENCH_MODULE}/}src/main/java"
JMH_OUT="${ROOT_DIR}/build/jmh-classes"

# Windows java/javac need C:/... paths and ';' as classpath separator.
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) winpath() { local p; p="$(cygpath -m "$1")"; echo "${p#//\?/}"; }; SEP=";"; MVNW="./mvnw.cmd"; GRADLEW="./gradlew.bat" ;;
  *)                    winpath() { echo "$1"; };       SEP=":"; MVNW="./mvnw";     GRADLEW="./gradlew" ;;
esac

# Fail fast with the setting to fix, instead of a confusing javac/JMH error later.
cfg_fail() { echo "[run-benchmarks] ERROR: $1 not found: $2 (check suts/${SUT_NAME}.env)" >&2; exit 1; }
[[ -d "${SUT_DIR}" ]] || cfg_fail SUT_GIT_DIR "${SUT_DIR}"
[[ -d "${SUT_DIR}/${SUT_BENCH_MODULE}" ]] || cfg_fail SUT_BENCH_MODULE "${SUT_DIR}/${SUT_BENCH_MODULE}"

# 0) Restore generated benchmarks from benchmarks/<sut>/ (a fresh SUT clone, e.g. CI, has none).
source "${ROOT_DIR}/scripts/lib/bench_store.sh"
bench_store_pull

# 1) Build the checked-out SUT with its own build tool and SUT_BUILD_CMD (word-split on purpose).
echo "[run-benchmarks] Building SUT ${SUT_NAME} (${SUT_BUILD_TOOL})..."
case "${SUT_BUILD_TOOL}" in
  maven)
    # Stale maven-status caches break on the non-ASCII path, so drop them.
    rm -rf "${SUT_DIR}"/target/maven-status "${SUT_DIR}"/*/target/maven-status
    (cd "${SUT_DIR}" && MAVEN_OPTS="${MAVEN_OPTS:-} -Dfile.encoding=UTF-8" "${MVNW}" ${SUT_BUILD_CMD}) ;;
  gradle) (cd "${SUT_DIR}" && "${GRADLEW}" ${SUT_BUILD_CMD}) ;;
  none)   echo "[run-benchmarks] SUT_BUILD_TOOL=none: using existing classes" ;;
  *)      echo "[run-benchmarks] ERROR: unknown SUT_BUILD_TOOL '${SUT_BUILD_TOOL}' (maven|gradle|none)" >&2; exit 1 ;;
esac
[[ -d "${SUT_DIR}/${SUT_CLASSES_DIR}" ]] || cfg_fail SUT_CLASSES_DIR "${SUT_DIR}/${SUT_CLASSES_DIR}"

AMBER_CORE="$(winpath "${ROOT_DIR}/libs/jmh-core-1.37-all.jar")"
AMBER_PROC="$(winpath "${ROOT_DIR}/libs/jmh-generator-annprocess-1.37-amber.jar")"
CP="${AMBER_CORE}${SEP}$(winpath "${SUT_DIR}/${SUT_CLASSES_DIR}")"
# Third-party jars the benchmarks need, one path per line:
#   - sut_extra_cp() from suts/<name>.env when defined (e.g. byte-buddy's cglib/javassist), else
#   - Maven SUTs: the module's own dependency classpath (dependency:build-classpath).
source "${ROOT_DIR}/scripts/lib/sut_classpath.sh"
EXTRA_JARS=""
if declare -F sut_extra_cp >/dev/null; then
  EXTRA_JARS="$(sut_extra_cp)"
elif [[ "${SUT_BUILD_TOOL}" == maven ]]; then
  echo "[run-benchmarks] Resolving ${SUT_NAME} dependency classpath (mvn dependency:build-classpath)..."
  EXTRA_JARS="$(maven_dep_cp "${SUT_DIR}" "${SUT_MODULE}" "${MVNW}" "${SEP}")" \
    || { echo "[run-benchmarks] ERROR: could not resolve the SUT classpath; define sut_extra_cp() in suts/${SUT_NAME}.env" >&2; exit 1; }
else
  echo "[run-benchmarks] note: no sut_extra_cp() for ${SUT_BUILD_TOOL} SUT — only SUT classes on the classpath"
fi
while IFS= read -r jar; do [[ -n "$jar" ]] && CP+="${SEP}$(winpath "$jar")"; done <<< "${EXTRA_JARS}"

# 2) Compile benchmarks with the AMBER annotation processor (stock one -> "unexpected tag = I").
#    Fresh output dir each run so no stale BenchmarkList entries survive.
echo "[run-benchmarks] Compiling benchmarks..."
rm -rf "${JMH_OUT}" && mkdir -p "${JMH_OUT}"
find "${BENCH_SRC}" -name '*.java' | while read -r f; do echo "\"$(winpath "$f")\""; done > "${JMH_OUT}/sources.txt"
javac -nowarn --release 17 -encoding UTF-8 \
  -cp "${CP}" -processorpath "${AMBER_PROC}${SEP}${AMBER_CORE}" \
  -d "$(winpath "${JMH_OUT}")" "@$(winpath "${JMH_OUT}/sources.txt")"

# 3) Run JMH. Same flags/defaults as the old jmhRun task; AMBER flags only when RUN_AMBER=1.
JMH_ARGS=(-rf json -rff "$(winpath "${OUTFILE}")" -f "${JMH_FORKS:-5}" -t 1
          -to "${AMBER_TIMEOUT:-1m}" -v "${AMBER_VERBOSE:-NORMAL}")
if [[ "${RUN_AMBER}" == "1" ]]; then
  JMH_ARGS+=(-wi 500 -w 100ms -i 100 -r 100ms
             -hmodel "${AMBER_MODEL:-oscnn}" -hhost "${AMBER_HOST:-localhost}" -hport "${AMBER_PORT:-5001}")
else
  JMH_ARGS+=(-wi "${JMH_WARMUP_ITER:-3}" -w "${JMH_WARMUP_TIME:-1s}"
             -i "${JMH_MEASURE_ITER:-5}" -r "${JMH_MEASURE_TIME:-1s}")
fi
# shellcheck disable=SC2206  # intentional word-split of extra flags
[[ -n "${AMBER_JMH_EXTRA}" ]] && JMH_ARGS+=(${AMBER_JMH_EXTRA})

rm -f "${OUTFILE}"  # so the existence check below can't pass on a stale result
java -cp "$(winpath "${JMH_OUT}")${SEP}${CP}" org.openjdk.jmh.Main \
  ${AMBER_INCLUDE:+"${AMBER_INCLUDE}"} "${JMH_ARGS[@]}"

if [[ ! -f "${OUTFILE}" ]]; then
  echo "[run-benchmarks] ERROR: expected ${OUTFILE} was not produced." >&2
  exit 1
fi

echo "[run-benchmarks] JMH run complete. Results -> ${OUTFILE}"

TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
SHA="$(git -C "${ROOT_DIR}" rev-parse --short HEAD 2>/dev/null || echo "unknown")"
# SUT version that was measured (Task 5); scores are only comparable per SUT commit.
SUT_SHA="$(git -C "${SUT_GIT_DIR:-${SUT_DIR}}" rev-parse --short HEAD 2>/dev/null || echo "unknown")"

echo "[run-benchmarks] Stamping sut_commit_id=${SUT_SHA} on jmh-result.json..."
python - "${OUTFILE}" "${SUT_SHA}" <<'PYEOF'
import json, sys

curr_path, sut_sha = sys.argv[1], sys.argv[2]

with open(curr_path, encoding="utf-8-sig") as f:
    data = json.load(f)

# Only the SUT commit is stamped; it reaches best-result.json via the merge step's **entry.
data = [
    {"sut_commit_id": sut_sha, **entry} if isinstance(entry, dict) else entry
    for entry in data
]

with open(curr_path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
PYEOF
echo "[run-benchmarks] Stamped sut_commit_id=${SUT_SHA} on jmh-result.json"

# Snapshot archiving disabled — bootstrap and dashboard read directly from jmh-result.json
# To re-enable, uncomment the three lines below:
# ARCH="${RUN_DIR}/jmh-result-snapshot_${TIMESTAMP}_${SHA}.json"
# cp "${OUTFILE}" "${ARCH}"
# echo "[run-benchmarks] Archived -> ${ARCH}"
ARCH="${OUTFILE}"

# Collect existing dashboards before generating.
# Used for safe cleanup: old dashboards are removed ONLY after the new one is confirmed.
OLD_DASHBOARDS=()
for f in "${RUN_DIR}"/dashboard_*.html; do
  [[ -f "$f" ]] && OLD_DASHBOARDS+=("$f")
done

NEW_DASHBOARD="${RUN_DIR}/dashboard_${TIMESTAMP}.html"
DASHBOARD_OK=0

# Derive prod/test metadata for dashboard header pills.
# TEST = benchmark class extracted from AMBER_INCLUDE (part before the first dot).
# PROD = production class looked up from coverage matrix by benchmark class name.
# When AMBER_INCLUDE was derived from the coverage matrix (multi-class regex, no single
# class name to slice), show the short label instead -- see task 6 in
# Docs/SmellBenchPipline_docs/coverage-matrix-default-filter-tasks.md.
DASHBOARD_TEST=""
DASHBOARD_PROD=""
if [[ -n "${AMBER_INCLUDE_LABEL:-}" ]]; then
  DASHBOARD_TEST="${AMBER_INCLUDE_LABEL}"
elif [[ -n "${AMBER_INCLUDE:-}" ]]; then
  DASHBOARD_TEST="${AMBER_INCLUDE%%.*}"
  MATRIX="${SUT_DATA_DIR}/coverage-matrix.csv"
  if [[ -f "${MATRIX}" ]]; then
    DASHBOARD_PROD="$(awk -F'|' -v bench="${DASHBOARD_TEST}" '
      { gsub(/ /, "", $1); gsub(/ /, "", $3);
        if ($3 == bench) { n=split($1,a,"/"); gsub(/\.java$/,"",a[n]); print a[n]; exit } }
    ' "${MATRIX}")"
  fi
fi

# --- Task 5: Configuration Consistency guard ---
# Per (benchmark, params) slot, compares forks/measurementIterations for this run against the
# stored best-result baseline. CONFIG_OVERRIDE=1 turns a mismatch into a one-time rebaseline
# instead of refusing it. See Docs/SmellBenchPipline_docs/Update-3-tasks.md task 5.
CONFIG_VERDICTS="${RUN_DIR}/config_verdicts.json"
python "${ROOT_DIR}/tools/bootstrap/config_guard.py" "${BEST_FILE}" "${ARCH}" "${CONFIG_OVERRIDE}" \
  > "${CONFIG_VERDICTS}"

# Slots flagged CONFIG_MISMATCH/REBASELINED are excluded from the comparable copy so the
# bootstrap comparison never runs on mismatched configs (misleading either way).
COMPARABLE="${RUN_DIR}/jmh-result-comparable.json"
python - "${ARCH}" "${CONFIG_VERDICTS}" "${COMPARABLE}" <<'PYEOF'
import json, sys

curr_path, verdicts_path, out_path = sys.argv[1], sys.argv[2], sys.argv[3]

with open(curr_path, encoding="utf-8-sig") as f:
    curr = json.load(f)
with open(verdicts_path, encoding="utf-8-sig") as f:
    verdicts = json.load(f)

def param_key(entry):
    return json.dumps(entry.get("params") or {}, sort_keys=True)

flagged = {
    (v["benchmark"], v["params"])
    for v in verdicts
    if v["verdict"] in ("CONFIG_MISMATCH", "REBASELINED")
}

comparable = [
    e for e in curr
    if not (isinstance(e, dict) and (e.get("benchmark", ""), param_key(e)) in flagged)
]

with open(out_path, "w", encoding="utf-8") as f:
    json.dump(comparable, f, indent=2)

for v in verdicts:
    if v["verdict"] == "CONFIG_MISMATCH":
        print(f"[run-benchmarks] CONFIG_MISMATCH: {v['benchmark']} "
              f"(forks {v['best_forks']}->{v['curr_forks']}, "
              f"measurementIterations {v['best_measurementIterations']}->{v['curr_measurementIterations']}) "
              "-- comparison refused, best-result left untouched", file=sys.stderr)
    elif v["verdict"] == "REBASELINED":
        print(f"[run-benchmarks] REBASELINED: {v['benchmark']} "
              f"(forks {v['best_forks']}->{v['curr_forks']}, "
              f"measurementIterations {v['best_measurementIterations']}->{v['curr_measurementIterations']}) "
              "-- comparison skipped, best-result adopts the new config", file=sys.stderr)
PYEOF

# Hierarchical bootstrap comparison: current vs all-time best
# Snapshots are kept as historical archives but are no longer the comparison reference.
COMPARABLE_COUNT="$(python -c "
import json, sys
with open(sys.argv[1], encoding='utf-8-sig') as f:
    print(len(json.load(f)))
" "${COMPARABLE}")"

if [[ -f "${BEST_FILE}" && "${COMPARABLE_COUNT}" -gt 0 ]]; then
  echo "[run-benchmarks] Running bootstrap comparison: current vs best-result.json"
  BOOTSTRAP_OUT="${RUN_DIR}/bootstrap_latest.json"
  python "${ROOT_DIR}/tools/bootstrap/hierarchical_bootstrap_compare.py" \
    "${BEST_FILE}" "${COMPARABLE}" > "${BOOTSTRAP_OUT}" \
    || { echo "[run-benchmarks] WARN: bootstrap comparison failed (non-fatal)"; BOOTSTRAP_OUT=""; }

  # HTML dashboard with comparison
  if bash "${ROOT_DIR}/tools/dashboard/generate_dashboard.sh" \
    --kind "modified" \
    --bench-dir "${RUN_DIR}" \
    --json "${ARCH}" \
    --out "${NEW_DASHBOARD}" \
    --sha "${SHA}" \
    --ts "${TIMESTAMP}" \
    --prod "${DASHBOARD_PROD}" \
    --test "${DASHBOARD_TEST}" \
    --verdicts-json "${CONFIG_VERDICTS}" \
    ${BOOTSTRAP_OUT:+--bootstrap-json "${BOOTSTRAP_OUT}"}; then
    DASHBOARD_OK=1
  else
    echo "[run-benchmarks] WARN: dashboard generation failed (non-fatal) — previous dashboard kept"
  fi
elif [[ -f "${BEST_FILE}" ]]; then
  echo "[run-benchmarks] Skipping bootstrap comparison — every benchmark this run was CONFIG_MISMATCH, nothing comparable"
  BOOTSTRAP_OUT=""

  # Dashboard without comparison (best-result exists, but nothing comparable this run)
  if bash "${ROOT_DIR}/tools/dashboard/generate_dashboard.sh" \
    --kind "modified" \
    --bench-dir "${RUN_DIR}" \
    --json "${ARCH}" \
    --out "${NEW_DASHBOARD}" \
    --sha "${SHA}" \
    --ts "${TIMESTAMP}" \
    --prod "${DASHBOARD_PROD}" \
    --test "${DASHBOARD_TEST}" \
    --verdicts-json "${CONFIG_VERDICTS}"; then
    DASHBOARD_OK=1
  else
    echo "[run-benchmarks] WARN: dashboard generation failed (non-fatal) — previous dashboard kept"
  fi
else
  echo "[run-benchmarks] No best result yet — skipping bootstrap (first run)."

  # Initial dashboard (no comparison)
  if bash "${ROOT_DIR}/tools/dashboard/generate_dashboard.sh" \
    --kind "added" \
    --bench-dir "${RUN_DIR}" \
    --json "${ARCH}" \
    --out "${NEW_DASHBOARD}" \
    --sha "${SHA}" \
    --ts "${TIMESTAMP}" \
    --prod "${DASHBOARD_PROD}" \
    --test "${DASHBOARD_TEST}" \
    --verdicts-json "${CONFIG_VERDICTS}"; then
    DASHBOARD_OK=1
  else
    echo "[run-benchmarks] WARN: dashboard generation failed (non-fatal) — previous dashboard kept"
  fi
fi

# Remove previous dashboards only after the new one was successfully generated.
# If generation failed, old dashboards are preserved as fallback.
if [[ "${DASHBOARD_OK}" -eq 1 && ${#OLD_DASHBOARDS[@]} -gt 0 ]]; then
  echo "[run-benchmarks] Cleaning up old dashboards..."
  for old in "${OLD_DASHBOARDS[@]}"; do
    [[ -f "$old" ]] && rm -f "$old" && echo "[run-benchmarks]   Removed: $(basename "$old")"
  done
fi

# --- Update best-result.json (per-benchmark) ---
# Runs LAST so bootstrap and compare both read the old best as a stable reference.
# New method    → no history → current becomes best automatically
# Existing, MATCH        → keep whichever is faster: the HIGHER score for throughput
#                          (thrpt, ops/time), the LOWER score for the other modes
#                          (avgt, sample, ss: time/op)
# Existing, CONFIG_MISMATCH → refused: baseline left untouched (see task 5 guard above)
# Existing, REBASELINED    → unconditional replace: score comparison would itself be unsound
# Deleted       → already removed from best by handle_deleted before this run
python - "${OUTFILE}" "${BEST_FILE}" "${SHA}" "${CONFIG_VERDICTS}" <<'PYEOF'
import json, sys

def score(entry):
    try:
        return float(entry["primaryMetric"]["score"])
    except Exception:
        return None

def is_faster(new, old):
    """True if result `new` is better than the stored best `old`.
    Throughput (thrpt) counts operations per time unit, so higher is better;
    every other JMH mode measures time per operation, so lower is better.
    A missing/unreadable score never wins, and always loses to a real one."""
    new_score, old_score = score(new), score(old)
    if new_score is None:
        return False
    if old_score is None:
        return True
    if new.get("mode") == "thrpt":
        return new_score > old_score
    return new_score < old_score

curr_path, best_path, pipeline_sha, verdicts_path = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]

with open(curr_path, encoding="utf-8-sig") as f:
    curr = json.load(f)

try:
    with open(best_path, encoding="utf-8-sig") as f:
        best = json.load(f)
except FileNotFoundError:
    best = []

try:
    with open(verdicts_path, encoding="utf-8-sig") as f:
        verdicts = json.load(f)
except FileNotFoundError:
    verdicts = []

def param_key(entry):
    params = entry.get("params") or {}
    return json.dumps(params, sort_keys=True)

def slot(entry):
    return (entry.get("benchmark", ""), param_key(entry))

verdict_map = {(v["benchmark"], v["params"]): v["verdict"] for v in verdicts}

best_map = {slot(e): e for e in best if isinstance(e, dict)}

added = updated = kept = refused = rebaselined = 0

for entry in curr:
    if not entry.get("benchmark"):
        continue
    k = slot(entry)
    verdict = verdict_map.get(k, "MATCH")

    if verdict == "CONFIG_MISMATCH":
        refused += 1
        continue  # refused: leave this slot's baseline untouched

    if verdict == "REBASELINED":
        best_map[k] = dict(entry)  # unconditional: old score isn't comparable
        rebaselined += 1
        continue

    # MATCH or NEW: normal score-based replace
    if k not in best_map:
        best_map[k] = dict(entry)
        added += 1
    elif is_faster(entry, best_map[k]):
        best_map[k] = dict(entry)
        updated += 1
    else:
        kept += 1

with open(best_path, "w", encoding="utf-8") as f:
    json.dump(list(best_map.values()), f, indent=2)

parts = []
if added:
    parts.append(f"{added} new")
if updated:
    parts.append(f"{updated} improved")
if rebaselined:
    parts.append(f"{rebaselined} rebaselined")
if kept:
    parts.append(f"{kept} kept (no improvement)")
if refused:
    parts.append(f"{refused} refused (CONFIG_MISMATCH)")
detail = f" ({', '.join(parts)})" if parts else ""

if added or updated or rebaselined:
    print(f"[run-benchmarks] best-result.json updated -> {best_path}{detail}")
else:
    print(f"[run-benchmarks] best-result.json unchanged -> {best_path}{detail}")
PYEOF

echo "[run-benchmarks] Done."
