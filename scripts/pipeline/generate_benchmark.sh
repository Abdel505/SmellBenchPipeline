#!/bin/bash
#: Usage: bash scripts/pipeline/generate_benchmark.sh <java_source_file> <method_id>   (shortcut: genbench)
#:        METHOD='<method id>' bash scripts/pipeline/generate_benchmark.sh   (file from 1-detect/applicability-targets.json)
#: Asks the Chat2Benchmark v3 LLM (tools/jars/chat2benchmark-v3.jar) for a JMH benchmark of one
#: method (1 generation + up to 5 fix-mode rounds), moves it from the production module's src/jmh/java to the
#: SUT benchmark module (production class's package), then checks it: compile, method-target
#: check and a short JMH run (-f 0 -i 1 -wi 0 -bm ss -foe true). Logs per method in
#: runs/<sut>/3-generate/generation-logs/<BenchClass>/, summary in runs/<sut>/3-generate/riepilogo.json.
#:
#: Needs in .env: BENCH_API_KEY, BENCH_ENDPOINT (optional BENCH_MODEL); without them it uses
#: LLM_API_KEY, LLM_ENDPOINT, LLM_MODEL (the smell check's settings)
#:
#: Commands:
#:   genbench sut/raphw/byte-buddy/byte-buddy-dep/src/main/java/net/bytebuddy/dynamic/loading/ClassLoadingStrategy.java 'opened()'
#:   genbench <file.java> 'load(ClassLoader,Map)'   # overloads: quote the param-qualified id
#:   genbench <file.java> getJavaVersion            # bare name also works
#:   METHOD='latest()' genbench                     # a changed method of this commit (run detect first)
set -euo pipefail

# -h / --help prints the "#:" block above and exits.
source "$(dirname "$0")/../lib/help.sh"
maybe_show_help "${1:-}"

# --- Load local secrets if .env exists ---
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
if [[ -f "${ROOT_DIR}/.env" ]]; then
  set -o allexport
  source "${ROOT_DIR}/.env"
  set +o allexport
fi
# Screen log: one line per step; v3, Maven and JMH output go to the generation logs.
source "${ROOT_DIR}/scripts/lib/log.sh"

