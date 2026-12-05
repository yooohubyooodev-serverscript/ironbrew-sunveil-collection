using IronBrew1.Bytecode;
using IronBrew1.Bytecode.IR;

namespace IronBrew1.Obfuscation.Opcodes;

public class OpPushXor : VOpcode
{
    public override string OverrideString { get; set; } = "Stk[Inst[OP_A]] = BitXOR;";

    public override bool IsInstruction(Instruction instruction)
    {
        return instruction.OpCode == Opcode.PushXor;
    }

    public override string GetObfuscated(ObfuscationContext context)
    {
        return OverrideString;
    }
}