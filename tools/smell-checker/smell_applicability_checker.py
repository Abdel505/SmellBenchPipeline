#: Usage: python tools/smell-checker/smell_applicability_checker.py   (shortcut: smells)
#: Asks the LLM which smell families apply to each method in
#: runs/<sut>/1-detect/applicability-targets.json -> runs/<sut>/2-smells/applicability-results.json
#:
#: Needs in .env: LLM_API_KEY, LLM_ENDPOINT (optional LLM_MODEL, default gpt-5)
#:
#: Commands:
#:   smells                               # all methods x all templates (run after: collect)
#:   LIST_METHODS=1 smells                # list the methods, no LLM call
#:   LIST_TEMPLATES=1 smells              # list the smell family IDs, no LLM call
#:   METHOD='latest()' smells             # only this method (exact signature from LIST_METHODS);
#:                                        #   the other methods' results are kept
#:   MAX_METHODS=3 smells                 # only the first 3 methods
#:   MAX_TEMPLATES=2 smells               # only the first 2 templates
#:   TEMPLATES=<ID1>,<ID2> smells         # only these families (IDs from LIST_TEMPLATES)
#:   LOG_LEVEL=debug smells               # also print raw LLM replies (always in smells.log)
import json
import os
import re
import sys
from pathlib import Path

# -h / --help prints the "#:" block above and exits (before needing openai/.env).
if len(sys.argv) > 1 and sys.argv[1] in ("-h", "--help"):
    for _line in Path(__file__).read_text(encoding="utf-8").splitlines():
        if _line.startswith("#:"):
            print(_line[3:] if _line.startswith("#: ") else _line[2:])
    sys.exit(0)

import openai
from dotenv import load_dotenv
from time import sleep
from json_repair import repair_json
# --- LOAD ENVIRONMENT ---
# First try to load from .env file if it exists
env_file = Path(".env")
if env_file.is_file():
    load_dotenv(env_file)
else:
    # If no .env file, load_dotenv still attempts to find .env in default locations
    load_dotenv()

# --- CONFIGURATION ---
# Per-SUT folders (runs/<owner>/<repo>/...): exported by sut.env / load_sut (and by CI's load_sut.sh).
RUN_DIR    = os.environ.get("SUT_RUN_DIR") or os.path.join(
    "runs", os.environ.get("SUT") or os.environ.get("SUT_NAME") or "raphw/byte-buddy")
DETECT_DIR = os.environ.get("SUT_DETECT_DIR") or os.path.join(RUN_DIR, "1-detect")   # input
OUTPUT_DIR = os.environ.get("SUT_SMELLS_DIR") or os.path.join(RUN_DIR, "2-smells")   # output
LOG_DIR    = os.environ.get("SUT_LOG_DIR")    or os.path.join(RUN_DIR, "logs")
TARGET_JSON_PATH      = os.path.join(DETECT_DIR, "applicability-targets.json")
TEMPLATES_JSON_PATH   = str(Path(__file__).resolve().parent / "generalized_templates.json")   # next to this script
OUTPUT_JSON_PATH      = os.path.join(OUTPUT_DIR, "applicability-results.json")
ADDED_METHODS_PATH    = os.path.join(DETECT_DIR, "added_methods.txt")
MODIFIED_METHODS_PATH = os.path.join(DETECT_DIR, "modified_methods.txt")
SLEEP_BETWEEN_CALLS = 5
MAX_RETRIES = 3

# --- SCREEN LOG (same style as scripts/lib/log.sh) ---
# One short line per step; raw answers and reasoning go to smells.log in LOG_DIR.
# LOG_LEVEL=quiet|normal|debug (debug also prints the details), NO_COLOR=1 turns colours off.
import time
for _stream in (sys.stdout, sys.stderr):
    try:
        _stream.reconfigure(encoding="utf-8")   # ✔ ⚠ ✖ on a Windows console (cp1252)
    except Exception:
        pass
LOG_LEVEL = os.environ.get("LOG_LEVEL", "normal").strip().lower()
_COLOR = sys.stderr.isatty() and not os.environ.get("NO_COLOR")
def _c(code, text): return f"\033[{code}m{text}\033[0m" if _COLOR else text
_START = time.time()
_ROOT = os.getcwd().replace("\\", "/")
_DETAIL_FILE = None

