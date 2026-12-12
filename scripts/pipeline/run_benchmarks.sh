#!/bin/bash
#: Usage: bash scripts/pipeline/run_benchmarks.sh [jmh_regex]                   (shortcut: runbench)
#:        METHOD='<method id>' bash scripts/pipeline/run_benchmarks.sh
#: Builds SUT + benchmarks, runs JMH, compares vs runs/<sut>/state/best-result.json, writes a dashboard.
#: No regex = all benchmarks in runs/<sut>/state/coverage-matrix.csv.
#:
#: Commands:
#:   RUN_AMBER=0 runbench                                            # all matrix benchmarks, plain JMH
#:   METHOD='latest()' runbench                                      # that method's benchmark (same METHOD as smells / matrix)
#:   RUN_AMBER=0 runbench ClassLoadingStrategyBenchmark_opened       # one benchmark class
#:   RUN_AMBER=0 runbench 'ClassLoadingStrategyBenchmark_(opened|with_Factory)'
#:   RUN_AMBER=0 JMH_FORKS=1 JMH_WARMUP_ITER=1 JMH_MEASURE_ITER=2 runbench <regex>   # quick smoke test
#:   RUN_AMBER=0 JMH_FORKS=3 JMH_MEASURE_ITER=10 CONFIG_OVERRIDE=1 runbench <regex>  # new baseline
#:   runbench <regex>                                                # AMBER mode (server on :5001)
#:
#: Env: RUN_AMBER=1 (AMBER, needs the server) | 0 (standard). Unset in a terminal → asks (Enter = 1);
#:      unset elsewhere (CI, scripts) → 1
#:      JMH_FORKS=5  JMH_WARMUP_ITER=3  JMH_WARMUP_TIME=1s  JMH_MEASURE_ITER=5  JMH_MEASURE_TIME=1s
#:      (the 4 warmup/measure vars are rejected when RUN_AMBER=1)
#:      AMBER_MODEL=oscnn  AMBER_HOST=localhost  AMBER_PORT=5001  AMBER_TIMEOUT=1m  AMBER_VERBOSE=NORMAL
#:      AMBER_JMH_EXTRA="-p x=1"  CONFIG_OVERRIDE=1 (accept a forks/iterations change as baseline)
set -euo pipefail

# -h / --help prints the "#:" block above and exits.
source "$(dirname "$0")/../lib/help.sh"
maybe_show_help "${1:-}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# SUT paths + the per-SUT folders under runs/<sut>/ come from suts/<name>.env.
source "$(dirname "$0")/../lib/sut_config.sh"
load_sut || exit 1
BENCH_REPORTS="${SUT_REPORTS_DIR}"
OUTFILE="${SUT_DATA_DIR}/jmh-result.json"
BEST_FILE="${SUT_DATA_DIR}/best-result.json"
mkdir -p "${SUT_DATA_DIR}"
# Mode: RUN_AMBER=1|0 set beforehand wins; otherwise ask in a terminal (Enter = AMBER),
# and default to AMBER when nobody can answer (CI, scripts, tests).
if [[ -z "${RUN_AMBER:-}" && -t 0 && -t 2 ]]; then
  while :; do
    read -r -p "Benchmark mode — 1 = AMBER, 0 = standard JMH [1]: " RUN_AMBER < /dev/tty >&2 || RUN_AMBER=1
    RUN_AMBER="${RUN_AMBER:-1}"
    [[ "${RUN_AMBER}" == 0 || "${RUN_AMBER}" == 1 ]] && break
    echo "  answer 1 or 0" >&2
  done
fi
export RUN_AMBER="${RUN_AMBER:-1}"
[[ "${RUN_AMBER}" == 0 || "${RUN_AMBER}" == 1 ]] || { echo "RUN_AMBER must be 1 or 0, got '${RUN_AMBER}'" >&2; exit 1; }

