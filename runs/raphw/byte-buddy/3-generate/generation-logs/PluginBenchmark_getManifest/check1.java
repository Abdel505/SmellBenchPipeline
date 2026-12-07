package net.bytebuddy.build;

import net.bytebuddy.build.Plugin;
import net.bytebuddy.build.Plugin.Engine.Source.Origin;
import net.bytebuddy.build.Plugin.Engine.Source;
import net.bytebuddy.utility.nullability.MaybeNull;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.Setup;
import org.openjdk.jmh.annotations.State;

import java.io.File;
import java.io.IOException;
import java.util.jar.Manifest;

@State(Scope.Thread)
public class PluginBenchmark_getManifest {

    private Source originSource;
    private Origin origin;

    @Setup
    public void setup() throws IOException {
        File file = new File("src/main/java"); // example folder, adjust as needed
        originSource = new Source.ForFolder(file);
        origin = originSource.read();
    }

    @Benchmark
    @MaybeNull
    public Manifest benchmarkGetManifest() throws IOException {
        return origin.getManifest();
    }
}