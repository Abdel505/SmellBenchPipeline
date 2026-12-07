"""Patch a SUT's build files so generated JMH benchmarks compile (used by scripts/setup/prepare_sut.sh).

Usage:
  python prepare_sut.py apply <sut_dir> <bench_module> <maven|gradle>
  python prepare_sut.py undo  <sut_dir> <bench_module>

Every edit is a block of whole lines between marker comments
("smellbench-prepare:<what> begin/end", or a trailing "// smellbench-prepare" on a single line),
so `undo` removes exactly what `apply` added and the file is byte-identical to before.
Applying twice is a no-op. Edits:
  jmh-dep   : jmh-core (provided / compileOnly) in the benchmark module's pom.xml or build.gradle[.kts]
  compiler  : maven-compiler-plugin <failOnWarning>false</failOnWarning>, only when the module pom
              or a parent pom in the repo sets failOnWarning=true (generated code trips -Xlint)
  module-info: "requires static jmh.core;", only when the build compiles module-info.java
"""
import os
import re
import sys

JMH_VERSION = "1.37"
MARK = "smellbench-prepare"
LINE_MARK = "// " + MARK


def log(msg):
    print(f"[prepare_sut] {msg}")


def read(path):
    # newline="" keeps CRLF files as CRLF, so undo restores them byte for byte.
    with open(path, encoding="utf-8", newline="") as f:
        return f.read()


def write(path, text):
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(text)


def eol_of(text):
    return "\r\n" if "\r\n" in text else "\n"


# ---------------------------------------------------------------------------
# Minimal XML element scanner (keeps exact offsets; ElementTree would reformat the pom)
# ---------------------------------------------------------------------------

class Node:
    def __init__(self, name, parent, open_start, open_end):
        self.name, self.parent = name, parent
        self.open_start, self.open_end = open_start, open_end
        self.close_start = self.close_end = open_end
        self.children = []

    def child(self, name):
        return next((c for c in self.children if c.name == name), None)

    def text(self, src):
        return src[self.open_end:self.close_start].strip()


TOKEN = re.compile(r"<!--.*?-->|<!\[CDATA\[.*?\]\]>|<\?.*?\?>|<!.*?>|<(/?)([\w:.-]+)[^>]*?(/?)>", re.S)


def parse_xml(src):
    root = Node("#doc", None, 0, 0)
    cur = root
    for m in TOKEN.finditer(src):
        if m.group(2) is None:          # comment / CDATA / PI / doctype
            continue
        closing, name, selfclose = m.group(1), m.group(2), m.group(3)
        if closing:
            if cur.name == name:
                cur.close_start, cur.close_end = m.start(), m.end()
                cur = cur.parent
            continue
        node = Node(name, cur, m.start(), m.end())
        cur.children.append(node)
        if selfclose:
            node.close_start = node.close_end = m.end()
        else:
            cur = node
    return root.child("project")


def line_start(src, pos):
    return src.rfind("\n", 0, pos) + 1


def line_end(src, pos):
    """Offset just past the newline ending the line that contains pos."""
    n = src.find("\n", pos)
    return len(src) if n < 0 else n + 1


def indent_at(src, pos):
    start = line_start(src, pos)
    return re.match(r"[ \t]*", src[start:]).group(0)


def indent_unit(src):
    m = re.search(r"\n( +|\t)<", src)
    return m.group(1) if m else "  "


def xml_block(what, lines, indent, eol):
    body = [f"<!-- {MARK}:{what} begin -->"] + lines + [f"<!-- {MARK}:{what} end -->"]
    return "".join(indent + l + eol for l in body)


def nest(lines, unit):
    return [unit + l for l in lines]


def insert(src, pos, block):
    return src[:pos] + block + src[pos:]


def insert_after_line(src, node_end, block):
    return insert(src, line_end(src, node_end - 1), block)


def insert_before_close(src, node, block):
    """Insert block on its own lines just before node's closing tag line."""
    return insert(src, line_start(src, node.close_start), block)


# ---------------------------------------------------------------------------
# Maven
# ---------------------------------------------------------------------------

JMH_DEP = [
    "<dependency>",
    "  <groupId>org.openjdk.jmh</groupId>",
    "  <artifactId>jmh-core</artifactId>",
    f"  <version>{JMH_VERSION}</version>",
    "  <scope>provided</scope>",
    "</dependency>",
]