def _ts(): return time.strftime("%H:%M:%S")
def fmt_secs(s):
    s = int(s)
    return f"{s // 60}m {s % 60}s" if s >= 60 else f"{s}s"
def rel(path):
    p = str(path).replace("\\", "/")
    return p[len(_ROOT) + 1:] if p.startswith(_ROOT + "/") else p
def short(path):
    """A source path from the package on: .../src/main/java/net/x/Foo.java -> net/x/Foo.java"""
    return str(path).replace("\\", "/").split("/main/java/", 1)[-1]
def class_of(path): return short(path).rsplit("/", 1)[-1].removesuffix(".java")
def _out(line): print(line, file=sys.stderr, flush=True)

def detail(msg):
    """Details for smells.log only (on screen too with LOG_LEVEL=debug)."""
    if _DETAIL_FILE:
        _DETAIL_FILE.write(msg + "\n")
        _DETAIL_FILE.flush()
    if LOG_LEVEL == "debug":
        _out(_c(2, msg))
def log_head(msg): detail(f"== {msg}"); _out(f"[{_ts()}] " + _c("1;36", f"▶ {msg}"))
def log_info(msg):
    detail(msg)
    if LOG_LEVEL != "quiet":
        _out(f"[{_ts()}]   {msg}")
def log_ok(msg):   detail(f"OK {msg}");    _out(f"[{_ts()}] " + _c(32, f"✔ {msg}"))
def log_warn(msg): detail(f"WARN {msg}");  _out(f"[{_ts()}] " + _c(33, f"⚠ {msg}"))
def log_err(msg):  detail(f"ERROR {msg}"); _out(f"[{_ts()}] " + _c(31, f"✖ {msg}"))

_step = {}
def step_begin(label):
    _step.update(label=label, start=time.time())
    if LOG_LEVEL == "debug":
        _out(f"[{_ts()}] {label} ...")
    else:
        print(f"[{_ts()}] {(label + ' ').ljust(34, '.')} ", end="", file=sys.stderr, flush=True)
def step_end(result, color=None, note=""):
    """Closes the step line: the result in colour, then the time and an optional note."""
    took = fmt_secs(time.time() - _step["start"])
    text = _c(color, result) if color else result
    tail = _c(2, f"({took}){'  ' + note if note else ''}")
    if LOG_LEVEL == "debug":
        _out(f"[{_ts()}] {_step['label']}: {text} {tail}")
    else:
        _out(f"{text} {tail}")
    detail(f"{_step['label'].strip()}: {result} ({took}) {note}".rstrip())

def fail(msg):
    log_err(msg)
    sys.exit(1)

# --- ENVIRONMENT VARIABLE HELPERS ---
def _env_flag(name):
    return os.environ.get(name, "").strip().lower() in ("1", "true", "yes")

def _env_limit(name):
    """Returns None for 'all' (the default), otherwise an integer >= 1."""
    raw = os.environ.get(name, "").strip().lower() or "all"
    if raw == "all":
        return None
    if raw.isdecimal() and int(raw) >= 1:
        return int(raw)
    fail(f"invalid {name} '{raw}' — expected 'all' or an integer >= 1.")

# --- INPUT HELPERS ---
def _load_templates():
    if not Path(TEMPLATES_JSON_PATH).is_file():
        raise FileNotFoundError(f"Required input file not found: {TEMPLATES_JSON_PATH}")
    templates = json.loads(Path(TEMPLATES_JSON_PATH).read_text(encoding="utf-8"))
    if not isinstance(templates, list):
        raise ValueError(f"Expected a JSON array in {TEMPLATES_JSON_PATH} but got {type(templates).__name__}.")
    return templates

