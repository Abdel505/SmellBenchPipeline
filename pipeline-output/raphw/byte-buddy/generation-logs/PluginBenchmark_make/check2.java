package net.bytebuddy.build;

import net.bytebuddy.build.Plugin;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.State;

@State(Scope.Thread)
public class PluginBenchmark_make {

    private final Plugin plugin = new Plugin.NoOp();

    @Benchmark
    public Plugin benchmarkMake() {
        return plugin.make();
    }
}