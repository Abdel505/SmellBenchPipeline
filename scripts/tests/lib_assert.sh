# Tiny assert helpers for the bash tests. Source it, call asserts, end with finish.
PASSES=0; FAILS=0
assert_eq() {        # <expected> <actual> <label>
  if [[ "$1" == "$2" ]]; then PASSES=$((PASSES+1)); else FAILS=$((FAILS+1)); echo "FAIL: $3 — expected [$1] got [$2]"; fi
}
assert_contains() {  # <haystack> <needle> <label>
  if [[ "$1" == *"$2"* ]]; then PASSES=$((PASSES+1)); else FAILS=$((FAILS+1)); echo "FAIL: $3 — [$2] not in [$1]"; fi
}
finish() { echo "${0##*/}: ${PASSES} passed, ${FAILS} failed"; [[ $FAILS -eq 0 ]]; }
