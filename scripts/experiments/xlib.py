"""Shared helpers for the smell-injection experiment (pick, inject, compare).

Screen log in the same style as scripts/lib/log.sh and the smell checker:
  [12:00:01] ▶ header · ✔ ok · ⚠ warning · ✖ error, one line per step;
  the full details go to runs/<sut>/logs/<name>.log.
LOG_LEVEL=quiet|normal|debug, NO_COLOR=1 turns colours off.

Paths come from the variables load_sut exports (source sut.env); every script runs from
the pipeline root (the experiment shortcuts use _pipe).
"""
import hashlib
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

for _stream in (sys.stdout, sys.stderr):
    try:
        _stream.reconfigure(encoding="utf-8")   # ✔ ⚠ ✖ on a Windows console (cp1252)
    except Exception:
        pass

# --- exit codes shared by the experiment commands ---
EXIT_OK, EXIT_ERROR, EXIT_NOT_APPLICABLE = 0, 1, 2

# --- paths ---
ROOT = Path(__file__).resolve().parents[2]          # SmellBenchPipeline/
TEMPLATES_PATH = ROOT / "tools" / "smell-checker" / "generalized_templates.json"


def _env_path(name, default):
    v = os.environ.get(name)
    return Path(v) if v else default


SUT_NAME = os.environ.get("SUT_NAME", "")
RUN_DIR = _env_path("SUT_RUN_DIR", ROOT / "runs" / (SUT_NAME or "raphw/byte-buddy"))
DETECT_DIR = _env_path("SUT_DETECT_DIR", RUN_DIR / "1-detect")
SMELLS_DIR = _env_path("SUT_SMELLS_DIR", RUN_DIR / "2-smells")
LOG_DIR = _env_path("SUT_LOG_DIR", RUN_DIR / "logs")
# EXPERIMENT_DIR overrides the output folder (CI replays write to experiments/ci/).
EXP_DIR = _env_path("EXPERIMENT_DIR", RUN_DIR / "experiments")
SUT_DIR = Path(os.environ["SUT_GIT_DIR"]) if os.environ.get("SUT_GIT_DIR") else None

# --- screen log ---
LOG_LEVEL = os.environ.get("LOG_LEVEL", "normal").strip().lower()
_COLOR = sys.stderr.isatty() and not os.environ.get("NO_COLOR")
_DETAIL = None
_STEP = {}


def _c(code, text):
    return f"\033[{code}m{text}\033[0m" if _COLOR else text


def _ts():
    return time.strftime("%H:%M:%S")


def _out(line):
    print(line, file=sys.stderr, flush=True)


def open_detail_log(name):
    """Starts runs/<sut>/logs/<name>.log (replaced every run); returns its path."""
    global _DETAIL
    LOG_DIR.mkdir(parents=True, exist_ok=True)
    path = LOG_DIR / f"{name}.log"
    _DETAIL = open(path, "w", encoding="utf-8")
    return path


def detail(msg):
    if _DETAIL:
        _DETAIL.write(str(msg) + "\n")
        _DETAIL.flush()
    if LOG_LEVEL == "debug":
        _out(_c(2, str(msg)))


def log_head(msg): detail(f"== {msg}"); _out(f"[{_ts()}] " + _c("1;36", f"▶ {msg}"))
def log_ok(msg):   detail(f"OK {msg}"); _out(f"[{_ts()}] " + _c(32, f"✔ {msg}"))
def log_warn(msg): detail(f"WARN {msg}"); _out(f"[{_ts()}] " + _c(33, f"⚠ {msg}"))
def log_err(msg):  detail(f"ERROR {msg}"); _out(f"[{_ts()}] " + _c(31, f"✖ {msg}"))


def log_info(msg):
    detail(msg)
    if LOG_LEVEL != "quiet":
        _out(f"[{_ts()}]   {msg}")


def step_begin(label):
    _STEP.update(label=label, start=time.time())
    detail(f"-- {label}")
    if LOG_LEVEL == "debug":
        _out(f"[{_ts()}] {label} ...")
    else:
        print(f"[{_ts()}] {(label + ' ').ljust(34, '.')} ", end="", file=sys.stderr, flush=True)


def step_end(result, color=32, note=""):
    took = f"{time.time() - _STEP.get('start', time.time()):.1f}s"
    detail(f"-- {_STEP.get('label')}: {result} {note} ({took})")
    if LOG_LEVEL == "debug":
        _out(f"[{_ts()}] {_STEP.get('label')}: {_c(color, result)} {note} ({took})")
    else:
        _out(f"{_c(color, result)}{(' ' + note) if note else ''} {_c(2, '(' + took + ')')}")


