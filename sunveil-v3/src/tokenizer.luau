--!strict
-- Lua/Luau tokenizer. Produces an array of tokens:
--   { kind = "name"|"keyword"|"number"|"string"|"op"|"eof", value, line, column }
-- Faithful port of the v2.4 tokenizer including Luau-isms: backtick strings,
-- compound assignments, "..=", "//", "->", "::", "continue".

local M = {}

local ParseError = {}
ParseError.__index = ParseError
ParseError.name_ = "ParseError" -- avoid clashing with .name used by messages

function M.ParseError(message: string, line: number, column: number)
        return setmetatable({ message = message .. " (" .. line .. ":" .. column .. ")", line = line, column = column }, ParseError)
end

local KEYWORDS = {
        ["and"] = true, ["break"] = true, ["do"] = true, ["else"] = true, ["elseif"] = true,
        ["end"] = true, ["false"] = true, ["for"] = true, ["function"] = true, ["if"] = true,
        ["in"] = true, ["local"] = true, ["nil"] = true, ["not"] = true, ["or"] = true,
        ["repeat"] = true, ["return"] = true, ["then"] = true, ["true"] = true, ["until"] = true,
        ["while"] = true, ["continue"] = true,
}

-- ordered longest-first so that "..=" wins over ".." over "."
local OPS = {
        "...", "..=", "..", "//=", "//", "+=", "-=", "*=", "/=", "%=", "^=", "==", "~=", "!=",
        "<=", ">=", "::", "->", "~", "+", "-", "*", "/", "%", "^", "#", "<", ">", "=",
        "(", ")", "{", "}", "[", "]", ";", ":", ",", ".",
}

local function isDigit(c: string): boolean
        return c >= "0" and c <= "9"
end

local function isHexDigit(c: string): boolean
        return (c >= "0" and c <= "9") or (c >= "a" and c <= "f") or (c >= "A" and c <= "F")
end

local function isBinDigit(c: string): boolean
        return c == "0" or c == "1" or c == "_"
end

