use crate::lexer::{Token, TokenType};
use rand::{rngs::StdRng, Rng, SeedableRng};

pub fn mask_number_tokens(tokens: &[Token]) -> Vec<Token> {
    let mut rng = StdRng::seed_from_u64(0x1337_c0de);
    let mut result = Vec::new();

    for token in tokens {
        if let TokenType::NumberLiteral(ref raw) = token.token_type {
            // Attempt to parse as i64 to apply arithmetic masking
            if let Ok(val) = raw.parse::<i64>() {
                if (0..=100_000).contains(&val) {
                    let offset: i64 = rng.gen_range(1..100);
                    let masked_expr = match rng.gen_range(0..2) {
                        0 => format!("(0x{:X})", val),
                        _ => format!("({} - {})", val + offset, offset),
                    };

                    result.push(Token::new(
                        TokenType::NumberLiteral(masked_expr.clone()),
                        masked_expr,
                        token.line,
                        token.col,
                    ));
                    continue;
                }
            }
            result.push(token.clone());
        } else {
            result.push(token.clone());
        }
    }

    result
}
