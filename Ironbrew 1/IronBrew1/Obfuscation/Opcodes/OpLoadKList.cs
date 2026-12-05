using IronBrew1.Bytecode;
using IronBrew1.Bytecode.IR;

namespace IronBrew1.Obfuscation.Opcodes
{
    public class OpLoadKList : VOpcode
    {
        public override string OverrideString { get; set; } = @"
        local off = Inst[OP_A];
        for i = off, Inst[OP_C] do
            Stk[i] = Const[i - off + 1];
        end;
        ";

        public override bool IsInstruction(Instruction instruction) =>
            instruction.OpCode == Opcode.LoadConstList;

        public override string GetObfuscated(ObfuscationContext context) =>
            OverrideString;

        public override void Mutate(Instruction instruction) =>
            instruction.B++;
    }
}