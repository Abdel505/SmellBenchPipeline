# Third-party classpath for compiling and running the benchmarks, shared by
# run-benchmarks.sh and generate_benchmark.sh (short JMH run).
#
# General rule, for any cloned repo: the jars come from the BENCHMARK module's own
# dependencies (SUT_BENCH_MODULE, or SUT_MODULE / the root when there is none).
# That module's build file already declares what its benchmarks import (for
# byte-buddy: cglib, javassist), so no per-repo list is needed.
# sut_extra_cp() in suts/<name>.env is optional: its jars are ADDED on top, for
# libraries the benchmark module does not declare.
#
# Uses winpath (from the calling script) when defined, so Windows tools get C:/ paths.
# Not meant to be executed directly: `source` it.

# maven_dep_cp <sut_dir> <module> <mvnw> <sep> — the module's runtime dependency jars, one per line.
maven_dep_cp() {
  local dir="$1" module="$2" mvnw="$3" sep="$4" out native
  out="$(mktemp)"; native="$out"
  declare -F winpath >/dev/null && native="$(winpath "$out")"
  # -am + the compile phase: sibling SNAPSHOT modules resolve from the reactor (a bare
  # build-classpath can't find them). The selected module is built last, so its list wins.
  # maven.main.skip: nothing is recompiled (the callers have built the SUT already), so a
  # broken benchmark in the module can't stop the classpath from resolving.
  # runtime scope: benchmarks need compile+runtime jars, not test deps.
  if ! (cd "$dir" && "$mvnw" -q compile dependency:build-classpath -Dmaven.main.skip=true \
          -Dmdep.includeScope=runtime -Dmdep.outputFile="$native" \
          ${module:+-pl "$module" -am}) >&2; then
    rm -f "$out"; return 1
  fi
  tr "$sep" '\n' < "$out" | sed '/^$/d'
  rm -f "$out"
}

# gradle_dep_cp <sut_dir> <module> <gradlew> — the module's runtimeClasspath, one jar per line.
# A temporary init script adds the printing task, so the SUT's build files stay untouched.
gradle_dep_cp() {
  local dir="$1" module="$2" gradlew="$3" init native project rc=0
  project=":${module//\//:}"; [[ -z "$module" ]] && project=":"
  init="$(mktemp --suffix=.gradle)"; native="$init"
  declare -F winpath >/dev/null && native="$(winpath "$init")"
  cat > "$init" <<'GRADLE'
allprojects { p ->
  if (p.path == System.getProperty('benchCpProject')) {
    p.tasks.register('printBenchClasspath') {
      doLast {
        def cp = p.configurations.findByName('runtimeClasspath')
        if (cp != null) cp.files.each { println "BENCHCP:" + it.absolutePath }
      }
    }
  }
}
GRADLE
  local task="${project%:}:printBenchClasspath"
  local out
  out="$(cd "$dir" && "$gradlew" -q --init-script "$native" -DbenchCpProject="$project" "$task")" || rc=$?
  rm -f "$init"
  (( rc == 0 )) || return "$rc"
  sed -n 's/^BENCHCP://p' <<< "$out" | tr -d '\r'
}

# sut_bench_cp <sep> — every third-party jar the benchmarks need, one per line.
# Needs SUT_GIT_DIR, SUT_BUILD_TOOL, SUT_BENCH_MODULE/SUT_MODULE, MVNW/GRADLEW.
# JMH's own jars are dropped: the pipeline always uses tools/jars/jmh-core-1.37-all.jar and
# the AMBER annotation processor, and a second jmh-core must not shadow them.
sut_bench_cp() {
  local sep="$1" module="${SUT_BENCH_MODULE:-${SUT_MODULE:-}}" jars=""
  case "${SUT_BUILD_TOOL}" in
    maven)  jars="$(maven_dep_cp "${SUT_GIT_DIR}" "$module" "${MVNW}" "$sep")" || return 1 ;;
    gradle) jars="$(gradle_dep_cp "${SUT_GIT_DIR}" "$module" "${GRADLEW}")" || return 1 ;;
  esac
  if declare -F sut_extra_cp >/dev/null; then
    local extra
    extra="$(MVNW="${MVNW:-}" sut_extra_cp)" || return 1
    jars+=$'\n'"$extra"
  fi
  grep -vE '[/\\]jmh-(core|generator-[a-z]+)-[^/\\]*\.jar$' <<< "$jars" | sed '/^[[:space:]]*$/d' | awk '!seen[$0]++' || true
}
