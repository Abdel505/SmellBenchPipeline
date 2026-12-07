#!/bin/bash
# Update 4 (Flink notes): constructors (<init>), nested classes ($), varargs ([]) and
# comment-only changes, from ast-generator.jar through collect / filter / naming.
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
unset SUT SUT_NAME SUT_GIT_DIR SUT_SRC_ROOT SUT_SRC_FILTER SUT_SRC_STRIP

NAME=zz-test-names
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP" "runs/${NAME}" "sut/${NAME}" "suts/${NAME}.env"' EXIT
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) winpath() { cygpath -m "$1"; } ;; *) winpath() { echo "$1"; } ;; esac

# --- naming helpers (scripts/lib/bench_naming.sh) ---
SUT=raphw/byte-buddy source scripts/lib/bench_naming.sh
assert_eq 'net/x/Foo|run(int)'          "$(split_method_entry 'net/x/Foo.run(int)')"         "split: top-level method"
assert_eq 'net/x/Foo|<init>(int)'       "$(split_method_entry 'net/x/Foo.<init>(int)')"      "split: constructor"
assert_eq 'net/x/Foo|Bar.run(int)'      "$(split_method_entry 'net/x/Foo$Bar.run(int)')"     "split: nested class"
assert_eq 'net/x/Foo|Bar$Baz.<init>()'  "$(split_method_entry 'net/x/Foo$Bar$Baz.<init>()')" "split: nested constructor"
assert_eq 'net/x/Foo|Bar.run(int)'      "$(split_method_entry 'net.x.Foo$Bar.run(int)')"     "split: dotted FQN"
assert_eq 'net/x/Foo$Bar$Baz.<init>()'  "$(method_entry_key net/x/Foo 'Bar$Baz.<init>()')"   "key: reverse of split"
assert_eq 'net/x/Foo.run(int)'          "$(method_entry_key net/x/Foo 'run(int)')"           "key: top-level"
assert_eq Baz  "$(method_call_name 'Bar$Baz.<init>()' Foo)" "call name: nested constructor"
assert_eq Foo  "$(method_call_name '<init>(int)' Foo)"      "call name: constructor"
assert_eq run  "$(method_call_name 'Bar.run(int)' Foo)"     "call name: nested method"
assert_eq getJavaVersion          "$(sanitize_method_id 'getJavaVersion()')"       "sanitize: unchanged for plain ids"
assert_eq load_ClassLoader_Map    "$(sanitize_method_id 'load(ClassLoader,Map)')"  "sanitize: unchanged for overloads"
assert_eq init_int                "$(sanitize_method_id '<init>(int)')"            "sanitize: constructor"
assert_eq Bar_Baz_run             "$(sanitize_method_id 'Bar$Baz.run()')"          "sanitize: nested"
assert_eq fmt_String_ObjectArray  "$(sanitize_method_id 'fmt(String,Object[])')"  "sanitize: varargs"
assert_eq 'constructor Foo.Bar(int)' "$(method_label 'Bar.<init>(int)' Foo)"       "label: nested constructor"

# --- ast-generator.jar: a throwaway git repo with two versions of one class ---
R="$TMP/repo"; mkdir -p "$R/mod/src/main/java/p"
git -C "$R" init -q; git -C "$R" config user.email t@t; git -C "$R" config user.name t
git -C "$R" config core.autocrlf false
cat > "$R/mod/src/main/java/p/Foo.java" <<'E'
package p;
public class Foo {
  public Foo(int x) { }
  /** doc */
  public int comments(int a) { return a + 1; }
  public void varargs(String f, Object... args) { }
  public void gone() { }
  static class Inner { void run(java.util.Map<String, Integer> m) { } }
}
E
git -C "$R" add -A; git -C "$R" commit -qm base
cat > "$R/mod/src/main/java/p/Foo.java" <<'E'
package p;
public class Foo {
  public Foo(int x) { int y = x; }
  public Foo() { }
  /** doc, changed */
  public int comments(int a) {
    // only comments and spaces changed
    return a   +   1;
  }
  public void varargs(String f, Object... args) { f.length(); }
  static class Inner { void run(java.util.Map<String, Integer> m) { m.clear(); } }
}
E
git -C "$R" commit -qam head
echo "p/Foo" > "$TMP/classes.txt"
mkdir -p "$TMP/ast"
JAR="$(winpath "$PWD/tools/jars/ast-generator.jar")"
( cd "$R" && AST_PATH_PREFIX=mod/src/main/java AST_BASE_REV=HEAD~1 AST_HEAD_REV=HEAD AST_OUT_DIR="$(winpath "$TMP/ast")" \
    java -jar "$JAR" "$(winpath "$TMP/classes.txt")" >/dev/null 2>&1 )
