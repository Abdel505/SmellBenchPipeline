#!/bin/bash
#: Usage: bash scripts/maintenance/migrate_to_runs.sh [--dry-run]
#: One-time move of every configured SUT's output (suts/*.env) from the old layout
#:   data/<sut>/  benchmarks/<sut>/  bench-reports/<sut>/  pipeline-output/<sut>/  build/run-logs/<sut>/
#: into runs/<sut>/{state,benchmarks,1-detect,2-smells,3-generate,4-reports,logs}/.
#: Tracked files move with git mv (history and uncommitted edits are kept), the others with mv.
#: Nothing is overwritten: a target that already exists is skipped with a warning.
#: Safe to run again: whatever was already moved is simply not found at the old path.
set -euo pipefail
source "$(dirname "$0")/../lib/help.sh"
maybe_show_help "${1:-}"
cd "$(dirname "$0")/../.."
source scripts/lib/sut_config.sh

DRY=""; [[ "${1:-}" == "--dry-run" ]] && DRY=1
run() { if [[ -n "$DRY" ]]; then echo "  would: $*"; else "$@"; fi; }
is_tracked() { [[ -n "$(git ls-files -- "$1" | head -1)" ]]; }

# move <src> <dst>: one file or folder; git mv when anything in it is tracked.
move() {
  local src="$1" dst="$2"
  [[ -e "$src" ]] || return 0
  if [[ -e "$dst" ]]; then echo "  SKIP (target exists): $src -> $dst"; return 0; fi
  run mkdir -p "$(dirname "$dst")"
  if is_tracked "$src"; then run git mv -- "$src" "$dst"; else run mv -- "$src" "$dst"; fi
  echo "  $src -> $dst"
}

# move_contents <src_dir> <dst_dir>: every entry of src_dir into dst_dir.
move_contents() {
  local src="$1" dst="$2" e
  [[ -d "$src" ]] || return 0
  for e in "$src"/* "$src"/.[!.]*; do
    if [[ -e "$e" ]]; then move "$e" "$dst/$(basename "$e")"; fi
  done
  return 0
}

while IFS= read -r N; do
  [[ -n "$N" ]] || continue
  R="runs/${N}"
  echo "== ${N} -> ${R}/"
  for f in coverage-matrix.csv best-result.json jmh-result.json; do move "data/${N}/$f" "${R}/state/$f"; done
  move_contents "benchmarks/${N}"    "${R}/benchmarks"
  move_contents "bench-reports/${N}" "${R}/4-reports"
  PO="pipeline-output/${N}"
  for f in added_methods.txt modified_methods.txt deleted_methods.txt changed_files.txt \
           changed_classes.txt applicability-targets.json; do move "$PO/$f" "${R}/1-detect/$f"; done
  for f in applicability-results.json smelly_methods.txt clean_methods.txt; do move "$PO/$f" "${R}/2-smells/$f"; done
  for f in riepilogo.json generation-logs rejected-benchmarks; do move "$PO/$f" "${R}/3-generate/$f"; done
  for f in "$PO"/*.log; do if [[ -e "$f" ]]; then move "$f" "${R}/logs/$(basename "$f")"; fi; done
  move_contents "build/run-logs/${N}" "${R}/logs"
done < <(list_suts)

# Files now under an ignored path (state/jmh-result.json, logs/) leave the index; they stay on disk.
if [[ -z "$DRY" ]]; then
  git ls-files -ci --exclude-standard -- runs | while IFS= read -r f; do
    # --cached -f: drops only the index entry (also with local edits); the file stays on disk.
    git rm -q --cached -f -- "$f" && echo "  untracked (now git-ignored): $f"
  done
  # Old top-level folders: drop the empty ones, list what is left (not a configured SUT).
  for d in data pipeline-output bench-reports benchmarks build/run-logs; do
    if [[ -d "$d" ]]; then find "$d" -depth -type d -empty -delete; fi
    if [[ -d "$d" ]]; then echo "  left in $d/ (not moved): $(find "$d" -type f | head -5 | tr '\n' ' ')"; fi
  done
fi
echo "done${DRY:+ (dry run, nothing changed)}"
