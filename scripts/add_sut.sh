#!/bin/bash
#: Usage: bash scripts/add_sut.sh <git-url> [name] [--module <dir>] [--force]   (shortcut: addsut)
#: Clones a Java repo into sut/<owner>/<repo>, detects its settings and writes suts/<owner>/<repo>.env,
#: plus empty data/<owner>/<repo>/, benchmarks/…, bench-reports/… and pipeline-output/… folders.
#: The SUT name is owner/repo, taken from the URL (override: second argument, also owner/repo).
#:
#: Detected: build tool (pom.xml -> maven, build.gradle[.kts] -> gradle), default branch,
#: source module (folder holding src/main/java), benchmark module, BenchAccess helper package.
#: A repo with several src/main/java folders needs --module <dir> (the production code).
#:
#: Commands:
#:   addsut https://github.com/google/gson --module gson
#:   addsut https://gitlab.example.com/a/b/project someone/my-project
#:   SUT=google/gson source sut.env      # then use it (or SUT=gson when only one owner has a gson)
set -euo pipefail

# -h / --help prints the "#:" block above and exits.
source "$(dirname "$0")/lib/help.sh"
maybe_show_help "${1:-}"

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"
die() { echo "[addsut] $*" >&2; exit 2; }

# --- Args ---
URL="" NAME="" MODULE="" MODULE_SET=0 FORCE=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --module) [[ $# -ge 2 ]] || die "--module needs a value"; MODULE="${2%/}"; MODULE_SET=1; shift 2 ;;
    --force)  FORCE=1; shift ;;
    -*)       die "unknown option $1" ;;
    *)        if [[ -z "$URL" ]]; then URL="$1"; elif [[ -z "$NAME" ]]; then NAME="$1"; else die "too many arguments"; fi; shift ;;
  esac
done
[[ -n "$URL" ]] || die "usage: add_sut.sh <git-url> [name] [--module <dir>] [--force]"
# The SUT's name is owner/repo, taken from the URL's last two parts
# (https://github.com/google/gson → google/gson; git@github.com:google/gson.git → google/gson).
if [[ -z "$NAME" ]]; then
  _u="${URL%/}"; _u="${_u%.git}"; _u="${_u//://}"
  NAME="$(basename "$(dirname "$_u")")/$(basename "$_u")"
