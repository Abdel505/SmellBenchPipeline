#!/bin/bash
#: Usage: bash tools/ast-generator/build.sh
#: Compiles tools/ast-generator/src/ASTGenerator.java and writes tools/jars/ast-generator.jar.
#:
#: The dependencies (JavaParser 3.24.4 and the other bundled libraries) are taken from
#: tools/ast-generator/deps.jar (an earlier build of the tool), kept for this purpose. Only the
#: ASTGenerator classes are replaced. Needs JDK 17+ (JAVA_HOME or the javac on PATH).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SRC="${ROOT_DIR}/tools/ast-generator/src/ASTGenerator.java"
DEPS_JAR="${ROOT_DIR}/tools/ast-generator/deps.jar"
OUT_JAR="${ROOT_DIR}/tools/jars/ast-generator.jar"
BUILD_DIR="${ROOT_DIR}/build/ast-generator"

if [[ -n "${JAVA_HOME:-}" && -x "${JAVA_HOME}/bin/javac" ]]; then JAVAC="${JAVA_HOME}/bin/javac"; else JAVAC="javac"; fi
[[ -f "$DEPS_JAR" ]] || { echo "[ast-generator] missing ${DEPS_JAR} (an earlier build that holds the dependencies)" >&2; exit 1; }

case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) winpath() { cygpath -m "$1"; } ;; *) winpath() { echo "$1"; } ;; esac

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/classes"
"$JAVAC" --release 17 -encoding UTF-8 -cp "$(winpath "$DEPS_JAR")" \
  -d "$(winpath "$BUILD_DIR/classes")" "$(winpath "$SRC")"

# New jar = every entry of the old jar except its ASTGenerator classes, plus the new ones.
python - "$(winpath "$DEPS_JAR")" "$(winpath "$BUILD_DIR/classes")" "$(winpath "$OUT_JAR")" <<'PYEOF'
import os, sys, zipfile
deps, classes, out = sys.argv[1:4]
tmp = out + ".tmp"
with zipfile.ZipFile(deps) as src, zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as dst:
    for item in src.infolist():
        if item.filename.startswith("ASTGenerator"):
            continue
        dst.writestr(item, src.read(item))
    for name in sorted(os.listdir(classes)):
        dst.write(os.path.join(classes, name), name)
os.replace(tmp, out)
PYEOF
echo "[ast-generator] built ${OUT_JAR}"
