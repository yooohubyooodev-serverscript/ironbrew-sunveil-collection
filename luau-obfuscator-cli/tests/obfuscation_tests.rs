use luau_obfuscator_cli::{execute_pipeline, PipelineConfig};

#[test]
fn test_comment_stripping() {
    let source = r#"
        -- This is a single line comment
        local target = 100 -- trailing comment
        --[[
            Multi-line comment block
        ]]
        print(target)
    "#;

    let config = PipelineConfig {
        minify: true,
        mangle: false,
        strings: false,
        numbers: false,
        watermark: false,
    };

    let result = execute_pipeline(source, &config).expect("Pipeline should succeed");
    assert!(!result.contains("single line comment"));
    assert!(!result.contains("Multi-line comment block"));
    assert!(result.contains("print"));
}

#[test]
fn test_string_encoding() {
    let source = r#"local secret = "HelloLuaByte""#;

    let config = PipelineConfig {
        minify: false,
        mangle: false,
        strings: true,
        numbers: false,
        watermark: false,
    };

    let result = execute_pipeline(source, &config).expect("Pipeline should succeed");
    assert!(!result.contains("\"HelloLuaByte\""));
    assert!(result.contains("string.char("));
}

#[test]
fn test_identifier_mangling() {
    let source = r#"
        local playerPoints = 50
        print(playerPoints)
    "#;

    let config = PipelineConfig {
        minify: false,
        mangle: true,
        strings: false,
        numbers: false,
        watermark: false,
    };

    let result = execute_pipeline(source, &config).expect("Pipeline should succeed");
    assert!(!result.contains("playerPoints"));
    assert!(result.contains("_0x"));
    // Global function print should NOT be renamed
    assert!(result.contains("print("));
}

#[test]
fn test_full_pipeline_with_watermark() {
    let source = r#"
        -- Sensitive utility module
        local function calculateFee(basePrice, taxRate)
            return basePrice * taxRate
        end
        local result = calculateFee(100, 0.15)
        print("Final fee:", result)
    "#;

    let config = PipelineConfig::default();
    let result = execute_pipeline(source, &config).expect("Pipeline should succeed");

    assert!(result.contains("LuaByte CLI"));
    assert!(result.contains("https://luabyte.com"));
    assert!(!result.contains("Sensitive utility module"));
    assert!(!result.contains("calculateFee"));
}
