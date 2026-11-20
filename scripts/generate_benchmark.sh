#!/bin/bash
#: Usage: bash scripts/generate_benchmark.sh <java_source_file> <method_id>   (shortcut: genbench)
#: Asks the Chat2Benchmark LLM for a JMH benchmark of one method (up to 10 attempts),
#: compiles + validates it, and writes it next to the production class's package in
#: sut/byte-buddy/byte-buddy-benchmark/src/main/java/.
#:
#: Needs in .env: BENCH_API_KEY, BENCH_ENDPOINT (optional BENCH_MODEL)
#:
#: Commands:
#:   genbench sut/byte-buddy/byte-buddy-dep/src/main/java/net/bytebuddy/dynamic/loading/ClassLoadingStrategy.java 'opened()'
#:   genbench <file.java> 'load(ClassLoader,Map)'   # overloads: quote the param-qualified id
#:   genbench <file.java> getJavaVersion            # bare name also works
set -euo pipefail

# -h / --help prints the "#:" block above and exits.
source "$(dirname "$0")/lib/help.sh"
maybe_show_help "${1:-}"

# --- Load local secrets if .env exists ---
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -f "${ROOT_DIR}/.env" ]]; then
  set -o allexport
  source "${ROOT_DIR}/.env"
  set +o allexport
fi

# --- Args validation ---
if [[ $# -ne 2 ]]; then
  echo "Usage: $0 <java_source_file> <method_name>"
  echo "  Example: $0 sut/byte-buddy/byte-buddy-dep/src/main/java/net/bytebuddy/ClassFileVersion.java getJavaVersion"
  echo "  Example (overloaded): $0 .../ClassFileVersion.java 'ofMinorMajor(int,int)'"
  exit 1
fi

# --- Env validation ---
: "${BENCH_API_KEY:?BENCH_API_KEY is required}"
: "${BENCH_ENDPOINT:?BENCH_ENDPOINT is required}"

# Stored benchmarks must be in the SUT before compiling (skip if the caller already pulled).
source "${ROOT_DIR}/scripts/lib/bench_store.sh"
[[ -n "${BENCH_STORE_PULLED:-}" ]] || bench_store_pull

# Build wrappers: .cmd/.bat on Windows (Git Bash), plain scripts elsewhere (CI).
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) MVNW="./mvnw.cmd"; GRADLEW="./gradlew.bat" ;;
  *)                    MVNW="./mvnw";     GRADLEW="./gradlew" ;;
esac

# Compile the SUT's benchmark module (SUT_BENCH_MODULE) with the SUT's build tool, to validate a benchmark.
compile_bench_module() {
  case "${SUT_BUILD_TOOL}" in
    maven)  (cd "${SUT_GIT_DIR}" && "$MVNW" -q ${SUT_BENCH_MODULE:+-pl "${SUT_BENCH_MODULE}"} -am compile) ;;
    gradle) (cd "${SUT_GIT_DIR}" && "$GRADLEW" -q "${SUT_BENCH_MODULE:+:${SUT_BENCH_MODULE//\//:}}:compileJava") ;;
    *)      echo "compile_bench_module: SUT_BUILD_TOOL '${SUT_BUILD_TOOL}' can't compile benchmarks (maven|gradle)"; return 1 ;;
  esac
}

# --- Path derivation ---
SOURCE_FILE="$(realpath "$1")"
if [[ ! -f "$SOURCE_FILE" ]]; then
  echo "ERROR: source file not found: $SOURCE_FILE"
  exit 1
fi

# $2 may be a bare method name ("getJavaVersion") or the parameter-qualified
# identifier produced by the AST pipeline ("methodName(paramType1,paramType2)").
# METHOD is the bare name — the only thing that actually appears as a call in
# generated Java source, so it's what's used for the Chat2Benchmark request and
# the method-target validation. METHOD_ID keeps the full qualified identifier
# (when present) so overloaded methods still get distinct BENCH_CLASS names.
METHOD_ID="$2"
METHOD="${METHOD_ID%%(*}"
CLASS_NAME="$(basename "$SOURCE_FILE" .java)"

