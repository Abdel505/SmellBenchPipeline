package net.bytebuddy.asm;

import net.bytebuddy.description.method.MethodDescription;
import net.bytebuddy.description.type.TypeDescription;
import net.bytebuddy.description.type.TypeDescription.Generic;
import net.bytebuddy.asm.Advice;
import net.bytebuddy.asm.Advice.StackMapFrameHandler.Default.WithPreservedArguments.WithArgumentCopy;
import org.objectweb.asm.ClassWriter;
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
    private final Object[] localVariables;
    private final Object[] stack;

    public AdviceBenchmark_StackMapFrameHandler_Default_WithPreservedArguments_6380e28b() {
        TypeDescription.Latent instrumentedType = new TypeDescription.Latent(
                "dummy",
                Opcodes.ACC_PUBLIC,
                TypeDescription.Generic.OBJECT,
                Collections.emptyList());

        MethodDescription.Latent instrumentedMethod = new MethodDescription.Latent(
                instrumentedType,
                "dummy",
                Opcodes.ACC_PUBLIC,
                Collections.emptyList(),
                TypeDescription.Generic.VOID,
                Collections.emptyList(),
                Collections.emptyList(),
                Collections.emptyList(),
                null,
                TypeDescription.Generic.VOID);

        handler = new WithArgumentCopy(
                null,
                instrumentedMethod,
                Collections.emptyList(),
                Collections.emptyList(),
                Collections.emptyList(),
                Collections.emptyList(),
                false);

        methodVisitor = new ClassWriter(ClassWriter.COMPUTE_FRAMES).visitMethod(Opcodes.ACC_PUBLIC, "dummy", "()V", null, null);

        localVariables = new Object[5];
        localVariables[0] = Opcodes.UNINITIALIZED_THIS;
        localVariables[1] = Opcodes.INTEGER;
        localVariables[2] = "java/lang/String";
        localVariables[3] = Opcodes.FLOAT;
        localVariables[4] = Opcodes.DOUBLE;

        stack = new Object[2];
        stack[0] = "java/lang/Object";
        stack[1] = Opcodes.INTEGER;
    }

    @Benchmark
    public void benchmarkTranslateFrame() {
        handler.translateFrame(methodVisitor, Opcodes.F_FULL, localVariables.length, localVariables, stack.length, stack);
    }
}