# --- METHOD='<method id>' (as for smells, matrix and runbench) ---
# With no arguments, the file comes from detect's 1-detect/applicability-targets.json (the
# changed methods of this commit). Explicit arguments win: matrix passes them while METHOD is set.
METHOD="$(echo "${METHOD:-}" | xargs)"
if [[ $# -eq 0 && -n "${METHOD}" ]]; then
  source "${ROOT_DIR}/scripts/lib/sut_config.sh"
  load_sut || exit 1
  TARGETS_JSON="${SUT_DETECT_DIR}/applicability-targets.json"
  [[ -f "$TARGETS_JSON" ]] || { log_err "no $(rel "$TARGETS_JSON") — run detect first, or: genbench <file.java> '${METHOD}'"; exit 1; }
  # One "file<TAB>method id" line per match: the exact id, or else a bare name ("latest", "Bar.run").
  MATCHES="$(PYTHONIOENCODING=utf-8 python - "$TARGETS_JSON" "$METHOD" <<'PYEOF'
import json, sys
targets, want = json.load(open(sys.argv[1], encoding="utf-8")), sys.argv[2]
pairs = [(f, m) for f, t in targets.items() for m in t.get("methods", [])]
hits = [p for p in pairs if p[1] == want] or [p for p in pairs if p[1].split("(")[0] == want]
for f, m in hits:
    print(f"{f}\t{m}")
PYEOF
)"
  N_MATCHES="$(grep -c . <<< "${MATCHES}" || true)"
  if [[ "${N_MATCHES}" == 0 ]]; then
    log_err "METHOD='${METHOD}' is not a changed method of this commit ($(rel "$TARGETS_JSON"))"
    echo "      Use the exact id from detect / pick, or: genbench <file.java> '${METHOD}'" >&2
    exit 1
  elif (( N_MATCHES > 1 )); then
    log_err "METHOD='${METHOD}' matches ${N_MATCHES} methods — run one of them:"
    while IFS=$'\t' read -r f m; do echo "        genbench \"${f}\" '${m}'" >&2; done <<< "${MATCHES}"
    exit 1
  fi
  IFS=$'\t' read -r MATCH_FILE MATCH_ID <<< "${MATCHES}"
  log_info "METHOD='${METHOD}' → ${MATCH_FILE##*/} :: ${MATCH_ID}"
  set -- "${MATCH_FILE}" "${MATCH_ID}"
fi

# --- Args validation ---
if [[ $# -ne 2 ]]; then
  echo "Usage: $0 <java_source_file> <method_name>   or   METHOD='<method id>' $0"
  echo "  Example: $0 sut/raphw/byte-buddy/byte-buddy-dep/src/main/java/net/bytebuddy/ClassFileVersion.java getJavaVersion"
  echo "  Example (overloaded): $0 .../ClassFileVersion.java 'ofMinorMajor(int,int)'"
  exit 1
fi

# --- Env validation ---
# Chat2Benchmark's own BENCH_* settings when set (e.g. in a local .env); otherwise the
# smell check's LLM_* ones (same OpenAI-style API) — CI passes only LLM_*.
BENCH_API_KEY="${BENCH_API_KEY:-${LLM_API_KEY:-}}"
BENCH_ENDPOINT="${BENCH_ENDPOINT:-${LLM_ENDPOINT:-}}"
BENCH_MODEL="${BENCH_MODEL:-${LLM_MODEL:-}}"
: "${BENCH_API_KEY:?BENCH_API_KEY or LLM_API_KEY is required}"
: "${BENCH_ENDPOINT:?BENCH_ENDPOINT or LLM_ENDPOINT is required}"

# Stored benchmarks must be in the SUT before compiling (skip if the caller already pulled).
source "${ROOT_DIR}/scripts/lib/bench_store.sh"
[[ -n "${BENCH_STORE_PULLED:-}" ]] || bench_store_pull

# Build wrappers: .cmd/.bat on Windows (Git Bash), plain scripts elsewhere (CI).
# Windows java/javac need C:/... paths and ';' as classpath separator.
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) MVNW="./mvnw.cmd"; GRADLEW="./gradlew.bat"; winpath() { local p; p="$(cygpath -m "$1")"; echo "${p#//\?/}"; }; SEP=";" ;;   # drop the //?/ long-path prefix: Java rejects it
  *)                    MVNW="./mvnw";     GRADLEW="./gradlew";     winpath() { echo "$1"; };       SEP=":" ;;
esac

# --- Java (Flink notes: v3 needs Java 17+; read javac/JMH output as UTF-8) ---
# v3, javac and the short JMH run use the same JDK as Maven: JAVA_HOME when set
# (e.g. from .env), otherwise the java on PATH. v3's classes are Java 17 (major 61).
if [[ -n "${JAVA_HOME:-}" && -x "${JAVA_HOME}/bin/java" ]]; then
  JAVA_BIN="${JAVA_HOME}/bin/java"; JAVAC_BIN="${JAVA_HOME}/bin/javac"
else
  JAVA_BIN="java"; JAVAC_BIN="javac"
fi
JAVA_MAJOR="$("$JAVA_BIN" -version 2>&1 | sed -n '1s/^[^"]*"\([0-9]*\).*/\1/p')"
if [[ -z "$JAVA_MAJOR" || "$JAVA_MAJOR" -lt 17 ]]; then
  log_err "Chat2Benchmark v3 needs Java 17 or newer, but ${JAVA_BIN} is Java '${JAVA_MAJOR:-unknown}'. Set JAVA_HOME to a JDK 17+."
  exit 1
fi
# On Windows the JVM otherwise prints in the code page (e.g. "Università" becomes
# invalid UTF-8) and v3 fails reading the error text. Old (sun.*) and new
# (JDK 19+) property names, so it works on every JDK 17+.
JAVA_UTF8=(-Dfile.encoding=UTF-8 -Dsun.stdout.encoding=UTF-8 -Dsun.stderr.encoding=UTF-8
           -Dstdout.encoding=UTF-8 -Dstderr.encoding=UTF-8)
export MAVEN_OPTS="${MAVEN_OPTS:-} ${JAVA_UTF8[*]}"