def pom_has_jmh(src, project):
    deps = project.child("dependencies")
    if not deps:
        return False
    return any((d.child("artifactId") and d.child("artifactId").text(src) == "jmh-core")
               for d in deps.children)


def patch_pom_jmh(src):
    if f"{MARK}:jmh-dep begin" in src:
        return src, "jmh-core already added"
    project = parse_xml(src)
    if pom_has_jmh(src, project):
        return src, "jmh-core already declared by the SUT"
    eol, unit = eol_of(src), indent_unit(src)
    dep_lines = [l.replace("  ", unit) for l in JMH_DEP]
    deps = project.child("dependencies")
    if deps:
        ind = indent_at(src, deps.open_start) + unit
        return insert_after_line(src, deps.open_end, xml_block("jmh-dep", dep_lines, ind, eol)), "added jmh-core"
    ind = indent_at(src, project.close_start) + unit
    lines = ["<dependencies>"] + nest(dep_lines, unit) + ["</dependencies>"]
    return insert_before_close(src, project, xml_block("jmh-dep", lines, ind, eol)), "added <dependencies> with jmh-core"


def fails_on_warning(module_dir, sut_dir):
    """True if the module pom or a pom in a parent folder (inside the repo) sets failOnWarning=true."""
    d, top = os.path.abspath(module_dir), os.path.abspath(sut_dir)
    pat = re.compile(r"<failOnWarning>\s*true\s*</failOnWarning>")
    while True:
        pom = os.path.join(d, "pom.xml")
        if os.path.isfile(pom) and pat.search(re.sub(r"<!--.*?-->", "", read(pom), flags=re.S)):
            return True
        if d == top or os.path.dirname(d) == d:
            return False
        d = os.path.dirname(d)


def patch_pom_compiler(src, module_dir, sut_dir):
    if f"{MARK}:compiler begin" in src:
        return src, "failOnWarning already relaxed"
    if not fails_on_warning(module_dir, sut_dir):
        return src, "failOnWarning not set - compiler left as is"
    project = parse_xml(src)
    eol, unit = eol_of(src), indent_unit(src)
    fow = ["<failOnWarning>false</failOnWarning>"]

    build = project.child("build")
    plugins = build.child("plugins") if build else None
    plugin = None
    if plugins:
        plugin = next((p for p in plugins.children if p.child("artifactId")
                       and p.child("artifactId").text(src) == "maven-compiler-plugin"), None)

    if plugin:
        conf = plugin.child("configuration")
        if conf and conf.child("failOnWarning"):
            return src, "module pom sets failOnWarning itself - left as is (WARN: compile may fail on warnings)"
        if conf:
            ind = indent_at(src, conf.open_start) + unit
            return insert_after_line(src, conf.open_end, xml_block("compiler", fow, ind, eol)), "failOnWarning=false"
        anchor = plugin.child("artifactId")
        ind = indent_at(src, anchor.open_start)
        lines = ["<configuration>"] + nest(fow, unit) + ["</configuration>"]
        return insert_after_line(src, anchor.close_end, xml_block("compiler", lines, ind, eol)), "failOnWarning=false"

    plugin_lines = ["<plugin>",
                    unit + "<groupId>org.apache.maven.plugins</groupId>",
                    unit + "<artifactId>maven-compiler-plugin</artifactId>",
                    unit + "<configuration>"] + nest(nest(fow, unit), unit) + [unit + "</configuration>", "</plugin>"]
    if plugins:
        ind = indent_at(src, plugins.open_start) + unit
        return insert_after_line(src, plugins.open_end, xml_block("compiler", plugin_lines, ind, eol)), "failOnWarning=false"
    lines = ["<plugins>"] + nest(plugin_lines, unit) + ["</plugins>"]
    if build:
        ind = indent_at(src, build.open_start) + unit
        return insert_after_line(src, build.open_end, xml_block("compiler", lines, ind, eol)), "failOnWarning=false"
    lines = ["<build>"] + nest(lines, unit) + ["</build>"]
    ind = indent_at(src, project.close_start) + unit
    return insert_before_close(src, project, xml_block("compiler", lines, ind, eol)), "failOnWarning=false"


def pom_excludes_module_info(module_dir):
    pom = os.path.join(module_dir, "pom.xml")
    return os.path.isfile(pom) and re.search(r"<exclude>\s*module-info\.java\s*</exclude>", read(pom)) is not None


# ---------------------------------------------------------------------------
# Gradle
# ---------------------------------------------------------------------------

