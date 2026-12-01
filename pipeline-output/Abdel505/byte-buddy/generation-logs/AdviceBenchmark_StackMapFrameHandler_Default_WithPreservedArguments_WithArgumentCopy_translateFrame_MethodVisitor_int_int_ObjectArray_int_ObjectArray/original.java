import net.bytebuddy.asm.Advice;
import net.bytebuddy.asm.Advice.StackMapFrameHandler;
import net.bytebuddy.asm.Advice.StackMapFrameHandler.Default.WithPreservedArguments.WithArgumentCopy;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.State;
import org.objectweb.asm.Label;
import org.objectweb.asm.MethodVisitor;
import org.objectweb.asm.Opcodes;

import java.util.Arrays;

@State(Scope.Thread)
public class AdviceBenchmark {

    private final WithArgumentCopy handler;
    private final MethodVisitor methodVisitor;
    private final int type;
    private final int localVariableLength;
    private final Object[] localVariable;
    private final int stackSize;
    private final Object[] stack;

    public AdviceBenchmark() {
        handler = new WithArgumentCopy(
                null,
                null,
                null,
                null,
                null,
                null,
                false,
                false
        );
        methodVisitor = new MethodVisitor(Opcodes.ASM9) {};
        type = Opcodes.F_FULL;
        localVariableLength = 3;
        localVariable = new Object[] {
                Opcodes.UNINITIALIZED_THIS,
                Opcodes.INTEGER,
                "java/lang/Object"
        };
        stackSize = 0;
        stack = new Object[0];
    }

    @Benchmark
    public void benchmarkTranslateFrame() {
        handler.translateFrame(methodVisitor, type, localVariableLength, localVariable, stackSize, stack);
    }
}