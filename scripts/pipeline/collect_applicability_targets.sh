#!/bin/bash
#: Usage: bash scripts/pipeline/collect_applicability_targets.sh [added.txt] [modified.txt] [deleted.txt]   (shortcut: collect)
#: Extracts the source of each added/modified method -> runs/<sut>/1-detect/applicability-targets.json
#:
#: Run from SmellBenchPipeline/ after:  source sut.env   (else every method is skipped)
#:
#: Commands:
#:   bash scripts/pipeline/collect_applicability_targets.sh                               # added + modified (default)
#:   METHOD_SCOPE=modified bash scripts/pipeline/collect_applicability_targets.sh         # modified only
#:   METHOD_SCOPE=added bash scripts/pipeline/collect_applicability_targets.sh            # added only
#:   bash scripts/pipeline/collect_applicability_targets.sh <added.txt> <modified.txt>    # custom input files
#:
#: Defaults: inputs runs/<sut>/1-detect/{added,modified,deleted}_methods.txt, METHOD_SCOPE=both
#:
#: Shortcut (after source sut.env): collect [args]   e.g. collect -h, METHOD_SCOPE=modified collect
set -euo pipefail

# -h / --help prints the "#:" block above and exits.
source "$(dirname "$0")/../lib/help.sh"
maybe_show_help "${1:-}"

# SUT_SRC_ROOT (read by the Python part below) comes from suts/<name>.env.
source "$(dirname "$0")/../lib/sut_config.sh"
load_sut || exit 1
source "$(dirname "$0")/../lib/log.sh"   # screen log (LOG_LEVEL=quiet|normal|debug, NO_COLOR=1)

# collect_applicability_targets.sh
# Reads added/modified_methods.txt, loads full Java source per method,
# and produces runs/<sut>/1-detect/applicability-targets.json for smell_applicability_checker.py.
#
# Input format (per line, from ast-generator.jar):
#   com/pipeline/demo/StringUtils.join(String,Object[])       method (varargs/arrays as [])
#   com/pipeline/demo/StringUtils.<init>(int)                 constructor
#   com/pipeline/demo/StringUtils$Cache.get(String)           member of a nested class
# Each member is looked up in its own class, by parameter types. A member that is
# not found, or has no body (abstract/interface), is skipped with a warning; the
# whole file is never sent in its place.
# Output: runs/<sut>/1-detect/applicability-targets.json, keyed by source file,
# method ids as in split_method_entry (scripts/lib/bench_naming.sh): "get(String)" →
# "Cache.get(String)" for the nested one, "<init>(int)" for the constructor.
#
# METHOD_SCOPE: added | modified | both (default: both) — selects which change
# lists feed the pipeline. Deleted methods are not affected (handled by
# update_coverage_matrix.sh regardless of scope).

ADDED_FILE="${1:-${SUT_DETECT_DIR}/added_methods.txt}"
MODIFIED_FILE="${2:-${SUT_DETECT_DIR}/modified_methods.txt}"
DELETED_FILE="${3:-${SUT_DETECT_DIR}/deleted_methods.txt}"
OUTPUT_FILE="${SUT_DETECT_DIR}/applicability-targets.json"
METHOD_SCOPE="${METHOD_SCOPE:-both}"

COLLECT_LOG="${SUT_LOG_DIR}/collect.log"
mkdir -p "${SUT_DETECT_DIR}" "${SUT_LOG_DIR}"

# show_python_output — the extractor's per-method lines go to collect.log; only its
# warnings reach the screen (paths shortened).
show_python_output() {
    local line msg
    while IFS= read -r line; do
        line="${line%$'\r'}"
        printf '%s\n' "$line" >> "$COLLECT_LOG"
        if [[ "${LOG_LEVEL}" == debug ]]; then echo "$line"; fi
        case "$line" in
            *"[WARN]"*) msg="${line#*\[WARN\] }"; msg="${msg//${SUT_GIT_DIR}\//}"; log_warn "$msg" ;;
        esac
    done
}

