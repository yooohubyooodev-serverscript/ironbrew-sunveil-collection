using IronBrew1.Bytecode;
using IronBrew1.Bytecode.IR;
using IronBrew1.Obfuscation.Opcodes;

namespace IronBrew1.Obfuscation;

public class DynamicData
{
    public OpDynamic Virtual;

    public string OverrideString { get; set; } = "";

    public Instruction PreviousData;

    public Opcode PreviousOpcode;
}