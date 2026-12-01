package net.bytebuddy.pool;

import net.bytebuddy.pool.TypePool;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.State;

@State(Scope.Thread)
public class TypePoolBenchmark_Default_signatureDepth {

    @Benchmark
    public int measureSignatureDepth() {
        return TypePool.Default.signatureDepth();
    }
}