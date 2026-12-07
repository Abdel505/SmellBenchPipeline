#!/bin/bash
#: Usage: [SUT=<name>] bash scripts/setup/prepare_sut.sh [--undo]   (shortcut: prepare)
#: Makes a cloned SUT able to compile generated JMH benchmarks. Safe to run again (no-op).
#: Run automatically by addsut, load_sut.sh and go/latest; run it by hand after a manual checkout.
#:
#: What it does (only where missing):
#:   1. Build wrapper  : Maven SUT without mvnw/mvnw.cmd -> copies tools/maven-wrapper/ in
#:                       (the wrapper downloads Maven itself; no local Maven install needed).
#:                       Gradle SUT without gradlew -> error (add the wrapper by hand).
#:   2. JMH dependency : jmh-core 1.37 (provided / compileOnly) in SUT_BENCH_MODULE's build file.
#:   3. Warnings       : failOnWarning=false for maven-compiler-plugin, only if the SUT sets it to true.
#:   4. module-info    : "requires static jmh.core;", only if the build compiles module-info.java.
#: Every edit is marked "smellbench-prepare", so --undo removes it exactly
#: (go/latest undo before checkout so git never conflicts with the patched files).
#:
#: Commands:
#:   prepare                     # current SUT
#:   SUT=gson prepare            # a given SUT
#:   prepare --undo              # remove the edits (wrapper files added by prepare too)
set -euo pipefail

source "$(dirname "$0")/../lib/help.sh"
maybe_show_help "${1:-}"

UNDO=0
case "${1:-}" in
  "")     ;;
  --undo) UNDO=1 ;;
  *)      echo "prepare: unknown argument '$1' (see -h)" >&2; exit 2 ;;
esac

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../lib/log.sh"   # screen log (LOG_LEVEL=quiet|normal|debug, NO_COLOR=1)
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
source "${SCRIPT_DIR}/../lib/sut_config.sh"
load_sut || exit 1

[[ -d "${SUT_GIT_DIR}/.git" ]] || { log_err "$(rel "${SUT_GIT_DIR}") is not cloned"; exit 1; }
PY="$(command -v python || command -v python3 || true)"
[[ -n "$PY" ]] || { log_err "python not found"; exit 1; }

WRAPPER_TEMPLATE="${ROOT_DIR}/tools/maven-wrapper"
# Wrapper files prepare added (relative to the SUT root) are listed in ADDED_LIST, so --undo
# deletes only those, never a wrapper the SUT ships.
ADDED_LIST="${SUT_GIT_DIR}/.mvn/wrapper/.smellbench-added"

undo_wrapper() {
  [[ -f "$ADDED_LIST" ]] || return 0
  local f
  while IFS= read -r f; do
    [[ -n "$f" ]] && rm -f "${SUT_GIT_DIR}/${f}"
  done < "$ADDED_LIST"
  rm -f "$ADDED_LIST"
  rmdir "${SUT_GIT_DIR}/.mvn/wrapper" 2>/dev/null || true
  rmdir "${SUT_GIT_DIR}/.mvn" 2>/dev/null || true
  log_info "wrapper: removed the Maven wrapper added by prepare"
}

ensure_wrapper() {
  case "${SUT_BUILD_TOOL}" in
    maven)
      if [[ -f "${SUT_GIT_DIR}/mvnw" || -f "${SUT_GIT_DIR}/mvnw.cmd" ]]; then
        log_info "wrapper: SUT ships mvnw"
        return 0
      fi
      mkdir -p "${SUT_GIT_DIR}/.mvn/wrapper"
      local added=(mvnw mvnw.cmd)
      cp "${WRAPPER_TEMPLATE}/mvnw" "${WRAPPER_TEMPLATE}/mvnw.cmd" "${SUT_GIT_DIR}/"
      chmod +x "${SUT_GIT_DIR}/mvnw"
      if [[ ! -f "${SUT_GIT_DIR}/.mvn/wrapper/maven-wrapper.properties" ]]; then
        cp "${WRAPPER_TEMPLATE}/maven-wrapper.properties" "${SUT_GIT_DIR}/.mvn/wrapper/"
        added+=(.mvn/wrapper/maven-wrapper.properties)
      fi
      # mvnw downloads the jar on first use; list it so --undo removes it too.
      [[ -f "${SUT_GIT_DIR}/.mvn/wrapper/maven-wrapper.jar" ]] || added+=(.mvn/wrapper/maven-wrapper.jar)
      printf '%s\n' "${added[@]}" > "$ADDED_LIST"
      log_info "wrapper: added the Maven wrapper from tools/maven-wrapper/"
      ;;
    gradle)
      if [[ ! -f "${SUT_GIT_DIR}/gradlew" && ! -f "${SUT_GIT_DIR}/gradlew.bat" ]]; then
        log_err "Gradle SUT without gradlew — add a Gradle wrapper to $(rel "${SUT_GIT_DIR}")"
        return 1
      fi
      log_info "wrapper: SUT ships gradlew"
      ;;
  esac
}

# prepare_py <args> — runs lib/prepare_sut.py, its "[prepare_sut] ..." lines as info lines.
prepare_py() {
  "$PY" "${SCRIPT_DIR}/../lib/prepare_sut.py" "$@" | while IFS= read -r l; do log_info "${l#\[prepare_sut\] }"; done
}

if (( UNDO )); then
  log_head "prepare --undo · ${SUT_NAME}"
  prepare_py undo "${SUT_GIT_DIR}" "${SUT_BENCH_MODULE}"
  undo_wrapper
  log_ok "pipeline edits removed from ${SUT_NAME}"
  exit 0
fi

case "${SUT_BUILD_TOOL}" in
  maven|gradle) ;;
  *) log_ok "SUT_BUILD_TOOL='${SUT_BUILD_TOOL}': nothing to prepare (set maven|gradle in suts/${SUT_NAME}.env)"; exit 0 ;;
esac

log_head "prepare · ${SUT_NAME} · ${SUT_BUILD_TOOL} · benchmark module '${SUT_BENCH_MODULE:-<root>}'"
ensure_wrapper
prepare_py apply "${SUT_GIT_DIR}" "${SUT_BENCH_MODULE}" "${SUT_BUILD_TOOL}"
log_ok "Done in $(fmt_secs $((SECONDS - LOG_START)))"
