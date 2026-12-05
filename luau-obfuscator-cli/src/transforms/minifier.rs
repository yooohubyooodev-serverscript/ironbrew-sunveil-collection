use crate::lexer::{Token, TokenType};

pub fn minify_tokens(tokens: &[Token]) -> Vec<Token> {
    let mut result = Vec::new();

    for token in tokens {
        match &token.token_type {
            // Strip comments entirely
            TokenType::Comment(_) => continue,

            // Normalize whitespace
            TokenType::Whitespace(_) => {
                // If previous token was an identifier/keyword and next token could be an identifier/keyword,
                // preserve a single space. Otherwise skip whitespace.
                if let Some(last) = result.last() {
                    if is_alphanumeric_token(last) {
                        result.push(Token::new(
                            TokenType::Whitespace(" ".to_string()),
                            " ".to_string(),
                            token.line,
                            token.col,
                        ));
                    }
                }
            }

            // Normalize newlines
            TokenType::Newline => {
                // In Lua/Luau, newlines can act as statement separators.
                // We keep a single newline or space if needed.
                if let Some(last) = result.last() {
                    if last.token_type != TokenType::Newline {
                        result.push(Token::new(
                            TokenType::Newline,
                            "\n".to_string(),
                            token.line,
                            token.col,
                        ));
                    }
                }
            }

            _ => {
                // If the previous token was a whitespace that we added, but this token doesn't need separation,
                // we can optionally clean it up.
                result.push(token.clone());
            }
        }
    }

    result
}

fn is_alphanumeric_token(token: &Token) -> bool {
    matches!(
        token.token_type,
        TokenType::Keyword(_) | TokenType::Identifier(_) | TokenType::NumberLiteral(_)
    )
}
