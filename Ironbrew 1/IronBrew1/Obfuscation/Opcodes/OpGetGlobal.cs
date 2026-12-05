using IronBrew1.Bytecode;
using IronBrew1.Bytecode.IR;

namespace IronBrew1.Obfuscation.Opcodes
{
    public class OpGetGlobal : VOpcode
    {
        public override string OverrideString { get; set; } = "Stk[Inst[OP_A]]=Env[Const[Inst[OP_B]]];";

        public override bool IsInstruction(Instruction instruction) =>
            instruction.OpCode == Opcode.GetGlobal;

        public override string GetObfuscated(ObfuscationContext context) =>
            OverrideString;

        public override void Mutate(Instruction instruction) =>
            instruction.B++;
    }
}