# Sanitize the (possibly parameter-qualified) method identifier into a valid
# Java identifier suffix for BENCH_CLASS — parens/commas aren't legal in a
# Java identifier. Shared with update_coverage_matrix.sh so both scripts
# agree on the same BENCH_CLASS name for a given method_id (see Update-3
# item 8 — they used to disagree for overloads).
source "${ROOT_DIR}/scripts/lib/bench_naming.sh"
METHOD_ID_SAFE="$(sanitize_method_id "$METHOD_ID")"

# Per-method bench class and target file — lands in the real Byte Buddy
# benchmark module (Maven), not the demo app's test tree, and in the SAME
# PACKAGE as the production class (see bench_dir_for in bench_naming.sh), so
# the benchmark can use protected / package-private types of that package.
BENCH_CLASS="${CLASS_NAME}Benchmark_${METHOD_ID_SAFE}"
PACKAGE_NAME="$(bench_package_for "$SOURCE_FILE")"
TARGET_DIR="$(bench_dir_for "$SOURCE_FILE")"
TARGET="${TARGET_DIR}/${BENCH_CLASS}.java"
JAR="$(realpath "libs/chat2benchmark.jar")"
BENCH_MODEL="${BENCH_MODEL:-llama-3.3-70b-versatile}"
MAX_ATTEMPTS=10
MAX_ACCESS_FIXES=3 # private-access rewrite + recompile rounds per attempt

# JMH runner imports required by the generated main() method; Chat2Benchmark
# may omit these even when it generates a main() block.
RUNNER_IMPORTS=(
  "import org.openjdk.jmh.runner.Runner;"
  "import org.openjdk.jmh.runner.RunnerException;"
  "import org.openjdk.jmh.runner.options.Options;"
  "import org.openjdk.jmh.runner.options.OptionsBuilder;"
)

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

# Chat2Benchmark writes directly into the real byte-buddy-benchmark module
# (via -out) instead of guessing a scratch location under the SUT's own
# module, so GENERATED is just TARGET_DIR/<ClassName>Benchmark.java.
mkdir -p "$TARGET_DIR"
OUTPUT_DIR_WIN="$(to_win_path "$(realpath "$TARGET_DIR")")"
GENERATED="${TARGET_DIR}/${CLASS_NAME}Benchmark.java"

# --- Input JSON (single method) ---
# NOTE: deliberately a bare relative filename (created in $PWD), NOT an
# absolute POSIX path — unlike SOURCE_FILE/TARGET_DIR above, this path is
# handed to Java as-is, with no to_win_path conversion. A relative name
# resolves correctly for both the WSL shell and Windows java.exe; an
# absolute /tmp/... path would not.
INPUT_JSON="$(mktemp c2b_input_XXXXXX.json)"
trap 'rm -f "$INPUT_JSON"' EXIT
printf '{ "%s": ["%s"] }\n' "$SOURCE_FILE_WIN" "$METHOD_ID" > "$INPUT_JSON"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }

# --- Method-target validation (benchmark_calls_target() and its helpers) ---
# Lives in scripts/lib/benchmark_validation.sh so it can also be driven
# standalone via scripts/validate_benchmark.sh, independent of a full
# generation attempt.
source "${ROOT_DIR}/scripts/lib/benchmark_validation.sh"

# Rejected attempts are kept for inspection instead of being lost: the file is
# copied to pipeline-output/rejected-benchmarks/ (outside the Maven module, so
# it is never compiled) before being removed from the benchmark module.
REJECTED_DIR="${ROOT_DIR}/pipeline-output/rejected-benchmarks"
reject_target() {
  local reason="$1"
  mkdir -p "$REJECTED_DIR"
  cp -f "$TARGET" "${REJECTED_DIR}/${BENCH_CLASS}_attempt${attempt}_${reason}.java" 2>/dev/null || true
  rm -f "$TARGET"
}

log "Starting benchmark generation for ${CLASS_NAME}.${METHOD}"
log "Source  : $SOURCE_FILE"
log "Target  : $TARGET"
log "BenchClass: $BENCH_CLASS"
log "Expected Chat2Benchmark output: $GENERATED"

