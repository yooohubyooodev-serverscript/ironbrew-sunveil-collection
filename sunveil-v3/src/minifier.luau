--!strict
-- Token-based minifier. Rewrites the token stream with minimal safe
-- spacing; string literal contents are re-escaped and never parsed.
-- Spacing rules include the cases v2.4 missed: a number followed by `..`
-- must be separated (`1..2` would re-lex as `1.` `.2` in real Lua).

local tokenizer = require("./tokenizer")

local M = {}

-- Escapes a string value back into a quoted literal.
function M.escapeString(v: string): string
	local out = { '"' }
	for i = 1, #v do
		local ch = v:sub(i, i)
		local b = string.byte(ch)
		if ch == "\\" then
			out[#out + 1] = "\\\\"
		elseif ch == '"' then
			out[#out + 1] = '\\"'
		elseif ch == "\n" then
			out[#out + 1] = "\\n"
		elseif ch == "\r" then
			out[#out + 1] = "\\r"
		elseif ch == "\t" then
			out[#out + 1] = "\\t"
		elseif b == 0 then
			out[#out + 1] = "\\0"
		elseif b < 32 then
			out[#out + 1] = "\\" .. tostring(b)
		else
			out[#out + 1] = ch
		end
	end
	out[#out + 1] = '"'
	return table.concat(out)
end

local function isWordy(tok)
	return tok.kind == "name" or tok.kind == "keyword" or tok.kind == "number"
end

-- Renders a token array back to source with safe spacing.
function M.render(tokens: { { kind: string, value: string } }): string
	local out = {}
	local n = #tokens
	for i = 1, n do
		local tok = tokens[i]
		if tok.kind == "eof" then
			break
		end
		if i > 1 then
			local prev = tokens[i - 1]
			if isWordy(prev) and isWordy(tok) then
				out[#out + 1] = " "
			elseif prev.kind == "number" and (tok.value == ".." or tok.value == "." or tok.kind == "string") then
				out[#out + 1] = " "
			elseif prev.value == "-" and tok.value == "-" then
				out[#out + 1] = " " -- avoid accidental comment `--`
			end
		end
		if tok.kind == "string" then
			out[#out + 1] = M.escapeString(tok.value)
		else
			out[#out + 1] = tok.value
		end
	end
	return table.concat(out)
end

function M.minify(src: string): string
	local ok, tokens = pcall(tokenizer.tokenize, src)
	if not ok then
		return src -- never make things worse
	end
	return M.render(tokens)
end

return M
