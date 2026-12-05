use clap::Parser;
use luau_obfuscator_cli::{execute_pipeline, CliArgs, PipelineConfig};
use std::{
    fs,
    io::{self, Read, Write},
    process,
};

fn main() {
    let args = CliArgs::parse();

    // Read source code
    let source = match args.input {
        Some(ref path) => match fs::read_to_string(path) {
            Ok(content) => content,
            Err(err) => {
                eprintln!("Error reading input file {}: {err}", path.display());
                process::exit(1);
            }
        },
        None => {
            let mut buffer = String::new();
            if let Err(err) = io::stdin().read_to_string(&mut buffer) {
                eprintln!("Error reading from standard input: {err}");
                process::exit(1);
            }
            buffer
        }
    };

    // Determine config
    let config = if args.all {
        PipelineConfig {
            minify: true,
            mangle: true,
            strings: true,
            numbers: true,
            watermark: !args.no_watermark,
        }
    } else if !args.minify && !args.mangle && !args.strings && !args.numbers {
        // Default behavior when no specific flags are passed
        PipelineConfig {
            minify: true,
            mangle: true,
            strings: true,
            numbers: false,
            watermark: !args.no_watermark,
        }
    } else {
        PipelineConfig {
            minify: args.minify,
            mangle: args.mangle,
            strings: args.strings,
            numbers: args.numbers,
            watermark: !args.no_watermark,
        }
    };

    // Run transformation pipeline
    let result = match execute_pipeline(&source, &config) {
        Ok(code) => code,
        Err(err) => {
            eprintln!("Obfuscation failed: {err}");
            process::exit(1);
        }
    };

    // Write output
    match args.output {
        Some(ref path) => {
            if let Err(err) = fs::write(path, result) {
                eprintln!("Error writing output file {}: {err}", path.display());
                process::exit(1);
            }
        }
        None => {
            if let Err(err) = io::stdout().write_all(result.as_bytes()) {
                eprintln!("Error writing to standard output: {err}");
                process::exit(1);
            }
        }
    }
}