assert_eq 'p/Foo.<init>()' "$(cat "$TMP/ast/added_methods.txt" 2>/dev/null | tr -d '\r')" "ast: added constructor"
assert_eq 'p/Foo$Inner.run(Map)
p/Foo.<init>(int)
p/Foo.varargs(String,Object[])' "$(cat "$TMP/ast/modified_methods.txt" 2>/dev/null | tr -d '\r')" "ast: modified (nested, constructor, varargs; comment-only change ignored)"
assert_eq 'p/Foo.gone()' "$(cat "$TMP/ast/deleted_methods.txt" 2>/dev/null | tr -d '\r')" "ast: deleted"

# --- collect: the right member's code only, never the whole file ---
mkdir -p "sut/${NAME}/core/src/main/java/org/acme"
cat > "sut/${NAME}/core/src/main/java/org/acme/App.java" <<'E'
package org.acme;
public class App {
    public App(int a) { int marker_ctor_int = a; }
    public App(String s) { int marker_ctor_string = 1; }
    public int run(int a) { return a * 2; /* marker_top_run */ }
    public void fmt(String f, Object... args) { int marker_varargs = 1; }
    public void grid(int[][] g, String names[]) { int marker_arrays = 1; }
    public abstract static class Inner {
        public int run(int a) { return a * 3; /* marker_inner_run */ }
        abstract void noBody();
        public Inner() { int marker_inner_ctor = 1; }
        public Runnable anon() { return new Runnable() { public void run() { } }; }
    }
    record Point(int x, String y) { Point { int marker_compact = 1; } }
    enum Mode { A, B; int code(java.util.List<String> l) { return 1; /* marker_enum */ } }
}
E
printf '%s\n' "SUT_NAME=${NAME}" "SUT_REPO_URL=https://example.invalid/x" "SUT_BRANCH=main" "SUT_MODULE=core" \
  "SUT_BENCH_MODULE=core" "SUT_BUILD_TOOL=none" "SUT_CLASSES_DIR=core/classes" > "suts/${NAME}.env"
printf '%s\n' 'org/acme/App.<init>(int)' 'org/acme/App.run(int)' 'org/acme/App$Inner.run(int)' \
  'org/acme/App.fmt(String,Object[])' 'org/acme/App.grid(int[][],String[])' 'org/acme/App$Inner.<init>()' \
  'org/acme/App$Point.<init>(int,String)' 'org/acme/App$Mode.code(List)' \
  'org/acme/App$Inner.noBody()' 'org/acme/App.missing()' > "$TMP/added.txt"
: > "$TMP/modified.txt"; : > "$TMP/deleted.txt"
out="$(SUT=${NAME} bash scripts/pipeline/collect_applicability_targets.sh "$TMP/added.txt" "$TMP/modified.txt" "$TMP/deleted.txt" 2>&1)"
json="runs/${NAME}/1-detect/applicability-targets.json"
src() {   # <method id> → that method's snippet
  python -c "import json,sys; d=json.load(open(sys.argv[1],encoding='utf-8')); print(next(iter(d.values()))['method_sources'].get(sys.argv[2],'<none>'))" "$json" "$1"
}
assert_contains "$(src '<init>(int)')"          marker_ctor_int     "collect: constructor overload by type"
assert_eq no "$([[ "$(src '<init>(int)')" == *marker_ctor_string* ]] && echo yes || echo no)" "collect: other constructor not mixed in"
assert_contains "$(src 'run(int)')"             marker_top_run      "collect: top-level run"
assert_eq no "$([[ "$(src 'run(int)')" == *marker_inner_run* ]] && echo yes || echo no)" "collect: nested run not mixed in"
assert_contains "$(src 'Inner.run(int)')"       marker_inner_run    "collect: nested class method"
assert_contains "$(src 'fmt(String,Object[])')" marker_varargs      "collect: varargs as []"
assert_contains "$(src 'grid(int[][],String[])')" marker_arrays     "collect: arrays incl. C-style"
assert_contains "$(src 'Inner.<init>()')"       marker_inner_ctor   "collect: nested constructor"
assert_contains "$(src 'Point.<init>(int,String)')" marker_compact  "collect: compact record constructor"
assert_contains "$(src 'Mode.code(List)')"      marker_enum         "collect: enum method"
assert_eq '<none>' "$(src 'Inner.noBody()')"   "collect: method without a body skipped"
assert_eq '<none>' "$(src 'missing()')"        "collect: missing method skipped"
assert_eq 8 "$(python -c "import json,sys; d=json.load(open(sys.argv[1],encoding='utf-8')); print(len(next(iter(d.values()))['methods']))" "$json")" "collect: 8 of 10 kept (no whole-file stand-in for the other 2)"
assert_contains "$out" "not found" "collect: warns about the missing method"

