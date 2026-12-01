package net.bytebuddy.asm;

import net.bytebuddy.asm.Advice;
import net.bytebuddy.asm.Advice.StackMapFrameHandler.Default.WithPreservedArguments.WithArgumentCopy;
import net.bytebuddy.description.method.MethodDescription;
import net.bytebuddy.description.type.TypeDescription;
import org.objectweb.asm.ClassWriter;
import org.objectweb.asm.Label;
import org.objectweb.asm.MethodVisitor;
import org.objectweb.asm.Opcodes;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.State;

import java.util.Collections;

@State(Scope.Thread)
public class AdviceBenchmark_StackMapFrameHandler_Default_WithPreservedArguments_6380e28b {

    private final WithArgumentCopy handler;
    private final MethodVisitor methodVisitor;
    private final Label label;
    private final Object[] localVariables;
    private final Object[] stack;

    public AdviceBenchmark_StackMapFrameHandler_Default_WithPreservedArguments_6380e28b() throws NoSuchMethodException {
        TypeDescription dummyType = TypeDescription.ForLoadedType.of(Object.class);
        MethodDescription dummyMethod = new MethodDescription.ForLoadedMethod(Object.class.getDeclaredMethods()[0]);

        handler = new WithArgumentCopy(
                dummyType,
                dummyMethod,
                Collections.emptyList(),
                Collections.emptyList(),
                Collections.emptyList(),
                Collections.emptyList(),
                false);

        methodVisitor = new DummyMethodVisitor();
        label = new Label();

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
        }

        @Override
        public void visitLabel(Label label) {
        }
    }
}