# --- Screen log (lib/log.sh) ---
# One short line per step; the noisy output (Maven, javac, JMH, dashboard) goes to
# runs/<sut>/logs/<step>.log (replaced every run). LOG_LEVEL=debug|quiet, NO_COLOR=1.
source "$(dirname "$0")/../lib/log.sh"
RUN_LOG_DIR="${SUT_LOG_DIR}"
mkdir -p "${RUN_LOG_DIR}"
RUN_START=$SECONDS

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
      log_warn "active JDK was ${major} (unsupported by Gradle 8.8) — switched JAVA_HOME to ${JAVA_HOME}"
      return 0
    fi
  done

  log_err "active JDK is ${major}, which Gradle 8.8 cannot run on, and no JDK 17 or 21 was found."
  echo "      Install a JDK 17-21 and set JAVA_HOME to it before rerunning." >&2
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
    log_err "RUN_AMBER=1 fixes warmup/measurement (-wi 500 -w 100ms -i 100 -r 100ms); these vars have no effect:"
    for cv in "${CONFLICTING_VARS[@]}"; do
      echo "      ${cv}" >&2
    done
    echo "      Unset them, run with RUN_AMBER=0, or use AMBER_JMH_EXTRA to override JMH flags directly." >&2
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
# Example: RUN_AMBER=1 bash scripts/pipeline/run_benchmarks.sh CalculatorBenchmark_buildMultiples
#
# No-arg case: instead of leaving the filter empty (which JMH treats as "run everything"),
# default to only the benchmarks tracked in runs/<sut>/state/coverage-matrix.csv. See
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

# METHOD='<method id>', as for smells and matrix: run that method's benchmark class.
# The class comes from the coverage matrix, or else from the generated *Benchmark_<method>.java
# (bench_classes_for_method). A bench class name given as METHOD is used as is.
METHOD="$(echo "${METHOD:-}" | xargs)"
if [[ -n "${METHOD}" ]]; then
  if [[ -n "${FILTER_ARG}" || -n "${ENV_INCLUDE}" ]]; then
    log_err "use METHOD='<method id>' or a regex argument, not both"; exit 1
  fi
  if [[ "${METHOD}" == *Benchmark_* && "${METHOD}" != *"("* ]]; then
    METHOD_BENCH="${METHOD}"
  else
    source "${ROOT_DIR}/scripts/lib/bench_naming.sh"
    METHOD_BENCH="$(bench_classes_for_method "${SUT_DATA_DIR}/coverage-matrix.csv" "${METHOD}")"
  fi
  N_METHOD_BENCH="$(grep -c . <<< "${METHOD_BENCH}" || true)"
  if [[ "${N_METHOD_BENCH}" == 0 ]]; then
    log_err "no benchmark for METHOD='${METHOD}' (not in the coverage matrix, no generated *Benchmark_<method>.java)"
    echo "      Generate it first: METHOD='${METHOD}' matrix   (use the exact id from smelly_methods.txt)" >&2
    exit 1
  elif (( N_METHOD_BENCH > 1 )); then
    log_err "METHOD='${METHOD}' matches ${N_METHOD_BENCH} benchmark classes — run one by name:"
    sed 's/^/        runbench /' <<< "${METHOD_BENCH}" >&2
    exit 1
  fi
  export AMBER_INCLUDE="${METHOD_BENCH}"
  AMBER_INCLUDE_LABEL="${METHOD_BENCH} (from METHOD='${METHOD}')"
fi

# Optional: extra ad-hoc JMH flags appended at the end of the JMH args list.
# Example: AMBER_JMH_EXTRA="-p count=10" to override @Param values at runtime.
# Example: AMBER_JMH_EXTRA="-p count=10 -p base=5" for multiple params.
export AMBER_JMH_EXTRA="${AMBER_JMH_EXTRA:-}"

# Optional: force a config-mismatched slot to rebaseline instead of being refused.
# One-time transition flag -- see Docs/SmellBenchPipline_docs/Update-3-tasks.md task 5.
export CONFIG_OVERRIDE="${CONFIG_OVERRIDE:-0}"

