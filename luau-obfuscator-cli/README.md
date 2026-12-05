<div align="center">

# Luau Obfuscator CLI

**Fast, lightweight Luau and Lua script minifier, AST identifier mangler, and string encoder.**

[![Official Portal](https://img.shields.io/badge/Official_Portal-luabyte.com-0ea5e9?style=flat&logo=googlechrome&logoColor=white)](https://luabyte.com)
[![Online Obfuscator](https://img.shields.io/badge/Online_Obfuscator-luabyte.com/obfuscator-8b5cf6?style=flat)](https://luabyte.com/obfuscator)
[![Discord](https://img.shields.io/badge/Discord-Join_Community-5865F2?style=flat&logo=discord&logoColor=white)](https://discord.com/invite/mQtVnWkhSG)

</div>

---

## Overview

`luau-obfuscator-cli` is an open-source command-line tool designed for Roblox and Luau developers. It provides rapid AST-level token minification, local variable mangling, string literal table encoding, and numeric masking without breaking script functionality or runtime performance.

## Feature Comparison: CLI vs Web Platform

| Capability | Open-Source CLI | [LuaByte Web Platform](https://luabyte.com/obfuscator) |
|---|:---:|:---:|
| **Comment Stripping & Minification** | Yes | Yes |
| **Local Variable & Function Mangling** | Yes | Yes |
| **String Bytecode (`string.char`) Encoding** | Yes | Yes |
| **Numeric Expression Masking** | Yes | Yes |
| **Control Flow Flattening** | No | **Yes (Multi-Tier)** |
| **Virtual Machine Bytecode Virtualization** | No | **Yes (Polymorphic)** |
| **Superinstruction Fusion** | No | **Yes** |
| **Anti-Tamper & Line Integrity** | No | **Yes** |

> For commercial scripts requiring full VM virtualization and anti-reverse-engineering defenses, use the full engine at **[https://luabyte.com/obfuscator](https://luabyte.com/obfuscator)**.

---

## Installation & Build

### From Source

```bash
git clone https://github.com/luabytehq/luau-obfuscator-cli.git
cd luau-obfuscator-cli
cargo build --release
```

The compiled binary will be located at `target/release/luau-obfuscator-cli`.

---

## Usage Examples

### 1. Basic File Obfuscation
Apply default transformation passes (minification, mangling, and string encoding):

```bash
luau-obfuscator-cli -i script.luau -o protected.luau
```

### 2. Enable All Passes
Enable minification, mangling, string encoding, and numeric masking:

```bash
luau-obfuscator-cli -i script.luau -o protected.luau --all
```

### 3. Unix Pipeline / Standard Input
Stream code directly through standard input and output:

```bash
cat input.luau | luau-obfuscator-cli --minify > output.luau
```

### 4. Custom Flags
```bash
luau-obfuscator-cli -i script.luau -o out.luau --mangle --strings --no-watermark
```

---

## Technical Architecture & Research

To learn more about the Luau runtime, register-based bytecode execution, and memory optimization, read our deep-dive engineering publication:

- [Luau Runtime & Generational Garbage Collection](https://luabyte.com/blog/programming/luau-runtime-architecture-gc-performance)
- [LuaByte Systems Engineering](https://luabyte.com)

---

## Community & Support

Join our developer community on [Discord](https://discord.com/invite/mQtVnWkhSG) for support, updates, and feedback.
