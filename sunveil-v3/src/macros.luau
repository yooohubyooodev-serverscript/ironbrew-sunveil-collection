--!strict
-- Source macro scanner. Recognizes line directives placed on the line
-- BEFORE a function definition:
--   -- @omit     : the following function is replaced by "omit" semantics
--                 (the compiler emits EVALFN which errors at runtime)
--   -- @no-cff   : the following function is compiled without control-flow
--                 flattening (for hot code paths)
--   -- @opaque   : mark function for extra opaque-predicate noise
--   -- @heavy    : request heavier junk/decoy treatment for this function
--   -- @protect  : cancels any pending directive
--   -- @ai-trap  : mark function so a refusal comment is emitted nearby
--   -- @seal     : request extra string sealing noise around this function

local M = {}

function M.scanMacros(src: string): { [number]: string }
        local macros = {}
        local pending = nil
        local lineNo = 0
        for line in src:gmatch("([^\n]*)\n?") do
                lineNo += 1
                if line:match("^%s*%-%-%s*@omit%s") then
                        pending = "omit"
                elseif line:match("^%s*%-%-%s*@opaque%s") then
                        pending = "opaque"
                elseif line:match("^%s*%-%-%s*@heavy%s") then
                        pending = "heavy"
                        continue
                end
                if line:match("^%s*%-%-%s*@no%-cff%s") then
                        pending = "nocff"
                        continue
                end
                if line:match("^%s*%-%-%s*@protect%s") then
                        pending = nil
                        continue
                end
                if pending and line:match("%S") and not line:match("^%s*%-%-") then
                        macros[lineNo] = pending
                        pending = nil
                end
        end
        return macros
end

return M
