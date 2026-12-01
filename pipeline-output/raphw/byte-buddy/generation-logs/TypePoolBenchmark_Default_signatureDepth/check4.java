package net.bytebuddy.pool;

import net.bytebuddy.pool.TypePool;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.State;

@State(Scope.Thread)
public class TypePoolBenchmark_Default_signatureDepth {

    private final TypePool typePool = TypePool.Default.ofSystemLoader();

    @Benchmark
    public int measureSignatureDepth() {
        return typePool.describe("java.lang.String").resolve().getTypeSignature().getDepth();
    }
}