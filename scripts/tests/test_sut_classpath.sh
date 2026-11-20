#!/bin/bash
# maven_dep_cp: the SUT's own dependency jars, one per line (default classpath for Maven SUTs).
cd "$(dirname "$0")/../.." || exit 1
source scripts/tests/lib_assert.sh
source scripts/lib/sut_classpath.sh

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
# Fake mvnw: records its args and writes two jars to -Dmdep.outputFile, joined by ';'.
cat > "$T/mvnw" <<'FAKE'
#!/bin/bash
echo "$*" > "$(dirname "$0")/args.txt"
for a in "$@"; do [[ "$a" == -Dmdep.outputFile=* ]] && printf '%s' "/m2/a.jar;/m2/b.jar" > "${a#-Dmdep.outputFile=}"; done
exit 0
FAKE
chmod +x "$T/mvnw"

out="$(maven_dep_cp "$T" core "$T/mvnw" ";")"; rc=$?
assert_eq 0 "$rc" "returns 0"
assert_eq $'/m2/a.jar\n/m2/b.jar' "$out" "one jar per line"
assert_contains "$(cat "$T/args.txt")" "compile dependency:build-classpath" "compiles in the same run so sibling modules resolve"
assert_contains "$(cat "$T/args.txt")" "-pl core -am" "scoped to the SUT module"
assert_contains "$(cat "$T/args.txt")" "-Dmdep.includeScope=runtime" "skips test-scope deps"

printf '#!/bin/bash\nexit 1\n' > "$T/mvnw"
maven_dep_cp "$T" core "$T/mvnw" ";" >/dev/null 2>&1; rc=$?
assert_eq 1 "$rc" "Maven failure is reported, not ignored"
finish