def _build_targets(target_data):
    """Maps applicability-targets.json to one prompt-ready entry per method."""
    targets = []
    for file_path, info in target_data.items():
        if not isinstance(info, dict) or "class" not in info:
            log_warn(f"skipped {short(file_path)} — missing 'class' key in the input JSON")
            continue
        methods = info.get("methods") or ([info["method"]] if "method" in info else [])
        if not methods:
            log_warn(f"skipped {short(file_path)} — no methods found")
            continue
        method_sources = info.get("method_sources", {})
        for method in methods:
            source_code = method_sources.get(method)
            if source_code is None:
                log_warn(f"no source for {method} — using the whole code of {short(file_path)}")
                source_code = info["class"]
            targets.append({
                "class_id": f"C{len(targets) + 1}",
                "file_path": file_path,
                "source_code": source_code,
                "method_signature": method
            })
    return targets

# --- LIST COMMANDS (LIST_TEMPLATES=1 / LIST_METHODS=1): print and exit, no LLM call ---
def _load_method_set(path):
    if not Path(path).is_file():
        return set()
    return {l.strip() for l in Path(path).read_text(encoding="utf-8").splitlines() if l.strip()}

def _print_templates():
    templates = _load_templates()
    print(f"{'ID':<4} Root cause")
    for template in templates:
        print(f"{template['family_id']:<4} {template['root_cause']}")
    print(f"\n{len(templates)} templates — use e.g. TEMPLATES=F4,F11")

def _print_methods():
    targets = []
    if Path(TARGET_JSON_PATH).is_file():
        target_data = json.loads(Path(TARGET_JSON_PATH).read_text(encoding="utf-8"))
        targets = _build_targets(target_data)
    if not targets:
        print("No methods — run scripts/pipeline/collect_applicability_targets.sh first")
        return
    added_set    = _load_method_set(ADDED_METHODS_PATH)
    modified_set = _load_method_set(MODIFIED_METHODS_PATH)
    rows = []
    for target in targets:
        # Same key format as to_slash_dot_key() in scripts/pipeline/filter_methods.sh
        path = target["file_path"].replace("\\", "/").split("/main/java/")[-1].removesuffix(".java")
        method = target["method_signature"]
        key = f"{path}{'$' if '.' in method.split('(', 1)[0] else '.'}{method}"   # nested class: Foo$Bar.run()
        change_type = "added" if key in added_set else "modified" if key in modified_set else "unknown"
        rows.append((path.rsplit("/", 1)[-1], target["method_signature"], change_type))
    class_width  = max(len("Class"), *(len(row[0]) for row in rows))
    method_width = max(len("Method"), *(len(row[1]) for row in rows))
    print(f"{'#':<3} {'Class':<{class_width}} {'Method':<{method_width}} Change")
    for number, (class_name, method, change_type) in enumerate(rows, 1):
        print(f"{number:<3} {class_name:<{class_width}} {method:<{method_width}} {change_type}")
    print(f"\n{len(rows)} methods — use e.g. METHOD='{rows[0][1]}' for one method, or MAX_METHODS=3 for rows 1-3")

_list_templates = _env_flag("LIST_TEMPLATES")
_list_methods   = _env_flag("LIST_METHODS")
if _list_templates or _list_methods:
    sys.stdout.reconfigure(encoding="utf-8")
    if _list_templates:
        _print_templates()
    if _list_templates and _list_methods:
        print()
    if _list_methods:
        _print_methods()
    exit(0)

# --- RUN LIMITS ---
max_methods   = _env_limit("MAX_METHODS")
max_templates = _env_limit("MAX_TEMPLATES")

# No changed methods (e.g. a commit without Java changes): nothing to ask the LLM,
# so no API key is needed. Write empty results for the filter and stop.
_targets_raw = json.loads(Path(TARGET_JSON_PATH).read_text(encoding="utf-8")) if Path(TARGET_JSON_PATH).is_file() else None
if _targets_raw == {}:
    Path(OUTPUT_JSON_PATH).parent.mkdir(parents=True, exist_ok=True)
    Path(OUTPUT_JSON_PATH).write_text("[]", encoding="utf-8")
    log_ok(f"no changed methods — wrote empty results to {rel(OUTPUT_JSON_PATH)} (no LLM call)")
    sys.exit(0)

# Validate required environment variables
for _required in ("LLM_API_KEY", "LLM_ENDPOINT"):
    if not os.environ.get(_required):
        fail(f"environment variable {_required} is not set (GitHub secrets or .env).")

