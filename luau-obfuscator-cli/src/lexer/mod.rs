pub mod token;

pub use token::{Token, TokenType};

const LUAU_KEYWORDS: &[&str] = &[
    "and", "break", "do", "else", "elseif", "end", "false", "for", "function", "if", "in", "local",
    "nil", "not", "or", "repeat", "return", "then", "true", "until", "while",
    // Luau extensions
    "continue", "export", "type",
];

pub struct Lexer<'a> {
    chars: Vec<char>,
    pos: usize,
    line: usize,
    col: usize,
    _phantom: std::marker::PhantomData<&'a ()>,
}

impl<'a> Lexer<'a> {
    pub fn new(source: &'a str) -> Self {
        Self {
            chars: source.chars().collect(),
            pos: 0,
            line: 1,
            col: 1,
            _phantom: std::marker::PhantomData,
        }
    }

    fn peek(&self) -> Option<char> {
        self.chars.get(self.pos).copied()
    }

    fn peek_next(&self) -> Option<char> {
        self.chars.get(self.pos + 1).copied()
    }

    fn advance(&mut self) -> Option<char> {
        if let Some(ch) = self.peek() {
            self.pos += 1;
            if ch == '\n' {
                self.line += 1;
                self.col = 1;
            } else {
                self.col += 1;
            }
            Some(ch)
        } else {
            None
        }
    }

