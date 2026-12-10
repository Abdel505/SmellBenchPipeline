#: Usage: python scripts/experiments/compare.py <detect|compare|rebuild|summary> [sha]   (called by record)
#: Smell-injection experiment: verdicts and the results table.
#:   detect  <sha>  did the smell checker flag the injected family? → <sha>.inject.json "detection"
#:   compare <sha>  bootstrap clean (baseline) vs injected → <sha>-compare.json, then rebuild
#:   rebuild        results.csv from every <sha>-compare.json (one row per benchmark method)
#:   summary        results.csv as a Markdown table (CI job summary)
#: The bootstrap is tools/bootstrap/hierarchical_bootstrap_compare.py (the pipeline's own).
import csv
import io
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import xlib as x  # noqa: E402

sys.path.insert(0, str(x.ROOT / "tools" / "bootstrap"))
from hierarchical_bootstrap_compare import run as bootstrap_run  # noqa: E402

ALPHA = 0.05
CSV_FIELDS = ["sha", "file", "method", "family", "injection", "detected", "benchmark", "mode", "unit",
              "clean", "injected", "delta_pct", "slowdown_pct", "p_value", "verdict"]


def detection(short):
    """yes / no / not-run / unknown: is the picked family in the smell checker's result for the
    picked method? Only results written after the injection count (else: not-run)."""
    t = x.read_json(x.exp_file(short, ".target.json"))
    results_path = x.SMELLS_DIR / "applicability-results.json"
    patch = x.exp_file(short, ".patch")
    if not results_path.is_file():
        return "not-run", "no applicability-results.json"
    if patch.is_file() and results_path.stat().st_mtime < patch.stat().st_mtime:
        return "not-run", "smells ran before the injection"
    for r in x.read_json(results_path, []):
        if r.get("method_signature") == t["method_id"] and x.rel_to_sut(r.get("file_path", "")) == t["file"]:
            if r.get("check_failed"):
                return "unknown", "the smell check failed (LLM error)"
            if t["family_id"] not in (r.get("templates_checked") or []):
                return "unknown", f"{t['family_id']} was not checked"
            fams = r.get("applicable_families") or []
            return ("yes" if t["family_id"] in fams else "no"), f"flagged: {', '.join(fams) or 'none'}"
    return "not-run", "the method is not in the smell results (METHOD='<id>' smells)"


def cmd_detect(short):
    result, why = detection(short)
    path = x.exp_file(short, ".inject.json")
    rec = x.read_json(path) or {"status": "manual", "note": "injected by hand (no inject.json)"}
    if result == "not-run" and rec.get("detection"):   # a replay: keep the original run's answer
        x.log_info(f"detected: {rec['detection'].get('detected')} (from the original run; smells not re-run)")
        return
    rec["detection"] = {"detected": result, "detail": why, "checked_at": time.strftime("%Y-%m-%dT%H:%M:%S")}
    x.write_json(path, rec)
    (x.log_ok if result == "yes" else x.log_warn)(f"detected: {result} ({why})")


def slowdown(mode, delta_pct):
    """Positive = the injected code is slower. Throughput modes: a lower score is slower."""
    if delta_pct is None:
        return None
    return -delta_pct if mode == "thrpt" else delta_pct


def verdict(p_value, slowdown_pct, boot_verdict):
    """The performance verdict of one benchmark method (clean vs injected)."""
    if boot_verdict == "INSUFFICIENT_DATA" or p_value is None or slowdown_pct is None:
        return "insufficient-data"
    if p_value >= ALPHA:
        return "no-change"
    return "regression" if slowdown_pct > 0 else "faster"


