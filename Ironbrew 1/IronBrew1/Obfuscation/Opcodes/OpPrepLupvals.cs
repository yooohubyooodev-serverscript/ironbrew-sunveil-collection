using IronBrew1.Bytecode;
using IronBrew1.Bytecode.IR;

namespace IronBrew1.Obfuscation.Opcodes
{
    public class OpPrepLupvals : VOpcode
    {
        public override string OverrideString { get; set; } = "Lupvals = {}";

        public override bool IsInstruction(Instruction instruction)
        {
            return instruction.OpCode == Opcode.PrepLUpvals;
        }

        public override string GetObfuscated(ObfuscationContext context)
        {
            return OverrideString;
        }
    }
}