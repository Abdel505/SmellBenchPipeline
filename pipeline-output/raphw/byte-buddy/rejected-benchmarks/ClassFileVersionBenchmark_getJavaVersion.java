package net.bytebuddy;

import net.bytebuddy.ClassFileVersion;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.State;

@State(Scope.Thread)
public class ClassFileVersionBenchmarkGetJavaVersion {

    private final ClassFileVersion version = ClassFileVersion.JAVA_V17;

    @Benchmark
    public int getJavaVersion() {
        return version.getJavaVersion();
    }
}