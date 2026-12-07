#!/bin/bash
#: Usage: bash scripts/pipeline/validate_benchmark.sh <Benchmark.java> <method_id> [sut_source.java]   (shortcut: validate)
#: Checks that an existing benchmark really calls the target method/overload. Prints PASS/FAIL.
#:
#: Commands:
#:   B=sut/raphw/byte-buddy/byte-buddy-benchmark/src/main/java/net/bytebuddy/dynamic/loading
#:   validate $B/ClassLoadingStrategyBenchmark_opened.java 'opened()'
#:   validate $B/ClassLoadingStrategyBenchmark_load_ClassLoader_Map.java 'load(ClassLoader,Map)'
#:   validate $B/ClassLoadingStrategyBenchmark_with_Factory.java 'with(Factory)' <ClassLoadingStrategy.java>
#:
#: The 3rd arg (SUT source) lets it resolve return types of SUT calls used as arguments.
set -euo pipefail

# -h / --help prints the "#:" block above and exits.
source "$(dirname "$0")/../lib/help.sh"
maybe_show_help "${1:-}"

# Standalone entry point for benchmark_calls_target() (scripts/lib/benchmark_validation.sh)
# — lets the method-target validation be run/audited against an already-generated
# benchmark file without going through a full generate_benchmark.sh attempt.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../lib/benchmark_validation.sh"

if [[ $# -lt 2 || $# -gt 3 ]]; then
  echo "Usage: $0 <generated_benchmark_java_file> <method_id> [sut_source_file]"
  echo "  <method_id> may be a bare name (\"getJavaVersion\") or the"
  echo "  parameter-qualified identifier (\"hashOf(Object)\")."
  echo "  [sut_source_file] is optional: the original SUT class source file"
  echo "  (e.g. what was passed to generate_benchmark.sh). When given, a call"
  echo "  argument shaped like \"target.someSutMethod()\" can be resolved via"
  echo "  that method's return type declared there, not just methods declared"
  echo "  in the benchmark file itself."
  echo "  Example: $0 sut/raphw/byte-buddy/byte-buddy-benchmark/.../FooBenchmark_hashOf_Object.java 'hashOf(Object)' sut/raphw/byte-buddy/byte-buddy-dep/src/main/java/net/bytebuddy/Foo.java"
  exit 2
fi

FILE="$1"
METHOD_ID="$2"
SUT_FILE="${3:-}"
# The name a call uses: the method name, or for a constructor ("<init>(int)",
# "Bar.<init>(int)") the class name. The SUT class name comes from the SUT file,
# else from the benchmark's name (<Class>Benchmark_<method>).
source "$(dirname "$0")/../lib/bench_naming.sh"
CLASS_NAME="$(basename "${SUT_FILE:-$FILE}" .java)"
CLASS_NAME="${CLASS_NAME%%Benchmark_*}"
METHOD="$(method_call_name "$METHOD_ID" "$CLASS_NAME")"

if [[ ! -f "$FILE" ]]; then
  echo "ERROR: file not found: $FILE"
  exit 2
fi

if [[ -n "$SUT_FILE" && ! -f "$SUT_FILE" ]]; then
  echo "ERROR: sut_source_file not found: $SUT_FILE"
  exit 2
fi

if benchmark_calls_target "$FILE" "$METHOD" "$METHOD_ID" "$SUT_FILE"; then
  echo "PASS — ${FILE} calls ${METHOD_ID}"
  exit 0
else
  echo "FAIL — ${FILE}: ${BV_FAILURE_REASON:-does not call ${METHOD_ID}}"
  exit 1
fi
