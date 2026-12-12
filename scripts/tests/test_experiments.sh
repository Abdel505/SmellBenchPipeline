#!/bin/bash
# Tests for the smell-injection experiment tools (scripts/experiments/, no LLM, no JMH):
# bench-class naming parity with bash, pick (reproducible, reroll, clean-SUT guard),
# record snapshot/restore of the baseline, compare (verdict, detection, results.csv),
# and the experiment.env load-order guard. Uses a throw-away SUT "zz-test/exp".
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
source scripts/lib/bench_naming.sh

NAME=zz-test/exp
trap 'rm -rf suts/zz-test runs/zz-test sut/zz-test' EXIT
rm -rf suts/zz-test runs/zz-test sut/zz-test
mkdir -p suts/zz-test && echo SUT_BUILD_TOOL=none > suts/zz-test/exp.env

# --- 1. bench class names: Python copy == scripts/lib/bench_naming.sh ---
for id in 'run()' 'Bar.run(int)' '<init>(int)' 'Bar$Baz.<init>()' 'fmt(Object[])' 'doWork(String,int)' \
          'StackMapFrameHandler$Default$WithPreservedArguments$WithArgumentCopy.translateFrame(MethodVisitor,int,int,Object[],int,Object[])'; do
  py="$(python -c 'import sys; sys.path.insert(0,"scripts/experiments"); import xlib; print(xlib.sanitize_method_id(sys.argv[1]))' "$id" 2>/dev/null)"
  assert_eq "$(sanitize_method_id "$id")" "$py" "sanitize parity: $id"
done

# --- a fake SUT with one commit, and detect output for it ---
SUTD="sut/${NAME}"
mkdir -p "$SUTD/src/main/java/p"
git -C "$SUTD" init -q
printf 'package p;\npublic class A {\n    public int f(int x) {\n        return x + 1;\n    }\n    public int g() {\n        return 2;\n    }\n}\n' > "$SUTD/src/main/java/p/A.java"
git -C "$SUTD" add -A && git -C "$SUTD" -c user.name=t -c user.email=t@t commit -qm init
SHA="$(git -C "$SUTD" rev-parse HEAD)"; SHORT="${SHA:0:7}"
RUN="runs/${NAME}"
mkdir -p "$RUN/1-detect"
python - "$PWD/$SUTD/src/main/java/p/A.java" "$RUN/1-detect/applicability-targets.json" <<'EOF'
import json, sys
src = open(sys.argv[1]).read()
json.dump({sys.argv[1]: {"class": src, "methods": ["f(int)", "g()"],
           "method_sources": {"f(int)": src, "g()": src}}}, open(sys.argv[2], "w"))
EOF

xp() { (SUT="$NAME"; source scripts/lib/sut_config.sh; load_sut "$NAME" >/dev/null 2>&1; NO_COLOR=1 "$@"); }

