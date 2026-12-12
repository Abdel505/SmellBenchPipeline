# scripts/lib/bench_naming.sh
# Shared: sanitizes a (possibly parameter-qualified) method identifier into a
# valid Java identifier suffix for a BENCH_CLASS name. Originally inline in
# generate_benchmark.sh only; update_coverage_matrix.sh had its own
# unsanitized copy of the ${class}Benchmark_${method} naming, which wrote CSV
# rows with raw parens/commas for overloads that didn't match the actual
# sanitized filename generate_benchmark.sh produced (Update-3 item 8). Both
# scripts now source this single implementation so they can't drift again.
#
# Not meant to be executed directly: `source` it, don't run it.

# --- Method ids ---------------------------------------------------------------
# ast-generator.jar writes one entry per changed member:
#   <class path>[$Inner...].<name>(<Type1,Type2>)
# with "<init>" for constructors and "[]" for arrays/varargs. The rest of the
# pipeline (applicability targets, smelly list, coverage matrix, generation)
# keys a member by its source FILE plus a METHOD ID: the entry without the
# file's class path. Members of nested classes keep the nested class names:
#   net/x/Foo.run(int)          -> file net/x/Foo   method id run(int)
#   net/x/Foo.<init>(int)       -> file net/x/Foo   method id <init>(int)
#   net/x/Foo$Bar.run(int)      -> file net/x/Foo   method id Bar.run(int)
#   net/x/Foo$Bar$Baz.<init>()  -> file net/x/Foo   method id Bar$Baz.<init>()
# The reverse (file + method id -> entry) is method_entry_key, and the same rule
# is written in Python in collect_applicability_targets.sh, filter_methods.sh
# and tools/smell-checker/smell_applicability_checker.py.

