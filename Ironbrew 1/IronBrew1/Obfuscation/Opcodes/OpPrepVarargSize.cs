using IronBrew1.Bytecode;
using IronBrew1.Bytecode.IR;

namespace IronBrew1.Obfuscation.Opcodes
{
    public class OpPrepVarargSize : VOpcode
    {
        public override string OverrideString { get; set; } = "Varargsz = PCount - Params + 1";

        public override bool IsInstruction(Instruction instruction)
        {
            return instruction.OpCode == Opcode.PrepVarargSize;
        }

        public override string GetObfuscated(ObfuscationContext context)
        {
            return OverrideString;
        }
    }
}