mkdir -p "${ROOT_DIR}/data" "${RUN_DIR}"

if [[ "${RUN_AMBER}" == "1" ]]; then
  log_head "run-benchmarks · ${SUT_NAME} · AMBER mode"
  log_info "config    : forks ${JMH_FORKS:-5} · AMBER decides warmup/measurement (model ${AMBER_MODEL:-oscnn})"
else
  log_head "run-benchmarks · ${SUT_NAME} · standard mode"
  log_info "config    : forks ${JMH_FORKS:-5} · warmup ${JMH_WARMUP_ITER:-3}×${JMH_WARMUP_TIME:-1s} · measure ${JMH_MEASURE_ITER:-5}×${JMH_MEASURE_TIME:-1s}"
fi
log_info "benchmarks: ${AMBER_INCLUDE_LABEL:-${AMBER_INCLUDE:-all}}"
log_info "logs      : $(rel "${RUN_LOG_DIR}")/"

# Pre-flight: verify AMBER server is reachable when RUN_AMBER=1
if [[ "${RUN_AMBER}" == "1" ]]; then
  AMBER_HOST="${AMBER_HOST:-localhost}"
  AMBER_PORT="${AMBER_PORT:-5001}"
  step_begin "AMBER server ${AMBER_HOST}:${AMBER_PORT}"
  if ! curl -sf --connect-timeout 3 "http://${AMBER_HOST}:${AMBER_PORT}/" > /dev/null 2>&1; then
    step_fail
    echo "      Start it with: cd AMBER/jpt_service && source venv/bin/activate && python service.py" >&2
    exit 1
  fi
  step_ok
fi

cd "${ROOT_DIR}"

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
    log_warn "skip ${name##*.}: config mismatch (forks ${bf}→${cf}, measurementIterations ${bmi}→${cmi}) — CONFIG_OVERRIDE=1 rebaselines"
  done <<< "${BLOCKED_INFO}"

  if [[ -z "${ORIGINAL_INCLUDE}" ]]; then
    log_err "config mismatch on an unfiltered run — nothing to narrow. Set CONFIG_OVERRIDE=1 or pass an explicit filter."
    exit 1
  fi

  BLOCKED_JOINED="$(IFS='|'; echo "${BLOCKED_NAMES[*]}")"
  NARROWED="$(python "${ROOT_DIR}/tools/bootstrap/config_guard.py" --narrow "${ORIGINAL_INCLUDE}" "${BLOCKED_JOINED}")"

  if [[ -z "${NARROWED}" ]]; then
    log_err "every benchmark in scope has a config mismatch — nothing left to run."
    exit 1
  fi

  export AMBER_INCLUDE="${NARROWED}"
  AMBER_INCLUDE_LABEL="${NARROWED} (skipped ${#BLOCKED_NAMES[@]} mismatched)"
  log_info "benchmarks: ${AMBER_INCLUDE_LABEL}"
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
cfg_fail() { log_err "$1 not found: $2 (check suts/${SUT_NAME}.env)"; exit 1; }
[[ -d "${SUT_DIR}" ]] || cfg_fail SUT_GIT_DIR "${SUT_DIR}"
[[ -d "${SUT_DIR}/${SUT_BENCH_MODULE}" ]] || cfg_fail SUT_BENCH_MODULE "${SUT_DIR}/${SUT_BENCH_MODULE}"

# 0) Restore generated benchmarks from runs/<sut>/benchmarks/ (a fresh SUT clone, e.g. CI, has none).
source "${ROOT_DIR}/scripts/lib/bench_store.sh"
bench_store_pull

