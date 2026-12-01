package net.bytebuddy.build;

import net.bytebuddy.build.Plugin;
import net.bytebuddy.build.Plugin.Source.Element;
import net.bytebuddy.build.Plugin.Source.Element.ForByteArray;
import net.bytebuddy.build.Plugin.Source.Element.ForFile;
import net.bytebuddy.build.Plugin.Source.Element.ForJarEntry;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.State;

import java.io.File;
import java.util.HashMap;
import java.util.Map;
import java.util.jar.JarEntry;
import java.util.jar.JarFile;

@State(Scope.Thread)
public class PluginBenchmark_getName {

    private final Element forByteArray = new ForByteArray("example/ByteArray.class", new byte[]{0, 1, 2});
    private final Element forFile = new ForFile(new File("."), new File("src/main/java/net/bytebuddy/build/Plugin.java"));
    private final Element forJarEntry;

    public PluginBenchmark_getName() throws Exception {
        JarFile jarFile = new JarFile(new File("target/classes"));
        JarEntry entry = null;
        for (JarEntry e : java.util.Collections.list(jarFile.entries())) {
            if (!e.isDirectory()) {
                entry = e;
                break;
            }
        }
        if (entry == null) {
            entry = new JarEntry("dummy");
        }
        forJarEntry = new ForJarEntry(jarFile, entry);
    }

    @Benchmark
    public String benchmarkGetNameForByteArray() {
        return forByteArray.getName();
    }

    @Benchmark
    public String benchmarkGetNameForFile() {
        return forFile.getName();
    }

    @Benchmark
    public String benchmarkGetNameForJarEntry() {
        return forJarEntry.getName();
    }
}