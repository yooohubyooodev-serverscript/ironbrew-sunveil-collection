using IronBrew1.Bytecode;
using IronBrew1.Bytecode.IR;

namespace IronBrew1.Obfuscation.Opcodes
{
    public class OpSetTop : VOpcode
    {
        public override string OverrideString { get; set; } = "Top=Inst[OP_A];";

        public override bool IsInstruction(Instruction instruction) =>
            instruction.OpCode == Opcode.SetTop;

        public override string GetObfuscated(ObfuscationContext context) =>
            OverrideString;
    }
}