def cmd_compare(short):
    clean = x.exp_file(short, "-clean.json")
    injected = x.exp_file(short, "-injected.json")
    if not (clean.is_file() and injected.is_file()):
        x.fail(f"need {clean.name} and {injected.name}")
    t = x.read_json(x.exp_file(short, ".target.json"))
    rec = x.read_json(x.exp_file(short, ".inject.json")) or {}
    modes = {e["benchmark"]: e.get("mode") for e in x.read_json(injected, [])}
    rows = []
    for b in bootstrap_run(str(clean), str(injected)):     # prev = clean, curr = injected
        mode = modes.get(b["benchmark"])
        s = slowdown(mode, b.get("delta_pct"))
        rows.append({
            "benchmark": b["benchmark"], "mode": mode, "unit": b.get("unit"),
            "clean": b.get("mean_prev"), "injected": b.get("mean_curr"),
            "delta_pct": b.get("delta_pct"), "slowdown_pct": s, "p_value": b.get("p_value"),
            "n_clean": b.get("n_prev"), "n_injected": b.get("n_curr"),
            "verdict": verdict(b.get("p_value"), s, b.get("verdict")), "note": b.get("note"),
        })
    out = {
        "commit": t["commit"], "file": t["file"], "method_id": t["method_id"],
        "family_id": t["family_id"], "bench_class": t["bench_class"],
        "injection": "manual" if rec.get("status") in (None, "manual") else "llm",
        "detected": (rec.get("detection") or {}).get("detected", "not-run"),
        "alpha": ALPHA, "benchmarks": rows, "compared_at": time.strftime("%Y-%m-%dT%H:%M:%S"),
    }
    x.write_json(x.exp_file(short, "-compare.json"), out)
    for r in rows:
        fmt = lambda v: "n/a" if v is None else f"{v:.4g}"   # noqa: E731
        x.log_info(f"{'.'.join(r['benchmark'].rsplit('.', 2)[-2:])}: clean {fmt(r['clean'])} · injected "
                   f"{fmt(r['injected'])} {r['unit'] or ''} · slowdown {fmt(r['slowdown_pct'])}% · "
                   f"p {fmt(r['p_value'])}")
        (x.log_ok if r["verdict"] == "regression" else x.log_warn)(f"verdict: {r['verdict']}")
    if not rows:
        x.log_warn("no common benchmark in the two runs — nothing compared")
    x.log_ok(f"saved → {x.rel(x.exp_file(short, '-compare.json'))}")
    cmd_rebuild()


def cmd_rebuild():
    rows = []
    for f in sorted(x.EXP_DIR.glob("*-compare.json")):
        c = x.read_json(f)
        for b in c.get("benchmarks", []):
            rows.append({
                "sha": c["commit"][:7], "file": c["file"], "method": c["method_id"],
                "family": c["family_id"], "injection": c.get("injection", ""),
                "detected": c.get("detected", ""), "benchmark": b["benchmark"], "mode": b.get("mode"),
                "unit": b.get("unit"), "clean": b.get("clean"), "injected": b.get("injected"),
                "delta_pct": b.get("delta_pct"), "slowdown_pct": b.get("slowdown_pct"),
                "p_value": b.get("p_value"), "verdict": b.get("verdict"),
            })
    path = x.EXP_DIR / "results.csv"
    with open(path, "w", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=CSV_FIELDS)
        w.writeheader()
        w.writerows(rows)
    x.log_ok(f"results.csv rebuilt: {len(rows)} row(s) → {x.rel(path)}")


def cmd_summary():
    path = x.EXP_DIR / "results.csv"
    rows = list(csv.DictReader(open(path, encoding="utf-8"))) if path.is_file() else []
    buf = io.StringIO()
    buf.write("| Commit | Method | Family | Detected | Clean | Injected | Slowdown | p | Verdict |\n")
    buf.write("|---|---|---|---|---|---|---|---|---|\n")

    def num(v, pct=False):
        try:
            return f"{float(v):+.1f}%" if pct else f"{float(v):.4g}"
        except (TypeError, ValueError):
            return "n/a"
    for r in rows:
        buf.write(f"| {r['sha']} | `{r['method']}` | {r['family']} | {r['detected']} | "
                  f"{num(r['clean'])} {r['unit']} | {num(r['injected'])} {r['unit']} | "
                  f"{num(r['slowdown_pct'], True)} | {num(r['p_value'])} | {r['verdict']} |\n")
    if not rows:
        buf.write("| (no results) | | | | | | | | |\n")
    print(buf.getvalue())


if __name__ == "__main__":
    x.maybe_help(__file__)
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd in ("detect", "compare") and len(sys.argv) < 3:
        x.fail(f"usage: compare.py {cmd} <sha>")
    if cmd == "detect":
        cmd_detect(sys.argv[2])
    elif cmd == "compare":
        cmd_compare(sys.argv[2])
    elif cmd == "rebuild":
        cmd_rebuild()
    elif cmd == "summary":
        cmd_summary()
    else:
        x.fail("usage: compare.py <detect|compare|rebuild|summary> [sha]")