# split_method_entry <entry> — prints "<file class path>|<method id>".
# Package separators may be "/" or "." (an FQN like net.x.Foo$Bar.run(int)).
split_method_entry() {
  local entry="$1"
  local head="${entry%%(*}"           # everything before the parameter list
  local params="${entry:${#head}}"    # "(int,String)" or "" for a bare name
  local member="${head##*.}" owner="${head%.*}"
  owner="${owner//.//}"
  local dir="" base="$owner"
  if [[ "$owner" == */* ]]; then dir="${owner%/*}/"; base="${owner##*/}"; fi
  if [[ "$base" == *'$'* ]]; then
    echo "${dir}${base%%\$*}|${base#*\$}.${member}${params}"
  else
    echo "${owner}|${member}${params}"
  fi
}

# method_entry_key <file class path> <method id> — the reverse of split_method_entry.
method_entry_key() {
  local file_class="$1" method_id="$2"
  local head="${method_id%%(*}"
  if [[ "$head" == *.* ]]; then echo "${file_class}\$${method_id}"; else echo "${file_class}.${method_id}"; fi
}

# method_call_name <method id> <file class name> — the name a benchmark writes to
# call the member: the method name, or for a constructor the class name
# ("new Bar(...)"). Used by the method-target check.
method_call_name() {
  local method_id="$1" file_class="$2"
  local head="${method_id%%(*}"
  local member="${head##*.}"
  if [[ "$member" == "<init>" ]]; then
    if [[ "$head" == *.* ]]; then
      local inner="${head%.*}"
      echo "${inner##*\$}"
    else
      echo "$file_class"
    fi
  else
    echo "$member"
  fi
}

# method_label <method id> <file class name> — how the member is named for the
# LLM, in Java source terms: "run(int)", "Foo.Bar.run(int)", "constructor Foo(int)".
method_label() {
  local method_id="$1" file_class="$2"
  local head="${method_id%%(*}"
  local params="${method_id:${#head}}"
  local member="${head##*.}" owner="$file_class"
  if [[ "$head" == *.* ]]; then
    local inner="${head%.*}"
    owner="${file_class}.${inner//\$/.}"
  fi
  if [[ "$member" == "<init>" ]]; then
    echo "constructor ${owner}${params}"
  elif [[ "$owner" == "$file_class" ]]; then
    echo "${method_id}"
  else
    echo "${owner}.${member}${params}"
  fi
}

# Prints the sanitized suffix for $1 (a method_id, e.g. "doWork(String,int)"
# or a bare "getJavaVersion"). Zero-arg/bare methods reduce to their bare name
# (no trailing underscore); overloads become e.g. "doWork_String_int" so
# sibling overloads never collide on the same BENCH_CLASS. Constructors and
# nested classes: "<init>(int)" -> "init_int", "Bar$Baz.run()" -> "Bar_Baz_run";
# arrays/varargs: "fmt(Object[])" -> "fmt_ObjectArray".
sanitize_method_id() {
  local method_id="$1"
  local safe="${method_id//<init>/init}"
  safe="${safe//\[\]/Array}"
  safe="${safe//,/_}"
  safe="${safe//(/_}"
  safe="${safe//)/}"
  safe="${safe//./_}"
  safe="${safe//\$/_}"
  safe="$(sed 's/[^A-Za-z0-9_]/_/g' <<< "$safe")"
  safe="${safe%_}"
  # Long ids (deep nested classes, long parameter lists) make file paths go past
  # Windows' 260-char limit, which breaks Java tools. Cap the suffix: keep the
  # start and add a hash of the full method id, so overloads stay unique and
  # the same id always gives the same name. The full id stays in the matrix.
  local max=60
  if (( ${#safe} > max )); then
    local hash
    hash="$(printf '%s' "$method_id" | md5sum | cut -c1-8)"
    safe="${safe:0:$((max - 9))}"
    safe="${safe%_}_${hash}"
  fi
  echo "$safe"
}

# --- Coverage-matrix rows ------------------------------------------------------
# A row is "<java_file>|<method id>|<benchmark class>|", where <java_file> is the absolute
# path on the machine that wrote it: C:/Users/... on a local Windows run, /home/runner/...
# in CI. Rows are therefore matched on the part that is the same everywhere: the path
# below .../main/java/ ("net/x/Foo.java") plus the method id.

# matrix_path_key <java_file> — that machine-independent part of a source path.
matrix_path_key() {
  local p="${1//\\//}"
  [[ "$p" == */main/java/* ]] && p="${p#*/main/java/}"
  echo "$p"
}

# matrix_rows <matrix> <java_file> <method id> [--others] — the rows of that method, or with
# --others every other row (to remove the method). Prints nothing if the matrix is missing.
matrix_rows() {
  local matrix="$1" key method="$3" others="${4:-}"
  key="$(matrix_path_key "$2")"
  [[ -f "$matrix" ]] || return 0
  awk -F'|' -v key="$key" -v method="$method" -v others="$others" '
    {
      p = $1; gsub(/\\/, "/", p); i = index(p, "/main/java/"); if (i) p = substr(p, i + 11)
      hit = (p == key && $2 == method)
      if ((others == "" && hit) || (others != "" && !hit)) print
    }' "$matrix"
}

# bench_classes_for_method <matrix> <method id> — the benchmark class(es) of a method, one per
# line (runbench's METHOD='<id>'). Its coverage-matrix rows first; with none (e.g. after an
# experiment's record restored the baseline), the generated files *Benchmark_<sanitized id>.java
# in the SUT's benchmark module or the bench store. Prints nothing if there is no benchmark.
bench_classes_for_method() {
  local matrix="$1" method="$2" found="" safe
  if [[ -f "$matrix" ]]; then
    found="$(awk -F'|' -v m="$method" '$2 == m { c = $3; gsub(/^[ \t]+|[ \t]+$/, "", c); if (c != "") print c }' \
      "$matrix" | sort -u)" || true
  fi
  if [[ -z "$found" ]]; then
    safe="$(sanitize_method_id "$method")"
    found="$(find "${BENCH_SRC_ROOT}" ${SUT_BENCH_STORE:+"${SUT_BENCH_STORE}"} -name "*Benchmark_${safe}.java" 2>/dev/null \
      | sed 's|.*/||; s|\.java$||' | sort -u)" || true
  fi
  [[ -z "$found" ]] || echo "$found"
}

# Source root of the benchmark Maven module. Benchmarks keep their own module
# (byte-buddy-benchmark) but are placed in the SAME PACKAGE as the production
# class they measure, so they can reach protected and package-private types
# (e.g. ClassLoadingStrategy.Default.WrappingDispatcher). Java merges a package
# across source roots/jars on the classpath, so only the package name has to
# match — the folder under this root mirrors it by convention.
# The module comes from the SUT config (SUT_BENCH_MODULE in suts/<name>.env).
source "$(dirname "${BASH_SOURCE[0]}")/sut_config.sh"
[[ -n "${SUT_GIT_DIR:-}" && -n "${SUT_BENCH_MODULE+x}" ]] || load_sut || return 1
BENCH_SRC_ROOT="${BENCH_SRC_ROOT:-${SUT_GIT_DIR}/${SUT_BENCH_MODULE:+${SUT_BENCH_MODULE}/}src/main/java}"

# Prints the Java package of production file $1, derived from its path below
# the nearest ".../main/java/" (absolute or relative path both work), e.g.
#   .../byte-buddy-dep/src/main/java/net/bytebuddy/dynamic/loading/ClassLoadingStrategy.java
#   → net.bytebuddy.dynamic.loading
bench_package_for() {
  local java_file="$1"
  dirname "$java_file" | sed 's|.*/main/java/||' | tr '/' '.'
}

# Prints the benchmark directory for production file $1: BENCH_SRC_ROOT plus
# the production package as a path, e.g.
#   sut/raphw/byte-buddy/byte-buddy-benchmark/src/main/java/net/bytebuddy/dynamic/loading
bench_dir_for() {
  local java_file="$1"
  local package
  package="$(bench_package_for "$java_file")"
  echo "${BENCH_SRC_ROOT}/${package//.//}"
}
