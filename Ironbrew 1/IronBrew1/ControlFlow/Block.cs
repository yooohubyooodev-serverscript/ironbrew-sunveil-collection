using IronBrew1.Bytecode.IR;
using System.Collections.Generic;

namespace IronBrew1.ControlFlow;

public class Block
{
    public int BlockId;

    public readonly List<Instruction> Instructions = new();
    public readonly List<Block> Edges = new();

    public BlockType BlockType = BlockType.Straight;

    public bool HasNextBlock = false;
    public Block? NextBlock;

    public Block? JumpBlock;
}