# --- 2. pick ---
out="$(xp python scripts/experiments/pick_target.py 2>&1)"; rc=$?
assert_eq 0 "$rc" "pick exits 0"
T="$RUN/experiments/${SHORT}.target.json"
assert_eq yes "$([[ -f "$T" ]] && echo yes)" "pick writes <sha>.target.json"
first="$(python -c 'import json,sys; t=json.load(open(sys.argv[1])); print(t["method_id"], t["family_id"], t["bench_class"])' "$T")"
assert_contains "$first" "Benchmark_" "target has a bench class"
rm -f "$T"; xp python scripts/experiments/pick_target.py >/dev/null 2>&1
again="$(python -c 'import json,sys; t=json.load(open(sys.argv[1])); print(t["method_id"], t["family_id"], t["bench_class"])' "$T")"
assert_eq "$first" "$again" "same commit → same pick (seeded)"
xp python scripts/experiments/pick_target.py --reroll >/dev/null 2>&1
rr="$(python -c 'import json,sys; t=json.load(open(sys.argv[1])); print(t["reroll"], len(t["rejected"]), t["method_id"], t["family_id"])' "$T")"
assert_eq "1 1" "${rr% * *}" "reroll: number 1, one rejected pair"
assert_eq no "$([[ "${rr#* * }" == "${first% *}" ]] && echo yes || echo no)" "reroll picks another pair"
echo "// dirty" >> "$SUTD/src/main/java/p/A.java"
xp python scripts/experiments/pick_target.py >/dev/null 2>&1; rc=$?
assert_eq 1 "$rc" "pick refuses a modified SUT"
git -C "$SUTD" checkout -q -- .

# --- 3. record snapshot / restore keeps the baseline ---
mkdir -p "$RUN/state" "$RUN/benchmarks/p"
echo A > "$RUN/state/best-result.json"; echo X > "$RUN/benchmarks/p/X.java"
xp bash scripts/experiments/record.sh snapshot >/dev/null 2>&1
echo B > "$RUN/state/best-result.json"; echo Y > "$RUN/benchmarks/p/Y.java"
echo m > "$RUN/state/coverage-matrix.csv"; mkdir -p "$RUN/4-reports" && echo r > "$RUN/4-reports/d.html"
xp bash scripts/experiments/record.sh restore >/dev/null 2>&1
assert_eq A "$(cat "$RUN/state/best-result.json")" "restore: best-result back"
assert_eq "X.java" "$(ls "$RUN/benchmarks/p" | tr '\n' ' ' | xargs)" "restore: new benchmark removed"
assert_eq no "$([[ -e "$RUN/state/coverage-matrix.csv" || -e "$RUN/4-reports" ]] && echo yes || echo no)" "restore: files created since are removed"
assert_eq no "$([[ -d "$RUN/logs/experiment-snapshot" ]] && echo yes || echo no)" "restore: snapshot dropped"
out="$(xp bash scripts/experiments/record.sh clean 2>&1)"; rc=$?
assert_eq 1 "$rc" "record clean without injected result fails"

# --- 3b. record clean saves the runbench result (no JMH run of its own) ---
BC="$(python -c 'import json,sys; print(json.load(open(sys.argv[1]))["bench_class"])' "$T")"
fake_result() {   # fake_result <touch -d date>: a jmh-result.json with one entry of BC
  printf '[{"benchmark": "p.%s.bench", "mode": "thrpt", "forks": 1, "primaryMetric": {"score": 1, "scoreUnit": "ops/s", "rawData": [[1]]}}]' \
    "$BC" > "$RUN/state/jmh-result.json"
  touch -d "$1" "$RUN/state/jmh-result.json"
}
mkdir -p "$RUN/experiments"; echo A > "$RUN/state/best-result.json"
xp bash scripts/experiments/record.sh snapshot >/dev/null 2>&1
fake_result now; cp "$RUN/state/jmh-result.json" "$RUN/experiments/${SHORT}-injected.json"
touch -d '-2 minutes' "$SUTD/src/main/java/p/A.java"   # git checkout -- . time
fake_result '-5 minutes'                                # the injected run's result
out="$(xp bash scripts/experiments/record.sh clean 2>&1)"; rc=$?
assert_eq 1 "$rc" "record clean refuses a result older than the clean code"
assert_contains "$out" "runbench ${BC}" "record clean says to run runbench first"
fake_result 'now'; echo B > "$RUN/state/best-result.json"   # what runbench would change
out="$(xp bash scripts/experiments/record.sh clean 2>&1)"; rc=$?
assert_eq yes "$([[ -f "$RUN/experiments/${SHORT}-clean.json" ]] && echo yes)" "record clean saves <sha>-clean.json"
assert_eq A "$(cat "$RUN/state/best-result.json")" "record clean restores the baseline"
rm -f "$RUN/state/jmh-result.json" "$RUN/experiments/${SHORT}-clean.json" "$RUN/experiments/${SHORT}-injected.json"

# --- 3c. record injected also only saves the runbench result ---
xp bash scripts/experiments/record.sh snapshot >/dev/null 2>&1
echo "// smell" >> "$SUTD/src/main/java/p/A.java"               # what inject would change
echo "package p; class ${BC} {}" > "$SUTD/src/main/java/p/${BC}.java"   # what matrix would generate
fake_result '-5 minutes'; touch "$SUTD/src/main/java/p/A.java"
out="$(xp bash scripts/experiments/record.sh injected 2>&1)"; rc=$?
assert_eq 1 "$rc" "record injected refuses a result older than the injected code"
assert_contains "$out" "runbench ${BC}" "record injected says to run runbench first"
fake_result 'now'; echo B > "$RUN/state/best-result.json"
out="$(xp bash scripts/experiments/record.sh injected 2>&1)"; rc=$?
assert_eq 0 "$rc" "record injected exits 0 with a fresh result"
assert_eq yes "$([[ -f "$RUN/experiments/${SHORT}-injected.json" ]] && echo yes)" "record injected saves <sha>-injected.json"
assert_eq yes "$([[ -f "$RUN/experiments/${SHORT}.bench/p/${BC}.java" ]] && echo yes)" "record injected saves the benchmark"
assert_eq A "$(cat "$RUN/state/best-result.json")" "record injected restores the baseline"
git -C "$SUTD" checkout -q -- .; rm -f "$SUTD/src/main/java/p/${BC}.java" "$RUN/state/jmh-result.json"
rm -rf "$RUN/experiments/${SHORT}-injected.json" "$RUN/experiments/${SHORT}.bench" "$RUN/experiments/${SHORT}.inject.json"
xp bash scripts/experiments/record.sh restore >/dev/null 2>&1

# --- 4. compare: verdict, detection, results.csv ---
python - "$RUN/experiments" "$SHORT" <<'EOF'
import json, random, sys
d, s = sys.argv[1:3]
def run(mu):
    rng = random.Random(mu)
    raw = [[[rng.gauss(mu, mu * 0.01) for _ in range(5)] for _ in range(3)]]
    flat = [v for f in raw[0] for v in f]
    return [{"benchmark": "p.ABenchmark_f_int.bench", "mode": "thrpt",
             "primaryMetric": {"score": sum(flat) / len(flat), "scoreUnit": "ops/s", "rawData": raw[0]}}]
json.dump(run(1000.0), open(f"{d}/{s}-clean.json", "w"))
json.dump(run(700.0), open(f"{d}/{s}-injected.json", "w"))
open(f"{d}/{s}.patch", "w").write("x")
EOF
mkdir -p "$RUN/2-smells"
fam="$(python -c 'import json,sys; print(json.load(open(sys.argv[1]))["family_id"])' "$T")"
mid="$(python -c 'import json,sys; print(json.load(open(sys.argv[1]))["method_id"])' "$T")"
printf '[{"file_path": "%s", "method_signature": "%s", "applicable_families": ["%s"], "templates_checked": ["%s"], "check_failed": false}]' \
  "$PWD/$SUTD/src/main/java/p/A.java" "$mid" "$fam" "$fam" > "$RUN/2-smells/applicability-results.json"
xp python scripts/experiments/compare.py detect "$SHORT" >/dev/null 2>&1
det="$(python -c 'import json,sys; print(json.load(open(sys.argv[1]))["detection"]["detected"])' "$RUN/experiments/${SHORT}.inject.json")"
assert_eq yes "$det" "detect: family flagged by smells"
xp python scripts/experiments/compare.py compare "$SHORT" >/dev/null 2>&1
v="$(python -c 'import json,sys; b=json.load(open(sys.argv[1]))["benchmarks"][0]; print(b["verdict"], b["slowdown_pct"] > 0)' "$RUN/experiments/${SHORT}-compare.json")"
assert_eq "regression True" "$v" "compare: 30% lower throughput = regression"
rows="$(python -c 'import csv,sys; r=list(csv.DictReader(open(sys.argv[1]))); print(len(r), r[0]["detected"], r[0]["verdict"], r[0]["injection"])' "$RUN/experiments/results.csv")"
assert_eq "1 yes regression manual" "$rows" "results.csv row"
v="$(python -c 'import sys; sys.path.insert(0,"scripts/experiments"); import compare as c; print(c.verdict(0.5, 3.0, "NOT_SIGNIFICANT"), c.verdict(0.01, -4.0, "SIGNIFICANT"), c.verdict(None, None, "INSUFFICIENT_DATA"), c.slowdown("avgt", 10.0), c.slowdown("thrpt", 10.0))' 2>/dev/null)"
assert_eq "no-change faster insufficient-data 10.0 -10.0" "$v" "verdict + slowdown rules"

# --- 5. experiment.env needs sut.env first ---
out="$(bash -c 'source scripts/experiments/experiment.env' 2>&1)"; rc=$?
assert_eq 1 "$rc" "experiment.env alone refuses to load"
assert_contains "$out" "source sut.env" "experiment.env says what to do"
out="$(bash -c 'source sut.env >/dev/null 2>&1; source scripts/experiments/experiment.env && declare -F pick inject record replay | wc -l')"
assert_eq 4 "$(echo "$out" | tr -d ' ')" "experiment.env defines pick, inject, record, replay"

finish