# 0b) Stop before the build when a benchmark file is still the output of a failed genbench:
# javac compiles every file of the module, so one broken file fails the whole run later.
# A file is "failed output" when its latest riepilogo.json status is not SUCCESS and its
# content equals that run's original.java / check<N>.java (an older good copy is fine).
BAD_BENCH="$(PYTHONIOENCODING=utf-8 python - "${SUT_GEN_DIR}/riepilogo.json" "${ROOT_DIR}" \
  "$(cd "${SUT_DIR}" && pwd)/${SUT_BENCH_MODULE:+${SUT_BENCH_MODULE}/}src/main/java" "${SUT_BENCH_STORE}" <<'PYEOF' || true
import glob, json, os, sys
summary, root, src, store = sys.argv[1:5]
try:
    entries = json.load(open(summary, encoding="utf-8"))
except (OSError, ValueError):
    sys.exit(0)
latest = {}
for e in entries:          # later entries win (riepilogo keeps one per bench class anyway)
    latest[e.get("bench_class")] = e
read = lambda p: open(p, "rb").read()
for cls, e in latest.items():
    if not cls or e.get("status") == "SUCCESS":
        continue
    files = glob.glob(os.path.join(src, "**", cls + ".java"), recursive=True)
    files += glob.glob(os.path.join(store, "**", cls + ".java"), recursive=True)   # pull would restore it
    if not files:
        continue
    logs = os.path.join(root, e.get("logs", ""))
    failed = [read(p) for p in glob.glob(os.path.join(logs, "original.java")) + glob.glob(os.path.join(logs, "check*.java"))]
    bad = [f for f in files if read(f) in failed]
    if bad:
        rels = " ".join('"' + os.path.relpath(f, root).replace(os.sep, "/") + '"' for f in bad)
        print(f"{cls}\t{e.get('status')}\t{e.get('method_id', '')}\t{e.get('logs', '')}\t{rels}")
PYEOF
)"
if [[ -n "${BAD_BENCH}" ]]; then
  log_err "benchmark(s) left by a failed genbench — they would break the compile of every benchmark:"
  while IFS=$'\t' read -r cls status mid logs files; do
    echo "        ${cls}  (genbench ${status}, logs: ${logs})" >&2
    echo "          remove it : rm ${files}" >&2
    echo "          then      : METHOD='${mid}' genbench   (or skip the method)" >&2
  done <<< "${BAD_BENCH}"
  exit 1
fi

