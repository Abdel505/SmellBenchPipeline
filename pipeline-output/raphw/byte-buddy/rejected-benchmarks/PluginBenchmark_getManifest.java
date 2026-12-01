package net.bytebuddy.build;

import net.bytebuddy.build.Plugin;
import net.bytebuddy.build.Plugin.Engine.Source.Origin;
import net.bytebuddy.build.Plugin.Engine.Source;
import net.bytebuddy.utility.nullability.MaybeNull;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Setup;
import org.openjdk.jmh.annotations.State;
import org.openjdk.jmh.annotations.Scope;

import java.io.File;
import java.io.IOException;
import java.net.URISyntaxException;
import java.net.URL;
import java.util.jar.Manifest;

@State(Scope.Thread)
public class PluginBenchmark_getManifest {

    private Origin originForFolder;
    private Origin originForJarFile;

    @Setup
    public void setup() throws IOException, URISyntaxException {
        URL folderUrl = PluginBenchmark_getManifest.class.getClassLoader().getResource("testfolder");
        if (folderUrl == null) {
            throw new IllegalStateException("Resource folder 'testfolder' not found");
        }
        File folder = new File(folderUrl.toURI());
        originForFolder = new Source.ForFolder(folder).read();

        URL jarUrl = PluginBenchmark_getManifest.class.getClassLoader().getResource("test.jar");
        if (jarUrl == null) {
            throw new IllegalStateException("Resource jar 'test.jar' not found");
        }
        File jarFile = new File(jarUrl.toURI());
        originForJarFile = new Source.ForJarFile(jarFile).read();
    }

    @Benchmark
    public @MaybeNull Manifest getManifestFromFolder() throws IOException {
        return originForFolder.getManifest();
    }

    @Benchmark
    public @MaybeNull Manifest getManifestFromJar() throws IOException {
        return originForJarFile.getManifest();
    }
}