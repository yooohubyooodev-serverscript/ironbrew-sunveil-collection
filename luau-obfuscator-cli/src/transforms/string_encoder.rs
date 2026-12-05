use crate::lexer::{Token, TokenType};

pub fn encode_string_tokens(tokens: &[Token]) -> Vec<Token> {
    let mut result = Vec::new();

    for token in tokens {
        if let TokenType::StringLiteral(ref text) = token.token_type {
            // Encode the string literal into string.char(c1, c2, c3, ...)
            // Only encode non-empty strings to avoid string.char() empty syntax errors
            if text.is_empty() {
                result.push(token.clone());
                continue;
            }

            let byte_chars: Vec<String> = text.bytes().map(|b| b.to_string()).collect();
            let char_expression = format!("(string.char({}))", byte_chars.join(","));

            result.push(Token::new(
                TokenType::Identifier(char_expression.clone()),
                char_expression,
                token.line,
                token.col,
            ));
        } else {
            result.push(token.clone());
        }
    }

    result
}
