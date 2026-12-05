#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TokenType {
    Keyword(String),
    Identifier(String),
    StringLiteral(String),
    NumberLiteral(String),
    Comment(String),
    Operator(String),
    Punctuation(char),
    Whitespace(String),
    Newline,
    Eof,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Token {
    pub token_type: TokenType,
    pub raw: String,
    pub line: usize,
    pub col: usize,
}

impl Token {
    pub fn new(token_type: TokenType, raw: String, line: usize, col: usize) -> Self {
        Self {
            token_type,
            raw,
            line,
            col,
        }
    }
}