# Maven's incremental-build cache (target/maven-status/**/*.lst) lists source
# paths. One written by a build WITHOUT UTF-8 holds "Università" in the Windows
# code page, and a UTF-8 build then fails reading it ("Error reading old mojo
# status ... Input length = 1"). Only such caches are removed: that module is
# recompiled once, and its new cache is UTF-8. (run_benchmarks.sh removes all of
# them on every build instead, which here would mean a full rebuild per check.)
drop_non_utf8_maven_status() {
  # <root or module>/target/maven-status/<plugin>/<goal>/<execution>/*.lst
  local lst
  for lst in "${SUT_GIT_DIR}"/target/maven-status/*/*/*/*.lst "${SUT_GIT_DIR}"/*/target/maven-status/*/*/*/*.lst; do
    [[ -f "$lst" ]] || continue
    iconv -f UTF-8 -t UTF-8 "$lst" >/dev/null 2>&1 || rm -rf "${lst%%/maven-status/*}/maven-status"
  done
}

# Compile the SUT's benchmark module (SUT_BENCH_MODULE) with the SUT's build tool, to validate a benchmark.
compile_bench_module() {
  case "${SUT_BUILD_TOOL}" in
    maven)  drop_non_utf8_maven_status
            (cd "${SUT_GIT_DIR}" && "$MVNW" -q ${SUT_BENCH_MODULE:+-pl "${SUT_BENCH_MODULE}"} -am compile) ;;
    gradle) (cd "${SUT_GIT_DIR}" && "$GRADLEW" -q "${SUT_BENCH_MODULE:+:${SUT_BENCH_MODULE//\//:}}:compileJava") ;;
    *)      echo "compile_bench_module: SUT_BUILD_TOOL '${SUT_BUILD_TOOL}' can't compile benchmarks (maven|gradle)"; return 1 ;;
  esac
}

# --- Path derivation ---
SOURCE_FILE="$(realpath "$1")"
if [[ ! -f "$SOURCE_FILE" ]]; then
  log_err "source file not found: $SOURCE_FILE"
  exit 1
fi

# $2 may be a bare method name ("getJavaVersion") or the parameter-qualified
# identifier produced by the AST pipeline ("methodName(paramType1,paramType2)").
# METHOD is the bare name — the only thing that actually appears as a call in
# generated Java source, so it's what's used for the Chat2Benchmark request and
# the method-target validation. METHOD_ID keeps the full qualified identifier
# (when present) so overloaded methods still get distinct BENCH_CLASS names.
# Nested classes and constructors (method ids from ast-generator.jar, see
# split_method_entry in lib/bench_naming.sh): "Bar.run(int)" calls run(...),
# "<init>(int)" / "Bar.<init>(int)" calls new Foo(...) / new Bar(...).
METHOD_ID="$2"
CLASS_NAME="$(basename "$SOURCE_FILE" .java)"

# Sanitize the (possibly parameter-qualified) method identifier into a valid
# Java identifier suffix for BENCH_CLASS — parens/commas aren't legal in a
# Java identifier. Shared with update_coverage_matrix.sh so both scripts
# agree on the same BENCH_CLASS name for a given method_id (see Update-3
# item 8 — they used to disagree for overloads).
source "${ROOT_DIR}/scripts/lib/bench_naming.sh"
METHOD="$(method_call_name "$METHOD_ID" "$CLASS_NAME")"      # what a call looks like: run(  / new Bar(
METHOD_LABEL="$(method_label "$METHOD_ID" "$CLASS_NAME")"    # for the LLM: "constructor Foo.Bar(int)"
case "$METHOD_LABEL" in                                       # for the fix-mode error text
  constructor*)          TARGET_DESC="the ${METHOD_LABEL}" ;;
  "${CLASS_NAME}."*)     TARGET_DESC="${METHOD_LABEL}" ;;
  *)                     TARGET_DESC="${CLASS_NAME}.${METHOD_LABEL}" ;;
esac
METHOD_ID_SAFE="$(sanitize_method_id "$METHOD_ID")"

# Per-method bench class and target file — lands in the real Byte Buddy
# benchmark module (Maven), not the demo app's test tree, and in the SAME
# PACKAGE as the production class (see bench_dir_for in bench_naming.sh), so
# the benchmark can use protected / package-private types of that package.
BENCH_CLASS="${CLASS_NAME}Benchmark_${METHOD_ID_SAFE}"
PACKAGE_NAME="$(bench_package_for "$SOURCE_FILE")"
TARGET_DIR="$(bench_dir_for "$SOURCE_FILE")"
TARGET="${TARGET_DIR}/${BENCH_CLASS}.java"
# Chat2Benchmark v3.0 (has -fix, no -out).
JAR="$(realpath "tools/jars/chat2benchmark-v3.jar")"
BENCH_MODEL="${BENCH_MODEL:-llama-3.3-70b-versatile}"
# One generation, then up to MAX_FIXES rounds of v3 fix mode (-fix) on the same
# file with the error text, as in the Flink notes. No hand-made code fixes.
MAX_FIXES=5

# --- Convert WSL path to Windows path for Java on Windows ---
# WSL mounts drives as /c/, /d/, etc. Windows JRE turns /c/... into \c\... (no drive letter).
# We convert /c/foo -> C:/foo so Files.readString() resolves correctly.
to_win_path() {
  local path="$1"
  if [[ "$path" =~ ^/([a-zA-Z])/(.*) ]]; then
    echo "${BASH_REMATCH[1]^^}:/${BASH_REMATCH[2]}"
  else
    echo "$path"
  fi
}
SOURCE_FILE_WIN="$(to_win_path "$SOURCE_FILE")"

# Chat2Benchmark v3 has no -out: it always writes next to the source, replacing
# "/main/" with "/jmh/" and ".java" with "Benchmark.java" in the source path
# (BenchmarkFileWriter.writeBenchmark), e.g.
#   byte-buddy-dep/src/main/java/net/bytebuddy/ClassFileVersion.java
#   -> byte-buddy-dep/src/jmh/java/net/bytebuddy/ClassFileVersionBenchmark.java
# That is inside the PRODUCTION module, so the file is moved automatically to the
# benchmark module (TARGET) right after the generation, and nothing may be
# left behind there (see cleanup_c2b_output). The rule only works on a path with
# forward slashes, which SOURCE_FILE_WIN ("C:/...") has.
C2B_OUTPUT="${SOURCE_FILE//\/main\//\/jmh\/}"
C2B_OUTPUT="${C2B_OUTPUT%.java}Benchmark.java"
C2B_JMH_ROOT="${C2B_OUTPUT%%/src/jmh/*}/src/jmh"   # the src/jmh tree v3 creates
# v3 would overwrite, and the cleanup below delete, a real SUT file at that path.
if [[ -f "$C2B_OUTPUT" ]] && git -C "$(dirname "$C2B_OUTPUT")" ls-files --error-unmatch "$C2B_OUTPUT" >/dev/null 2>&1; then
  log_err "$(rel "$C2B_OUTPUT") is a tracked SUT file; Chat2Benchmark v3 would overwrite it. Aborting."
  exit 1
fi
mkdir -p "$TARGET_DIR"

# Removes v3's output from the production module, plus the empty folders v3
# created for it, so the SUT build never sees a benchmark there and nothing is
# committed to the SUT repo by mistake. Non-empty folders are left alone.
cleanup_c2b_output() {
  rm -f "$C2B_OUTPUT"
  [[ -d "$C2B_JMH_ROOT" ]] && find "$C2B_JMH_ROOT" -depth -type d -empty -delete 2>/dev/null
  return 0
}

# --- Input JSON (single method) ---
# NOTE: deliberately a bare relative filename (created in $PWD), NOT an
# absolute POSIX path — unlike SOURCE_FILE/TARGET_DIR above, this path is
# handed to Java as-is, with no to_win_path conversion. A relative name
# resolves correctly for both the WSL shell and Windows java.exe; an
# absolute /tmp/... path would not.
INPUT_JSON="$(mktemp c2b_input_XXXXXX.json)"
trap 'rm -f "$INPUT_JSON"; cleanup_c2b_output' EXIT
# v3 puts the method string into the prompt as is, so nested-class members and
# constructors are named the Java way ("Foo.Bar.run(int)", "constructor Foo(int)");
# a plain method's label is its method id.
printf '{ "%s": ["%s"] }\n' "$SOURCE_FILE_WIN" "$METHOD_LABEL" > "$INPUT_JSON"

# --- Method-target validation (benchmark_calls_target() and its helpers) ---
# Lives in scripts/lib/benchmark_validation.sh so it can also be driven
# standalone via scripts/pipeline/validate_benchmark.sh, independent of a full
# generation attempt.
source "${ROOT_DIR}/scripts/lib/benchmark_validation.sh"

# --- Logs (Flink notes) ---
# Per method, in runs/<sut>/3-generate/generation-logs/<BenchClass>/ (outside the
# Maven module, so never compiled), fresh for each run:
#   original.java                  the benchmark exactly as v3 generated it
#   check<N>.java                  the version checked in round N (after fix N, if N > 0)
#   check<N>_<reason>.error.txt    the error of a failed check, as sent to fix mode
#   check<N>_compile.log / check<N>_jmh.log   the full build / short JMH run output
#   v3_generate.log, v3_fix<N>.log Chat2Benchmark's own output (e.g. a crash)
#   final.java                     the benchmark that passed
# One entry per benchmark goes into runs/<sut>/3-generate/riepilogo.json.
# A benchmark that still fails at the end is also copied to rejected-benchmarks/.
LOG_DIR="${SUT_GEN_DIR}/generation-logs/${BENCH_CLASS}"
rm -rf "$LOG_DIR" && mkdir -p "$LOG_DIR"
REJECTED_DIR="${SUT_GEN_DIR}/rejected-benchmarks"
SUMMARY_FILE="${SUT_GEN_DIR}/riepilogo.json"
CHECKS=()          # "<round>:<result>" for every check, e.g. "0:compile" "1:pass"
SUMMARY_DONE=""

# Adds or replaces this benchmark's entry in riepilogo.json.
write_summary() {   # <status: SUCCESS|FAILED|NO_OUTPUT|ERROR>
  SUMMARY_DONE=1
  SUMMARY_STATUS="$1" SUMMARY_FILE_W="$(winpath "$SUMMARY_FILE")" \
  S_BENCH="$BENCH_CLASS" S_METHOD="$METHOD_ID" \
  S_SOURCE="$(winpath "$SOURCE_FILE")" S_SUT_DIR="$(winpath "$(realpath "$SUT_GIT_DIR")")" \
  S_LOGS="$(winpath "$(realpath "$LOG_DIR")")" S_ROOT="$(winpath "$ROOT_DIR")" \
  S_CHECKS="${CHECKS[*]:-}" S_MODEL="$BENCH_MODEL" S_SUT="${SUT_NAME:-}" \
  S_COMMIT="$(git -C "$SUT_GIT_DIR" rev-parse --short HEAD 2>/dev/null || echo unknown)" \
  python - <<'PYEOF' || log_warn "could not write riepilogo.json"
import json, os, datetime
e = os.environ
def rel(path, start):   # "/"-separated relative path; the path itself if not below start
    try:
        return os.path.relpath(path, start).replace(os.sep, "/")
    except ValueError:
        return path
path = e["SUMMARY_FILE_W"]
try:
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
except (FileNotFoundError, ValueError):
    data = []
checks = [{"round": int(r), "result": res}
          for r, res in (c.split(":", 1) for c in e["S_CHECKS"].split() if ":" in c)]
entry = {
    "bench_class": e["S_BENCH"], "method_id": e["S_METHOD"],
    "source": rel(e["S_SOURCE"], e["S_SUT_DIR"]),
    "sut": e["S_SUT"], "sut_commit": e["S_COMMIT"], "model": e["S_MODEL"],
    "status": e["SUMMARY_STATUS"],
    "fix_rounds": sum(1 for c in checks if c["round"] > 0),
    "checks": checks, "logs": rel(e["S_LOGS"], e["S_ROOT"]),
    "finished_at": datetime.datetime.now().isoformat(timespec="seconds"),
}
data = [d for d in data if d.get("bench_class") != entry["bench_class"]] + [entry]
with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
PYEOF
}

# The automatic step, the same for every benchmark (Flink notes): the package of
# the measured method and the class name <Class>Benchmark_<method>. Run after the
# generation and after every fix. \b keeps an already renamed
# "<Class>Benchmark_<method>" from being renamed a second time.
normalize_benchmark() {
  if grep -q "^package " "$TARGET"; then
    sed -i "0,/^package .*/s//package ${PACKAGE_NAME};/" "$TARGET"
  else
    { echo "package ${PACKAGE_NAME};"; echo ""; cat "$TARGET"; } > "${TARGET}.tmp" && mv "${TARGET}.tmp" "$TARGET"
  fi
  sed -i -E "s/\b${CLASS_NAME}Benchmark\b/${BENCH_CLASS}/g" "$TARGET"
}

