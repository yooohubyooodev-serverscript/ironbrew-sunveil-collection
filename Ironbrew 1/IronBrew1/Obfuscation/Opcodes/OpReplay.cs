using IronBrew1.Bytecode;
using IronBrew1.Bytecode.IR;

namespace IronBrew1.Obfuscation.Opcodes
{
    public class OpReplay : VOpcode
    {
        public override string OverrideString { get; set; } = "if Inst[OP_A] ~= 0 then local _b = Inst[OP_B]; Col_B[InstrPoint] = 0; InstrPoint = InstrPoint + _b; end;";

        public override bool IsInstruction(Instruction instruction) =>
            instruction.OpCode == Opcode.Replay;

        public override string GetObfuscated(ObfuscationContext context) =>
            OverrideString;
    }
}
