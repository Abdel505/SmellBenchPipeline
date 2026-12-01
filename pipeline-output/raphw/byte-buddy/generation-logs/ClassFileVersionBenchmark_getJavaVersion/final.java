package net.bytebuddy;

import net.bytebuddy.ClassFileVersion;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.State;

@State(Scope.Thread)
public class ClassFileVersionBenchmark_getJavaVersion {

    private final ClassFileVersion javaV8 = ClassFileVersion.JAVA_V8;
    private final ClassFileVersion javaV17 = ClassFileVersion.JAVA_V17;
    private final ClassFileVersion javaV28 = ClassFileVersion.JAVA_V28;

    @Benchmark
    public int getJavaVersion_javaV8() {
        return javaV8.getJavaVersion();
    }

    @Benchmark
    public int getJavaVersion_javaV17() {
        return javaV17.getJavaVersion();
    }

    @Benchmark
    public int getJavaVersion_javaV28() {
        return javaV28.getJavaVersion();
    }
}