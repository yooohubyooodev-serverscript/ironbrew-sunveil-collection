--!strict
-- Recursive-descent parser producing the AST consumed by the compiler.
-- Port of the v2.4 parser with the same node shapes, including Luau syntax
-- support: type annotations (skipped), if-expressions, compound assignment,
-- continue, string/table call args.

local tokenizer = require("./tokenizer")

local M = {}

local ParseError = M.ParseError or tokenizer.ParseError

local COMPOUND = {
        ["+"] = "+", ["-"] = "-", ["*"] = "*", ["/"] = "/", ["%"] = "%",
        ["^"] = "^", [".."] = "..", ["//"] = "//",
        ["+="] = "+", ["-="] = "-", ["*="] = "*", ["/="] = "/", ["%="] = "%",
        ["^="] = "^", ["..="] = "..", ["//="] = "//",
}
-- only the assignment forms are "compound":
local COMPOUND_OPS = { ["+="] = true, ["-="] = true, ["*="] = true, ["/="] = true, ["%="] = true, ["^="] = true, ["..="] = true, ["//="] = true }

local UNARY_PREC = { ["not"] = 8, ["#"] = 8, ["-"] = 8 }

local PRIO = {
        ["or"] = { p = 1 },
        ["and"] = { p = 2 },
        ["<"] = { p = 3 }, [">"] = { p = 3 }, ["<="] = { p = 3 }, [">="] = { p = 3 },
        ["~="] = { p = 3 }, ["!="] = { p = 3 }, ["=="] = { p = 3 },
        [".."] = { p = 4, right = true },
        ["+"] = { p = 5 }, ["-"] = { p = 5 },
        ["*"] = { p = 6 }, ["/"] = { p = 6 }, ["//"] = { p = 6 }, ["%"] = { p = 6 },
        ["^"] = { p = 9, right = true },
}

local function ikw(t, w)
        return t.kind == "keyword" and t.value == w
end

-- Converts a numeric literal (post-underscore-strip) into a number.
local function parseNumberValue(raw: string): number?
        local s = raw:gsub("_", "")
        local v = tonumber(s)
        if v == nil then
                local low = s:lower()
                if low:sub(1, 2) == "0b" then
                        v = tonumber(low:sub(3), 2)
                end
        end
        return v
end
M.parseNumberValue = parseNumberValue

local PS = {}
PS.__index = PS

function M.new(src: string)
        local self = setmetatable({}, PS)
        self.src = src
        self.T = tokenizer.tokenize(src)
        self.i = 1
        return self
end