# LLMClient reads OPENAI_API_KEY from env
export OPENAI_API_KEY="$BENCH_API_KEY"

# --- Retry loop ---
for ((attempt = 1; attempt <= MAX_ATTEMPTS; attempt++)); do
  log "Attempt $attempt/$MAX_ATTEMPTS — ${BENCH_CLASS}"

  # Run Chat2Benchmark (allow failure so we can retry)
  java -jar "$JAR" "$INPUT_JSON" -host "$BENCH_ENDPOINT" -mdl "$BENCH_MODEL" -out "$OUTPUT_DIR_WIN" || true

  if [[ -f "$GENERATED" ]]; then
    log "Chat2Benchmark produced output — post-processing and moving to target location"

    # Fix: ensure the package declaration is the production class's package
    # (PACKAGE_NAME), matching the folder TARGET_DIR the file will live in.
    # Chat2Benchmark usually omits the line, and may write a different one
    # when it does add it, so it is always injected or rewritten.
    if ! grep -q "^package " "$GENERATED"; then
      log "  Injecting missing package declaration: package ${PACKAGE_NAME};"
      { echo "package ${PACKAGE_NAME};"; echo ""; cat "$GENERATED"; } > "${GENERATED}.fixed"
      mv "${GENERATED}.fixed" "$GENERATED"
    else
      log "  Rewriting package declaration to: package ${PACKAGE_NAME};"
      sed -i "0,/^package .*/s//package ${PACKAGE_NAME};/" "$GENERATED"
    fi

    # Fix: import every production class Chat2Benchmark references by simple
    # name only. The benchmark shares the package of the class under test, so
    # classes of THAT package need no import and are skipped — but classes
    # from any OTHER SUT package still need an explicit import, or the compile
    # fails with "cannot find symbol". Those classes are NOT necessarily
    # siblings of the class under test — e.g. ClassFileLocator lives in
    # net/bytebuddy/dynamic/, a sub-package of ClassFileVersion's net/bytebuddy/
    # — so this scans the whole SUT source root (src/main/java) recursively,
    # not just the source file's own directory.
    #
    # A class counts as referenced only when its name is NOT preceded by a "."
    # — "ClassLoadingStrategy.Default" names a nested type (no import needed),
    # and must not pull in an unrelated top-level class that happens to be
    # called "Default" (e.g. net.bytebuddy.implementation.bind.annotation.Default).
    JAVA_SRC_ROOT="$(echo "$SOURCE_FILE" | sed -E 's|(.*/main/java)/.*|\1|')"
    while IFS= read -r CANDIDATE_FILE; do
      CANDIDATE_CLASS="$(basename "$CANDIDATE_FILE" .java)"
      CANDIDATE_PACKAGE="$(dirname "$CANDIDATE_FILE" | sed "s|${JAVA_SRC_ROOT}/||" | tr '/' '.')"
      [[ "$CANDIDATE_PACKAGE" == "$PACKAGE_NAME" ]] && continue
      CANDIDATE_IMPORT="import ${CANDIDATE_PACKAGE}.${CANDIDATE_CLASS};"
      if grep -qE "(^|[^.A-Za-z0-9_\$])${CANDIDATE_CLASS}([^A-Za-z0-9_\$]|\$)" "$GENERATED"; then
        # Chat2Benchmark sometimes guesses its own import for this class,
        # and guesses the wrong package (e.g. "net.bytebuddy.ClassFileLocator"
        # when the class actually lives in "net.bytebuddy.dynamic"). An
        # import naming a nonexistent class fails the build even if the
        # correct import is also present elsewhere in the file, so strip any
        # existing import of this class name that isn't the correct one.
        CANDIDATE_IMPORT_ESCAPED="${CANDIDATE_IMPORT//./\\.}"
        sed -i -E "\|^import [a-zA-Z0-9_.]+\.${CANDIDATE_CLASS};\$|{ \|^${CANDIDATE_IMPORT_ESCAPED}\$| !d }" "$GENERATED"

        if ! grep -qF "$CANDIDATE_IMPORT" "$GENERATED"; then
          log "  Injecting missing import for referenced class: ${CANDIDATE_IMPORT}"
          awk -v imp="$CANDIDATE_IMPORT" '
            /^import / && !done { print imp; done=1 }
            { print }
          ' "$GENERATED" > "${GENERATED}.fixed" && mv "${GENERATED}.fixed" "$GENERATED"
        fi
      fi
    done < <(find "$JAVA_SRC_ROOT" -name "*.java")

    # Fix: inject any of the JMH runner imports (declared above) that are missing.
    MISSING_RUNNER_IMPORTS=""
    for imp in "${RUNNER_IMPORTS[@]}"; do
      if ! grep -qF "$imp" "$GENERATED"; then
        MISSING_RUNNER_IMPORTS="${MISSING_RUNNER_IMPORTS}${imp}\n"
      fi
    done

    # Fix: inject missing @Setup import. Chat2Benchmark sometimes emits an
    # @Setup-annotated method without importing the annotation itself.
    if grep -q '@Setup' "$GENERATED" && ! grep -qF "import org.openjdk.jmh.annotations.Setup;" "$GENERATED"; then
      MISSING_RUNNER_IMPORTS="${MISSING_RUNNER_IMPORTS}import org.openjdk.jmh.annotations.Setup;\n"
    fi

    if [[ -n "$MISSING_RUNNER_IMPORTS" ]]; then
      log "  Injecting missing JMH imports"
      # Append missing imports after the last import line in the file
      awk -v imports="$MISSING_RUNNER_IMPORTS" '
        /^import / { last_import = NR }
        { lines[NR] = $0 }
        END {
          for (i = 1; i <= NR; i++) {
            print lines[i]
            if (i == last_import) printf imports
          }
        }
      ' "$GENERATED" > "${GENERATED}.fixed" && mv "${GENERATED}.fixed" "$GENERATED"
      # Deduplicate import lines only, preserving all structural braces
      awk '/^import / && seen[$0]++ { next } { print }' "$GENERATED" > "${GENERATED}.dedup" && mv "${GENERATED}.dedup" "$GENERATED"
    fi

    # Replace ALL occurrences of the old class name with the new one:
    # covers class declaration, constructor, class literals (.class), string literals, comments
    log "  Renaming class ${CLASS_NAME}Benchmark → ${BENCH_CLASS} inside file"
    sed -i "s/${CLASS_NAME}Benchmark/${BENCH_CLASS}/g" "$GENERATED"

    # Rename the generated file to match the per-method class name
    GENERATED_RENAMED="$(dirname "$GENERATED")/${BENCH_CLASS}.java"
    mv "$GENERATED" "$GENERATED_RENAMED"
    log "  Renamed file: $(basename "$GENERATED") → $(basename "$GENERATED_RENAMED")"

    # Strip @Param annotations and their import (use fixed input size instead)
    sed -i '/@Param/d' "$GENERATED_RENAMED"
    sed -i '/import org\.openjdk\.jmh\.annotations\.Param;/d' "$GENERATED_RENAMED"

    # Fix: initialize all uninitialized primitive fields to safe non-zero defaults.
    # Java silently defaults int/long/double/float to 0, which breaks any API
    # that requires a positive value (version numbers, sizes, counts, etc.).
    sed -i -E 's/(private|public) int ([a-zA-Z_][a-zA-Z0-9_]*);/\1 int \2 = 1;/g' "$GENERATED_RENAMED"
    sed -i -E 's/(private|public) long ([a-zA-Z_][a-zA-Z0-9_]*);/\1 long \2 = 1L;/g' "$GENERATED_RENAMED"
    sed -i -E 's/(private|public) double ([a-zA-Z_][a-zA-Z0-9_]*);/\1 double \2 = 1.0;/g' "$GENERATED_RENAMED"
    sed -i -E 's/(private|public) float ([a-zA-Z_][a-zA-Z0-9_]*);/\1 float \2 = 1.0f;/g' "$GENERATED_RENAMED"
    # Override: size/count/length/capacity → 1000 (meaningful benchmark collection size)
    sed -i -E 's/(private|public) int (size|count|length|capacity) = 1;/\1 int \2 = 1000;/g' "$GENERATED_RENAMED"
    log "  Initialized uninitialized primitive fields to safe defaults (int=1, long=1L, double=1.0, float=1.0f; size/count/length/capacity=1000)"

    mv "$GENERATED_RENAMED" "$TARGET"

    # Fix: reject @Benchmark method names that differ only in case (e.g.
    # "foo_withHints" vs "foo_WithHints"). JMH generates one public
    # <BenchClass>_<method>_jmhTest class per @Benchmark method, and on a
    # case-insensitive filesystem (Windows) two such names land in the same
    # file, so the compile fails with "class ... is public, should be declared
    # in a file named ...". Checked before Maven so the retry is cheap.
    # Comments/strings are blanked first; annotations (on their own line or
    # inline before the declaration) are stripped so "@Fork(1)" etc. under
    # each @Benchmark aren't mistaken for method names.
    CASE_DUPS="$(strip_comments_and_strings "$(cat "$TARGET")" | awk '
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
    if [[ -n "$CASE_DUPS" ]]; then
      log "Case-duplicate @Benchmark method names on attempt $attempt (${CASE_DUPS}) — removing bad file"
      reject_target "case-duplicate"
      continue
    fi

    # Fix: drop this class's JMH-generated sources/classes left over from
    # earlier attempts. Without a `clean`, they persist under target/, and on
    # Windows a regenerated file keeps the OLD name's casing, producing the
    # same "should be declared in a file named ..." compile error.
    # JMH writes these under <benchmark package>/jmh_generated/, which is now
    # the production package (PACKAGE_NAME), not net/bytebuddy/benchmark.
    PACKAGE_PATH="${PACKAGE_NAME//.//}"
    BENCH_MOD_DIR="${SUT_GIT_DIR}/${SUT_BENCH_MODULE}"
    rm -f "${BENCH_MOD_DIR}/target/generated-sources/annotations/${PACKAGE_PATH}/jmh_generated/${BENCH_CLASS}_"* \
          "${BENCH_MOD_DIR}/target/classes/${PACKAGE_PATH}/jmh_generated/${BENCH_CLASS}_"* \
          "${BENCH_MOD_DIR}/build/classes/java/main/${PACKAGE_PATH}/jmh_generated/${BENCH_CLASS}_"*

    log "Validating with ${SUT_BUILD_TOOL} compile (${SUT_BENCH_MODULE:-root} module)..."
    COMPILED=0
    for ((fix_round = 0; ; fix_round++)); do
      if COMPILE_OUT="$(compile_bench_module 2>&1)"; then
        COMPILED=1
        break
      fi
      echo "$COMPILE_OUT"
      # Private constructor calls → reflection via BenchAccess, then recompile (no new LLM call).
      (( fix_round < MAX_ACCESS_FIXES )) && grep -q "has private access" <<< "$COMPILE_OUT" || break
      printf '%s\n' "$COMPILE_OUT" | java scripts/lib/PrivateAccessFixer.java "$TARGET" "${SUT_BENCH_HELPER_PKG}" || break
      log "  Rewrote private constructor call(s) to BenchAccess — recompiling"
    done
    if (( COMPILED )); then
      if benchmark_calls_target "$TARGET" "$METHOD" "$METHOD_ID" "$SOURCE_FILE"; then
        log "  Method-target check: PASS — every @Benchmark method calls ${METHOD}()"
        log "SUCCESS — benchmark written to $TARGET"
        bench_store_push   # keep benchmarks/ in sync (also for standalone genbench runs)
        exit 0
      else
        log "Method-target check FAILED on attempt $attempt — ${BV_FAILURE_REASON:-@Benchmark method does not call ${METHOD}()}; removing bad file"
        reject_target "method-target"
      fi
    else
      log "Compile failed on attempt $attempt — removing bad file"
      reject_target "compile"
    fi
  else
    log "No output from Chat2Benchmark on attempt $attempt (expected: $GENERATED)"
  fi
done

log "FAILED — no valid benchmark generated after $MAX_ATTEMPTS attempts for ${BENCH_CLASS}"
exit 1