def patch_gradle_jmh(path):
    src = read(path)
    if f"{MARK}:jmh-dep begin" in src:
        return src, "jmh-core already added"
    if "jmh" in src:
        return src, "build file already mentions jmh - left as is"
    eol = eol_of(src)
    dep = (f'compileOnly("org.openjdk.jmh:jmh-core:{JMH_VERSION}")' if path.endswith(".kts")
           else f"compileOnly 'org.openjdk.jmh:jmh-core:{JMH_VERSION}'")
    lines = [f"// {MARK}:jmh-dep begin", "dependencies {", "    " + dep, "}", f"// {MARK}:jmh-dep end"]
    sep = "" if src.endswith("\n") or not src else eol
    return src + sep + "".join(l + eol for l in lines), "added jmh-core (compileOnly)"


# ---------------------------------------------------------------------------
# module-info.java
# ---------------------------------------------------------------------------

def patch_module_info(path):
    src = read(path)
    if LINE_MARK in src:
        return src, "module-info already requires jmh.core"
    if re.search(r"requires\s+(static\s+)?jmh\.core\s*;", src):
        return src, "module-info already requires jmh.core"
    brace = src.rfind("}")
    start = line_start(src, brace)
    if brace < 0 or src[start:brace].strip():
        return src, "WARN: closing } of module-info not on its own line - add 'requires static jmh.core;' by hand"
    line = indent_unit(src) + "requires static jmh.core; " + LINE_MARK + eol_of(src)
    return insert(src, start, line), "added 'requires static jmh.core;'"


# ---------------------------------------------------------------------------
# Undo: drop every marked block / line
# ---------------------------------------------------------------------------

BLOCK = re.compile(r"^[^\n]*" + MARK + r":(\S+) begin[^\n]*\n.*?^[^\n]*" + MARK + r":\1 end[^\n]*(?:\n|$)", re.S | re.M)


def unpatch(path):
    if not os.path.isfile(path):
        return
    src = read(path)
    new = BLOCK.sub("", src)
    new = "".join(l for l in new.splitlines(keepends=True) if LINE_MARK not in l)
    if new != src:
        write(path, new)
        log(f"  undone: {path}")


# ---------------------------------------------------------------------------

def build_files(module_dir):
    return [os.path.join(module_dir, n) for n in ("pom.xml", "build.gradle", "build.gradle.kts")]


def main(argv):
    if len(argv) < 3 or argv[0] not in ("apply", "undo"):
        print(__doc__)
        return 2
    action, sut_dir, bench_module = argv[0], argv[1], argv[2]
    module_dir = os.path.join(sut_dir, bench_module) if bench_module else sut_dir
    module_info = os.path.join(module_dir, "src", "main", "java", "module-info.java")

    if action == "undo":
        for f in build_files(module_dir) + [module_info]:
            unpatch(f)
        return 0

    tool = argv[3] if len(argv) > 3 else ""
    changes = []
    if tool == "maven":
        pom = os.path.join(module_dir, "pom.xml")
        if not os.path.isfile(pom):
            log(f"ERROR: no pom.xml in benchmark module {module_dir}")
            return 1
        src = read(pom)
        src, msg1 = patch_pom_jmh(src)
        src, msg2 = patch_pom_compiler(src, module_dir, sut_dir)
        if src != read(pom):
            write(pom, src)
        changes += [f"pom.xml: {msg1}", f"pom.xml: {msg2}"]
    elif tool == "gradle":
        gradle = next((f for f in build_files(module_dir)[1:] if os.path.isfile(f)), None)
        if not gradle:
            log(f"ERROR: no build.gradle[.kts] in benchmark module {module_dir}")
            return 1
        src, msg = patch_gradle_jmh(gradle)
        write(gradle, src)
        changes.append(f"{os.path.basename(gradle)}: {msg}")
    else:
        log(f"ERROR: unknown build tool '{tool}' (maven|gradle)")
        return 1

    if os.path.isfile(module_info):
        if tool == "maven" and pom_excludes_module_info(module_dir):
            changes.append("module-info.java: excluded from compile by the pom - left as is")
        else:
            src, msg = patch_module_info(module_info)
            write(module_info, src)
            changes.append(f"module-info.java: {msg}")

    for c in changes:
        log("  " + c)
    return 0


if __name__ == "__main__":
    # Windows consoles default to cp1252; paths like "Università" need UTF-8.
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main(sys.argv[1:]))