# --- filter: nested-class ids map back to the AST entry ---
printf '%s\n' 'org/acme/App$Inner.run(int)' 'org/acme/App.<init>(int)' > "runs/${NAME}/1-detect/added_methods.txt"
: > "runs/${NAME}/1-detect/modified_methods.txt"
f="$(winpath "$PWD/sut/${NAME}/core/src/main/java/org/acme/App.java")"
mkdir -p "runs/${NAME}/2-smells"   # the smells step creates it in a real run
printf '[{"file_path":"%s","method_signature":"Inner.run(int)","applicable_families":["x"]},{"file_path":"%s","method_signature":"<init>(int)","applicable_families":[]}]' "$f" "$f" \
  > "runs/${NAME}/2-smells/applicability-results.json"
SUT=${NAME} bash scripts/pipeline/filter_methods.sh >/dev/null 2>&1
assert_contains "$(cat "runs/${NAME}/2-smells/smelly_methods.txt")" "| Inner.run(int) | added" "filter: nested id matched to its AST entry"
assert_contains "$(cat "runs/${NAME}/2-smells/clean_methods.txt")"  "| <init>(int) | added"    "filter: constructor id matched"

# --- method-target check (validate_benchmark.sh): constructors, nested classes, varargs ---
cat > "$TMP/AppBenchmark_x.java" <<'E'
public class AppBenchmark_x {
    @Benchmark public Object ctor() { return new App(5); }
    @Benchmark public Object nestedCtor() { return new App.Inner(); }
    @Benchmark public void fmt3() { app.fmt("a", 1, 2); }
    @Benchmark public void fmt1() { app.fmt("a"); }
    @Benchmark public int run() { return inner.run(1); }
}
E
check() { SUT=${NAME} bash scripts/pipeline/validate_benchmark.sh "$TMP/AppBenchmark_x.java" "$1" 2>&1 | head -1; }
one() {   # <@Benchmark method to keep> — writes a file with only that benchmark
  awk -v keep="$1" '/@Benchmark/ { if ($0 !~ " " keep "\\(") next } { print }' "$TMP/AppBenchmark_x.java" > "$TMP/one/AppBenchmark_x.java"
}
mkdir -p "$TMP/one"
v() { SUT=${NAME} bash scripts/pipeline/validate_benchmark.sh "$TMP/one/AppBenchmark_x.java" "$1" 2>&1 | head -1; }
one ctor;       assert_contains "$(v '<init>(int)')"            PASS "validate: constructor via new App(...)"
one nestedCtor; assert_contains "$(v 'Inner.<init>()')"         PASS "validate: nested constructor via new App.Inner()"
one fmt3;       assert_contains "$(v 'fmt(String,Object[])')"   PASS "validate: varargs call with 2 extra args"
one fmt1;       assert_contains "$(v 'fmt(String,Object[])')"   PASS "validate: varargs call with no extra args"
one run;        assert_contains "$(v 'Inner.run(int)')"         PASS "validate: nested method"
one ctor;       assert_contains "$(v 'run(int)')"               FAIL "validate: still fails when the target is not called"

finish