# Details of this run (raw answers, reasoning, retries): replaced every run.
Path(OUTPUT_DIR).mkdir(parents=True, exist_ok=True)
Path(LOG_DIR).mkdir(parents=True, exist_ok=True)
DETAIL_LOG_PATH = os.path.join(LOG_DIR, "smells.log")
_DETAIL_FILE = open(DETAIL_LOG_PATH, "w", encoding="utf-8")

# --- LOAD FILES ---
if not Path(TARGET_JSON_PATH).is_file():
    fail(f"input not found: {rel(TARGET_JSON_PATH)} — run collect first.")
target_data    = json.loads(Path(TARGET_JSON_PATH).read_text(encoding="utf-8"))
templates_data = _load_templates()
template_total = len(templates_data)
LLM_MODEL = os.environ.get("LLM_MODEL", "gpt-5")
log_head(f"smells · {os.environ.get('SUT_NAME') or os.environ.get('SUT') or OUTPUT_DIR} · {LLM_MODEL}")
log_info(f"input    : {rel(TARGET_JSON_PATH)} ({len(target_data)} file(s))")

# --- SELECT TEMPLATES: TEMPLATES (by ID) first, then MAX_TEMPLATES (by count) ---
_raw_templates = os.environ.get("TEMPLATES", "").strip()
if _raw_templates:
    _selected_ids = {x.strip().upper() for x in _raw_templates.split(",") if x.strip()}
    _unknown_ids = sorted(_selected_ids - {t["family_id"] for t in templates_data})
    if _unknown_ids or not _selected_ids:
        fail(f"invalid TEMPLATES '{_raw_templates}' — unknown ID(s): {', '.join(_unknown_ids) or 'none given'}. Run LIST_TEMPLATES=1 to see the valid IDs.")
    templates_data = [t for t in templates_data if t["family_id"] in _selected_ids]
if max_templates is not None:
    if max_templates > len(templates_data):
        log_warn(f"MAX_TEMPLATES={max_templates} is more than the {len(templates_data)} available — using them all.")
    templates_data = templates_data[:max_templates]
if not templates_data:
    fail(f"no templates to check in {TEMPLATES_JSON_PATH}.")
known_family_ids = {t["family_id"] for t in templates_data}
log_info(f"templates: {len(templates_data)}/{template_total} ({', '.join(t['family_id'] for t in templates_data)})")

# Build the template sent to the LLM: all its rules, plus one short example instead of the full list.
def _compact(t):
    ex = t.get("canonical_examples", [])
    short_ex = ex[0][:600] if ex else ""
    return {
        "family_id":                 t["family_id"],
        "root_cause":                t["root_cause"],
        "generalized_template":      t.get("generalized_template", ""),
        "type_and_flow_constraints": t.get("type_and_flow_constraints", []),
        "matching_rules":            t.get("matching_rules", []),
        "negative_constraints":      t.get("negative_constraints", []),
        "signals":                   t.get("signals", []),
        "example":                   short_ex,
    }

# --- MAP TARGET DATA TO PROMPT FORMAT ---
_all_targets = _build_targets(target_data)

# METHOD: check only this method (its exact signature, as LIST_METHODS shows it). Its
# result replaces only its own entry in applicability-results.json; the others are kept.
ONLY_METHOD = os.environ.get("METHOD", "").strip()
if ONLY_METHOD:
    _all_targets = [t for t in _all_targets if t["method_signature"] == ONLY_METHOD]
    if not _all_targets:
        fail(f"METHOD '{ONLY_METHOD}' not found in {rel(TARGET_JSON_PATH)} — "
             "use the exact signature from LIST_METHODS=1 smells.")
    log_info(f"method   : {ONLY_METHOD} (only this one)")

# Skipped methods stay out of the results: filter_methods.sh would count them as clean.
target_json_object_list = _all_targets if max_methods is None else _all_targets[:max_methods]
for target in target_json_object_list:
    detail(f"method: {target['file_path']} :: {target['method_signature']}")
for target in _all_targets[len(target_json_object_list):]:
    detail(f"skipped (over MAX_METHODS): {target['file_path']} :: {target['method_signature']}")
