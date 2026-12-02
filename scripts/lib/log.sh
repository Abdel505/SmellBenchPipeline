# scripts/lib/log.sh — the screen log shared by every pipeline script.
#
# One short line per step, with its time; the noisy output of tools (Maven, javac,
# JMH, Chat2Benchmark, ...) goes to log files and only its tail is shown on failure.
#   [12:00:01] ▶ header                         (bold cyan)
#   [12:00:01]   info line                      (hidden with LOG_LEVEL=quiet)
#   [12:00:01] build SUT (maven) ...... ok (41s)  → build/run-logs/.../build-sut.log
#   [12:00:42] check 1/6 .............. FAIL compile (39s)  → check0_compile.error.txt
#   [12:01:30] ✔ done / ⚠ warning / ✖ error
# LOG_LEVEL=quiet|normal|debug (debug also prints the tools' output on screen).
# Colours only on a terminal and never with NO_COLOR set; every line also has a text
# marker (ok / FAIL / ✔ / ⚠ / ✖), so it reads the same without colour.
#
# Not meant to be executed directly: `source` it.

LOG_LEVEL="${LOG_LEVEL:-normal}"
_LOG_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
_LOG_ROOT_M="$(cygpath -m "${_LOG_ROOT}" 2>/dev/null || echo "${_LOG_ROOT}")"
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  C_RESET=$'\e[0m' C_BOLD=$'\e[1m' C_DIM=$'\e[2m' C_RED=$'\e[31m' C_GREEN=$'\e[32m' C_YELLOW=$'\e[33m' C_CYAN=$'\e[36m'
else
  C_RESET="" C_BOLD="" C_DIM="" C_RED="" C_GREEN="" C_YELLOW="" C_CYAN=""
fi
LOG_START="${LOG_START:-$SECONDS}"

ts()       { date +%H:%M:%S; }
dim()      { printf '%s' "${C_DIM}$*${C_RESET}"; }
fmt_secs() { local s=$1; if (( s >= 60 )); then echo "$((s / 60))m $((s % 60))s"; else echo "${s}s"; fi; }
# rel <path> — the path relative to the pipeline root (short, for the screen).
rel()      { local p="$1"; p="${p#"${_LOG_ROOT}/"}"; p="${p#"${_LOG_ROOT_M}/"}"; echo "$p"; }

log_head() { echo "[$(ts)] ${C_BOLD}${C_CYAN}▶ $*${C_RESET}"; }
log_info() { [[ "${LOG_LEVEL}" == quiet ]] || echo "[$(ts)]   $*"; }
log_ok()   { echo "[$(ts)] ${C_GREEN}✔ $*${C_RESET}"; }
log_warn() { echo "[$(ts)] ${C_YELLOW}⚠ $*${C_RESET}" >&2; }
log_err()  { echo "[$(ts)] ${C_RED}✖ $*${C_RESET}" >&2; }
# log_tail <file> [lines] — the last lines of a tool's log, indented (skipped in debug,
# where the whole output was already on screen).
log_tail() { [[ "${LOG_LEVEL}" != debug && -s "$1" ]] && tail -n "${2:-20}" "$1" | sed 's/^/      /' >&2; return 0; }

# step_begin <label> … then one of step_ok / step_warn / step_fail closes the line.
step_begin() {
  STEP_LABEL="$1"; STEP_START=$SECONDS
  if [[ "${LOG_LEVEL}" == debug ]]; then
    echo "[$(ts)] ${STEP_LABEL} ..."
  else
    local s="${STEP_LABEL} "; while (( ${#s} < 34 )); do s+="."; done
    printf '[%s] %s ' "$(ts)" "$s"
  fi
}
_step_took() { fmt_secs $((SECONDS - STEP_START)); }
# step_ok [file] [note] — green "ok", e.g. "ok compile ✓ jmh-run ✓ (12s) → file".
step_ok() {
  local took; took="$(_step_took)"
  if [[ "${LOG_LEVEL}" == debug ]]; then
    log_ok "${STEP_LABEL}${2:+ — $2} (${took})"
  else
    echo "${C_GREEN}ok${C_RESET}${2:+ $2} $(dim "(${took})${1:+  → $(rel "$1")}")"
  fi
}
# step_warn <reason> [file] — yellow "FAIL <reason>": a failure the script handles itself.
step_warn() {
  local took; took="$(_step_took)"
  if [[ "${LOG_LEVEL}" == debug ]]; then
    log_warn "${STEP_LABEL}: FAIL $1 (${took})${2:+ → $(rel "$2")}"
  else
    echo "${C_YELLOW}FAIL $1${C_RESET} $(dim "(${took})${2:+  → $(rel "$2")}")"
  fi
}
# step_fail [file] — red "FAIL" plus an error line and the tail of the log file.
step_fail() {
  local took; took="$(_step_took)"
  [[ "${LOG_LEVEL}" == debug ]] || echo "${C_RED}FAIL${C_RESET}"
  log_err "${STEP_LABEL} failed (${took})${1:+ → $(rel "$1")}"
  [[ -n "${1:-}" ]] && log_tail "$1"
  return 0
}

# run_step <label> <log file> <command...> — runs the command with its output in the
# log file; on failure shows the tail and exits with the command's code.
run_step() {
  local label="$1" file="$2" rc=0; shift 2
  mkdir -p "$(dirname "$file")"
  step_begin "${label}"
  if [[ "${LOG_LEVEL}" == debug ]]; then
    "$@" > >(tee "${file}") 2>&1 || rc=$?
  else
    "$@" > "${file}" 2>&1 || rc=$?
  fi
  if (( rc != 0 )); then step_fail "${file}"; exit "${rc}"; fi
  step_ok "${file}"
}

# log_quiet_run <log file> <command...> — runs the command with its output in the log
# file (on screen too with LOG_LEVEL=debug); returns the command's exit code.
log_quiet_run() {
  local file="$1" rc=0; shift
  mkdir -p "$(dirname "$file")"
  if [[ "${LOG_LEVEL}" == debug ]]; then
    "$@" > >(tee "${file}") 2>&1 || rc=$?
  else
    "$@" > "${file}" 2>&1 || rc=$?
  fi
  return "$rc"
}