local function isAlpha(c: string): boolean
        return (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or c == "_"
end

local function isWhitespace(c: string): boolean
        return c == " " or c == "\t" or c == "\r" or c == "\n" or c == "\v" or c == "\f"
end

local function isNameByte(c: string): boolean
        local b = string.byte(c)
        return isAlpha(c) or (b ~= nil and b > 127)
end

local function isNameCont(c: string): boolean
        local b = string.byte(c)
        return (c >= "0" and c <= "9") or isAlpha(c) or (b ~= nil and b > 127)
end

function M.tokenize(src: string): { { kind: string, value: string, line: number, column: number } }
        -- strip UTF-8 BOM
        if src:sub(1, 3) == "\xEF\xBB\xBF" then
                src = src:sub(4)
        end

        local T = {}
        local i, n = 1, #src
        local L, C = 1, 1

        local function pk(k: number?): string
                local o = i + (k or 0)
                return src:sub(o, o)
        end

        local function adv(k: number?)
                k = k or 1
                for _ = 1, k do
                        if src:sub(i, i) == "\n" then
                                L += 1
                                C = 1
                        else
                                C += 1
                        end
                        i += 1
                end
        end

        local function mk(kind: string, value: string, line: number, column: number, offset: number)
                return { kind = kind, value = value, line = line, column = column, offset = offset }
        end

        -- long string / long comment bracket detection
        local function lng(f: number, isComment: boolean)
                local p = f
                if isComment then
                        if src:sub(f, f + 2) ~= "--[" then
                                return nil
                        end
                        p = f + 3
                else
                        if src:sub(f, f) ~= "[" then
                                return nil
                        end
                        p = f + 1
                end
                local eq = 0
                while src:sub(p, p) == "=" do
                        eq += 1
                        p += 1
                end
                if src:sub(p, p) ~= "[" then
                        return nil
                end
                return { eq = eq }
        end

        -- read a long bracket payload starting at current position (already validated)
        local function rl(eq: number, skipAmount: number): string
                adv(skipAmount)
                local closer = "]" .. string.rep("=", eq) .. "]"
                local st = i
                local ix = string.find(src, closer, st, true)
                if ix == nil then
                        error(M.ParseError("unfinished long string", L, C))
                end
                local v = src:sub(st, ix - 1)
                adv(ix + #closer - i)
                return v
        end

        -- short (quoted) string reader; q is the quote char
        local function rstr(q: string): string
                local posLine, posCol = L, C
                adv()
                local o = {}
                while i <= n do
                        local c = pk()
                        if c == q then
                                adv()
                                return table.concat(o)
                        end
                        if c == "\n" then
                                error(M.ParseError("unfinished string", posLine, posCol))
                        end
                        if c == "\\" then
                                adv()
                                local e = pk()
                                local simple = {
                                        a = "\a", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t",
                                        v = "\v", ["\\"] = "\\", ['"'] = '"', ["'"] = "'", ["`"] = "`", ["\n"] = "\n",
                                }
                                if simple[e] then
                                        o[#o + 1] = simple[e]
                                        adv()
                                elseif e == "x" then
                                        local h = src:sub(i + 1, i + 2)
                                        if not (isHexDigit(h:sub(1, 1)) and isHexDigit(h:sub(2, 2))) then
                                                error(M.ParseError("bad hex escape", L, C))
                                        end
                                        o[#o + 1] = string.char(tonumber(h, 16) :: number)
                                        adv(3)
                                elseif e == "u" then
                                        if pk(1) ~= "{" then
                                                error(M.ParseError("bad unicode escape", L, C))
                                        end
                                        local j = i + 1
                                        while src:sub(j, j) ~= "" and src:sub(j, j) ~= "}" do
                                                j += 1
                                        end
                                        local cp = tonumber(src:sub(i + 2, j - 1), 16) or 0
                                        o[#o + 1] = utf8.char(cp)
                                        adv(j + 1 - i)
                                elseif isDigit(e) then
                                        -- decimal escape: up to 3 digits, first is e itself (pk(0))
                                        local d = {}
                                        local k = 0
                                        while k < 3 and isDigit(pk(k)) do
                                                k += 1
                                                d[#d + 1] = pk(k - 1)
                                        end
                                        o[#o + 1] = string.char((tonumber(table.concat(d), 10) :: number) % 256)
                                        adv(k)
                                elseif e == "z" then
                                        adv()
                                        while isWhitespace(pk()) do
                                                adv()
                                        end
                                else
                                        o[#o + 1] = e
                                        adv()
                                end
                        else
                                o[#o + 1] = c
                                adv()
                        end
                end
                error(M.ParseError("unfinished string", posLine, posCol))
        end

        -- number reader
        local function rnum(): string
                local st = i
                if pk() == "0" and (pk(1) == "x" or pk(1) == "X") then
                        adv(2)
                        while isHexDigit(pk()) or pk() == "_" do
                                adv()
                        end
                        if pk() == "p" or pk() == "P" then
                                adv()
                                if pk() == "+" or pk() == "-" then
                                        adv()
                                end
                                while isDigit(pk()) or pk() == "_" do
                                        adv()
                                end
                        end
                        return src:sub(st, i - 1)
                end
                if pk() == "0" and (pk(1) == "b" or pk(1) == "B") then
                        adv(2)
                        while isBinDigit(pk()) do
                                adv()
                        end
                        return src:sub(st, i - 1)
                end
                while isDigit(pk()) or pk() == "_" do
                        adv()
                end
                if pk() == "." and pk(1) ~= "." then
                        adv()
                        while isDigit(pk()) or pk() == "_" do
                                adv()
                        end
                end
                if pk() == "e" or pk() == "E" then
                        adv()
                        if pk() == "+" or pk() == "-" then
                                adv()
                        end
                        while isDigit(pk()) or pk() == "_" do
                                adv()
                        end
                end
                return src:sub(st, i - 1)
        end

        while i <= n do
                local c = pk()
                if isWhitespace(c) then
                        adv()
                        continue
                end
                if c == "-" and pk(1) == "-" then
                        local l = lng(i, true)
                        if l then
                                rl(l.eq, 3 + l.eq + 1)
                                continue
                        end
                        while i <= n and pk() ~= "\n" do
                                adv()
                        end
                        continue
                end
                if c == "#" and L == 1 and C == 1 then
                        while i <= n and pk() ~= "\n" do
                                adv()
                        end
                        continue
                end
                local ls = lng(i, false)
                if ls then
                        local tokLine, tokCol, tokOff = L, C, i
                        local v = rl(ls.eq, 1 + ls.eq + 1)
                        T[#T + 1] = mk("string", v, tokLine, tokCol, tokOff)
                        continue
                end
                if c == '"' or c == "'" then
                        local tokLine, tokCol, tokOff = L, C, i
                        local v = rstr(c)
                        T[#T + 1] = mk("string", v, tokLine, tokCol, tokOff)
                        continue
                end
                if c == "`" then
                        local tokLine, tokCol, tokOff = L, C, i
                        local v = rstr("`")
                        T[#T + 1] = mk("string", v, tokLine, tokCol, tokOff)
                        continue
                end
                if isDigit(c) or (c == "." and isDigit(pk(1))) then
                        local tokLine, tokCol, tokOff = L, C, i
                        local v = rnum()
                        T[#T + 1] = mk("number", v, tokLine, tokCol, tokOff)
                        continue
                end
                if isNameByte(c) then
                        local tokLine, tokCol, tokOff = L, C, i
                        local o = {}
                        while i <= n and isNameCont(pk()) do
                                o[#o + 1] = pk()
                                adv()
                        end
                        local v = table.concat(o)
                        T[#T + 1] = mk(KEYWORDS[v] and "keyword" or "name", v, tokLine, tokCol, tokOff)
                        continue
                end
                local m = ""
                for _, opv in ipairs(OPS) do
                        if src:sub(i, i + #opv - 1) == opv then
                                m = opv
                                break
                        end
                end
                if m ~= "" then
                        local tokLine, tokCol, tokOff = L, C, i
                        adv(#m)
                        T[#T + 1] = mk("op", m, tokLine, tokCol, tokOff)
                        continue
                end
                error(M.ParseError("unexpected " .. string.format("%q", c), L, C))
        end

        T[#T + 1] = mk("eof", "", L, C, i)
        return T
end

return M