# 1) Build the checked-out SUT with its own build tool and SUT_BUILD_CMD (word-split on purpose).
build_sut() {
  case "${SUT_BUILD_TOOL}" in
    maven)
      # Stale maven-status caches break on the non-ASCII path, so drop them.
      rm -rf "${SUT_DIR}"/target/maven-status "${SUT_DIR}"/*/target/maven-status
      (cd "${SUT_DIR}" && MAVEN_OPTS="${MAVEN_OPTS:-} -Dfile.encoding=UTF-8" "${MVNW}" ${SUT_BUILD_CMD}) ;;
    gradle) (cd "${SUT_DIR}" && "${GRADLEW}" ${SUT_BUILD_CMD}) ;;
  esac
}
case "${SUT_BUILD_TOOL}" in
  maven|gradle) run_step "build SUT (${SUT_BUILD_TOOL})" "${RUN_LOG_DIR}/build-sut.log" build_sut ;;
  none)         log_info "build SUT : skipped (SUT_BUILD_TOOL=none, using existing classes)" ;;
  *)            log_err "unknown SUT_BUILD_TOOL '${SUT_BUILD_TOOL}' (maven|gradle|none)"; exit 1 ;;
esac
[[ -d "${SUT_DIR}/${SUT_CLASSES_DIR}" ]] || cfg_fail SUT_CLASSES_DIR "${SUT_DIR}/${SUT_CLASSES_DIR}"

AMBER_CORE="$(winpath "${ROOT_DIR}/tools/jars/jmh-core-1.37-all.jar")"
AMBER_PROC="$(winpath "${ROOT_DIR}/tools/jars/jmh-generator-annprocess-1.37-amber.jar")"
CP="${AMBER_CORE}${SEP}$(winpath "${SUT_DIR}/${SUT_CLASSES_DIR}")"
# Third-party jars the benchmarks need, one path per line: the benchmark module's own
# dependencies, plus sut_extra_cp() from suts/<name>.env when defined (lib/sut_classpath.sh).
source "${ROOT_DIR}/scripts/lib/sut_classpath.sh"
EXTRA_JARS=""
if [[ "${SUT_BUILD_TOOL}" == none ]] && ! declare -F sut_extra_cp >/dev/null; then
  log_info "classpath : SUT_BUILD_TOOL=none and no sut_extra_cp() — only SUT classes"
else
  step_begin "resolve classpath (${SUT_BENCH_MODULE:-${SUT_MODULE:-root}})"
  CP_LOG="${RUN_LOG_DIR}/classpath.log"
  EXTRA_JARS="$(sut_bench_cp "${SEP}" 2> "${CP_LOG}")" \
    || { step_fail "${CP_LOG}"; echo "      Check the module's build file, or add sut_extra_cp() in suts/${SUT_NAME}.env" >&2; exit 1; }
  echo "${EXTRA_JARS}" >> "${CP_LOG}"
  step_ok "${CP_LOG}"
fi
while IFS= read -r jar; do [[ -n "$jar" ]] && CP+="${SEP}$(winpath "$jar")"; done <<< "${EXTRA_JARS}"

# 2) Compile benchmarks with the AMBER annotation processor (stock one -> "unexpected tag = I").
#    Fresh output dir each run so no stale BenchmarkList entries survive.
rm -rf "${JMH_OUT}" && mkdir -p "${JMH_OUT}"
find "${BENCH_SRC}" -name '*.java' | while read -r f; do echo "\"$(winpath "$f")\""; done > "${JMH_OUT}/sources.txt"
compile_benchmarks() {
  javac -nowarn --release 17 -encoding UTF-8 \
    -cp "${CP}" -processorpath "${AMBER_PROC}${SEP}${AMBER_CORE}" \
    -d "$(winpath "${JMH_OUT}")" "@$(winpath "${JMH_OUT}/sources.txt")"
}
run_step "compile benchmarks ($(wc -l < "${JMH_OUT}/sources.txt" | tr -d ' ') files)" "${RUN_LOG_DIR}/javac.log" compile_benchmarks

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

# jmh_progress: reads JMH's output and prints one line per benchmark, its score,
# and failures. The full output is kept in jmh.log (LOG_LEVEL=debug shows it all).
jmh_progress() {
  local line name="" params="" progress="" shown=0 want_result=0
  while IFS= read -r line; do
    line="${line%$'\r'}"
    if [[ "${LOG_LEVEL}" == debug ]]; then echo "${line}"; continue; fi
    case "${line}" in
      "# Benchmark: "*)
        name="${line#\# Benchmark: }"; name="${name%.*}"; name="${name##*.}.${line##*.}"
        params=""; shown=0 ;;
      "# Parameters: "*) params=" ${line#\# Parameters: }" ;;
      "# Run progress: "*)
        progress="${line#\# Run progress: }"; progress="${progress/ complete,/ ·}" ;;
      *"<failure>"*)
        echo "[$(ts)]     ${C_RED}✖ failure${C_RESET} $(dim "(details in jmh.log)")" ;;
      "# Fork: "*|"# Warmup Iteration"*)
        if (( ! shown )) && [[ -n "${name}" ]]; then
          echo "[$(ts)]   ${C_CYAN}▶${C_RESET} ${name}${params} $(dim "(${progress})")"
          shown=1
        fi ;;
      "Result \""*) want_result=1 ;;
      *)
        if (( want_result )) && [[ -n "${line// /}" ]]; then
          local score="${line#"${line%%[! ]*}"}"; score="${score%% \[*}"; score="${score/±(99.9%)/±}"
          echo "[$(ts)]     ${C_GREEN}✔${C_RESET} ${score}"
          want_result=0
        fi ;;
    esac
  done
}

rm -f "${OUTFILE}"  # so the existence check below can't pass on a stale result
JMH_LOG="${RUN_LOG_DIR}/jmh.log"
log_head "JMH run $(dim "(full output → $(rel "${JMH_LOG}"))")"
STEP_LABEL="JMH run"; STEP_START=$SECONDS
set +e
java -cp "$(winpath "${JMH_OUT}")${SEP}${CP}" org.openjdk.jmh.Main \
  ${AMBER_INCLUDE:+"${AMBER_INCLUDE}"} "${JMH_ARGS[@]}" 2>&1 | tee "${JMH_LOG}" | jmh_progress
JMH_RC=${PIPESTATUS[0]}
set -e

if (( JMH_RC != 0 )) || [[ ! -f "${OUTFILE}" ]]; then
  log_err "JMH run failed (exit ${JMH_RC}, $(fmt_secs $((SECONDS - STEP_START)))) — no $(rel "${OUTFILE}") → $(rel "${JMH_LOG}")"
  log_tail "${JMH_LOG}"
  exit 1
fi
log_ok "JMH run done ($(fmt_secs $((SECONDS - STEP_START)))) → $(rel "${OUTFILE}")"

TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
SHA="$(git -C "${ROOT_DIR}" rev-parse --short HEAD 2>/dev/null || echo "unknown")"
# SUT version that was measured (Task 5); scores are only comparable per SUT commit.
SUT_SHA="$(git -C "${SUT_GIT_DIR:-${SUT_DIR}}" rev-parse --short HEAD 2>/dev/null || echo "unknown")"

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
log_info "stamped sut_commit_id=${SUT_SHA} on $(rel "${OUTFILE}")"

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
VERDICT_MSGS="$(python - "${ARCH}" "${CONFIG_VERDICTS}" "${COMPARABLE}" <<'PYEOF'
import json, sys
sys.stdout.reconfigure(encoding="utf-8")  # → and — in the messages (Windows default is cp1252)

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

# One message per flagged slot on stdout; the shell prints them as warnings.
for v in verdicts:
    short = ".".join(v["benchmark"].split(".")[-2:])
    change = (f"forks {v['best_forks']}→{v['curr_forks']}, "
              f"measurementIterations {v['best_measurementIterations']}→{v['curr_measurementIterations']}")
    if v["verdict"] == "CONFIG_MISMATCH":
        print(f"CONFIG_MISMATCH {short} ({change}) — not compared, best-result untouched")
    elif v["verdict"] == "REBASELINED":
        print(f"REBASELINED {short} ({change}) — not compared, best-result takes the new config")
PYEOF
)"
while IFS= read -r msg; do if [[ -n "${msg}" ]]; then log_warn "${msg}"; fi; done <<< "${VERDICT_MSGS}"

# Hierarchical bootstrap comparison: current vs all-time best
# Snapshots are kept as historical archives but are no longer the comparison reference.
COMPARABLE_COUNT="$(python -c "
import json, sys
with open(sys.argv[1], encoding='utf-8-sig') as f:
    print(len(json.load(f)))
" "${COMPARABLE}")"

# make_dashboard <added|modified> [bootstrap json]: writes NEW_DASHBOARD (output in
# dashboard.log). Failure is non-fatal: the previous dashboard is kept.
make_dashboard() {
  local kind="$1" bootstrap="${2:-}" file="${RUN_LOG_DIR}/dashboard.log"
  step_begin "dashboard"
  if bash "${ROOT_DIR}/tools/dashboard/generate_dashboard.sh" \
       --kind "${kind}" \
       --bench-dir "${RUN_DIR}" \
       --json "${ARCH}" \
       --out "${NEW_DASHBOARD}" \
       --sha "${SHA}" \
       --ts "${TIMESTAMP}" \
       --prod "${DASHBOARD_PROD}" \
       --test "${DASHBOARD_TEST}" \
       --verdicts-json "${CONFIG_VERDICTS}" \
       ${bootstrap:+--bootstrap-json "${bootstrap}"} > "${file}" 2>&1; then
    DASHBOARD_OK=1
    step_ok "${NEW_DASHBOARD}"
  else
    step_fail "${file}"
    log_warn "previous dashboard kept (non-fatal)"
  fi
}

BOOTSTRAP_OUT=""
BEST_EXISTED=0; [[ -f "${BEST_FILE}" ]] && BEST_EXISTED=1
if [[ -f "${BEST_FILE}" && "${COMPARABLE_COUNT}" -gt 0 ]]; then
  # Hierarchical bootstrap comparison: current vs all-time best (non-fatal).
  BOOTSTRAP_OUT="${RUN_DIR}/bootstrap_latest.json"
  BOOTSTRAP_LOG="${RUN_LOG_DIR}/bootstrap.log"
  step_begin "compare vs best-result"
  if python "${ROOT_DIR}/tools/bootstrap/hierarchical_bootstrap_compare.py" \
       "${BEST_FILE}" "${COMPARABLE}" > "${BOOTSTRAP_OUT}" 2> "${BOOTSTRAP_LOG}"; then
    step_ok "${BOOTSTRAP_OUT}"
  else
    step_fail "${BOOTSTRAP_LOG}"
    log_warn "dashboard will have no comparison (non-fatal)"
    BOOTSTRAP_OUT=""
  fi
  make_dashboard modified "${BOOTSTRAP_OUT}"
elif [[ -f "${BEST_FILE}" ]]; then
  log_info "compare   : skipped — every benchmark was CONFIG_MISMATCH, nothing comparable"
  make_dashboard modified
else
  log_info "compare   : skipped — no best result yet (first run)"
  make_dashboard added
fi

# Remove previous dashboards only after the new one was successfully generated.
# If generation failed, old dashboards are preserved as fallback.
if [[ "${DASHBOARD_OK}" -eq 1 && ${#OLD_DASHBOARDS[@]} -gt 0 ]]; then
  for old in "${OLD_DASHBOARDS[@]}"; do
    [[ -f "$old" ]] && rm -f "$old"
  done
  log_info "removed ${#OLD_DASHBOARDS[@]} old dashboard(s)"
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
BEST_MSG="$(python - "${OUTFILE}" "${BEST_FILE}" "${SHA}" "${CONFIG_VERDICTS}" <<'PYEOF'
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
    parts.append(f"{updated} new best score")
if rebaselined:
    parts.append(f"{rebaselined} rebaselined")
if kept:
    parts.append(f"{kept} kept (old score better)")
if refused:
    parts.append(f"{refused} refused (CONFIG_MISMATCH)")
# One short line for the shell's final summary.
state = "updated" if (added or updated or rebaselined) else "unchanged"
print(f"{state}" + (f" ({', '.join(parts)})" if parts else ""))
PYEOF
)"

# --- Final summary: one line per benchmark result, then the totals ---
# One line per result: score, then the real statistical comparison with best-result.json
# (the bootstrap verdict also shown in the dashboard), so the screen and the dashboard agree.
RESULTS="$(C_GREEN="${C_GREEN}" C_RED="${C_RED}" C_YELLOW="${C_YELLOW}" C_DIM="${C_DIM}" C_RESET="${C_RESET}" \
  python - "${OUTFILE}" "${BOOTSTRAP_OUT:-}" "${CONFIG_VERDICTS}" "${BEST_EXISTED}" <<'PYEOF'
import json, math, os, sys
sys.stdout.reconfigure(encoding="utf-8")  # ± → (Windows default is cp1252)
curr_path, boot_path, verdicts_path, best_existed = sys.argv[1:5]
E = os.environ
def c(name, text): return f"{E.get(name, '')}{text}{E.get('C_RESET', '')}"

def load(path):
    try:
        with open(path, encoding="utf-8-sig") as f:
            return json.load(f)
    except (OSError, ValueError):
        return []

data = [e for e in load(curr_path) if isinstance(e, dict) and e.get("benchmark")]
boot = {b.get("benchmark"): b for b in load(boot_path) if isinstance(b, dict)} if boot_path else {}
flagged = {v.get("benchmark"): v.get("verdict") for v in load(verdicts_path)
           if isinstance(v, dict) and v.get("verdict") in ("CONFIG_MISMATCH", "REBASELINED")}

def stats(e):
    """The statistical verdict against best-result.json, as one short coloured text."""
    bench = e["benchmark"]
    if bench in flagged:
        return c("C_DIM", f"not compared ({flagged[bench].lower()})")
    b = boot.get(bench)
    if b is None:
        return c("C_DIM", "no baseline yet (first result)" if best_existed != "1" or not boot_path
                 else "not compared")
    d = b.get("delta_pct")
    delta = f"{d:+.1f}%" if isinstance(d, (int, float)) and math.isfinite(d) else "?"
    verdict = b.get("verdict")
    if verdict == "INSUFFICIENT_DATA":
        return c("C_YELLOW", f"insufficient data ({delta}, n={b.get('n_prev', 0)}/{b.get('n_curr', 0)}, need ≥10 each)")
    p = b.get("p_value")
    pv = ("p<0.001" if p < 0.001 else f"p={p:.3f}") if isinstance(p, (int, float)) else "p=?"
    if verdict == "NOT_SIGNIFICANT":
        return c("C_DIM", f"no significant change ({delta}, {pv})")
    # SIGNIFICANT: higher is better for thrpt, lower for avgt/sample/ss.
    higher_better = e.get("mode") == "thrpt"
    faster = (d > 0) == higher_better if isinstance(d, (int, float)) else None
    if faster is None:
        return f"significant ({delta}, {pv})"
    return c("C_GREEN", f"significantly faster ({delta}, {pv})") if faster \
        else c("C_RED", f"significantly SLOWER ({delta}, {pv})")

rows = []
for e in data:
    name = ".".join(e["benchmark"].split(".")[-2:])
    params = e.get("params") or {}
    if params:
        name += " (" + ", ".join(f"{k}={v}" for k, v in params.items()) + ")"
    m = e.get("primaryMetric") or {}
    try:
        s, err = float(m["score"]), float(m["scoreError"])
        fmt = (lambda x: f"{x:,.0f}") if abs(s) >= 1000 else (lambda x: f"{x:.3f}")
        score = fmt(s) if err != err else f"{fmt(s)} ± {fmt(err)}"  # err != err: NaN (1 iteration)
    except Exception:
        score = str(m.get("score", "?"))
    rows.append((name, e.get("mode", ""), f"{score} {m.get('scoreUnit', '')}", stats(e)))
w_name = max((len(r[0]) for r in rows), default=0)
w_score = max((len(r[2]) for r in rows), default=0)
print(len(rows))
for name, mode, score, verdict in rows:
    print(f"{name.ljust(w_name)}  {mode:<6} {score.ljust(w_score)}  → {verdict}")
PYEOF
)"
RESULT_COUNT="$(head -n 1 <<< "${RESULTS}")"

echo
log_ok "Done in $(fmt_secs $((SECONDS - RUN_START))) — ${RESULT_COUNT} result(s) · best-result ${BEST_MSG}"
tail -n +2 <<< "${RESULTS}" | while IFS= read -r row; do if [[ -n "${row}" ]]; then echo "           ${row}"; fi; done
if [[ "${DASHBOARD_OK}" -eq 1 ]]; then echo "           $(dim "dashboard: $(rel "${NEW_DASHBOARD}")")"; fi
echo "           $(dim "logs     : $(rel "${RUN_LOG_DIR}")/")"
