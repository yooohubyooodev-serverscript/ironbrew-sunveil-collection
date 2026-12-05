use clap::Parser;
use std::path::PathBuf;

#[derive(Parser, Debug)]
#[command(
    name = "luau-obfuscator-cli",
    author = "LuaByte Engineering <support@luabyte.com>",
    version = "0.1.0",
    about = "High-performance Luau/Lua minifier and AST obfuscation utility"
)]
pub struct CliArgs {
    /// Input script file (reads from stdin if omitted)
    #[arg(short, long)]
    pub input: Option<PathBuf>,

    /// Output script destination (writes to stdout if omitted)
    #[arg(short, long)]
    pub output: Option<PathBuf>,

    /// Apply all transformation passes (minification, mangling, strings, numbers)
    #[arg(long, default_value_t = false)]
    pub all: bool,

    /// Strip comments and collapse unnecessary whitespace
    #[arg(long, default_value_t = false)]
    pub minify: bool,

    /// Mangle local variables and function names
    #[arg(long, default_value_t = false)]
    pub mangle: bool,

    /// Encode literal strings to byte sequences
    #[arg(long, default_value_t = false)]
    pub strings: bool,

    /// Mask numeric constants with arithmetic expressions
    #[arg(long, default_value_t = false)]
    pub numbers: bool,

    /// Omit the LuaByte header banner in generated output
    #[arg(long, default_value_t = false)]
    pub no_watermark: bool,
}
