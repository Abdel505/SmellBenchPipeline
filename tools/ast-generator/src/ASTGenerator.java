import com.github.javaparser.JavaParser;
import com.github.javaparser.ParseResult;
import com.github.javaparser.ParserConfiguration;
import com.github.javaparser.ast.CompilationUnit;
import com.github.javaparser.ast.Node;
import com.github.javaparser.ast.NodeList;
import com.github.javaparser.ast.body.BodyDeclaration;
import com.github.javaparser.ast.body.CompactConstructorDeclaration;
import com.github.javaparser.ast.body.ConstructorDeclaration;
import com.github.javaparser.ast.body.MethodDeclaration;
import com.github.javaparser.ast.body.Parameter;
import com.github.javaparser.ast.body.RecordDeclaration;
import com.github.javaparser.ast.body.TypeDeclaration;
import com.github.javaparser.ast.type.Type;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeSet;

/**
 * Lists the methods and constructors that changed between two versions of the SUT's classes.
 *
 * Usage: java -jar ast-generator.jar <changed_classes.txt>
 *   Each input line is a class path without ".java", relative to the source root,
 *   e.g. "net/bytebuddy/ClassFileVersion".
 *
 * Writes added_methods.txt, modified_methods.txt and deleted_methods.txt, one id per line:
 *   <class path>[$Inner...].<name>(<Type1,Type2>)
 *   - constructors are named "<init>"                 e.g. net/x/Foo.<init>(int)
 *   - members of nested classes use "$"               e.g. net/x/Foo$Bar.run()
 *   - parameter types are simple names, generics erased, arrays and varargs as "[]"
 *
 * A member counts as modified only when its code changed: comments and formatting are ignored.
 * Members of anonymous and local classes belong to the method that contains them.
 *
 * Environment (all optional):
 *   AST_BASE_REV     old version, a git revision                      (default: HEAD^)
 *   AST_HEAD_REV     new version, a git revision                      (default: the files on disk)
 *   AST_PATH_PREFIX  path of the source root inside the git repo, e.g. "byte-buddy-dep/src/main/java/";
 *                    lets a multi-module SUT be analysed one module at a time
 *                    (default: the current directory's path inside the repo)
 *   AST_OUT_DIR      folder for the three output files                (default: the current directory)
 */
public class ASTGenerator {

    private static final String CONSTRUCTOR = "<init>";

    private static final JavaParser PARSER = new JavaParser(new ParserConfiguration()
            .setLanguageLevel(ParserConfiguration.LanguageLevel.JAVA_17)
            // Without attributed comments, two members that differ only in comments are equal.
            .setAttributeComments(false));

    public static void main(String[] args) throws IOException {
        if (args.length != 1) {
            System.out.println("Usage: java -jar ast-generator.jar <file_with_modified_classes>");
            System.exit(2);
        }

        String baseRev = env("AST_BASE_REV", "HEAD^");
        String headRev = env("AST_HEAD_REV", "");          // "" = files on disk
        String prefix = env("AST_PATH_PREFIX", null);
        if (prefix == null) {
            prefix = git("rev-parse", "--show-prefix");
            prefix = prefix == null ? "" : prefix.trim();
        }
        if (!prefix.isEmpty() && !prefix.endsWith("/")) prefix += "/";
        String repoRoot = git("rev-parse", "--show-toplevel");
        Path outDir = Paths.get(env("AST_OUT_DIR", "."));

        System.out.println("Comparing " + baseRev + " -> " + (headRev.isEmpty() ? "working tree" : headRev)
                + " (path prefix: '" + prefix + "')");

        TreeSet<String> added = new TreeSet<>();
        TreeSet<String> modified = new TreeSet<>();
        TreeSet<String> deleted = new TreeSet<>();

        for (String line : Files.readAllLines(Paths.get(args[0]), StandardCharsets.UTF_8)) {
            String classPath = line.trim();
            if (classPath.isEmpty()) continue;
            classPath = classPath.replace('\\', '/');
            if (classPath.endsWith(".java")) classPath = classPath.substring(0, classPath.length() - 5);
            String repoPath = prefix + classPath + ".java";

            String headSource;
            if (headRev.isEmpty()) {
                Path file = repoRoot == null ? Paths.get(classPath + ".java") : Paths.get(repoRoot.trim(), repoPath);
                headSource = Files.exists(file) ? Files.readString(file, StandardCharsets.UTF_8) : null;
            } else {
                headSource = git("show", headRev + ":" + repoPath);
            }
            String baseSource = git("show", baseRev + ":" + repoPath);

            Map<String, Node> headMembers = members(headSource, classPath, "new");
            Map<String, Node> baseMembers = members(baseSource, classPath, "old");
            if (headMembers == null || baseMembers == null) continue;   // parse error, reported

            for (Map.Entry<String, Node> e : headMembers.entrySet()) {
                Node old = baseMembers.get(e.getKey());
                if (old == null) added.add(e.getKey());
                else if (!old.equals(e.getValue())) modified.add(e.getKey());
            }
            for (String id : baseMembers.keySet()) {
                if (!headMembers.containsKey(id)) deleted.add(id);
            }
        }

        Files.createDirectories(outDir);
        write(outDir.resolve("modified_methods.txt"), modified);
        write(outDir.resolve("added_methods.txt"), added);
        write(outDir.resolve("deleted_methods.txt"), deleted);
        System.out.println("Modified methods: " + modified.size());
        System.out.println("Added methods: " + added.size());
        System.out.println("Deleted methods: " + deleted.size());
    }