function PS:t()
        return self.T[self.i] or self.T[#self.T]
end

function PS:pk()
        local x = self:t()
        if x.kind == "keyword" or x.kind == "op" then
                return x.value
        end
        return x.kind
end

function PS:at(k, v)
        local x = self:t()
        if v ~= nil then
                return x.kind == k and x.value == v
        end
        if x.kind == "keyword" or x.kind == "op" then
                return x.value == k
        end
        return x.kind == k
end

function PS:eat(k, v)
        if self:at(k, v) then
                local x = self:t()
                self.i += 1
                return x
        end
        return nil
end

function PS:ex(k, v)
        local x = self:eat(k, v)
        if x then
                return x
        end
        local c = self:t()
        error(M.err("expected " .. (v == nil and k or v) .. ", got " .. (c.value ~= "" and c.value or c.kind), c.line, c.column))
end

function M.err(msg, line, col)
        return tokenizer.ParseError(msg, line, col)
end

function PS:err(m)
        local x = self:t()
        error(M.err(m, x.line, x.column))
end

function PS:chunk()
        local b = self:blk()
        if not self:at("eof") then
                self:err("expected eof")
        end
        return { type = "Chunk", body = b }
end

local BLK_STOP = { end_ = true, else_ = true, elseif_ = true, until_ = true }

function PS:blk(terms)
        terms = terms or {}
        local b = {}
        while not self:at("eof") do
                local k = self:pk()
                for _, t in ipairs(terms) do
                        if k == t then
                                return b
                        end
                end
                if k == "end" or k == "else" or k == "elseif" or k == "until" then
                        return b
                end
                if self:eat("op", ";") then
                        continue
                end
                if k == "return" then
                        b[#b + 1] = self:ret()
                        self:eat("op", ";")
                        return b
                end
                local s = self:st()
                if s then
                        b[#b + 1] = s
                end
                self:eat("op", ";")
        end
        return b
end

function PS:st()
        if ikw(self:t(), "do") then
                self.i += 1
                local b = self:blk()
                self:ex("keyword", "end")
                return { type = "Do", body = b }
        end
        if ikw(self:t(), "while") then
                self.i += 1
                local c = self:e()
                self:ex("keyword", "do")
                local b = self:blk()
                self:ex("keyword", "end")
                return { type = "While", cond = c, body = b }
        end
        if ikw(self:t(), "repeat") then
                self.i += 1
                local b = self:blk({ "until" })
                self:ex("keyword", "until")
                local c = self:e()
                return { type = "Repeat", body = b, cond = c }
        end
        if ikw(self:t(), "if") then
                return self:ifs()
        end
        if ikw(self:t(), "for") then
                return self:fors()
        end
        if ikw(self:t(), "function") then
                self.i += 1
                local fnStart = self.T[self.i - 1].offset or 0
                local fnLine = self.T[self.i - 1].line or 1
                local n = self:fn()
                local b = self:fb()
                local eTok = self.T[self.i - 1]
                return {
                        type = "FunctionStat", name = n, body = b,
                        fnStart = fnStart, fnEnd = (eTok.offset or 0) + #eTok.value, line = fnLine,
                }
        end
        if ikw(self:t(), "local") then
                return self:loc()
        end
        if ikw(self:t(), "break") then
                self.i += 1
                return { type = "Break" }
        end
        if ikw(self:t(), "continue") then
                self.i += 1
                return { type = "Continue" }
        end
        -- Luau type statement: `type X = ...` / `export type X = ...`
        if self:at("name", "type") and self:tta() then
                self:sta()
                return { type = "Do", body = {} }
        end
        if self:at("name", "export") and self:eta() then
                self:sta()
                return { type = "Do", body = {} }
        end
        local f = self:pfx()
        if self:at("op", ",") or self:at("op", "=") or COMPOUND_OPS[self:t().value] then
                local vs = { f }
                while self:eat("op", ",") do
                        vs[#vs + 1] = self:pfx()
                end
                local op = self:t()
                if COMPOUND_OPS[op.value] then
                        self.i += 1
                        if #vs ~= 1 then
                                self:err("compound assignment needs exactly 1 target")
                        end
                        local es = self:el()
                        return { type = "Assignment", vars = vs, exps = es, compound = COMPOUND[op.value] }
                end
                self:ex("op", "=")
                local es2 = self:el()
                return { type = "Assignment", vars = vs, exps = es2 }
        end
        if f.type == "Call" then
                return { type = "CallStat", call = f }
        end
        self:err("expected statement")
        return nil
end

-- lookahead: is this `type Name =` or `type Name<...> =`
function PS:tta()
        local n = self.T[self.i + 1]
        if not n or n.kind ~= "name" then
                return false
        end
        local a = self.T[self.i + 2]
        return a ~= nil and a.kind == "op" and (a.value == "=" or a.value == "<")
end

-- lookahead: is this `export type ...`
function PS:eta()
        local n = self.T[self.i + 1]
        return n ~= nil and ((n.kind == "name" and n.value == "type") or (n.kind == "keyword" and n.value == "type"))
end

-- skip a Luau type statement
function PS:sta()
        if self:at("name", "export") then
                self.i += 1
        end
        if self:at("name", "type") or ikw(self:t(), "type") then
                self.i += 1
        end
        if self:at("name") then
                self.i += 1
        end
        if self:at("op", "<") then
                self:sb("<", ">")
        end
        if self:eat("op", "=") then
                self:ty()
        end
end

-- balanced bracket skipper
function PS:sb(o, c)
        local d = 0
        repeat
                local x = self:t()
                if x.kind == "eof" then
                        self:err("unfinished")
                end
                if x.kind == "op" and x.value == o then
                        d += 1
                elseif x.kind == "op" and x.value == c then
                        d -= 1
                end
                self.i += 1
        until d <= 0
end

-- skip a type expression up to the next statement boundary
function PS:sy()
        local d = 0
        while not self:at("eof") do
                local x = self:t()
                local v = x.value
                if d == 0 then
                        if x.kind == "op" and (v == "," or v == ")" or v == ";" or v == "=") then
                                break
                        end
                        if x.kind == "keyword" and (v == "end" or v == "then" or v == "do" or v == "else" or v == "elseif" or v == "until" or v == "in") then
                                break
                        end
                end
                if x.kind == "op" and (v == "(" or v == "{" or v == "[" or v == "<") then
                        d += 1
                        self.i += 1
                        continue
                end
                if x.kind == "op" and (v == ")" or v == "}" or v == "]" or v == ">") then
                        if d == 0 then
                                break
                        end
                        d -= 1
                        self.i += 1
                        continue
                end
                self.i += 1
        end
end

function PS:ifs()
        self:ex("keyword", "if")
        local cl = {}
        local t = self:e()
        self:ex("keyword", "then")
        cl[#cl + 1] = { test = t, body = self:blk() }
        while ikw(self:t(), "elseif") do
                self.i += 1
                local tt = self:e()
                self:ex("keyword", "then")
                cl[#cl + 1] = { test = tt, body = self:blk() }
        end
        local o
        if ikw(self:t(), "else") then
                self.i += 1
                o = self:blk()
        end
        self:ex("keyword", "end")
        return { type = "If", clauses = cl, otherwise = o }
end

function PS:fors()
        self:ex("keyword", "for")
        local f = self:ex("name").value
        self:msa()
        if self:eat("op", "=") then
                local s = self:e()
                self:ex("op", ",")
                local l = self:e()
                local stp
                if self:eat("op", ",") then
                        stp = self:e()
                end
                self:ex("keyword", "do")
                local b = self:blk()
                self:ex("keyword", "end")
                return { type = "ForNum", name = f, start = s, last = l, step = stp, body = b }
        end
        local ns = { f }
        while self:eat("op", ",") do
                ns[#ns + 1] = self:ex("name").value
                self:msa()
        end
        self:ex("keyword", "in")
        local es = self:el()
        self:ex("keyword", "do")
        local b = self:blk()
        self:ex("keyword", "end")
        return { type = "ForIn", names = ns, exps = es, body = b }
end

function PS:loc()
        self:ex("keyword", "local")
        if ikw(self:t(), "function") then
                self.i += 1
                local fnStart = self.T[self.i - 1].offset or 0
                local fnLine = self.T[self.i - 1].line or 1
                local n = self:ex("name").value
                self:mg()
                local b = self:fb()
                local eTok = self.T[self.i - 1]
                return {
                        type = "LocalFunction", name = n, body = b,
                        fnStart = fnStart, fnEnd = (eTok.offset or 0) + #eTok.value, line = fnLine,
                }
        end
        local ns = { self:ex("name").value }
        self:mg()
        self:msa()
        while self:eat("op", ",") do
                ns[#ns + 1] = self:ex("name").value
                self:mg()
                self:msa()
        end
        local es
        if self:eat("op", "=") then
                es = self:el()
        end
        return { type = "Local", names = ns, exps = es }
end

-- generic type parameter skip: `<T, U>`
function PS:mg()
        if self:at("op", "<") then
                self:sb("<", ">")
        end
end

-- type annotation skip: `: Type` or `:: Type`
-- skip a Luau type expression (recursive, structure-aware)
function PS:ty()
        self:tatom()
        while self:at("op", "|") or self:at("op", "&") do
                self.i += 1
                self:tatom()
        end
end

function PS:tatom()
        if self:eat("op", "(") then
                if not self:at("op", ")") then
                        repeat
                                if self:eat("op", "...") then
                                        -- vararg type: ... : T
                                        if self:eat("op", ":") then
                                                self:ty()
                                        end
                                else
                                        self:ty()
                                end
                        until not self:eat("op", ",")
                end
                if self:eat("op", "->") then
                        self:ty()
                end
                self:ex("op", ")")
        elseif self:at("op", "{") then
                self:sb("{", "}")
        elseif self:eat("op", "[") then
                -- array type [T] or table index handled inside {}
                self:ty()
                self:ex("op", "]")
                if self:eat("op", "->") then
                        self:ty()
                end
        elseif self:at("string") then
                self.i += 1
        elseif ikw(self:t(), "nil") or ikw(self:t(), "true") or ikw(self:t(), "false") then
                self.i += 1
        elseif self:eat("op", "...") then
                if self:eat("op", ":") then
                        self:ty()
                end
        elseif self:at("name") then
                -- dotted type name, possibly with generics
                if self:t().value == "typeof" then
                        self.i += 1
                        if self:at("op", "(") then
                                self:sb("(", ")")
                        end
                        return
                end
                self.i += 1
                while self:eat("op", ".") do
                        self:ex("name")
                end
                if self:at("op", "<") then
                        self:sb("<", ">")
                end
        end
end

function PS:msa()
        if self:eat("op", ":") or self:eat("op", "::") then
                self:ty()
        end
end

function PS:ret()
        self:ex("keyword", "return")
        local k = self:pk()
        if k == "eof" or k == ";" or k == "end" or k == "else" or k == "elseif" or k == "until" then
                return { type = "Return" }
        end
        return { type = "Return", exps = self:el() }
end

-- function name: a.b.c[:m]
function PS:fn()
        local ps = { self:ex("name").value }
        while self:eat("op", ".") do
                ps[#ps + 1] = self:ex("name").value
        end
        local m
        if self:eat("op", ":") then
                m = self:ex("name").value
        end
        return { parts = ps, method = m }
end

-- function body: (params) body end
function PS:fb()
        self:mg()
        self:ex("op", "(")
        local ps = {}
        local va = false
        if not self:at("op", ")") then
                while true do
                        if self:eat("op", "...") then
                                va = true
                                self:msa()
                                break
                        end
                        ps[#ps + 1] = self:ex("name").value
                        self:msa()
                        if not self:eat("op", ",") then
                                break
                        end
                end
        end
        self:ex("op", ")")
        self:msa()
        local b = self:blk()
        self:ex("keyword", "end")
        return { params = ps, vararg = va, body = b }
end

function PS:el()
        local l = { self:e() }
        while self:eat("op", ",") do
                l[#l + 1] = self:e()
        end
        return l
end

function PS:e(min)
        min = min or 0
        local l = self:pe()
        while true do
                if self:eat("op", "::") then
                        -- type assertion: skip and continue binding same left operand
                        self:ty()
                        continue
                end
                local x = self:t()
                local op = (x.kind == "keyword" or x.kind == "op") and x.value or ""
                local info = PRIO[op]
                if not info or info.p < min then
                        break
                end
                self.i += 1
                local nm = info.right and info.p or info.p + 1
                local r = self:e(nm)
                local norm = op == "!=" and "~=" or op
                l = { type = "Binary", op = norm, left = l, right = r }
        end
        return l
end

function PS:pe()
        local x = self:t()
        if x.kind == "keyword" and x.value == "not" then
                self.i += 1
                return { type = "Unary", op = "not", arg = self:e(UNARY_PREC["not"]) }
        end
        if x.kind == "op" and (x.value == "-" or x.value == "#") then
                self.i += 1
                return { type = "Unary", op = x.value, arg = self:e(UNARY_PREC[x.value]) }
        end
        return self:pr()
end

function PS:pr()
        local x = self:t()
        if ikw(x, "nil") then
                self.i += 1
                return { type = "Nil" }
        end
        if ikw(x, "true") or ikw(x, "false") then
                self.i += 1
                return { type = "Boolean", value = x.value == "true" }
        end
        if x.kind == "number" then
                self.i += 1
                local v = parseNumberValue(x.value)
                if v == nil then
                        error(M.err("malformed number " .. tostring(x.value), x.line, x.column))
                end
                return { type = "Number", value = v, raw = x.value }
        end
        if x.kind == "string" then
                self.i += 1
                return { type = "String", value = x.value }
        end
        if x.kind == "op" and x.value == "..." then
                self.i += 1
                return { type = "Vararg" }
        end
        if ikw(x, "function") then
                self.i += 1
                return { type = "Function", body = self:fb() }
        end
        if ikw(x, "if") then
                return self:ie()
        end
        if x.kind == "op" and x.value == "{" then
                return self:tb()
        end
        return self:pfx()
end

function PS:ie()
        self:ex("keyword", "if")
        local cl = {}
        local t = self:e()
        self:ex("keyword", "then")
        cl[#cl + 1] = { test = t, value = self:e() }
        while ikw(self:t(), "elseif") do
                self.i += 1
                local tt = self:e()
                self:ex("keyword", "then")
                cl[#cl + 1] = { test = tt, value = self:e() }
        end
        self:ex("keyword", "else")
        return { type = "IfExp", clauses = cl, otherwise = self:e() }
end

function PS:pfx()
        local n
        if self:at("op", "(") then
                self.i += 1
                local inner = self:e()
                self:ex("op", ")")
                n = { type = "Paren", exp = inner }
        elseif self:at("name") then
                n = { type = "Name", name = self:ex("name").value }
        else
                self:err("expected expression")
        end
        while true do
                if self:eat("op", "[") then
                        local k = self:e()
                        self:ex("op", "]")
                        n = { type = "Index", object = n, key = k }
                        continue
                end
                if self:eat("op", ".") then
                        n = { type = "Member", object = n, name = self:ex("name").value }
                        continue
                end
                if self:eat("op", ":") then
                        local m = self:ex("name").value
                        local a = self:ag()
                        if not a then
                                self:err("expected args after method")
                        end
                        n = { type = "Call", callee = n, args = a, method = m }
                        continue
                end
                local a2 = self:ag()
                if a2 then
                        n = { type = "Call", callee = n, args = a2 }
                        continue
                end
                break
        end
        return n
end

function PS:ag()
        if self:eat("op", "(") then
                if self:eat("op", ")") then
                        return {}
                end
                local l = self:el()
                self:ex("op", ")")
                return l
        end
        if self:at("op", "{") then
                return { self:tb() }
        end
        if self:at("string") then
                local s = self:ex("string")
                return { { type = "String", value = s.value } }
        end
        return nil
end

function PS:tb()
        self:ex("op", "{")
        local f = {}
        while not self:at("op", "}") and not self:at("eof") do
                if self:eat("op", "[") then
                        local k = self:e()
                        self:ex("op", "]")
                        self:ex("op", "=")
                        f[#f + 1] = { kind = "index", key = k, value = self:e() }
                elseif self:at("name") and self.T[self.i + 1] and self.T[self.i + 1].value == "=" then
                        local n = self:ex("name").value
                        self:ex("op", "=")
                        f[#f + 1] = { kind = "rec", name = n, value = self:e() }
                else
                        f[#f + 1] = { kind = "list", value = self:e() }
                end
                if self:eat("op", ",") or self:eat("op", ";") then
                        continue
                end
                break
        end
        self:ex("op", "}")
        return { type = "Table", fields = f }
end

function M.parse(src: string)
        return M.new(src):chunk()
end

return M