# The useful part of a failed build for the LLM: error lines and javac's
# symbol/location details, without Maven's generic help footer. Absolute paths
# are cut to the package path (".../src/main/java/net/x/Y.java" -> "net/x/Y.java"):
# shorter for the LLM, and it drops folder names like "Università", which Maven
# prints in the Windows code page, not UTF-8.
compile_errors() {
  local errs
  errs="$(sed 's/\x1b\[[0-9;]*m//g' <<< "$1" \
    | grep -E '^\[ERROR\]|error:|^[[:space:]]+(symbol|location|required|found|reason)[[:space:]]*:' \
    | grep -vE 'Help 1\]|Re-run Maven|full stack trace|For more information|-> \[Help|^\[ERROR\][[:space:]]*$' \
    | sed -E 's#^(\[ERROR\][[:space:]]+).*/src/(main|jmh)/java/#\1#' \
    | head -80)"
  [[ -n "$errs" ]] && echo "$errs" || tail -80 <<< "$1"
}

# --- Short JMH run (Flink notes: -f 0 -i 1 -wi 0 -bm ss -foe true, timeout 180 s) ---
# Only proves the benchmark runs without an exception; it is not a measurement.
# Built like run_benchmarks.sh builds it (javac + the AMBER JMH annotation
# processor + jmh-core-1.37-all), so it passes here only if it can run there.
JMH_CHECK_DIR="${ROOT_DIR}/build/jmh-check/${BENCH_CLASS}"
JMH_CORE="$(winpath "${ROOT_DIR}/tools/jars/jmh-core-1.37-all.jar")"
JMH_PROC="$(winpath "${ROOT_DIR}/tools/jars/jmh-generator-annprocess-1.37-amber.jar")"
JMH_CHECK_TIMEOUT="${JMH_CHECK_TIMEOUT:-180}"
JMH_CHECK_CP=""    # resolved once, on the first short run
source "${ROOT_DIR}/scripts/lib/sut_classpath.sh"