_n_skipped = len(_all_targets) - len(target_json_object_list)
log_info(f"methods  : {len(target_json_object_list)}/{len(_all_targets)}"
         + (f" ({_n_skipped} over MAX_METHODS)" if _n_skipped else ""))
log_info(f"details  : {rel(DETAIL_LOG_PATH)}")

# ---------------------------------------------------------------------------
# FOCUSED PER-TEMPLATE PROMPT
# One call per selected template.
# Chain-of-thought + calibration example keep the model focused.
# ---------------------------------------------------------------------------
SINGLE_CHECK_PROMPT = """
You are a Java performance-smell analyst.
Decide if the smell pattern below is present in the TARGET method.

TARGET METHOD:
{target_json}

SMELL TEMPLATE:
{template_json}

CONFIRMED MATCH EXAMPLE (same family — use this to calibrate your verdict):
{example}

Think step by step:
1. Compare the target method with generalized_template.
2. Check signals, matching_rules and type_and_flow_constraints against the target method line by line.
3. Check negative_constraints. If one applies, reply "applicable": false.
4. Conclude.

Reply with VALID JSON only — no markdown, no explanation:
{{
  "family_id": "{family_id}",
  "reasoning": "step-by-step evidence from the target",
  "applicable": true or false,
  "reason": "one-line summary citing exact line(s)"
}}
"""

# --- LLM CLIENT ---
client = openai.OpenAI(
    api_key=os.environ["LLM_API_KEY"],
    base_url=os.environ["LLM_ENDPOINT"].replace("/chat/completions", "")
)


# --- HELPER: strip markdown fences and extract JSON ---
def extract_json(text):
    text = text.strip()
    if text.startswith("```"):
        text = re.sub(r"^```(?:json)?\s*", "", text)
        text = re.sub(r"\s*```$", "", text)
        text = text.strip()
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        pass
    match = re.search(r"(\[.*\]|\{.*\})", text, re.DOTALL)
    if match:
        try:
            return json.loads(match.group(1))
        except json.JSONDecodeError:
            pass
    try:
        repaired = repair_json(text, return_objects=True)
        if repaired:
            return repaired
    except Exception:
        pass
    return None


SYSTEM_MSG = (
    "You are a Java performance-smell analyst. "
    "You receive a Java method and a single smell template. "
    "Carefully examine the method source and decide if the smell pattern is present. "
    "Cite exact line content when you match or reject the template. "
    "Be thorough — err on the side of marking applicable=true when the signal is present even partially, "
    "but a matching negative constraint always means applicable=false."
)

def llm_call(prompt):
    """Single LLM call with MAX_RETRIES attempts. Returns parsed JSON or None."""
    last_error = ""
    for attempt in range(1, MAX_RETRIES + 1):
        try:
            response = client.chat.completions.create(
                #model=os.environ.get("LLM_MODEL", "openai/gpt-oss-120b"),
                model=LLM_MODEL,
                messages=[
                    {"role": "system", "content": SYSTEM_MSG},
                    {"role": "user",   "content": prompt},
                ]
            )
            output_text = response.choices[0].message.content.strip()
            detail(f"raw answer: {output_text[:2000]}")
            parsed = extract_json(output_text)
            if parsed is not None:
                return parsed
            detail(f"attempt {attempt}/{MAX_RETRIES}: the answer is not valid JSON")
            last_error = "invalid JSON"
        except Exception as e:
            detail(f"attempt {attempt}/{MAX_RETRIES}: API error: {e}")
            last_error = type(e).__name__
        if attempt < MAX_RETRIES:
            sleep(SLEEP_BETWEEN_CALLS)
    detail(f"all {MAX_RETRIES} attempts failed ({last_error})")
    return None


