using IronBrew1.Bytecode;
using IronBrew1.Bytecode.IR;

namespace IronBrew1.Obfuscation.Opcodes;

public class OpPushConsts : VOpcode
{
    public override string OverrideString { get; set; } = "Stk[Inst[OP_A]] = Const;";

    public override bool IsInstruction(Instruction instruction)
    {
        return instruction.OpCode == Opcode.PushConsts;
    }

    public override string GetObfuscated(ObfuscationContext context)
    {
        return OverrideString;
    }
}