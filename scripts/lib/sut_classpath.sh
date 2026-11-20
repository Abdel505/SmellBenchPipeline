# maven_dep_cp <sut_dir> <module> <mvnw> <sep> — print the module's dependency jars, one per line.
# Default extra classpath for Maven SUTs that define no sut_extra_cp() in suts/<name>.env.
# Uses winpath (from run-benchmarks.sh) when defined, so Windows Maven gets a C:/ output path.
# Not meant to be executed directly: `source` it.
maven_dep_cp() {
  local dir="$1" module="$2" mvnw="$3" sep="$4" out native
  out="$(mktemp)"; native="$out"
  declare -F winpath >/dev/null && native="$(winpath "$out")"
  # -am + compile in the same run: sibling SNAPSHOT modules resolve from the reactor (a bare
  # build-classpath can't find them). The selected module is built last, so its list wins.
  # runtime scope: benchmarks need compile+runtime jars, not test deps.
  if ! (cd "$dir" && "$mvnw" -q compile dependency:build-classpath -Dmdep.includeScope=runtime -Dmdep.outputFile="$native" \
          ${module:+-pl "$module" -am}) >&2; then
    rm -f "$out"; return 1
  fi
  tr "$sep" '\n' < "$out" | sed '/^$/d'
  rm -f "$out"
}