# --- Resolve METHOD_SCOPE (case-insensitive, whitespace-trimmed) ---
METHOD_SCOPE="$(echo "$METHOD_SCOPE" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
case "$METHOD_SCOPE" in
    added)    input_files=("$ADDED_FILE") ;;
    modified) input_files=("$MODIFIED_FILE") ;;
    both)     input_files=("$ADDED_FILE" "$MODIFIED_FILE") ;;
    *)
        log_err "invalid METHOD_SCOPE '${METHOD_SCOPE}' — expected added, modified or both."
        exit 1
        ;;
esac
log_head "collect · ${SUT_NAME}"
log_info "scope  : ${METHOD_SCOPE}"

# Prevent Git-Bash/MSYS from rewriting leading "/" in env var values (e.g. the
# "/byte-buddy-dep/..." entries below) into a Windows path like "C:/Program Files/Git/..."
# when python.exe (a native, non-MSYS binary) is spawned below.
export MSYS_NO_PATHCONV=1
export MSYS2_ARG_CONV_EXCL='*'

# --- Collect all unique entries from the in-scope input files ---
declare -A seen_entries
entries=()

for input_file in "${input_files[@]}"; do
    if [[ ! -f "$input_file" ]]; then
        log_warn "missing input, skipped: $(rel "$input_file")"
        continue
    fi
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="$(echo "$line" | tr -d '\r' | xargs)"   # trim whitespace/CRLF
        [[ -z "$line" ]] && continue
        if [[ -z "${seen_entries[$line]+x}" ]]; then
            seen_entries["$line"]=1
            entries+=("$line")
        fi
    done < "$input_file"
done