def fail(msg, code=EXIT_ERROR):
    log_err(msg)
    sys.exit(code)


def rel(path):
    """A path relative to the pipeline root (short, for the screen)."""
    p = str(path).replace("\\", "/")
    root = str(ROOT).replace("\\", "/")
    return p[len(root) + 1:] if p.startswith(root + "/") else p


def maybe_help(script_file):
    """-h / --help prints the script's "#:" block and exits."""
    if len(sys.argv) > 1 and sys.argv[1] in ("-h", "--help"):
        for line in Path(script_file).read_text(encoding="utf-8").splitlines():
            if line.startswith("#:"):
                print(line[3:] if line.startswith("#: ") else line[2:])
        sys.exit(0)


# --- SUT ---
def need_sut():
    if SUT_DIR is None or not (SUT_DIR / ".git").exists():
        fail("SUT_GIT_DIR is not set or not a git checkout — run 'source sut.env' first.")
    return SUT_DIR


def git(*args, check=True):
    """git -C <SUT> ...; returns stdout (stripped)."""
    r = subprocess.run(["git", "-C", str(need_sut()), *args], capture_output=True, text=True,
                       encoding="utf-8", errors="replace")
    if check and r.returncode != 0:
        fail(f"git {' '.join(args)} failed: {r.stderr.strip()}")
    return r.stdout.strip()


def sut_head():
    """(full SHA, short id) of the SUT's HEAD. The short id (7 chars) names the files."""
    full = git("rev-parse", "HEAD")
    return full, full[:7]


def sut_is_clean():
    """True when no tracked file of the SUT is modified (untracked generated files are fine)."""
    return git("status", "--porcelain", "--untracked-files=no") == ""


def rel_to_sut(path):
    """A source path relative to the SUT root (machine-independent, works locally and in CI)."""
    p = str(path).replace("\\", "/")
    s = str(need_sut()).replace("\\", "/")
    if p.lower().startswith(s.lower() + "/"):
        return p[len(s) + 1:]
    m = re.search(r"/sut/[^/]+/[^/]+/(.*)$", p)   # recorded on another machine
    return m.group(1) if m else p


# --- experiment files ---
def exp_file(short, suffix):
    """runs/<sut>/experiments/<short><suffix>, e.g. exp_file('d7bf69f', '.target.json')."""
    return EXP_DIR / f"{short}{suffix}"


def read_json(path, default=None):
    path = Path(path)
    if not path.is_file():
        return default
    return json.loads(path.read_text(encoding="utf-8-sig"))


def write_json(path, data):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def load_templates():
    data = json.loads(TEMPLATES_PATH.read_text(encoding="utf-8"))
    if not isinstance(data, list) or not data:
        fail(f"no templates in {rel(TEMPLATES_PATH)}")
    return data


# --- method ids (same rules as scripts/lib/bench_naming.sh) ---
def sanitize_method_id(method_id):
    """Python copy of sanitize_method_id in scripts/lib/bench_naming.sh (tested for parity)."""
    s = method_id.replace("<init>", "init").replace("[]", "Array").replace(",", "_")
    s = s.replace("(", "_").replace(")", "").replace(".", "_").replace("$", "_")
    s = re.sub(r"[^A-Za-z0-9_]", "_", s)
    if s.endswith("_"):
        s = s[:-1]
    if len(s) > 60:
        h = hashlib.md5(method_id.encode("utf-8")).hexdigest()[:8]
        s = s[:51]
        if s.endswith("_"):
            s = s[:-1]
        s = f"{s}_{h}"
    return s


def bench_class_for(java_file, method_id):
    """<Class>Benchmark_<sanitized id>: the class name generate_benchmark.sh gives the benchmark."""
    cls = Path(str(java_file).replace("\\", "/")).name.removesuffix(".java")
    return f"{cls}Benchmark_{sanitize_method_id(method_id)}"


def member_name(method_id):
    """The Java name of the member: 'Bar.run(int)' -> 'run'; constructors -> their class name."""
    head = method_id.split("(", 1)[0]
    member = head.rsplit(".", 1)[-1]
    if member == "<init>":
        owner = head.rsplit(".", 1)[0] if "." in head else ""
        return owner.rsplit("$", 1)[-1] if owner else None
    return member
