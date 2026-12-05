using IronBrew1.Bytecode;
using IronBrew1.Bytecode.IR;

namespace IronBrew1.Obfuscation.Opcodes
{
    public class OpUnm : VOpcode
    {
        public override string OverrideString { get; set; } = "Stk[Inst[OP_A]]=-Stk[Inst[OP_B]];";

        public override bool IsInstruction(Instruction instruction) =>
            instruction.OpCode == Opcode.Unm;

        public override string GetObfuscated(ObfuscationContext context) =>
            OverrideString;
    }
}