if [[ ${#entries[@]} -eq 0 ]]; then
    log_ok "no changed methods — wrote an empty $(rel "$OUTPUT_FILE")"
    echo '{}' > "$OUTPUT_FILE"
    exit 0
fi

log_info "methods: ${#entries[@]} changed"
: > "$COLLECT_LOG"


# --- Build applicability-targets.json via Python for safe JSON encoding ---
# Pass entries as newline-separated env var to avoid shell escaping issues
ENTRIES="$(printf '%s\n' "${entries[@]}")" python - <<'PYEOF' 2>&1 | show_python_output
import json, os, re

def _simple_type_name(type_text):
    """Reduce a declared parameter type to the form ast-generator.jar writes
    (tools/ast-generator/): annotations and generics removed, package/outer
    qualification dropped, array "[]" kept, e.g.
    "java.util.Map.Entry<K, V>[]" -> "Entry[]", "@Nullable String" -> "String"."""
    t = re.sub(r"@[\w.]+(\s*\([^)]*\))?", "", type_text)
    while True:                                   # erase nested generics, innermost first
        erased = re.sub(r"<[^<>]*>", "", t)
        if erased == t:
            break
        t = erased
    t = re.sub(r"\s+", "", t)
    dims = ""
    while t.endswith("[]"):
        dims += "[]"
        t = t[:-2]
    return t.rsplit(".", 1)[-1] + dims


def _count_params_regex(lines, method_idx):
    """Best-effort top-level comma count in the matched signature line's
    parameter list (regex-fallback path only -- no real type info available
    here, so callers can only filter by arg count, not by type)."""
    text = "\n".join(lines[method_idx:method_idx + 5])
    m = re.search(re.escape("(") + r"(.*?)" + re.escape(")"), text, re.DOTALL)
    if not m:
        return None
    params = m.group(1).strip()
    if not params:
        return 0
    return params.count(",") + 1


def _extract_method_windows_regex(lines, method_name, context_before=15, expected_params=None):
    """Fallback: original regex + brace-counting extraction. When
    expected_params is given, windows are filtered by parameter COUNT only
    (no real type info is available in this text-only fallback path)."""
    windows = []
    search_from = 0
    while search_from < len(lines):
        method_idx = None
        for i in range(search_from, len(lines)):
            stripped = lines[i].strip()
            if not stripped.startswith("//") and not stripped.startswith("*"):
                if re.search(r"(?<!\.)\b" + re.escape(method_name) + r"\s*\(", stripped):
                    method_idx = i
                    break
        if method_idx is None:
            break
        has_body = False
        for j in range(method_idx, min(method_idx + 10, len(lines))):
            for ch in lines[j]:
                if ch == "{":
                    has_body = True
                    break
                if ch == ";":
                    break
            if has_body or ";" in lines[j]:
                break
        if not has_body:
            search_from = method_idx + 1
            continue
        start = max(0, method_idx - context_before)
        brace_count = 0
        started = False
        end_idx = len(lines)
        for i in range(method_idx, len(lines)):
            for ch in lines[i]:
                if ch == "{":
                    brace_count += 1
                    started = True
                elif ch == "}":
                    brace_count -= 1
            if started and brace_count == 0:
                end_idx = i + 1
                break
        if expected_params is None or _count_params_regex(lines, method_idx) == len(expected_params):
            windows.append(lines[start:end_idx])
        search_from = end_idx
    return windows


TYPE_DECLARATIONS = ("class_declaration", "interface_declaration", "enum_declaration",
                     "record_declaration", "annotation_type_declaration")
TYPE_BODIES = ("class_body", "interface_body", "enum_body", "enum_body_declarations",
               "annotation_type_body")


def _param_types(params_node):
    """Simple type names of a formal_parameters node, in the ast-generator form:
    arrays keep "[]" (also C-style "String args[]"), varargs "Object..." -> "Object[]"."""
    types = []
    if params_node is None:
        return types
    for p in params_node.children:
        if p.type == "formal_parameter":
            type_node = p.child_by_field_name("type")
            if type_node is None:
                continue
            name = _simple_type_name(type_node.text.decode("utf-8"))
            dims = p.child_by_field_name("dimensions")
            if dims is not None:
                name += "[]" * dims.text.decode("utf-8").count("[")
            types.append(name)
        elif p.type == "spread_parameter":
            # (modifiers) <type> ... <declarator> -- the grammar has no "type" field here
            type_node = next((c for c in p.children if c.is_named
                              and c.type not in ("modifiers", "variable_declarator")), None)
            if type_node is not None:
                types.append(_simple_type_name(type_node.text.decode("utf-8")) + "[]")
    return types


def extract_method_windows(lines, method_name, context_before=15, expected_params=None,
                           owner=None, member=None):
    """Extract the implementation(s) of one member using the tree-sitter AST.

    owner: the class path inside the file, e.g. ["Foo"] or ["Foo", "Bar"] for Foo.Bar.
           Only members declared directly in that class are considered, so a
           method of a nested class is never mixed up with a same-named one
           elsewhere in the file (None = any class, the old behaviour).
    member: the method name, or "<init>" for a constructor (incl. a compact
           record constructor, whose parameters are the record components).
    expected_params: erased simple type names, e.g. ["int", "String[]"] for
           "doWork(int,String[])". Only the overload with exactly these types is
           returned -- otherwise every overload sharing the bare name would be
           concatenated into one snippet (see Update-3 item 8).
    Members without a body (abstract or interface methods) are skipped.
    Each window: package + imports + enclosing class line + the full member.
    Falls back to regex (by name only) if tree-sitter-java is missing or parsing fails."""
    member = member or method_name
    try:
        import tree_sitter_java as tsjava
        from tree_sitter import Language, Parser
    except ImportError:
        print(f"  [WARN] tree-sitter-java not installed — falling back to regex extraction", flush=True)
        return _extract_method_windows_regex(lines, method_name, context_before, expected_params)

    source = "\n".join(lines)
    try:
        JAVA_LANGUAGE = Language(tsjava.language())
        try:
            ts_parser = Parser(JAVA_LANGUAGE)
        except TypeError:
            ts_parser = Parser()
            ts_parser.set_language(JAVA_LANGUAGE)

        tree = ts_parser.parse(source.encode("utf-8"))
        root = tree.root_node

        if root.has_error:
            print(f"  [WARN] tree-sitter parse errors — falling back to regex extraction", flush=True)
            return _extract_method_windows_regex(lines, method_name, context_before, expected_params)

        # Collect package + import lines from the file header (always at root level)
        header_end = 0
        for child in root.children:
            if child.type in ("package_declaration", "import_declaration"):
                header_end = max(header_end, child.end_point[0])
        header_lines = lines[:header_end + 1]

        # Walk the class declarations (only through class bodies, so members of
        # anonymous and local classes inside a method are not taken: they belong to
        # that method, as in ast-generator.jar) and collect every concrete member
        # named `member` in the `owner` class, tagged with its parameter types so
        # overloads can be told apart.
        all_matches = []  # list of (window_lines, [simple_param_types])

        def window(decl, node):
            ctx = list(header_lines)
            ctx.append(lines[decl.start_point[0]])          # enclosing class declaration line
            ctx.extend(lines[node.start_point[0] : node.end_point[0] + 1])
            return ctx

        def visit_type(decl, path):
            name_node = decl.child_by_field_name("name")
            path = path + [name_node.text.decode("utf-8") if name_node else "?"]
            in_owner = owner is None or path == owner
            body = decl.child_by_field_name("body")
            members = []
            stack = [body] if body is not None else []
            while stack:                                    # enum_body nests enum_body_declarations
                node = stack.pop(0)
                for child in node.children:
                    if child.type in TYPE_BODIES:
                        stack.append(child)
                    else:
                        members.append(child)
            for node in members:
                if node.type in TYPE_DECLARATIONS:
                    visit_type(node, path)
                    continue
                if not in_owner:
                    continue
                if member == "<init>":
                    if node.type == "constructor_declaration":
                        params = _param_types(node.child_by_field_name("parameters"))
                    elif node.type == "compact_constructor_declaration":
                        params = _param_types(decl.child_by_field_name("parameters"))
                    else:
                        continue
                    all_matches.append((window(decl, node), params))
                elif node.type == "method_declaration":
                    name_node = node.child_by_field_name("name")
                    if name_node is None or name_node.text.decode("utf-8") != member:
                        continue
                    if node.child_by_field_name("body") is None:
                        continue                            # abstract / interface method: no code
                    params = _param_types(node.child_by_field_name("parameters"))
                    all_matches.append((window(decl, node), params))

        for child in root.children:
            if child.type in TYPE_DECLARATIONS:
                visit_type(child, [])

        if not all_matches:
            return []

        if expected_params is None:
            return [w for w, _ in all_matches]

        exact = [w for w, params in all_matches if params == expected_params]
        if exact:
            return exact

        same_count = [w for w, params in all_matches if len(params) == len(expected_params)]
        if same_count:
            print(f"  [WARN] No overload of '{member}' matched expected params "
                  f"{expected_params} by type — using the {len(same_count)} "
                  f"overload(s) with the same number of parameters", flush=True)
        return same_count

    except Exception as e:
        print(f"  [WARN] AST extraction failed ({e}) — falling back to regex", flush=True)
        return _extract_method_windows_regex(lines, method_name, context_before, expected_params)

entries_env = os.environ.get("ENTRIES", "")
entries = [e for e in entries_env.split("\n") if e.strip()]

result = {}

for entry in entries:
    entry = entry.strip()
    if not entry:
        continue

    # AST entry: <class path>[$Inner...].<name|<init>>(<types>), e.g.
    #   net/bytebuddy/NamingStrategy.name(TypeDescription)
    #   net/bytebuddy/ClassFileVersion$VersionLocator$Resolved.<init>(ClassFileVersion)
    # Split before the parameter list (types never contain "."). The source is the
    # outer class's file; `method` is the method id the rest of the pipeline uses
    # (split_method_entry in scripts/lib/bench_naming.sh): "name(TypeDescription)",
    # "VersionLocator$Resolved.<init>(ClassFileVersion)".
    head = entry.split("(", 1)[0]
    params_part = entry[len(head):]                   # "(int,String)", or "" for a bare name
    if "." not in head:
        print(f"  [WARN] Cannot parse entry (no dot separator): {entry} — skipping", flush=True)
        continue
    class_part, member = head.rsplit(".", 1)
    class_part = class_part.lstrip("/")
    file_class_part, _, inner = class_part.partition("$")
    file_class = file_class_part.rsplit("/", 1)[-1]
    owner = [file_class] + (inner.split("$") if inner else [])
    method = (f"{inner}." if inner else "") + member + params_part
    if member == "<init>":
        method_name = owner[-1]        # regex fallback looks for "Name(" like a call
    else:
        method_name = member
    # Parameter-qualified identifiers carry an expected param list so the right
    # overload is picked below. Bare names (no "(") keep the name-only behaviour.
    if params_part:
        params_str = params_part[1:].rsplit(")", 1)[0].strip()
        expected_params = [p.strip() for p in params_str.split(",")] if params_str else []
    else:
        expected_params = None
    sut_src_root = os.environ["SUT_SRC_ROOT"]   # exported by load_sut
    java_file    = f"{sut_src_root}/{file_class_part}.java"

    if not os.path.isfile(java_file):
        print(f"  [WARN] Source file not found: {java_file} — skipping", flush=True)
        continue

    all_lines = open(java_file, "r", encoding="utf-8").read().splitlines()
    windows = extract_method_windows(all_lines, method_name, expected_params=expected_params,
                                     owner=owner, member=member)
    if not windows:
        # Never send the whole file instead: the smell checker would judge other code.
        print(f"  [WARN] '{method}' not found in {java_file} (or it has no body) — skipping", flush=True)
        continue
    elif len(windows) == 1:
        snippet = "\n".join(windows[0])
        print(f"  [EXTRACTED] {java_file} :: {method} ({len(windows[0])} lines)", flush=True)
    else:
        parts = [f"// === implementation {i+1} of {len(windows)} ===\n" + "\n".join(w)
                 for i, w in enumerate(windows)]
        snippet = "\n\n".join(parts)
        print(f"  [EXTRACTED] {java_file} :: {method} ({len(windows)} implementations)", flush=True)

    if java_file not in result:
        result[java_file] = {
            "class": snippet,
            "methods": [method],
            "method_sources": {method: snippet}  # one method's code only, keyed by signature
        }
        print(f"  [ADDED] {java_file} :: {method}", flush=True)
    else:
        if method not in result[java_file]["methods"]:
            result[java_file]["methods"].append(method)
            result[java_file]["method_sources"][method] = snippet
            # Append this method's window to the existing snippet
            result[java_file]["class"] += f"\n\n// --- method: {method} ---\n{snippet}"
            print(f"  [ADDED method] {java_file} :: {method}", flush=True)
        else:
            print(f"  [DUP] {java_file} :: {method} already registered", flush=True)

output_path = os.path.join(os.environ["SUT_DETECT_DIR"], "applicability-targets.json")   # exported by load_sut
os.makedirs(os.path.dirname(output_path), exist_ok=True)
with open(output_path, "w", encoding="utf-8") as f:
    json.dump(result, f, indent=2)

print(f"Wrote {len(result)} target(s) to {output_path}", flush=True)
PYEOF

N_TARGETS="$(grep -o '^Wrote [0-9]*' "$COLLECT_LOG" | tail -1 | tr -dc '0-9')"
log_ok "Done in $(fmt_secs $((SECONDS - LOG_START))) — ${N_TARGETS:-?} target file(s) for ${#entries[@]} method(s) → $(rel "$OUTPUT_FILE")"
echo "           $(dim "details: $(rel "$COLLECT_LOG")")"
