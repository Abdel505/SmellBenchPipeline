package net.bytebuddy.asm;

import net.bytebuddy.asm.Advice;
import net.bytebuddy.asm.Advice.StackMapFrameHandler.Default.WithPreservedArguments.WithArgumentCopy;
import org.objectweb.asm.ClassWriter;
import org.objectweb.asm.Label;
import org.objectweb.asm.MethodVisitor;
import org.objectweb.asm.Opcodes;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.State;

import java.util.ArrayList;
import java.util.List;

@State(Scope.Thread)
public class AdviceBenchmark_StackMapFrameHandler_Default_WithPreservedArguments_6380e28b {

    private final WithArgumentCopy handler;
    private final MethodVisitor methodVisitor;
    private final Label label;
    private final Object[] localVariables;
    private final Object[] stack;

    public AdviceBenchmark_StackMapFrameHandler_Default_WithPreservedArguments_6380e28b() throws NoSuchMethodException {
        // Create dummy instrumented type and method for WithArgumentCopy constructor
        // We use dummy values as the actual method is not called in translateFrame benchmark
        handler = new WithArgumentCopy(
                null,
                null,
                null,
                null,
                null,
                null,
                false,
                false);

        methodVisitor = new DummyMethodVisitor();
        label = new Label();

        // Setup dummy frame data for translateFrame call
        localVariables = new Object[] {
                Opcodes.UNINITIALIZED_THIS,
                Opcodes.INTEGER,
                Opcodes.FLOAT,
                Opcodes.LONG,
                Opcodes.DOUBLE,
                "java/lang/Object"
        };
        stack = new Object[] {
                Opcodes.INTEGER,
                Opcodes.FLOAT
        };
    }

    @Benchmark
    public void benchmarkTranslateFrame() {
        handler.translateFrame(methodVisitor,
                Opcodes.F_FULL,
                localVariables.length,
                localVariables,
                stack.length,
                stack);
    }

    static class DummyMethodVisitor extends MethodVisitor {
        public DummyMethodVisitor() {
            super(Opcodes.ASM9);
        }

        @Override
        public void visitFrame(int type, int nLocal, Object[] local, int nStack, Object[] stack) {
            // no-op
        }

        @Override
        public void visitLabel(Label label) {
            // no-op
        }
    }
}