#: Usage: python scripts/experiments/pick_target.py [--reroll]   (shortcut: pick)
#: Smell-injection experiment, step 3-4: picks ONE random method changed by the SUT's current
#: commit and ONE random smell family (F1-F22) -> runs/<sut>/experiments/<sha>.target.json
#:
#: Run on the clean commit, after detect (its method list is the input):
#:   go <sha> && detect && pick
#:
#: Commands:
#:   pick              # pick (or show the existing pick for this commit: same seed, same result)
#:   pick --reroll     # reject the current pair (reason from inject, if any) and pick another
#:
#: The choice is seeded with the commit SHA (+ the reroll number), so it is reproducible.
#: Exit codes: 0 ok · 1 error · 2 nothing left to pick (every method/family pair rejected)
import random
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import xlib as x  # noqa: E402

x.maybe_help(__file__)
args = [a for a in sys.argv[1:]]
REROLL = "--reroll" in args
unknown = [a for a in args if a != "--reroll"]
if unknown:
    x.fail(f"unknown argument(s): {' '.join(unknown)} (see pick -h)")

x.open_detail_log("pick")
full_sha, short = x.sut_head()
x.log_head(f"pick · {x.SUT_NAME or x.RUN_DIR.name} · {short}{' · reroll' if REROLL else ''}")
if not x.sut_is_clean():
    x.fail("the SUT has modified files — pick runs on the clean commit "
           "(git -C \"$SUT_GIT_DIR\" checkout -- . first).")

target_path = x.exp_file(short, ".target.json")
previous = x.read_json(target_path)

# Without --reroll an existing pick is shown again, never replaced.
if previous and not REROLL:
    x.log_ok(f"already picked for {short} (pick --reroll for another pair)")
    t = previous
else:
    # --- candidates: the methods detect + collect found (they have a body and a source) ---
    targets_json = x.DETECT_DIR / "applicability-targets.json"
    data = x.read_json(targets_json)
    if not data:
        x.fail(f"no methods in {x.rel(targets_json)} — run detect first (on this commit).")

    # detect may still hold another commit's lists: its files must be among this commit's changes.
    changed_now = set(x.git("show", "--name-only", "--format=", "HEAD").splitlines())
    listed = {x.rel_to_sut(f) for f in data}
    if changed_now and not (listed & changed_now):
        x.log_warn(f"the methods in {x.rel(targets_json)} are not from {short}'s changes — "
                   "did you run detect after go?")

    methods = []
    for java_file, info in sorted(data.items()):
        for mid in info.get("methods") or ([info["method"]] if "method" in info else []):
            methods.append((x.rel_to_sut(java_file), mid))
    templates = x.load_templates()
    families = [(t["family_id"], t.get("root_cause", "")) for t in templates]

    rejected = list(previous.get("rejected", [])) if previous else []
    reroll_n = (previous.get("reroll", 0) + 1) if (previous and REROLL) else 0
    if previous and REROLL:
        rejected.append({
            "file": previous["file"], "method_id": previous["method_id"],
            "family_id": previous["family_id"],
            "reason": (previous.get("inject_status") or {}).get("reason", "rerolled by hand"),
        })
    done = {(r["file"], r["method_id"], r["family_id"]) for r in rejected}
    pairs = [(f, m, fid) for (f, m) in methods for (fid, _) in families if (f, m, fid) not in done]
    x.log_info(f"methods: {len(methods)} changed · families: {len(families)} · "
               f"seed: {short}#{reroll_n}" + (f" · {len(rejected)} rejected" if rejected else ""))
    if not pairs:
        x.fail("every method/family pair of this commit was rejected — skip this commit "
               "(record it as not applicable).", x.EXIT_NOT_APPLICABLE)

    # Uniform over methods first, then over families (so a method with many families isn't favoured).
    rng = random.Random(f"{full_sha}#{reroll_n}")
    method_pool = sorted({(f, m) for (f, m, _) in pairs})
    f_pick, m_pick = rng.choice(method_pool)
    fam_pool = sorted({fid for (f, m, fid) in pairs if (f, m) == (f_pick, m_pick)},
                      key=lambda s: int(s[1:]) if s[1:].isdigit() else 0)
    fid_pick = rng.choice(fam_pool)
    root_cause = dict(families)[fid_pick]

    t = {
        "commit": full_sha,
        "short": short,
        "sut": x.SUT_NAME,
        "file": f_pick,                      # relative to the SUT root
        "method_id": m_pick,                 # as in applicability-targets.json / genbench
        "family_id": fid_pick,
        "root_cause": root_cause,
        "bench_class": x.bench_class_for(f_pick, m_pick),
        "seed": f"{short}#{reroll_n}",
        "reroll": reroll_n,
        "rejected": rejected,
        "picked_at": time.strftime("%Y-%m-%dT%H:%M:%S"),
    }
    x.write_json(target_path, t)

tmpl = next((tt for tt in x.load_templates() if tt["family_id"] == t["family_id"]), {})
x.log_ok(f"method  {t['method_id']}")
x.log_info(f"file    {t['file']}")
x.log_ok(f"family  {t['family_id']} · {t['root_cause']}")
x.detail(f"template: {tmpl.get('generalized_template', '')}")
x.log_info(f"bench   {t['bench_class']}")
x.log_ok(f"saved → {x.rel(target_path)}")
x.log_info("next: inject → METHOD='" + t["method_id"] + "' smells → genbench \"$SUT_GIT_DIR/"
           + t["file"] + "\" '" + t["method_id"] + "' → record injected")