    pub fn tokenize(&mut self) -> Result<Vec<Token>, String> {
        let mut tokens = Vec::new();

        while let Some(ch) = self.peek() {
            let start_line = self.line;
            let start_col = self.col;

            // 1. Newlines
            if ch == '\n' {
                self.advance();
                tokens.push(Token::new(
                    TokenType::Newline,
                    "\n".to_string(),
                    start_line,
                    start_col,
                ));
                continue;
            }

            // 2. Whitespace (spaces, tabs, carriage return)
            if ch == ' ' || ch == '\t' || ch == '\r' {
                let mut ws = String::new();
                while let Some(c) = self.peek() {
                    if c == ' ' || c == '\t' || c == '\r' {
                        ws.push(c);
                        self.advance();
                    } else {
                        break;
                    }
                }
                tokens.push(Token::new(
                    TokenType::Whitespace(ws.clone()),
                    ws,
                    start_line,
                    start_col,
                ));
                continue;
            }

            // 3. Comments: check for "--"
            if ch == '-' && self.peek_next() == Some('-') {
                self.advance(); // consume first '-'
                self.advance(); // consume second '-'

                let mut comment_content = String::from("--");

                // Check for multi-line comment: --[[ or --[=[
                if self.peek() == Some('[') {
                    let mut equals_count = 0;
                    let mut lookahead = self.pos + 1;
                    while lookahead < self.chars.len() && self.chars[lookahead] == '=' {
                        equals_count += 1;
                        lookahead += 1;
                    }

                    if lookahead < self.chars.len() && self.chars[lookahead] == '[' {
                        // Multi-line comment confirmed
                        self.advance(); // consume '['
                        comment_content.push('[');
                        for _ in 0..equals_count {
                            self.advance();
                            comment_content.push('=');
                        }
                        self.advance(); // consume inner '['
                        comment_content.push('[');

                        // Read until matching ']' '='* ']'
                        let mut closed = false;
                        while let Some(c) = self.peek() {
                            if c == ']' {
                                let mut close_equals = 0;
                                let mut check_pos = self.pos + 1;
                                while check_pos < self.chars.len() && self.chars[check_pos] == '=' {
                                    close_equals += 1;
                                    check_pos += 1;
                                }
                                if close_equals == equals_count
                                    && check_pos < self.chars.len()
                                    && self.chars[check_pos] == ']'
                                {
                                    comment_content.push(']');
                                    self.advance();
                                    for _ in 0..close_equals {
                                        comment_content.push('=');
                                        self.advance();
                                    }
                                    comment_content.push(']');
                                    self.advance();
                                    closed = true;
                                    break;
                                }
                            }
                            comment_content.push(c);
                            self.advance();
                        }
                        if !closed {
                            return Err(format!(
                                "Unterminated multi-line comment starting at line {start_line}"
                            ));
                        }
                        tokens.push(Token::new(
                            TokenType::Comment(comment_content.clone()),
                            comment_content,
                            start_line,
                            start_col,
                        ));
                        continue;
                    }
                }

                // Single-line comment: read until newline or EOF
                while let Some(c) = self.peek() {
                    if c == '\n' {
                        break;
                    }
                    comment_content.push(c);
                    self.advance();
                }
                tokens.push(Token::new(
                    TokenType::Comment(comment_content.clone()),
                    comment_content,
                    start_line,
                    start_col,
                ));
                continue;
            }

            // 4. String Literals
            if ch == '"' || ch == '\'' {
                let quote = ch;
                self.advance(); // consume quote
                let mut content = String::new();
                let mut raw = String::from(quote);

                while let Some(c) = self.peek() {
                    if c == '\\' {
                        raw.push(c);
                        content.push(c);
                        self.advance();
                        if let Some(escaped) = self.peek() {
                            raw.push(escaped);
                            content.push(escaped);
                            self.advance();
                        }
                        continue;
                    }
                    if c == quote {
                        raw.push(c);
                        self.advance(); // consume closing quote
                        break;
                    }
                    raw.push(c);
                    content.push(c);
                    self.advance();
                }

                tokens.push(Token::new(
                    TokenType::StringLiteral(content),
                    raw,
                    start_line,
                    start_col,
                ));
                continue;
            }

            // Multi-line Raw Strings: [[ ... ]] or [=[ ... ]=]
            if ch == '[' && (self.peek_next() == Some('[') || self.peek_next() == Some('=')) {
                let mut equals_count = 0;
                let mut lookahead = self.pos + 1;
                while lookahead < self.chars.len() && self.chars[lookahead] == '=' {
                    equals_count += 1;
                    lookahead += 1;
                }

                if lookahead < self.chars.len() && self.chars[lookahead] == '[' {
                    let mut raw = String::from('[');
                    self.advance(); // consume outer '['
                    for _ in 0..equals_count {
                        raw.push('=');
                        self.advance();
                    }
                    raw.push('[');
                    self.advance(); // consume inner '['

                    let mut content = String::new();
                    let mut closed = false;

                    while let Some(c) = self.peek() {
                        if c == ']' {
                            let mut close_eq = 0;
                            let mut check_pos = self.pos + 1;
                            while check_pos < self.chars.len() && self.chars[check_pos] == '=' {
                                close_eq += 1;
                                check_pos += 1;
                            }
                            if close_eq == equals_count
                                && check_pos < self.chars.len()
                                && self.chars[check_pos] == ']'
                            {
                                raw.push(']');
                                self.advance();
                                for _ in 0..close_eq {
                                    raw.push('=');
                                    self.advance();
                                }
                                raw.push(']');
                                self.advance();
                                closed = true;
                                break;
                            }
                        }
                        content.push(c);
                        raw.push(c);
                        self.advance();
                    }

                    if !closed {
                        return Err(format!("Unterminated raw string at line {start_line}"));
                    }

                    tokens.push(Token::new(
                        TokenType::StringLiteral(content),
                        raw,
                        start_line,
                        start_col,
                    ));
                    continue;
                }
            }

            // 5. Numeric Literals
            if ch.is_ascii_digit()
                || (ch == '.' && self.peek_next().is_some_and(|c| c.is_ascii_digit()))
            {
                let mut num = String::new();

                // Check for hex (0x) or binary (0b)
                if ch == '0' && (self.peek_next() == Some('x') || self.peek_next() == Some('X')) {
                    num.push(self.advance().unwrap()); // '0'
                    num.push(self.advance().unwrap()); // 'x'
                    while let Some(c) = self.peek() {
                        if c.is_ascii_hexdigit() || c == '_' {
                            num.push(self.advance().unwrap());
                        } else {
                            break;
                        }
                    }
                } else if ch == '0'
                    && (self.peek_next() == Some('b') || self.peek_next() == Some('B'))
                {
                    num.push(self.advance().unwrap()); // '0'
                    num.push(self.advance().unwrap()); // 'b'
                    while let Some(c) = self.peek() {
                        if c == '0' || c == '1' || c == '_' {
                            num.push(self.advance().unwrap());
                        } else {
                            break;
                        }
                    }
                } else {
                    let mut seen_dot = false;
                    let mut seen_exp = false;

                    while let Some(c) = self.peek() {
                        if c.is_ascii_digit() || c == '_' {
                            num.push(self.advance().unwrap());
                        } else if c == '.' && !seen_dot && !seen_exp {
                            seen_dot = true;
                            num.push(self.advance().unwrap());
                        } else if (c == 'e' || c == 'E') && !seen_exp {
                            seen_exp = true;
                            num.push(self.advance().unwrap());
                            if let Some(sign) = self.peek() {
                                if sign == '+' || sign == '-' {
                                    num.push(self.advance().unwrap());
                                }
                            }
                        } else {
                            break;
                        }
                    }
                }

                tokens.push(Token::new(
                    TokenType::NumberLiteral(num.clone()),
                    num,
                    start_line,
                    start_col,
                ));
                continue;
            }

            // 6. Identifiers and Keywords
            if ch.is_alphabetic() || ch == '_' {
                let mut ident = String::new();
                while let Some(c) = self.peek() {
                    if c.is_alphanumeric() || c == '_' {
                        ident.push(self.advance().unwrap());
                    } else {
                        break;
                    }
                }

                if LUAU_KEYWORDS.contains(&ident.as_str()) {
                    tokens.push(Token::new(
                        TokenType::Keyword(ident.clone()),
                        ident,
                        start_line,
                        start_col,
                    ));
                } else {
                    tokens.push(Token::new(
                        TokenType::Identifier(ident.clone()),
                        ident,
                        start_line,
                        start_col,
                    ));
                }
                continue;
            }

            // 7. Multi-character Operators: ==, ~=, <=, >=, .., ..., //, +=, -=, *=, /=
            let two_char = if let Some(next) = self.peek_next() {
                format!("{ch}{next}")
            } else {
                String::new()
            };

            let three_char = if self.pos + 2 < self.chars.len() {
                format!(
                    "{ch}{}{}",
                    self.chars[self.pos + 1],
                    self.chars[self.pos + 2]
                )
            } else {
                String::new()
            };

            if three_char == "..." {
                self.advance();
                self.advance();
                self.advance();
                tokens.push(Token::new(
                    TokenType::Operator("...".to_string()),
                    "...".to_string(),
                    start_line,
                    start_col,
                ));
                continue;
            }

            if [
                "==", "~=", "<=", ">=", "..", "//", "+=", "-=", "*=", "/=", "%=", "^=",
            ]
            .contains(&two_char.as_str())
            {
                self.advance();
                self.advance();
                tokens.push(Token::new(
                    TokenType::Operator(two_char.clone()),
                    two_char,
                    start_line,
                    start_col,
                ));
                continue;
            }

            // 8. Single-character Operators & Punctuation
            if [
                '+', '-', '*', '/', '%', '^', '#', '<', '>', '=', '&', '|', '~',
            ]
            .contains(&ch)
            {
                self.advance();
                tokens.push(Token::new(
                    TokenType::Operator(ch.to_string()),
                    ch.to_string(),
                    start_line,
                    start_col,
                ));
                continue;
            }

            if ['(', ')', '{', '}', '[', ']', ';', ':', ',', '.'].contains(&ch) {
                self.advance();
                tokens.push(Token::new(
                    TokenType::Punctuation(ch),
                    ch.to_string(),
                    start_line,
                    start_col,
                ));
                continue;
            }

            // Unknown character fallback
            self.advance();
            tokens.push(Token::new(
                TokenType::Punctuation(ch),
                ch.to_string(),
                start_line,
                start_col,
            ));
        }

        tokens.push(Token::new(
            TokenType::Eof,
            String::new(),
            self.line,
            self.col,
        ));
        Ok(tokens)
    }
}