# ---------------------------------------------------------------------------
# CHECK APPLICABILITY — one focused LLM call per selected template
# Returns (applicable family IDs or None if every call failed, IDs actually checked).
# ---------------------------------------------------------------------------
def check_applicability(target):
    applicable = []
    checked = []
    for idx, template in enumerate(templates_data):
        compact = _compact(template)
        prompt = SINGLE_CHECK_PROMPT \
            .replace("{target_json}",   json.dumps(target, indent=2)) \
            .replace("{template_json}", json.dumps(compact, indent=2)) \
            .replace("{family_id}",     template["family_id"]) \
            .replace("{example}",       json.dumps(compact.get("example") or "N/A"))
        step_begin(f"  {template['family_id']} {template['root_cause'][:24]}")
        result = llm_call(prompt)
        if result is None:
            step_end(f"FAIL llm error ({MAX_RETRIES} tries)", 31, f"→ {rel(DETAIL_LOG_PATH)}")
            if idx < len(templates_data) - 1:
                sleep(SLEEP_BETWEEN_CALLS)
            continue
        checked.append(template["family_id"])
        entry = result if isinstance(result, dict) else (result[0] if isinstance(result, list) and result else None)
        if isinstance(entry, dict):
            detail(f"{template['family_id']} reasoning: {entry.get('reasoning', '')}")
        if entry and entry.get("applicable") is True and entry.get("family_id") in known_family_ids:
            applicable.append(entry["family_id"])
            step_end("MATCH", "1;33", str(entry.get("reason", ""))[:70])
        else:
            step_end("no", 32)
        if idx < len(templates_data) - 1:
            sleep(SLEEP_BETWEEN_CALLS)

    if not checked:
        log_err("every template check failed — the method is left out of smelly/clean")
        return None, checked

    log_info(f"smelly: {', '.join(applicable)}" if applicable else "clean")
    return applicable, checked


# ---------------------------------------------------------------------------
# MAIN — check applicability for each target
# ---------------------------------------------------------------------------
if not target_json_object_list:
    Path(OUTPUT_JSON_PATH).parent.mkdir(parents=True, exist_ok=True)
    Path(OUTPUT_JSON_PATH).write_text("[]", encoding="utf-8")
    log_ok(f"no target methods — wrote empty results to {rel(OUTPUT_JSON_PATH)}")
    exit(0)

all_results = []

for i, target in enumerate(target_json_object_list):
    log_head(f"[{i + 1}/{len(target_json_object_list)}] {class_of(target['file_path'])} :: {target['method_signature']}")

    applicable_families, templates_checked = check_applicability(target)

    all_results.append({
        "class_id":            target["class_id"],
        "file_path":           target["file_path"],
        "method_signature":    target["method_signature"],
        "applicable_families": applicable_families if applicable_families is not None else [],
        "templates_checked":   templates_checked,   # "clean" only covers these families
        "check_failed":        applicable_families is None   # True = LLM error, not a real verdict
    })

    if i < len(target_json_object_list) - 1:
        sleep(SLEEP_BETWEEN_CALLS)

# --- WRITE OUTPUT TO FILE ---
Path(OUTPUT_JSON_PATH).parent.mkdir(parents=True, exist_ok=True)
written = all_results
if ONLY_METHOD and Path(OUTPUT_JSON_PATH).is_file():
    # Keep the other methods' results; replace only the entries checked now.
    try:
        previous = json.loads(Path(OUTPUT_JSON_PATH).read_text(encoding="utf-8"))
    except ValueError:
        previous = []
    done = {(r["file_path"], r["method_signature"]) for r in all_results}
    written = [r for r in previous
               if isinstance(r, dict) and (r.get("file_path"), r.get("method_signature")) not in done] + all_results
Path(OUTPUT_JSON_PATH).write_text(json.dumps(written, indent=2), encoding="utf-8")
n_smelly = sum(1 for r in all_results if r["applicable_families"])
n_failed = sum(1 for r in all_results if r["check_failed"])
n_clean  = len(all_results) - n_smelly - n_failed
summary = (f"Done in {fmt_secs(time.time() - _START)} — {n_smelly} smelly · {n_clean} clean · {n_failed} failed"
           f" ({len(all_results)} method(s) × {len(templates_data)} template(s))")
_out("")
(log_err if n_failed else log_ok)(summary)
for r in all_results:
    if r["applicable_families"]:
        _out(f"           {class_of(r['file_path'])} :: {r['method_signature']}  → {', '.join(r['applicable_families'])}")
_out("           " + _c(2, f"results: {rel(OUTPUT_JSON_PATH)}"))
_out("           " + _c(2, f"details: {rel(DETAIL_LOG_PATH)}"))