# Classpath for the short run: jmh-core, the SUT classes and the benchmark module's
# third-party jars (sut_bench_cp, the same as run_benchmarks.sh). The SUT classes
# exist because the benchmark-module compile (-am) has just built them.
jmh_check_cp() {
  [[ -n "$JMH_CHECK_CP" ]] && return 0
  local extra="" jar
  extra="$(sut_bench_cp "${SEP}" 2>> "${LOG_DIR}/classpath.log")" || return 1
  JMH_CHECK_CP="${JMH_CORE}${SEP}$(winpath "${SUT_GIT_DIR}/${SUT_CLASSES_DIR}")"
  while IFS= read -r jar; do [[ -n "$jar" ]] && JMH_CHECK_CP+="${SEP}$(winpath "$jar")"; done <<< "$extra"
  return 0
}

# Returns 0 if the benchmark runs; otherwise sets CHECK_KIND / CHECK_ERROR.
short_jmh_run() {
  if ! jmh_check_cp; then
    CHECK_KIND="jmh-classpath"
    CHECK_ERROR="(pipeline) could not resolve the SUT classpath for the short JMH run"
    return 1
  fi
  rm -rf "$JMH_CHECK_DIR" && mkdir -p "$JMH_CHECK_DIR"
  local out rc=0 jmh_log="${LOG_DIR}/check${fix}_jmh.log"
  if ! out="$("$JAVAC_BIN" -J-Dfile.encoding=UTF-8 -nowarn --release 17 -encoding UTF-8 \
                -cp "$JMH_CHECK_CP" -processorpath "${JMH_PROC}${SEP}${JMH_CORE}" \
                -d "$(winpath "$JMH_CHECK_DIR")" "$(winpath "$TARGET")" 2>&1)"; then
    printf '%s\n' "$out" > "$jmh_log"
    CHECK_KIND="jmh-compile"
    CHECK_ERROR="$(compile_errors "$out")"
    return 1
  fi
  CHECK_PASSED+=" jmh-compile ✓"
  out="$(timeout "$JMH_CHECK_TIMEOUT" "$JAVA_BIN" "${JAVA_UTF8[@]}" \
           -cp "$(winpath "$JMH_CHECK_DIR")${SEP}${JMH_CHECK_CP}" org.openjdk.jmh.Main \
           "\\.${BENCH_CLASS}\\." -f 0 -i 1 -wi 0 -bm ss -foe true 2>&1)" || rc=$?
  printf '%s\n' "$out" > "$jmh_log"
  if (( rc == 124 )); then
    CHECK_KIND="jmh-timeout"
    CHECK_ERROR="The benchmark compiles, but one short JMH run (single shot, 1 iteration, no warm-up) did not finish within ${JMH_CHECK_TIMEOUT} seconds. Make each @Benchmark invocation, and the @Setup work, fast enough."
    return 1
  elif (( rc != 0 )) || grep -q '<failure>' <<< "$out"; then
    CHECK_KIND="jmh-run"
    CHECK_ERROR="The benchmark compiles, but it fails at runtime in a short JMH run (-f 0 -i 1 -wi 0 -bm ss -foe true):
$(grep -vE '^# |^$' <<< "$out" | sed -E 's#[^ ]*/src/(main|jmh)/java/##' | tail -60)"
    return 1
  elif ! grep -q "${BENCH_CLASS}\." <<< "$out"; then
    CHECK_KIND="jmh-run"
    CHECK_ERROR="The short JMH run found no @Benchmark method in ${BENCH_CLASS}. The class must contain at least one public @Benchmark method. JMH output: $(tail -5 <<< "$out")"
    return 1
  fi
  return 0
}

