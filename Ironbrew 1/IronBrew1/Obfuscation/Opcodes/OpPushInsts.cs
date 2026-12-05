using IronBrew1.Bytecode;
using IronBrew1.Bytecode.IR;

namespace IronBrew1.Obfuscation.Opcodes;

public class OpPushInsts : VOpcode
{
    public override string OverrideString { get; set; } = "Stk[Inst[OP_A]] = _instrTableProxy();";

    public override bool IsInstruction(Instruction instruction)
    {
        return instruction.OpCode == Opcode.PushInsts;
    }

    public override string GetObfuscated(ObfuscationContext context)
    {
        return OverrideString;
    }
}