fi
[[ "$NAME" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] \
  || die "invalid name '$NAME' (owner/repo; letters, digits, . _ - only)"
CFG="suts/${NAME}.env"
[[ ! -f "$CFG" || $FORCE -eq 1 ]] || die "${CFG} already exists (use --force to overwrite)"

# --- Clone (reuse an existing, finished clone) ---
# Blobless clone (--filter=blob:none): the full commit history (detect, commits) but file contents
# only for the checked-out commit; older contents are fetched on demand. Much faster for big repos.
DIR="sut/${NAME}"
if [[ -d "${DIR}/.git" ]]; then
  # --git-dir: on a broken .git, "git -C" would silently fall back to the pipeline repo itself.
  git --git-dir="${DIR}/.git" rev-parse --verify -q HEAD >/dev/null \
    && [[ -n "$(ls -A "$DIR" | grep -vx .git)" ]] \
    || die "${DIR} is a clone that is not finished (still running, or stopped): wait for it, or delete ${DIR} and rerun"
  echo "[addsut] Reusing existing clone ${DIR}"
else
  echo "[addsut] Cloning ${URL} into ${DIR} (blobless; big repos take a few minutes)..."
  git clone -q --filter=blob:none "$URL" "$DIR"
fi
BRANCH="$(git -C "$DIR" symbolic-ref --short HEAD 2>/dev/null || echo main)"

# --- Build tool ---
if   [[ -f "${DIR}/pom.xml" ]]; then TOOL=maven
elif [[ -f "${DIR}/build.gradle" || -f "${DIR}/build.gradle.kts" ]]; then TOOL=gradle
else TOOL=none; echo "[addsut] WARN: no pom.xml or build.gradle — set SUT_BUILD_TOOL by hand in ${CFG}" >&2
fi

# --- Modules: every folder holding src/main/java ("" = repo root) ---
mapfile -t MODULES < <(cd "$DIR" && find . -path '*/src/main/java' -type d \
  -not -path '*/target/*' -not -path '*/build/*' -not -path '*/.git/*' \
  | sed -e 's|^\./||' -e 's|/\{0,1\}src/main/java$||' | sort)
[[ ${#MODULES[@]} -gt 0 ]] || die "no src/main/java folder found in ${DIR}"
if (( MODULE_SET )); then
  printf '%s\n' "${MODULES[@]}" | grep -qxF -- "$MODULE" || die "module '${MODULE}' has no src/main/java; found: ${MODULES[*]}"
elif [[ ${#MODULES[@]} -eq 1 ]]; then
  MODULE="${MODULES[0]}"
else
  { echo "[addsut] multiple modules found, rerun with --module <dir>:"; printf '  %s\n' "${MODULES[@]}"; } >&2
  exit 2
fi

# Benchmark module: first module named like "*bench*", else the production module.
BENCH_MODULE="$MODULE"
for m in "${MODULES[@]}"; do [[ "$m" == *bench* ]] && { BENCH_MODULE="$m"; break; }; done

# --- Build command + classes dir per tool ---
case "$TOOL" in
  maven)  BUILD_CMD="-q ${MODULE:+-pl ${MODULE} -am }compile"; CLASSES="${MODULE:+${MODULE}/}target/classes" ;;
  gradle) BUILD_CMD="-q ${MODULE:+:${MODULE//\//:}}:compileJava"; CLASSES="${MODULE:+${MODULE}/}build/classes/java/main" ;;
  *)      BUILD_CMD="";                                       CLASSES="${MODULE:+${MODULE}/}classes" ;;
esac

# --- Top package: descend while a folder has exactly one subfolder and no classes ---
# (module-info.java / package-info.java are not classes, so they don't stop the descent.)
pkg_dir="${DIR}/${MODULE:+${MODULE}/}src/main/java"; pkg=""
while :; do
  mapfile -t subs < <(find "$pkg_dir" -mindepth 1 -maxdepth 1 -type d)
  [[ ${#subs[@]} -eq 1 && -z "$(find "$pkg_dir" -maxdepth 1 -name '*.java' \
       -not -name module-info.java -not -name package-info.java -print -quit)" ]] || break
  pkg_dir="${subs[0]}"; pkg="${pkg:+${pkg}.}$(basename "$pkg_dir")"
done
HELPER_PKG="${pkg:+${pkg}.}benchmark"

# --- Write config + per-SUT folders ---
mkdir -p "$(dirname "$CFG")" "data/${NAME}" "benchmarks/${NAME}" "bench-reports/${NAME}" "pipeline-output/${NAME}"
# Every value is shell-quoted (printf %q), so spaces and shell characters (& # $ ...) survive sourcing.
q() { printf %q "$1"; }
{
  echo "# SUT config: ${NAME}. Written by scripts/add_sut.sh — check it, then: SUT=${NAME} source sut.env"
  echo "# Paths are relative to the SUT root (sut/${NAME}/)."
  echo "SUT_NAME=$(q "$NAME")"
  echo "SUT_REPO_URL=$(q "$URL")"
  echo "SUT_BRANCH=$(q "$BRANCH")"
  echo "SUT_MODULE=$(q "$MODULE")"
  echo "SUT_BENCH_MODULE=$(q "$BENCH_MODULE")"
  echo "SUT_BUILD_TOOL=$(q "$TOOL")"
  echo "SUT_BUILD_CMD=$(q "$BUILD_CMD")"
  echo "SUT_CLASSES_DIR=$(q "$CLASSES")"
  echo "SUT_BENCH_HELPER_PKG=$(q "$HELPER_PKG")"
} > "$CFG"

echo "[addsut] Wrote ${CFG}:"
sed -n 's/^SUT_/  SUT_/p' "$CFG"
echo "[addsut] Next: SUT=${NAME} source sut.env"
