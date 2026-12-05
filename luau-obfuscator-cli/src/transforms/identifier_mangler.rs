use crate::lexer::{Token, TokenType};
use std::collections::{HashMap, HashSet};

const STANDARD_GLOBALS: &[&str] = &[
    "print",
    "warn",
    "error",
    "math",
    "string",
    "table",
    "coroutine",
    "os",
    "debug",
    "game",
    "workspace",
    "script",
    "Instance",
    "Vector3",
    "CFrame",
    "Color3",
    "UDim2",
    "task",
    "typeof",
    "type",
    "assert",
    "pcall",
    "xpcall",
    "setmetatable",
    "getmetatable",
    "rawget",
    "rawset",
    "rawequal",
    "pairs",
    "ipairs",
    "next",
    "select",
    "unpack",
    "tonumber",
    "tostring",
    "tick",
    "time",
    "wait",
    "delay",
    "spawn",
    "shared",
    "_G",
];

pub fn mangle_identifiers(tokens: &[Token]) -> Vec<Token> {
    let mut rename_map: HashMap<String, String> = HashMap::new();
    let reserved: HashSet<&str> = STANDARD_GLOBALS.iter().copied().collect();
    let mut counter = 1;

    // First pass: identify local variable and function declarations
    let mut i = 0;
    while i < tokens.len() {
        if let TokenType::Keyword(ref kw) = tokens[i].token_type {
            if kw == "local" {
                // Look ahead past whitespace for identifier(s)
                let mut j = i + 1;
                while j < tokens.len() {
                    match &tokens[j].token_type {
                        TokenType::Whitespace(_) | TokenType::Comment(_) => j += 1,
                        TokenType::Keyword(ref k) if k == "function" => {
                            // local function name(...)
                            let mut k_pos = j + 1;
                            while k_pos < tokens.len() {
                                if let TokenType::Identifier(ref name) = tokens[k_pos].token_type {
                                    if !reserved.contains(name.as_str())
                                        && !rename_map.contains_key(name)
                                    {
                                        rename_map
                                            .insert(name.clone(), format!("_0x{:04x}", counter));
                                        counter += 1;
                                    }
                                    break;
                                }
                                k_pos += 1;
                            }
                            break;
                        }
                        TokenType::Identifier(ref name) => {
                            if !reserved.contains(name.as_str()) && !rename_map.contains_key(name) {
                                rename_map.insert(name.clone(), format!("_0x{:04x}", counter));
                                counter += 1;
                            }
                            // Check if next non-whitespace is comma for `local a, b, c`
                            let mut next_k = j + 1;
                            let mut found_comma = false;
                            while next_k < tokens.len() {
                                match &tokens[next_k].token_type {
                                    TokenType::Whitespace(_) | TokenType::Comment(_) => next_k += 1,
                                    TokenType::Punctuation(',') => {
                                        found_comma = true;
                                        j = next_k;
                                        break;
                                    }
                                    _ => break,
                                }
                            }
                            if !found_comma {
                                break;
                            }
                        }
                        _ => break,
                    }
                }
            }
        }
        i += 1;
    }

    // Second pass: apply renames to matched identifiers,
    // making sure we don't rename table properties (after . or :)
    let mut result = Vec::with_capacity(tokens.len());
    for (idx, token) in tokens.iter().enumerate() {
        if let TokenType::Identifier(ref name) = token.token_type {
            // Check previous non-whitespace token
            let is_field_access = idx > 0 && {
                let mut prev_idx = idx - 1;
                let mut is_dot = false;
                loop {
                    match &tokens[prev_idx].token_type {
                        TokenType::Whitespace(_) | TokenType::Comment(_) => {
                            if prev_idx == 0 {
                                break;
                            }
                            prev_idx -= 1;
                        }
                        TokenType::Punctuation('.') | TokenType::Punctuation(':') => {
                            is_dot = true;
                            break;
                        }
                        _ => break,
                    }
                }
                is_dot
            };

            if !is_field_access {
                if let Some(new_name) = rename_map.get(name) {
                    result.push(Token::new(
                        TokenType::Identifier(new_name.clone()),
                        new_name.clone(),
                        token.line,
                        token.col,
                    ));
                    continue;
                }
            }
        }
        result.push(token.clone());
    }

    result
}
