use crate::{
    lexer::Lexer,
    transforms::{encode_string_tokens, mangle_identifiers, mask_number_tokens, minify_tokens},
};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum PipelineError {
    #[error("Lexer error: {0}")]
    Lexer(String),

    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),
}

#[derive(Clone, Debug)]
pub struct PipelineConfig {
    pub minify: bool,
    pub mangle: bool,
    pub strings: bool,
    pub numbers: bool,
    pub watermark: bool,
}

impl Default for PipelineConfig {
    fn default() -> Self {
        Self {
            minify: true,
            mangle: true,
            strings: true,
            numbers: true,
            watermark: true,
        }
    }
}

pub fn execute_pipeline(source: &str, config: &PipelineConfig) -> Result<String, PipelineError> {
    let mut lexer = Lexer::new(source);
    let mut tokens = lexer.tokenize().map_err(PipelineError::Lexer)?;

    // 1. Minify pass (strip comments)
    if config.minify {
        tokens = minify_tokens(&tokens);
    }

    // 2. Mangle identifiers
    if config.mangle {
        tokens = mangle_identifiers(&tokens);
    }

    // 3. Encode strings
    if config.strings {
        tokens = encode_string_tokens(&tokens);
    }

    // 4. Mask numbers
    if config.numbers {
        tokens = mask_number_tokens(&tokens);
    }

    // Reconstruct source string from tokens
    let mut output = String::new();

    if config.watermark {
        output.push_str("-- [ Protected with LuaByte CLI v0.1.0 | https://luabyte.com ]\n");
        output.push_str("-- [ Enterprise AST Virtualization: https://luabyte.com/obfuscator ]\n\n");
    }

    for token in tokens {
        output.push_str(&token.raw);
    }

    Ok(output)
}