# Checks the benchmark at TARGET. Returns 0 if it passes; otherwise sets
# CHECK_KIND (short reason) and CHECK_ERROR (text for fix mode) and returns 1.
check_benchmark() {
  CHECK_KIND=""; CHECK_ERROR=""; CHECK_PASSED=""   # CHECK_PASSED: "compile ✓ ..." for the screen

  # @Benchmark method names that differ only in case (e.g. "foo_withHints" vs
  # "foo_WithHints"): JMH generates one public <BenchClass>_<method>_jmhTest
  # class per @Benchmark method, and on a case-insensitive filesystem (Windows)
  # two such names land in the same file, so the compile fails with "class ...
  # is public, should be declared in a file named ...". Checked before Maven so
  # it is cheap. Comments/strings are blanked first; annotations (on their own
  # line or inline before the declaration) are stripped so "@Fork(1)" etc.
  # under each @Benchmark aren't mistaken for method names.
  local dups
  dups="$(strip_comments_and_strings "$(cat "$TARGET")" | awk '
    /@Benchmark([^A-Za-z0-9_]|$)/ { armed = 1; sub(/.*@Benchmark/, "") }
    armed {
      gsub(/@[A-Za-z_][A-Za-z0-9_.]*[ \t]*(\([^)]*\))?/, "")
      if ($0 ~ /^[ \t]*$/) next
      if (match($0, /[A-Za-z_$][A-Za-z0-9_$]*[ \t]*\(/)) {
        name = substr($0, RSTART, RLENGTH)
        sub(/[ \t]*\($/, "", name)
        print tolower(name)
      }
      armed = 0
    }
  ' | sort | uniq -d | paste -sd, -)"
  if [[ -n "$dups" ]]; then
    CHECK_KIND="case-duplicate"
    CHECK_ERROR="These @Benchmark method names differ only in letter case: ${dups}. JMH generates one class per @Benchmark method, so on a case-insensitive file system they collide. Give every @Benchmark method a name that is unique ignoring case."
    return 1
  fi

  # Drop this class's JMH-generated sources/classes left over from earlier
  # rounds. Without a `clean`, they persist under target/, and on Windows a
  # regenerated file keeps the OLD name's casing, producing the same "should be
  # declared in a file named ..." compile error. JMH writes these under
  # <benchmark package>/jmh_generated/.
  local package_path="${PACKAGE_NAME//.//}"
  local bench_mod_dir="${SUT_GIT_DIR}/${SUT_BENCH_MODULE}"
  rm -f "${bench_mod_dir}/target/generated-sources/annotations/${package_path}/jmh_generated/${BENCH_CLASS}_"* \
        "${bench_mod_dir}/target/classes/${package_path}/jmh_generated/${BENCH_CLASS}_"* \
        "${bench_mod_dir}/build/classes/java/main/${package_path}/jmh_generated/${BENCH_CLASS}_"*

  local out rc=0
  out="$(compile_bench_module 2>&1)" || rc=$?
  printf '%s\n' "$out" > "${LOG_DIR}/check${fix}_compile.log"
  if (( rc != 0 )); then
    CHECK_KIND="compile"
    CHECK_ERROR="$(compile_errors "$out")"
    return 1
  fi
  CHECK_PASSED="compile ✓"

  if ! benchmark_calls_target "$TARGET" "$METHOD" "$METHOD_ID" "$SOURCE_FILE"; then
    CHECK_KIND="method-target"
    CHECK_ERROR="The benchmark compiles, but it does not measure the target method. Every @Benchmark method must call ${TARGET_DESC} (this exact overload). Problem found: ${BV_FAILURE_REASON:-a @Benchmark method does not call ${METHOD}()}."
    return 1
  fi
  CHECK_PASSED+=" method-target ✓"

  short_jmh_run || return 1
  CHECK_PASSED+=" jmh-run ✓"
  return 0
}

GEN_START=$SECONDS
log_head "${BENCH_CLASS}"
log_info "method : ${METHOD_LABEL}"
log_info "source : $(rel "$SOURCE_FILE")"
log_info "logs   : $(rel "$LOG_DIR")/"

# LLMClient reads OPENAI_API_KEY from env
export OPENAI_API_KEY="$BENCH_API_KEY"

# From here on every exit leaves an entry in riepilogo.json; an unexpected one
# (e.g. a set -e failure, Ctrl-C) is recorded as ERROR, and the unchecked file this run
# wrote is moved to rejected-benchmarks/ — left in the module, it breaks every runbench compile.
TARGET_WRITTEN=""
drop_unchecked_target() {
  [[ -n "$TARGET_WRITTEN" && -f "$TARGET" ]] || return 0
  mkdir -p "$REJECTED_DIR" && cp -f "$TARGET" "${REJECTED_DIR}/${BENCH_CLASS}.java" 2>/dev/null || true
  rm -f "$TARGET"
  log_warn "generation ended with ERROR — removed $(rel "$TARGET") (copy in $(rel "$REJECTED_DIR"))"
}
trap 'rm -f "$INPUT_JSON"; cleanup_c2b_output; [[ -n "$SUMMARY_DONE" ]] || { drop_unchecked_target; write_summary ERROR; }' EXIT

# v3_error <log file> — the exception name from a v3 crash, else "exit code".
v3_error() { grep -m1 -oE '[A-Za-z0-9_.]*(Exception|Error)\b' "$1" 2>/dev/null | sed 's/.*\.//' || true; }

# --- 1. Generation (one call) ---
# A stale file from an earlier run must not be mistaken for this run's output.
cleanup_c2b_output
step_begin "generate (${BENCH_MODEL})"
GEN_LOG="${LOG_DIR}/v3_generate.log"
log_quiet_run "$GEN_LOG" "$JAVA_BIN" "${JAVA_UTF8[@]}" -jar "$JAR" "$INPUT_JSON" -host "$BENCH_ENDPOINT" -mdl "$BENCH_MODEL" || true

# Automatic move: production module (src/jmh/java) -> benchmark module.
if [[ ! -f "$C2B_OUTPUT" ]]; then
  step_fail "$GEN_LOG"
  log_err "FAILED — Chat2Benchmark produced no output ($(fmt_secs $((SECONDS - GEN_START))))"
  write_summary NO_OUTPUT
  exit 1
fi
mv -f "$C2B_OUTPUT" "$TARGET"
TARGET_WRITTEN=1
cleanup_c2b_output
step_ok
cp -f "$TARGET" "${LOG_DIR}/original.java"
normalize_benchmark

# --- 2. Check, and fix mode on failure (up to MAX_FIXES rounds) ---
for ((fix = 0; ; fix++)); do
  step_begin "check $((fix + 1))/$((MAX_FIXES + 1))"
  cp -f "$TARGET" "${LOG_DIR}/check${fix}.java"
  if check_benchmark; then
    CHECKS+=("${fix}:pass")
    step_ok "" "${CHECK_PASSED}"
    cp -f "$TARGET" "${LOG_DIR}/final.java"
    log_ok "SUCCESS after ${fix} fix(es) ($(fmt_secs $((SECONDS - GEN_START)))) → $(rel "$TARGET")"
    write_summary SUCCESS
    bench_store_push   # keep runs/<sut>/benchmarks/ in sync (also for standalone genbench runs)
    exit 0
  fi
  CHECKS+=("${fix}:${CHECK_KIND}")

  # v3 reads error.txt strictly as UTF-8 (MalformedInputException otherwise), so
  # any byte that is still not valid UTF-8 is dropped.
  # (iconv -c exits 1 when it drops bytes, hence || true under set -e/pipefail.)
  ERROR_FILE="${LOG_DIR}/check${fix}_${CHECK_KIND}.error.txt"
  printf '%s\n' "$CHECK_ERROR" | iconv -c -f UTF-8 -t UTF-8 > "$ERROR_FILE" || true
  step_warn "${CHECK_KIND}" "$ERROR_FILE"

  # A pipeline problem (not the benchmark's) cannot be fixed by the LLM.
  if [[ "$CHECK_KIND" == jmh-classpath ]]; then
    log_err "${CHECK_ERROR} — stopping without fix mode (see $(rel "${LOG_DIR}/classpath.log"))"
    break
  fi
  (( fix < MAX_FIXES )) || break

  # Fix mode overwrites TARGET in place with the corrected code.
  step_begin "fix $((fix + 1))/${MAX_FIXES}"
  FIX_LOG="${LOG_DIR}/v3_fix$((fix + 1)).log"
  if log_quiet_run "$FIX_LOG" "$JAVA_BIN" "${JAVA_UTF8[@]}" -jar "$JAR" -fix "$(winpath "$TARGET")" "$(winpath "$ERROR_FILE")" \
       -host "$BENCH_ENDPOINT" -mdl "$BENCH_MODEL"; then
    step_ok
  else
    err="$(v3_error "$FIX_LOG")"
    step_warn "v3 crashed (${err:-exit code}) — checking the file as it is" "$FIX_LOG"
  fi
  normalize_benchmark
done

mkdir -p "$REJECTED_DIR"
cp -f "$TARGET" "${REJECTED_DIR}/${BENCH_CLASS}.java" 2>/dev/null || true
rm -f "$TARGET"
log_err "FAILED after ${fix} fix(es) ($(fmt_secs $((SECONDS - GEN_START)))) — last error: ${CHECK_KIND}"
log_info "saved  : $(rel "${REJECTED_DIR}/${BENCH_CLASS}.java")"
write_summary FAILED
exit 1