    /**
     * Every method and constructor of the file, keyed by id. An absent file (null source)
     * has no members. Returns null if the file does not parse.
     */
    private static Map<String, Node> members(String source, String classPath, String version) {
        Map<String, Node> out = new LinkedHashMap<>();
        if (source == null) return out;

        ParseResult<CompilationUnit> result = PARSER.parse(source);
        if (!result.isSuccessful() || result.getResult().isEmpty()) {
            System.err.println("[ast-generator] could not parse the " + version + " version of " + classPath
                    + " -- skipped: " + result.getProblems());
            return null;
        }

        int slash = classPath.lastIndexOf('/');
        String packageDir = classPath.substring(0, slash + 1);
        String fileClass = classPath.substring(slash + 1);
        for (TypeDeclaration<?> type : result.getResult().get().getTypes()) {
            // The file's main class keeps the path from the input; any other top-level class
            // in the same file sits in the same package.
            String owner = type.getNameAsString().equals(fileClass) ? classPath : packageDir + type.getNameAsString();
            collect(type, owner, out);
        }
        return out;
    }

    /** Adds the members of {@code type}, and of the classes nested in it, to {@code out}. */
    private static void collect(TypeDeclaration<?> type, String owner, Map<String, Node> out) {
        for (BodyDeclaration<?> member : type.getMembers()) {
            if (member instanceof MethodDeclaration m) {
                put(out, owner + "." + m.getNameAsString() + params(m.getParameters()), m);
            } else if (member instanceof ConstructorDeclaration c) {
                put(out, owner + "." + CONSTRUCTOR + params(c.getParameters()), c);
            } else if (member instanceof CompactConstructorDeclaration c && type instanceof RecordDeclaration r) {
                // A compact record constructor takes the record components as parameters.
                put(out, owner + "." + CONSTRUCTOR + params(r.getParameters()), c);
            } else if (member instanceof TypeDeclaration<?> nested) {
                collect(nested, owner + "$" + nested.getNameAsString(), out);
            }
        }
    }

    private static void put(Map<String, Node> out, String id, Node member) {
        // Two overloads whose parameter types have the same simple name (java.util.Date and
        // java.sql.Date) get the same id; the first one is kept.
        if (out.putIfAbsent(id, member) != null) {
            System.err.println("[ast-generator] duplicate id " + id + " -- only the first is compared");
        }
    }

    /** "(Type1,Type2)": simple names, generics erased, arrays and varargs as "[]". */
    private static String params(NodeList<Parameter> parameters) {
        List<String> names = new ArrayList<>();
        for (Parameter p : parameters) {
            names.add(typeName(p.getType()) + (p.isVarArgs() ? "[]" : ""));
        }
        return "(" + String.join(",", names) + ")";
    }

    private static String typeName(Type type) {
        if (type.isArrayType()) return typeName(type.asArrayType().getComponentType()) + "[]";
        if (type.isClassOrInterfaceType()) return type.asClassOrInterfaceType().getNameAsString();
        if (type.isPrimitiveType()) return type.asPrimitiveType().getType().asString();
        return type.asString();
    }

    private static void write(Path file, TreeSet<String> ids) throws IOException {
        Files.write(file, ids, StandardCharsets.UTF_8);
        System.out.println("Written " + ids.size() + " lines to " + file);
    }

    /** Output of a git command (UTF-8), or null if it fails (e.g. the file does not exist there). */
    private static String git(String... args) {
        List<String> cmd = new ArrayList<>();
        cmd.add("git");
        cmd.addAll(List.of(args));
        try {
            Process p = new ProcessBuilder(cmd).redirectError(ProcessBuilder.Redirect.DISCARD).start();
            String out;
            try (InputStream in = p.getInputStream()) {
                ByteArrayOutputStream buf = new ByteArrayOutputStream();
                in.transferTo(buf);   // read before waitFor: a large file would fill the pipe
                out = buf.toString(StandardCharsets.UTF_8);
            }
            return p.waitFor() == 0 ? out : null;
        } catch (IOException e) {
            System.err.println("[ast-generator] cannot run git: " + e.getMessage());
            return null;
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            return null;
        }
    }

    private static String env(String name, String fallback) {
        String value = System.getenv(name);
        return value == null || value.isBlank() ? fallback : value.trim();
    }
}
