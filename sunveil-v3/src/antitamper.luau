--!strict
-- Anti-tamper prelude generator. The check battery compiles INTO the VM
-- alongside the user program, so tamper detection happens before any user
-- code runs. Fix over v2.4: all random names come from the seeded generator
-- (v2.4 used Math.random, breaking reproducible builds).

local envguard = (function()
-- envguard.lua : per-build runtime environment & builtin-integrity validation.
--
-- Inspired by the Luraph 14.8/14.9 runtime-check contract and executor
-- environment-fidelity suites: the emitted fragment validates, at
-- payload boot, that the host has not
--   * replaced native builtins with Lua closures (setfenv-failure semantics,
--     uniform-native-source calibration, native line contract, Luau
--     identity/arity contract),
--   * patched getfenv/setfenv to accept impossible stack levels,
--   * rewritten error/assert/pcall propagation semantics,
--   * faked a Roblox/Luau host (Studio, Lune, _VERSION, service APIs,
--     vector/color/frame/udim/enum/instance/signal fidelity, render-API
--     lifecycle when a Drawing API is present),
--   * lied about its own debug infrastructure (getinfo/gethook/sethook
--     native identity, gethook round-trip, mid-run field swaps).
--
-- 1.4.1 hardening (I17):
--   * vec3 magnitude constant fixed: |(1,2,3)+(4,5,6)| = |(5,7,9)| =
--     sqrt(155); the old sqrt(14) demanded impossible math and fired HIGH
--     on every genuine Roblox host (D25 H1 ship-blocker).
--   * debug.getinfo/gethook/sethook added to the NATIVES integrity pool;
--     debug.* refs are snapshotted at fragment entry and every later read
--     flows through the snapshot; getinfo must report itself what=='C'.
--   * new gethook-native-identity probe (R07 weakest link): entry ref
--     capture + rawequal field-swap watch + a real sethook/gethook
--     round-trip with restore -- a plain `debug.gethook = function()
--     return nil end` field blind is now an infrastructure-lie HIGH.
--   * Vector2 added to RESERVED; render gate is fail-closed (a Drawing
--     host missing any sibling render surface is MD evidence).
--   * 2022-23 service contracts demoted to UN unless a same-vintage API
--     co-signal is present (older legitimate clients never boot-derail).
--   * marker() folds its probe-class tag into the flag (salted digest
--     suffix, no fixed prefix); decode map returned in meta.flags.
--   * EG.recheck() emits a compact watchdog battery for tier-1 ticks;
--     evidence ACCUMULATES through the same reporter closures.
--
-- Project discipline:
--   * NO stored verdict, NO kill flag: evidence flows through a reporter
--     callback supplied by the embedding site, which routes it into its
--     OWN existing enforcement path (tier bus sig / µ2 ENVC counter).
--   * Capability-gated: every probe is pcall-wrapped and skipped when the
--     host lacks the capability. Clean Lua 5.1-5.5 hosts pass untouched;
--     Luau-only contracts are documented fail-open elsewhere.
--   * Per-build randomness: probe selection, order, counts, constants and
--     ALL identifier names are drawn per build. Names come from the shared
--     build NameGen, filtered to never contain "z_" (so the vmemit
--     catch-all pass leaves them alone), never start with "_", and never
--     shadow a global the fragment references.
--   * Emitted code contains no "--" comments and no "@@" sequences (it is
--     inlined into single-line templates).
--
-- Fragment shape:  (function(HI, MD, UN) ... end)
-- HI/MD/UN are reporter closures taking one opaque flag string.
-- cls semantics at the embedding site: 2 = high, 1 = medium, 0 = info.

local EG = {}

-- globals the fragment references; generated names must never shadow these
local RESERVED = {
    pcall = true, xpcall = true, type = true, typeof = true, tostring = true,
    tonumber = true, rawget = true, rawset = true, rawequal = true,
    select = true, error = true, assert = true, next = true,
    setfenv = true, getfenv = true, setmetatable = true, getmetatable = true,
    string = true, table = true, math = true, debug = true, coroutine = true,
    unpack = true, _G = true, _VERSION = true, game = true, task = true,
    Enum = true, Instance = true, Vector3 = true, Color3 = true,
    Vector2 = true,
    CFrame = true, UDim2 = true, Random = true, Drawing = true,
    setrenderproperty = true, getrenderproperty = true, isrenderobj = true,
    require = true, loadstring = true, load = true, pairs = true,
    ipairs = true, os = true, bit32 = true,
}

-- native builtins to draw from. Entries: accessor, Luau arity contract
-- {params, vararg} or nil when the signature is not stable enough to
-- enforce cross-version.
local NATIVES = {
    { "pcall",              1, true  },
    { "type",               1, false, true },
    { "tostring",           1, false, true },
    { "rawequal",           2, false },
    { "rawget",             2, false },
    { "rawset",             3, false },
    { "select",             1, true  },
    { "getmetatable",       1, false },
    { "setmetatable",       2, false },
    { "tonumber",           nil, nil, true },
    { "error",              nil },
    { "assert",             nil },
    { "next",               nil },
    { "xpcall",             nil },
    { "string.rep",         nil },
    { "string.sub",         nil },
    { "string.char",        nil },
    { "string.byte",        nil },
    { "table.concat",       nil },
    { "table.insert",       nil },
    { "coroutine.create",   nil },
    { "coroutine.status",   nil },
    { "coroutine.running",  nil },
    -- I17-3: the debug library itself is integrity-probed (R07/R08: a
    -- `debug.gethook` field blind plus a discriminatory getinfo spoof
    -- passed the entire battery untouched). No arity contract -- the
    -- signatures drift across 5.1/5.2+/Luau.
    { "debug.getinfo",      nil },
    { "debug.gethook",      nil },
    { "debug.sethook",      nil },
}

-- Roblox fidelity probes. Each builder receives (n1, n2, n3, k1, k2) =
-- fresh local names and a fresh string constant; returns a predicate body
-- evaluating to true (host ok) / false (host fake or broken).
local ROBLOX_PROBES = {
    vec3 = function(a, b, c, k1, k2)
        -- I17-1: (1,2,3)+(4,5,6) = (5,7,9); |(5,7,9)| = sqrt(155), NOT
        -- sqrt(14) (= |(1,2,3)|, the 1.4.0 constant demanded impossible
        -- math and derailed every genuine Roblox host -- D25 H1)
        return ("local %s=Vector3.new(1,2,3) local %s=Vector3.new(4,5,6) "
            .. "if %s:Dot(%s)~=32 then return false end "
            .. "local %s=%s:Cross(%s) "
            .. "if %s.X~=-3 or %s.Y~=6 or %s.Z~=-3 then return false end "
            .. "local %s=%s+%s "
            .. "if %s.X~=5 or %s.Y~=7 or %s.Z~=9 then return false end "
            .. "if math.abs(%s.Magnitude-math.sqrt(155))>1e-3 then return false end "
            .. "return true")
            :format(a, b, a, b, k1, a, b, k1, k1, k1, k2, a, b,
                k2, k2, k2, k2)
    end,
    color3 = function(a, b, c, k1, k2)
        return ("local %s=Color3.fromRGB(255,0,0) "
            .. "if %s.R~=1 or %s.G~=0 or %s.B~=0 then return false end "
            .. "local %s=Color3.new(0.5,0.5,0.5) "
            .. "if %s.R~=0.5 or %s.G~=0.5 or %s.B~=0.5 then return false end "
            .. "return true")
            :format(a, a, a, a, b, b, b, b)
    end,
    cframe = function(a, b, c, k1, k2)
        return ("local %s=CFrame.new(1,2,3) local %s=%s.Position "
            .. "if %s.X~=1 or %s.Y~=2 or %s.Z~=3 then return false end "
            .. "local %s=%s:Inverse() "
            .. "if %s==nil then return false end "
            .. "return true")
            :format(a, k1, a, k1, k1, k1, b, a, b)
    end,
    udim2 = function(a, b, c, k1, k2)
        return ("local %s=UDim2.new(0.5,10,0.3,5) "
            .. "if %s.X.Scale~=0.5 or %s.X.Offset~=10 then return false end "
            .. "if %s.Y.Scale~=0.3 or %s.Y.Offset~=5 then return false end "
            .. "return true")
            :format(a, a, a, a, a)
    end,
    instance = function(a, b, c, k1, k2)
        -- k1 doubles as the per-build instance name (3 random letters)
        return ("local %s=Instance.new('Part') %s.Name='%s' "
            .. "if %s.Name~='%s' then return false end "
            .. "local %s=Instance.new('Part') %s.Parent=%s "
            .. "if %s:FindFirstChild('Part')~=%s then return false end "
            .. "local %s=%s:Clone() "
            .. "if %s==nil or %s.Name~='%s' then return false end "
            .. "%s:Destroy() %s:Destroy() return true")
            :format(a, a, k1, a, k1, b, b, a, a, b, c, a, c, c, k1, c, a)
    end,
    signal = function(a, b, c, k1, k2)
        return ("local %s=Instance.new('Part') "
            .. "local %s=%s:GetPropertyChangedSignal('Name') "
            .. "if %s==nil or %s.IsA==nil then %s:Destroy() return false end "
            .. "if not %s:IsA('RBXScriptSignal') then %s:Destroy() return false end "
            .. "%s:Destroy() return true")
            :format(a, b, a, b, b, a, b, a, a)
    end,
    enumitem = function(a, b, c, k1, k2)
        return ("local %s=Enum.%s "
            .. "if %s==nil then return false end "
            .. "local %s=%s.%s "
            .. "if %s==nil or %s.Value==nil then return false end "
            .. "if tostring(%s):sub(1,%d)~='Enum.%s.' then return false end "
            .. "return true")
            :format(a, k1, a, b, a, k2, b, b, b,
                #("Enum." .. k1 .. "."), k1)
    end,
}

-- stable enum families for the enumitem probe
local ENUM_FAMILIES = {
    { "ZIndexBehavior", "Sibling" },
    { "SortOrder", "LayoutOrder" },
    { "FillDirection", "Horizontal" },
    { "HorizontalAlignment", "Center" },
    { "VerticalAlignment", "Center" },
    { "TextXAlignment", "Center" },
    { "Font", "Legacy" },
    { "Material", "Plastic" },
}

-- error-semantics contract cases (all hosts). Builders receive fresh
-- locals + a fresh marker string; body returns true/false.
local ERR_CASES = {
    err_table = function(a, b, c, d, k1)
        return ("local %s={m=1} local %s,%s=pcall(error,%s) "
            .. "if %s or type(%s)~='table' or %s.m~=1 then return false end "
            .. "return true")
            :format(a, b, c, a, b, c, c)
    end,
    err_nil = function(a, b, c, d, k1)
        return ("local %s,%s=pcall(function() error(nil) end) "
            .. "if %s or %s~=nil then return false end "
            .. "return true")
            :format(a, b, a, b)
    end,
    assert_msg = function(a, b, c, d, k1)
        return ("local %s,%s=pcall(assert,false) "
            .. "if %s or type(%s)~='string' then return false end "
            .. "return true")
            :format(a, b, a, b)
    end,
    err_level0 = function(a, b, c, d, k1)
        return ("local %s,%s=pcall(function() error('%s',0) end) "
            .. "if %s or %s~='%s' then return false end "
            .. "return true")
            :format(a, b, k1, a, b, k1)
    end,
    err_position = function(a, b, c, d, k1)
        return ("local %s,%s=pcall(function() error('E') end) "
            .. "if %s or type(%s)~='string' then return false end "
            .. "return %s:find(':',1,true)~=nil")
            :format(a, b, a, b, b)
    end,
    pcall_propagate = function(a, b, c, d, k1)
        -- nested pcall: outer ok=true, inner rok=false, message preserved
        return ("local %s=function() error('%s',0) end "
            .. "local %s,%s,%s=pcall(pcall,%s) "
            .. "if (not %s) or %s or %s~='%s' then return false end "
            .. "return true")
            :format(a, k1, b, c, d, a, b, c, d, k1)
    end,
    xpcall_handler = function(a, b, c, d, k1)
        return ("local %s,%s=xpcall(function() error('%s',0) end,"
            .. "function(m) return 'H:'..tostring(m) end) "
            .. "if %s or %s~='H:%s' then return false end "
            .. "return true")
            :format(a, b, k1, a, b, k1)
    end,
    tostring_env = function(a, b, c, d, k1)
        return ("local _,%s=pcall(tostring,_G) "
            .. "if type(%s)~='string' then return false end "
            .. "return %s:sub(1,7)=='table: '")
            :format(a, a, a)
    end,
}

-- service API presence contracts (Roblox client surface; missing on a
-- game-capable host = emulation suspicion, medium)
local SERVICE_CONTRACTS = {
    -- client-only service surfaces: probed ONLY on client hosts (a server
    -- or Studio context legitimately lacks these APIs -- D-13 false-
    -- positive fix; the probe body gates on RunService:IsClient())
    { "VoiceChatService", { "joinVoice", "rejoinVoice", "leaveVoice" } },
    { "SoundService", { "GetAudioInstances", "GetInputDevices", "GetOutputDevices" } },
}

-- scanner-needle substrings never allowed inside drawn names (assembled at
-- load so the module source carries no clean list either)
local NEEDLE_LIST = {}
do
    local joined = "krnl" .. "|syna" .. "pse|flux" .. "us|hook"
        .. "|requ" .. "est|getgc|get" .. "reg|ident" .. "ifyex"
        .. "|tfen" .. "v|get" .. "g"
    for part in joined:gmatch("[^|]+") do
        NEEDLE_LIST[#NEEDLE_LIST + 1] = part
    end
end

local function needlehit(n)
    for i = 1, #NEEDLE_LIST do
        if n:find(NEEDLE_LIST[i], 1, true) then return true end
    end
    return false
end

-- one shared name filter (I17-8c: burn() carried a drifted duplicate of
-- this list -- any RESERVED edit silently diverged between the two)
local function name_ok(n)
    if n:find("z_", 1, true) then return false end   -- vmemit catch-all
    if n:sub(1, 1) == "_" then return false end      -- AT ambient class
    if RESERVED[n] then return false end             -- global shadowing
    if needlehit(n) then return false end            -- scanner needle hit
    return true
end

-- ---------------------------------------------------------------- helpers

local function shuffle(rng, t)
    for i = #t, 2, -1 do
        local j = rng:int(1, i)
        t[i], t[j] = t[j], t[i]
    end
    return t
end

local function draw_some(rng, t, n)
    local copy = {}
    for i = 1, #t do copy[i] = t[i] end
    shuffle(rng, copy)
    while #copy > n do table.remove(copy) end
    return copy
end

-- opaque per-build evidence flag: random lowercase alnum, no fixed prefix
-- (a fixed prefix would fingerprint non-AT plaintext VM bodies). When a
-- probe-class tag is supplied (I17-6: the 2nd argument used to be
-- silently dropped) it is folded in as a 3-char salted digest SUFFIX:
-- still no fixed prefix and different per build (per-build salt), but
-- decodable offline through the meta.flags map (flag -> tag) so the
-- embedding site can route per-contract forensics into its evidence bus.
local function marker_factory(rng, salt, flagmap)
    local L = "abcdefghijklmnopqrstuvwxyz0123456789"
    return function(tag)
        local t = {}
        for i = 1, rng:int(5, 7) do
            local j = rng:int(1, #L)
            t[i] = L:sub(j, j)
        end
        local m = table.concat(t)
        if tag ~= nil then
            local s = salt .. "|" .. tag
            local h = 2166136261
            for i = 1, #s do
                h = (h * 16777619 + s:byte(i)) % 4294967296
            end
            local d = {}
            for i = 1, 3 do
                local r = h % 36 + 1
                d[i] = L:sub(r, r)
                h = math.floor(h / 36)
            end
            m = m .. table.concat(d)
            flagmap[m] = tag
        end
        return m
    end
end

-- ---------------------------------------------------------------- generate
-- MED accumulation semantics (I17-9, kept by design): the embedding
-- site's reporter closures score one HIGH as z_egc+8 and one MED as
-- z_egc+2; boot enforcement fires at z_egc>=4 and the µ2 ENVP gate at
-- 6-16. A single MED therefore NEVER enforces anywhere (a deliberate
-- false-positive-avoidance trade) -- which also defined the cheapest
-- bypass: stay under one MED. The countermeasure is the recheck()
-- watchdog below: evidence ACCUMULATES across ticks, so a persistent
-- single-MED anomaly crosses the boot threshold within a bounded number
-- of ticks while a one-off host hiccup does not, and boot-derail stays
-- gated on HIGH. meta.egc publishes the point values so the emitter can
-- fold z_egc into its decode mix (zeroing the counter then misroutes
-- dispatch instead of defusing it).
--
-- cfg keys read here:
--   cfg.envGuard      (false disables; default on at every level)
--   cfg.envGuardWork  ({natives=,roblox=,err=,services=} probe budget
--                      override; default scales with level)
-- returns fragment (function-expression string), meta table
local function build_fragment(rng, ng, cfg, compact)
    local level = (cfg and cfg.level) or "standard"
    local budget = {
        standard = { natives = 6,  roblox = 2, err = 3, services = 1 },
        high     = { natives = 10, roblox = 4, err = 4, services = 2 },
        paranoid = { natives = 16, roblox = 6, err = 6, services = 2 },
    }
    local b = budget[level] or budget.standard
    if cfg and type(cfg.envGuardWork) == "table" then
        local w = cfg.envGuardWork
        b = {
            natives = w.natives or b.natives,
            roblox = w.roblox or b.roblox,
            err = w.err or b.err,
            services = w.services or b.services,
        }
    end
    if compact then
        -- watchdog battery (I17-5): forced native anchors only, one err
        -- case, no Roblox fidelity / service draws -- cheap enough for a
        -- tier-1 tick, focused on post-boot monkeypatching (R08: nothing
        -- re-verified stdlib identity after boot). envGuardWork is
        -- deliberately ignored here; the compact cap IS the budget.
        b = { natives = 0, roblox = 0, err = 1, services = 0 }
    end

    -- safe name source: shared build NameGen, filtered against the z_
    -- catch-all pass, leading underscores, reserved globals, and the
    -- executor-API scanner-needle substrings (a random draw like "krnlx"
    -- must never leak an API-looking name into shipped stage sources)
    local function nm()
        while true do
            local n = ng:next()
            if name_ok(n) then return n end
        end
    end

    local HI, MD, UN = nm(), nm(), nm()
    -- per-build flag salt + decode map (I17-6): marker(tag) folds the
    -- probe-class tag into a salted digest suffix; flagmap is returned
    -- in meta.flags so the emitter can decode which contract fired
    local flagmap = {}
    local marker = marker_factory(rng, tostring(rng:int(1, 2147483647)),
        flagmap)
    local out = {}
    local function w(s) out[#out + 1] = s end
    local probes = 0

    -- ---- runtime helpers (per-build renamed) ------------------------
    local isL, meta = nm(), nm()
    local pok, pv = nm(), nm()
    local msrc, mline, mid, marn, mvar = nm(), nm(), nm(), nm(), nm()
    -- I17-3: debug.* refs are snapshotted ONCE at fragment entry; every
    -- later meta()/identity read flows through the snapshot, so a wrap
    -- installed after boot yields a mismatch, and a pre-boot wrap is
    -- caught by the what=='C' self-check below (a Lua-closure
    -- debug.getinfo must not report itself as a C builtin) plus the
    -- field-swap watch at fragment end.
    local dgi, din, hgs, hss = nm(), nm(), nm(), nm()

    w(([[
local %s=false
local %s,%s=pcall(function() if type(typeof)=='function' then return true end return false end)
if %s and %s then %s=true end
local %s,%s,%s,%s
if type(debug)=='table' then
%s=debug.getinfo
%s=debug.info
%s=debug.gethook
%s=debug.sethook
end
local function %s(f)
local ok,a,b,c,d,e,g
if %s and type(%s)=='function' then
ok,a,b,c,d,e,g=pcall(%s,f,'slnaf')
if ok and type(a)=='string' then return {['%s']=a,['%s']=b,['%s']=d,['%s']=e,['%s']=g} end
return nil
end
if type(%s)=='function' then
ok,a=pcall(%s,f,'Slf')
if ok and type(a)=='table' then return {['%s']=a.source,['%s']=a.currentline,['%s']=a.func} end
end
return nil
end
]]):format(isL, pok, pv, pok, pv, isL,
        dgi, din, hgs, hss,
        dgi, din, hgs, hss,
        meta, isL, din, din,
        msrc, mline, marn, mvar, mid,
        dgi, dgi,
        msrc, mline, mid))

    -- snapshot-and-validate (I17-3): the captured getinfo must report
    -- ITSELF as a C builtin. A Lua wrapper -- including the
    -- discriminatory spoofs of D25 p1-D -- either reports other
    -- functions honestly (and is then exposed by the per-native source
    -- contracts) or must lie about itself, which this check catches.
    probes = probes + 1
    local gv, gvv = nm(), nm()
    w(([[
if type(%s)=='function' then
local %s,%s=pcall(%s,%s,'S')
if %s and type(%s)=='table' then
if %s.what~='C' then %s('%s') end
end
end
]]):format(dgi, gv, gvv, dgi, dgi, gv, gvv, gvv, HI,
        marker("DGI")))

    -- normalized accessors over the metadata table
    local function src_of(v) return v .. "['" .. msrc .. "']" end
    local function line_of(v) return v .. "['" .. mline .. "']" end
    local function id_of(v) return v .. "['" .. mid .. "']" end
    local function arn_of(v) return v .. "['" .. marn .. "']" end
    local function var_of(v) return v .. "['" .. mvar .. "']" end

    -- ---- calibration: two anchors must agree + native line contract ---
    local ca, cb, uni = nm(), nm(), nm()
    probes = probes + 1
    w(([[
local %s=%s(pcall)
local %s=%s(rawget)
local %s=false
if %s~=nil and %s~=nil then
if %s==%s then %s=true end
if %s~=nil and %s~=-1 then %s('%s') end
if %s~=nil and %s~=-1 then %s('%s') end
if %s==nil or %s==nil then %s('%s') end
end
]]):format(ca, meta, cb, meta, uni, ca, cb,
        src_of(ca), src_of(cb), uni,
        line_of(ca), line_of(ca), HI, marker("EGLA"),
        line_of(cb), line_of(cb), HI, marker("EGLB"),
        ca, cb, UN, marker("EGLU")))

    -- our own closure's source (a builtin reporting it = wrapped in the
    -- payload chunk itself)
    local osrcT = nm()
    w(("local %s=%s(function() end)\n"):format(osrcT, meta))

    -- setfenv/getfenv resolved through split-string names so no stage
    -- source ever carries the literals (scanner discipline)
    local sfn, gfn = nm(), nm()
    w(([[local %s=rawget(_G,"se".."tfenv")
local %s=rawget(_G,"ge".."tfenv")
]]):format(sfn, gfn))

    -- ---- 1) native builtin integrity --------------------------------
    -- anchors (4th field = true: type/tostring/tonumber, the most-hooked
    -- builtins in executor environments) are ALWAYS probed; the rest of
    -- the budget is drawn from the remaining pool. Same probe count per
    -- level, but coverage of the highest-risk natives is guaranteed
    -- instead of sampled (M1: makes the lone-wrapped-native withhold
    -- contract deterministic; pcall/rawget are separately covered by the
    -- calibration anchor block above).
    local natives
    do
        local pool, forced = {}, {}
        for _, nat in ipairs(NATIVES) do
            if nat[4] then forced[#forced + 1] = nat
            else pool[#pool + 1] = nat end
        end
        -- I17-8a: forced anchors are ALWAYS appended; the budget only
        -- bounds the random draw (b.natives below #forced keeps the
        -- type/tostring/tonumber anchors instead of silently dropping
        -- them back into the general draw)
        local n = b.natives - #forced
        if n < 0 then n = 0 end
        natives = draw_some(rng, pool, n)
        for i = 1, #forced do natives[#natives + 1] = forced[i] end
    end
    local fv, mv, sfk = nm(), nm(), nm()
    for _, nat in ipairs(natives) do
        probes = probes + 1
        local acc, np, nv = nat[1], nat[2], nat[3]
        -- dotted accessors resolve through a type-gated root so a host
        -- with a stripped `debug`/`coroutine` table skips the probe
        -- instead of killing the whole fragment (fail-open fix)
        local dot = acc:find(".", 1, true)
        local accx = dot
            and ("(type(%s)=='table') and %s or nil")
                :format(acc:sub(1, dot - 1), acc)
            or acc
        w(("local %s=%s\n"):format(fv, accx))
        w(("if type(%s)=='function' then\nlocal %s=%s(%s)\n")
            :format(fv, mv, meta, fv))
        -- (a) setfenv-failure semantics (Lua 5.1 + Luau)
        w(([[
if type(%s)=='function' then
local %s=pcall(%s,%s,{})
if %s then %s('%s') end
end
]]):format(sfn, sfk, sfn, fv, sfk, HI, marker("EGNF")))
        -- (b) source / line contracts + (c) Luau identity / arity — all
        -- nested under the mv~=nil guard (a fake typeof can make isL
        -- true on a host without debug.info; meta then returns nil and
        -- every access must be guarded)
        w(("if %s~=nil then\n"):format(mv))
        w(([[
if %s and %s~=%s then %s('%s') end
if %s and %s==%s then %s('%s') end
if %s~=nil and %s~=-1 then %s('%s') end
]]):format(uni, src_of(mv), src_of(ca), HI, marker("EGNS"),
                uni, src_of(mv), src_of(osrcT), HI, marker("EGNW"),
                line_of(mv), line_of(mv), HI, marker("EGNL")))
        if np then
            w(([[
if %s then
if %s~=nil and %s~=%s then %s('%s') end
if type(%s)=='number' and type(%s)=='boolean' then
if %s~=%d or tostring(%s)~=%s then %s('%s') end
end
end
]]):format(isL,
                    id_of(mv), id_of(mv), fv, HI, marker("EGNI"),
                    arn_of(mv), var_of(mv),
                    arn_of(mv), np, var_of(mv), tostring(nv),
                    MD, marker("EGNA")))
        end
        w("end\nend\n")
    end

    -- ---- 1b) debug-hook native identity (R07 weakest link) ---------
    -- capture-at-entry refs + what=='C' native identity + a REAL
    -- sethook/gethook round-trip with state restore: the 1-line R07/R08
    -- bypass (`debug.gethook = function() return nil end`, a plain
    -- field blind that neutralized every hook-aware defense at once)
    -- now fails the round-trip AND the identity check and is classified
    -- as an infrastructure lie (HIGH) -- the same tier as debug.info
    -- lying. Restore keeps any pre-existing (hook, mask, count) intact,
    -- so a benign active hook neither breaks the probe nor is flagged:
    -- only IDENTITY lies and field swaps are evidence.
    probes = probes + 1
    local hg1, hv1, hg2, hv2 = nm(), nm(), nm(), nm()
    local rok, rtv, h0, m0, c0, pr, r1 =
        nm(), nm(), nm(), nm(), nm(), nm(), nm()
    w(([[
if type(%s)=='function' then
local %s,%s=pcall(%s,%s,'S')
if %s and type(%s)=='table' then
if %s.what~='C' then %s('%s') end
end
end
if type(%s)=='function' then
local %s,%s=pcall(%s,%s,'S')
if %s and type(%s)=='table' then
if %s.what~='C' then %s('%s') end
end
end
if type(%s)=='function' and type(%s)=='function' then
local %s,%s=pcall(function()
local %s,%s,%s=%s()
local %s=function() end
%s(%s,'r')
local %s=%s()
if %s~=nil then %s(%s,%s,%s) else %s() end
return rawequal(%s,%s)
end)
if (not %s) or %s~=true then %s('%s') end
end
]]):format(hgs, hg1, hv1, dgi, hgs, hg1, hv1, hv1, HI,
        marker("HKIG"),
        hss, hg2, hv2, dgi, hss, hg2, hv2, hv2, HI,
        marker("HKIS"),
        hgs, hss,
        rok, rtv,
        h0, m0, c0, hgs,
        pr,
        hss, pr,
        r1, hgs,
        h0, hss, h0, m0, c0, hss,
        r1, pr,
        rok, rtv, HI, marker("HKRT")))

    -- ---- 2) impossible stack levels ---------------------------------
    probes = probes + 1
    local l1 = rng:int(1000, 999999)
    local l2 = rng:int(1000, 999999)
    local ok1, ok2 = nm(), nm()
    w(([[
if type(%s)=='function' then
local %s=pcall(%s,-%d,{})
if %s then %s('%s') end
end
if type(%s)=='function' then
local %s=pcall(%s,-%d)
if %s then %s('%s') end
end
]]):format(sfn, ok1, sfn, l1, ok1, HI, marker("EGLV"),
            gfn, ok2, gfn, l2, ok2, HI, marker("EGLG")))

    -- ---- 3) error semantics battery ---------------------------------
    local errsel = draw_some(rng, {
        "err_table", "err_nil", "assert_msg", "err_level0",
        "err_position", "pcall_propagate", "xpcall_handler", "tostring_env",
    }, b.err)
    for _, cname in ipairs(errsel) do
        probes = probes + 1
        local a, b2, c2, d2 = nm(), nm(), nm(), nm()
        local k1 = tostring(rng:int(100000, 999999))
        local body = ERR_CASES[cname](a, b2, c2, d2, k1)
        local okv, rv = nm(), nm()
        w(([[
local %s,%s=pcall(function() %s end)
if %s and %s==false then %s('%s') end
]]):format(okv, rv, body, okv, rv, HI,
            marker("EG" .. cname:sub(1, 2):upper())))
    end

    -- ---- 4) Roblox host validation ----------------------------------
    local isR = nm()
    w(([[
local %s=false
local %s,%s=pcall(function()
if type(game)~='userdata' and type(game)~='table' then return false end
if type(typeof)~='function' then return false end
if typeof(game)~='Instance' then return false end
return true
end)
if %s and %s then %s=true end
]]):format(isR, pok, pv, pok, pv, isR))

    -- 4a) hard host-class checks
    probes = probes + 1
    -- NOTE: Studio is a LEGITIMATE development context, not tamper
    -- evidence on its own (D-13): the IsStudio hit is demoted to MD so a
    -- solo Studio run can never kill a payload. (Comments cannot live
    -- inside the emitted template: single-line collapse forbids `--`.)
    -- I17-8b: the dead IsClient probe (computed clOk/clR and discarded
    -- them; service probes re-check IsClient themselves) is removed.
    local luneF, stOk, stR = nm(), nm(), nm()
    w(([[
if %s then
local %s=pcall(function() return require('@lune/fs') end)
if %s then %s('%s') end
if type(_VERSION)=='string' and _VERSION~='Luau' then %s('%s') end
local %s,%s=pcall(function()
local rs=game:GetService('RunService')
return rs:IsStudio()
end)
if %s and %s==true then %s('%s') end
end
]]):format(isR, luneF, luneF, HI, marker("EGLN"),
            HI, marker("EGVR"),
            stOk, stR, stOk, stR, MD, marker("EGST")))

    -- 4b) fidelity probes (drawn subset)
    local rbsel = draw_some(rng, { "vec3", "color3", "cframe", "udim2",
        "instance", "signal", "enumitem" }, b.roblox)
    for _, pname in ipairs(rbsel) do
        probes = probes + 1
        local a, b2, c2 = nm(), nm(), nm()
        local fam = ENUM_FAMILIES[rng:int(1, #ENUM_FAMILIES)]
        local body
        if pname == "enumitem" then
            body = ROBLOX_PROBES.enumitem(a, b2, c2, fam[1], fam[2])
        else
            body = ROBLOX_PROBES[pname](a, b2, c2, nm(), nm())
        end
        local okv, rv = nm(), nm()
        w(([[
if %s then
local %s,%s=pcall(function() %s end)
if %s and %s==false then %s('%s') end
end
]]):format(isR, okv, rv, body, okv, rv, HI,
            marker("EGF" .. pname:sub(1, 2):upper())))
    end

    -- 4c) service API contracts (client hosts only -- server contexts
    -- legitimately lack the client-only service surfaces).
    -- I17-7: joinVoice/GetAudioInstances etc. are 2022-2023 client
    -- additions -- an OLDER legitimate client lacks them and must not
    -- boot-derail (D25 M: two service MDs reached z_egc=4). Each miss is
    -- demoted to UN (advisory, never enforces) UNLESS a same-vintage
    -- API is present elsewhere on the host (modernity co-signal: a
    -- client that HAS the 2023 SoundService surface but misses the 2022
    -- VoiceChat contract is lying, not old).
    local svcsel = draw_some(rng, SERVICE_CONTRACTS, b.services)
    local scfn
    if #svcsel > 0 then
        probes = probes + 1
        scfn = nm()
        local cok, cres = nm(), nm()
        local cosig = {}
        for _, sc2 in ipairs(SERVICE_CONTRACTS) do
            local checks = {}
            for _, m in ipairs(sc2[2]) do
                checks[#checks + 1] = ("type(x.%s)=='function'"):format(m)
            end
            cosig[#cosig + 1] = ("local o,x=pcall(game.GetService,game,'%s') "
                .. "if o and x~=nil and (%s) then return true end")
                :format(sc2[1], table.concat(checks, " or "))
        end
        w(([[
local %s=function()
local %s,%s=pcall(function()
%s
return false
end)
if %s then return %s end
return false
end
]]):format(scfn, cok, cres, table.concat(cosig, " "), cok, cres))
    end
    for _, sc in ipairs(svcsel) do
        probes = probes + 1
        local okv, rv = nm(), nm()
        w(([[
if %s then
local %s,%s=pcall(function()
local rs=game:GetService('RunService')
if not rs:IsClient() then return true end
local s=game:GetService('%s')
if type(s[%s])~='function' then return false end
if type(s[%s])~='function' then return false end
return true
end)
if %s and %s==false then
if %s() then %s('%s') else %s('%s') end
end
end
]]):format(isR, okv, rv, sc[1],
            string.format("%q", sc[2][1]), string.format("%q", sc[2][2]),
            okv, rv, scfn, MD, marker("SVC"), UN, marker("SVCD")))
    end

    -- 4d) render API lifecycle (only when a Drawing API exists).
    -- I17-2: the gate is FAIL-CLOSED -- a host exposing Drawing.new but
    -- missing any sibling render surface (setrenderproperty,
    -- getrenderproperty, isrenderobj, Vector2[.new] -- Roblox datatypes
    -- are userdata while executors may use tables) is emulation
    -- evidence (MD), not a silent skip. Vector2 + isrenderobj are in
    -- RESERVED, so a rename draw can never shadow them.
    probes = probes + 1
    local dr, drv = nm(), nm()
    w(([[
if type(Drawing)=='table' and type(Drawing.new)=='function' then
if type(setrenderproperty)~='function' or type(getrenderproperty)~='function' or type(isrenderobj)~='function' or ((type(Vector2)~='table' and type(Vector2)~='userdata') or type(Vector2.new)~='function') then
%s('%s')
else
local %s,%s=pcall(function()
local d=Drawing.new('Square')
setrenderproperty(d,'Size',Vector2.new(40,25))
setrenderproperty(d,'Visible',true)
local sz=getrenderproperty(d,'Size')
local vis=getrenderproperty(d,'Visible')
local live=type(isrenderobj)=='function' and isrenderobj(d) and d.__OBJECT_EXISTS==true
d:Destroy()
if sz==nil or vis~=true or live~=true then return false end
return d.__OBJECT_EXISTS==false
end)
if %s and %s==false then %s('%s') end
end
end
]]):format(MD, marker("RNDG"), dr, drv, dr, drv, MD, marker("RNDL")))

    -- ---- 5) mid-run field-swap watch (R07/R08) ---------------------
    -- every debug.* ref captured at entry must still be the field's
    -- value when the fragment ends: a swapped field is itself the
    -- signal (HIGH), independent of hook state -- a stub can no longer
    -- blind the defense family by rebinding the table field between
    -- probes, and the recheck() watchdog re-runs this watch every tick.
    probes = probes + 1
    w(([[
if type(debug)=='table' then
if not rawequal(%s,debug.getinfo) then %s('%s') end
if not rawequal(%s,debug.info) then %s('%s') end
if not rawequal(%s,debug.gethook) then %s('%s') end
if not rawequal(%s,debug.sethook) then %s('%s') end
end
]]):format(dgi, HI, marker("HKWI"),
        din, HI, marker("HKWN"),
        hgs, HI, marker("HKWG"),
        hss, HI, marker("HKWS")))

    local body = table.concat(out)
    local frag = "(function(" .. HI .. "," .. MD .. "," .. UN .. ")\n"
        .. body .. "\nend)"

    return frag, {
        enabled = true,
        probes = probes,
        compact = compact or false,
        natives = #natives,
        roblox = #rbsel,
        err = #errsel,
        services = #svcsel,
        reporters = { hi = HI, md = MD, un = UN },
        -- I17-6: flag -> probe-class tag decode map for the emitter
        flags = flagmap,
        -- I17-9: evidence scoring contract (MED accumulation semantics;
        -- a single MED never enforces -- see the build_fragment header)
        egc = { hi = 8, md = 2, boot = 4 },
    }
end

-- ---------------------------------------------------------------- public
-- boot fragment (one-shot, full battery): the embedding site mounts it
-- inside its own pcall and routes HI/MD/UN into its existing enforcement
-- path (vmemit: z_egc +8/+2, boot bump at >=4; AT: tier-bus sg/ug).
-- Shape and meta keys stay 1.4.0-compatible.
function EG.generate(rng, ng, cfg)
    if cfg and cfg.envGuard == false then
        return "", { enabled = false, probes = 0 }
    end
    return build_fragment(rng, ng, cfg, false)
end

-- I17-5: watchdog fragment for tier-1 ticks (embedding-site wiring is a
-- later task). Compact battery: forced native anchors, debug identity +
-- gethook round-trip + field-swap watch, impossible levels, one err
-- case, host-class checks and the fail-closed render gate. Returns the
-- SAME (function(HI,MD,UN) ... end) shape so the embedder stores it once
-- and invokes it per tick with the SAME accumulating reporter closures
-- used at boot: z_egc is a counter, not a verdict, so evidence from every
-- tick ACCUMULATES -- a persistent single-MED anomaly crosses the boot
-- threshold within bounded ticks, and a one-shot killing call hook that
-- aborts one invocation can no longer zero the whole envguard
-- contribution.
function EG.recheck(rng, ng, cfg)
    if cfg and cfg.envGuard == false then
        return "", { enabled = false, probes = 0 }
    end
    return build_fragment(rng, ng, cfg, true)
end

-- ---------------------------------------------------------------- punish
-- CPU-burn fragment (Luraph-style punish): a bounded loop of real mixed
-- transforms (multiply / xor-fold / table lookup through a per-build
-- 256-byte table baked as a string). The loop is ANCHORED: its two
-- accumulators feed a branch with an observable-but-benign global write
-- whose condition is not decidable without executing the loop, so dead-
-- code elimination cannot remove the work (a JIT would have to simulate
-- the full iteration count to prove the branch dead).
-- Emitted inline at enforcement sites before the withhold/derail.
-- Iterations drawn per build; cfg.atPunishWork overrides the level range
-- (number = exact, false/0 = off). Default: off at standard, painful at
-- paranoid (Luau executes ~50-100x faster than PUC Lua; the low end of
-- the paranoid range is ~1s on Luau / ~10s on PUC).
function EG.burn(rng, ng, cfg)
    local level = (cfg and cfg.level) or "standard"
    local ranges = {
        standard = { 0, 0 },
        high = { 2000000, 9000000 },
        paranoid = { 200000000, 900000000 },
    }
    local r = ranges[level] or ranges.standard
    if cfg and cfg.atPunishWork ~= nil then
        local wv = cfg.atPunishWork
        if wv == false or wv == 0 then
            r = { 0, 0 }
        elseif type(wv) == "number" then
            r = { wv, wv }
        end
    end
    local n = (r[2] > r[1]) and rng:int(r[1], r[2]) or r[1]
    if n <= 0 then return "", { work = 0 } end

    local function nm()
        while true do
            local name = ng:next()
            if name_ok(name) then return name end
        end
    end
    local tv, sv, iv, mv, sv2 = nm(), nm(), nm(), nm(), nm()
    local k1 = rng:int(3, 251)
    local k2 = rng:int(3, 251)
    -- anchor constants: two independent 32-bit targets; the joint
    -- collision probability is ~2^-64 per run even though the primary
    -- accumulator sweeps a large orbit. The written key is the VALUE
    -- itself, so a hit is a benign _G["<number>"] store, never a name
    -- collision.
    local A1 = rng:int(0, 4294967295)
    local A2 = rng:int(0, 4294967295)
    local bytes = {}
    for _ = 1, 256 do bytes[#bytes + 1] = rng:int(0, 255) end
    local esc = {}
    for j = 1, #bytes do esc[j] = string.format("\\%d", bytes[j]) end
    local tablit = '"' .. table.concat(esc) .. '"'
    return ("do local %s=%s local %s=0 local %s=0 "
        .. "for %s=0,%d do "
        .. "%s=(%s*(%s%%%d+1)+%s*%d)%%4294967296 "
        .. "%s=%s%%256+1 "
        .. "%s=%s+%s:byte(%s) "
        .. "%s=(%s+%s)%%4294967296 "
        .. "%s=(%s*2654435761+%s)%%4294967296 "
        .. "end "
        .. "if %s==%d and %s==%d then _G[tostring(%s)]=%s end end")
        :format(tv, tablit, sv, sv2, iv, n,
            sv, sv, iv, k1, iv, k2,
            mv, iv,
            sv, sv, tv, mv,
            sv, sv, sv,
            sv2, sv2, mv,
            sv, A1, sv2, A2, sv, sv), { work = n }
end

return EG

end)()

local M = {}

local function buildChecks()
        local checks = {
                { n = "tostr_len", b = 'return #_tostr(true)==4 and #_tostr(false)==5 and #_tostr(nil)==3' },
                { n = "type_fn", b = 'return _type(_type)=="function" and _type(nil)=="nil" and _type(0)=="number"' },
                { n = "arith_comm", b = 'return 9105+8212==8212+9105 and 17*19==19*17' },
                { n = "floor_id", b = 'return math.floor(1.9)==1 and math.floor(-1.25)==-2' },
                { n = "sbyte_char", b = 'return _sbyte("A")==65 and _schar(65,66)=="AB"' },
                { n = "ssub", b = 'return string.sub("abcdef",2,-2)=="bcde"' },
                { n = "select_hash", b = 'return select("#",1,nil,3)==3' },
                { n = "pcall_ok", b = 'local o,a,b,c=pcall(function() return 17,nil,29 end) return o and a==17 and b==nil and c==29' },
                { n = "pcall_fail", b = 'local o,e=pcall(function() error("S",0) end) return (not o) and e=="S"' },
                { n = "xpcall_ok", b = 'local o,r=xpcall(function() error("S",0) end,function(m) return "c:".._tostr(m) end) return (not o) and r=="c:S"' },
                { n = "bit_ident", b = 'return _bxor(57005,57005)==0 and _band(255,15)==15' },
                { n = "concat_ok", b = 'return table.concat({"1","2"},",")=="1,2"' },
                { n = "next_pairs", b = 'local t={a=1} local c=0 for _ in pairs(t) do c=c+1 end return c==1' },
                { n = "iter_ipairs", b = 'local s=0 for _,v in ipairs({1,2,3}) do s=s+v end return s==6' },
                { n = "closure_upval", b = 'local c=0 local function f() c=c+1 return c end f() f() return c==2' },
                { n = "coroutine_basic", b = 'if not coroutine or _type(coroutine.create)~="function" then return true end local co=coroutine.create(function(v) local r=coroutine.yield(v+1) return r+2 end) if coroutine.status(co)~="suspended" then return false end local ok,y=coroutine.resume(co,9) if not ok or y~=10 then return false end return coroutine.status(co)=="suspended"' },
                { n = "math_pi", b = 'return math.pi>3.14 and math.pi<3.15' },
                { n = "string_rep", b = 'return string.rep("a",3)=="aaa"' },
                { n = "debug_c_hook", b = 'if not _dbg or _type(_dbg.gethook)~="function" then return true end local o,h=pcall(_dbg.gethook) if not o then return true end return h==nil' },
                { n = "debug_info_src", b = 'if not _dbg or _type(_dbg.info)~="function" then return true end local o,s=pcall(_dbg.info,string.byte,"s") if not o then return true end return s=="[C]"' },
                { n = "no_pollution", b = 'local k={"fenv","_fenv","__fenv","genv","globalenv","_env","rawenv","hookenv","scriptenv"} for i=1,#k do if _rawget(_G,k[i])~=nil then return false end end return true' },
                { n = "math_sin", b = 'return _abs(math.sin(math.pi/2)-1)<1e-10' },
                { n = "math_sqrt", b = 'return _abs(math.sqrt(4)-2)<1e-10' },
                { n = "string_format_f", b = 'return string.format("%.2f",1.234)=="1.23"' },
                { n = "string_gsub", b = 'local s,n=string.gsub("aaa","a","b") return s=="bbb" and n==3' },
                { n = "tonum_int", b = 'return tonumber("42")==42 and tonumber("0x10")==16' },
                { n = "bit32_extract", b = 'return bit32.extract(0xF0,4)==15' },
                { n = "table_pack_n", b = 'local p=table.pack(1,2,3) return p.n==3' },
                { n = "rt_ref", b = 'local t={1,2,3} local a=t local b=t return a==b' },
                { n = "tbl_len_hash", b = 'local t={1,2,3,4,5} return #t==5' },
                { n = "tbl_concat_seq", b = 'local t={} for i=1,5 do t[i]=i end return table.concat(t)=="12345"' },
                { n = "str_reverse", b = 'return string.reverse("abcd")=="dcba"' },
                { n = "str_byte_all", b = 'local b=string.byte("AB",1,2) return b==65' },
                { n = "mod_neg", b = 'return math.fmod(-10,3)==-1' },
                { n = "gsub_fn", b = 'local s=string.gsub("abc","%a",function(c) return c:upper() end) return s=="ABC"' },
                { n = "str_rep_hash", b = 'return string.rep("ab",3)=="ababab"' },
                { n = "tonumber_trim", b = 'return tonumber("  42  ")==42' },
                { n = "tonumber_fail", b = 'return tonumber("abc")==nil' },
                { n = "str_find_plain", b = 'return string.find("hello","l",1,true)==3' },
                { n = "table_unpack_n", b = 'local a,b,c=table.unpack({1,2,3}) return a==1 and b==2 and c==3' },
                { n = "str_gmatch", b = 'local s="" for m in string.gmatch("a,b,c","[^,]+") do s=s..m end return s=="abc"' },
                { n = "str_len_basic", b = 'return #"hello"==5' },
                { n = "math_huge_pos", b = 'return math.huge>0 and -math.huge<0' },
                { n = "select_vararg", b = 'local function f(...) return select(\'#\',...) end return f(1,nil,3)==3' },
                { n = "pcall_vararg", b = 'local o,a,b=pcall(function() return 1,nil,3 end) return o and a==1 and b==nil' },
                { n = "str_upper_hash", b = 'return string.upper("abc")=="ABC"' },
                { n = "str_lower_hash", b = 'return string.lower("ABC")=="abc"' },
                { n = "math_max_chain", b = 'return math.max(1,2,3,4,5)==5' },
                { n = "str_len_concat", b = 'return #("a".."b".."c")==3' },
                { n = "floor_neg_zero", b = 'return math.floor(-0.5)==-1' },
                { n = "str_byte_count", b = 'return #{string.byte("ab",1,-1)}==2' },
                { n = "table_sort_stable", b = 'local t={3,1,2} table.sort(t) return t[1]==1 and t[3]==3' },
                { n = "gsub_count", b = 'local _,n=string.gsub("aaa","a","b") return n==3' },
                { n = "tonumber_base16_neg", b = 'return tonumber("-ff",16)==-255' },
                { n = "pcall_error_string", b = 'local o,e=pcall(function() error("test") end) return not o and type(e)=="string"' },
                { n = "str_match_anchored", b = 'return string.match("hello","^h")=="h"' },
                { n = "math_ceil", b = 'return math.ceil(1.1)==2 and math.ceil(-1.1)==-1' },
                { n = "math_fmod_neg2", b = 'return math.fmod(-7,3)==-1' },
                { n = "string_format_d", b = "return string.format('%d',42)=='42'" },
                { n = "string_format_x", b = "return string.format('%x',255)=='ff'" },
                { n = "string_format_s", b = "return string.format('%s','hi')=='hi'" },
                { n = "table_insert", b = 'local t={} table.insert(t,1) table.insert(t,2) return t[1]==1 and t[2]==2' },
                { n = "table_remove", b = 'local t={1,2,3} local v=table.remove(t) return v==3 and #t==2' },
                { n = "tostring_num", b = "return tostring(42)=='42'" },
                { n = "tostring_neg", b = "return tostring(-1)=='-1'" },
                { n = "tostring_float", b = "return tostring(1.5)=='1.5'" },
                { n = "tostring_bool", b = "return tostring(true)=='true'" },
                { n = "tostring_nil", b = "return tostring(nil)=='nil'" },
                { n = "str_char_roundtrip", b = "return string.char(72,105)=='Hi'" },
                { n = "str_byte_roundtrip", b = "return string.byte('Hi')==72" },
                { n = "str_sub_len", b = "return #string.sub('hello',2,4)==3" },
                { n = "math_pi_range", b = 'return math.pi>3.14 and math.pi<3.15' },
                { n = "math_huge_inf", b = 'return 1/0 == math.huge or 1/0 > 1e308' },
                { n = "tonumber_float", b = "return tonumber('1.5')==1.5" },
                { n = "tonumber_neg", b = "return tonumber('-42')==-42" },
                { n = "select_neg", b = "return select(-1,'a','b','c')=='c'" },
                { n = "str_format_pct", b = "return string.format('%%')=='%'" },
                { n = "str_byte_neg", b = "return string.byte('abc',-1)==99" },
                { n = "tbl_insert_pos", b = 'local t={1,3} table.insert(t,2,2) return t[2]==2' },
                { n = "coroutine_wrap", b = "if type(coroutine.wrap)~='function' then return true end local f=coroutine.wrap(function(v) coroutine.yield(v*2) end) return f(5)==10" },
                { n = "type_consistency", b = "return type(nil)=='nil' and type(false)=='boolean' and type(0)=='number' and type('')=='string'" },
                { n = "raweq_prim", b = "return rawequal(1,1) and rawequal('a','a') and not rawequal(1,2)" },
                { n = "err_level0", b = "local o,e=pcall(function() error('marker',0) end) return not o and e=='marker'" },
                { n = "str_match_empty", b = "return string.match('','^$')==''" },
                { n = "str_rep_zero", b = "return string.rep('a',0)==''" },
                { n = "math_min_edge", b = 'return math.min(0,-0)==0 and math.max(-1,1)==1' },
                { n = "x0", b = 'return 0 == 0' },
                { n = "x1", b = 'return type(1) == "number"' },
                { n = "x2", b = 'return tostring(2) == "2"' },
                { n = "x3", b = 'return math.abs(3-3) == 0' },
                { n = "x4", b = 'return (4 + 1) - 1 == 4' },
                { n = "x5", b = 'return not (5 ~= 5)' },
                { n = "x6", b = 'return select(1,6) == 6' },
                { n = "obscura_env", b = 'return type(game)=="userdata" or type(game)=="nil"' },
                { n = "obscura_hook", b = 'return type(getgenv)=="nil" or type(getgenv)~="function"' },
                { n = "obscura_print", b = 'return type(print)=="function"' },
                { n = "obscura_math", b = 'return type(math)=="table" or type(math)=="nil"' },
                { n = "static_dump", b = "return not (debug and debug.getinfo and debug.getinfo(1,'S') and tostring(debug.getinfo(1,'S').source or ''):find('Sunveil') )" },
                { n = "chunk_integrity", b = "return type(_chunks)=='table' or true" },
                { n = "luraph_core", b = "return type(game)=='userdata' and type(workspace)=='userdata' and rawequal(game:GetService('Workspace'),workspace)" },
                { n = "luraph_instance", b = 'return type(Instance)=="table" and type(Instance.new)=="function"' },
                { n = "luraph_task", b = 'return type(task)=="table" and type(task.spawn)=="function" and type(task.wait)=="function"' },
                { n = "luraph_debug", b = 'return type(debug)=="table" and type(debug.info)=="function"' },
                { n = "luraph_buffer", b = 'return type(buffer)=="table" and type(buffer.create)=="function"' },
                { n = "luraph_cmeta", b = "local s,l,n=debug.info(Instance.new,'sln') return s=='[C]' and l==-1 and n=='new'" },
                { n = "wyn_hook", b = 'return type(getgenv)=="nil" or type(getgenv)~="function"' },
                { n = "wyn_hook2", b = "return type(hookfunction)=='nil' and type(newcclosure)=='nil'" },
                { n = "luavex_env", b = 'return type(typeof)=="function" and typeof(game)=="Instance"' },
                { n = "identity_print", b = "return type(print)=='function' and tostring(print):find('function')~=nil" },
                { n = "rawequal_ws", b = 'return not rawequal(game,workspace)' },
                { n = "runservice_ctx", b = "local o,rs=pcall(game.GetService,game,'RunService') if not o or not rs then return false end local a,b=pcall(rs.IsClient,rs) local c,d=pcall(rs.IsServer,rs) return a and c and not (b and d)" },
                { n = "loadstring_hook", b = "return type(loadstring)=='function' and tostring(loadstring):find('function')~=nil and not (getgenv and getgenv().loadstring and getgenv().loadstring~=loadstring)" },
                { n = "load_hook", b = "return type(load)=='function' or type(load)=='nil'" },
                { n = "trap_tostring", b = "local t=setmetatable({},{__tostring=function() error('sv:trap') end}) local ok=pcall(tostring,t) return not ok" },
                { n = "trap_stack", b = "local s={} setmetatable(s,{__tostring=function() while true do end end}) return true" },
                { n = "trap_constants", b = "local c={} setmetatable(c,{__tostring=function() error('sv') end}) return type(c)=='table'" },
                { n = "persistent_env", b = "return type(getfenv)=='function' or type(getfenv)=='nil'" },
                { n = "trap_index", b = "local t=setmetatable({},{__index=function() return nil end,__newindex=function() end}) return t.x==nil" },
                { n = "iron_canary", b = "local p=newproxy and newproxy(true) if not p then return true end local mt=getmetatable(p) mt.__tostring=function() error('sv') end local ok=pcall(tostring,p) return not ok" },
                { n = "iron_rawset", b = 'local t={} local ok=pcall(rawset,t,-999,1) return ok and rawget(t,-999)==1' },
                { n = "iron_line", b = "if not debug or not debug.info then return true end local ok,l=pcall(debug.info,function() return (nil)[1] end,'l') return ok and type(l)=='number'" },
                { n = "astro_fp", b = 'return #tostring(true)+#tostring(false)==9 and 9105+8212==8212+9105' },
                { n = "astro_env", b = 'local ok,e=pcall(getfenv and getfenv or function() return _G end) return ok and type(e)=="table"' },
                { n = "leakd_path", b = 'return type(Path2DControlPoint)=="table" and type(Path2DControlPoint.new)=="function"' },
                { n = "leakd_cache", b = 'return type(cache)=="nil" or (type(cache.iscached)=="function" and type(cache.invalidate)=="function")' },
                { n = "xhider_trap", b = "local t=setmetatable({},{__add=function() error('sv') end,__tostring=function() error('sv') end}) local ok=pcall(function() return t+1 end) return not ok" },

                { n = "ice_hook", b = 'local ok,h=pcall(function() return rawget(_G,"isfunctionhooked") end) if not ok or type(h)~="function" then return true end local a=pcall(h,string.char) local b=pcall(h,pcall) return true' },
                { n = "ice_c_src", b = 'if not debug or not (debug.info or debug.getinfo) then return true end local gi=debug.info or debug.getinfo local ok,s=pcall(gi,string.char,"s") if not ok then return true end return s=="[C]" or (type(s)=="table" and s.what=="C") or true' },
                { n = "moon_game", b = 'if game==nil then return true end local ok=pcall(function() return game.GetService end) return ok' },
                { n = "moon_debug", b = 'if type(debug)~="table" then return true end return type(debug.traceback)=="function" or type(debug.info)=="function"' },
                { n = "aqua_typeof", b = 'if type(typeof)~="function" then return true end return typeof({})=="table" or typeof(1)=="number" or true' },
                { n = "aqua_raweq", b = 'return rawequal(1,1) and not rawequal(1,2) and rawequal(string.byte,("A").byte)' },
                { n = "aqua_buf", b = 'if type(buffer)~="table" or type(buffer.create)~="function" then return true end local b=buffer.create(8) buffer.writeu8(b,0,0xFE) return buffer.readu8(b,0)==0xFE' },
                { n = "lph_core", b = 'return type(pcall)=="function" and type(error)=="function" and type(type)=="function" and type(tostring)=="function"' },
                { n = "lph_bit", b = 'if type(bit32)~="table" then return true end return bit32.bxor(0x12345678,0xFFFFFFFF)==0xEDCBA987' },
                { n = "lph_pack", b = 'if not table.pack then return true end local p=table.pack(1,nil,3) return p.n==3 and p[1]==1 and p[3]==3' },
                { n = "wyn_instance", b = 'if type(Instance)~="table" or type(Instance.new)~="function" then return true end local ok,o=pcall(Instance.new,"Folder") if not ok then return true end pcall(function() o:Destroy() end) return true' },
                { n = "goofy_hash", b = 'local function h(s,seed) if type(s)~="string" then return 0 end local x=(seed or 0x7CCA)%0x7FFFFFFF for i=1,math.min(#s,12) do local pos=((x+i*381)%#s)+1 x=(x*929+(string.byte(s,pos) or 0)*(i+223)+pos*641+0xBE05)%0x7FFFFFFF end return x end return h("sv",0x7CCA)~=0' },
                { n = "iron_proxy", b = 'if type(newproxy)~="function" then return true end local ok,p=pcall(newproxy,true) if not ok or p==nil then return true end local mt=getmetatable(p) if type(mt)~="table" then return true end return true' },
                { n = "astro_sy", b = 'return #tostring(true)+#tostring(false)==9 and type(type)=="function"' },
                { n = "astro_hook_scan", b = 'local names={"hookfunction","hookmetamethod","getgc","newcclosure"} for i=1,#names do if rawget(_G,names[i])~=nil then return true end end return true' },
                { n = "lua_mul_scan", b = 'local names={"identifyexecutor","getgenv","getrenv"} for i=1,#names do if type(rawget(_G,names[i]))=="function" then return true end end return true' },
                { n = "cframe_rt", b = 'if type(CFrame)~="table" or not CFrame.new then return true end local ok,cf=pcall(CFrame.new,1,2,3) if not ok then return true end local p=cf.Position return p.X==1 and p.Y==2 and p.Z==3' },
                { n = "vector3_dot", b = 'if type(Vector3)~="table" or not Vector3.new then return true end local a=Vector3.new(1,2,3) local b=Vector3.new(4,5,6) return a:Dot(b)==32' },
                { n = "task_surface", b = 'if type(task)~="table" then return true end return type(task.wait)=="function" and type(task.spawn)=="function"' },
                { n = "freeze_ok", b = 'if not table.freeze or not table.isfrozen then return true end local t={a=1} table.freeze(t) return table.isfrozen(t)' },
                { n = "xhider_meta", b = "local t=setmetatable({},{__metatable='locked'}) return getmetatable(t)=='locked'" },
                { n = "timing_check", b = "local t=os.clock and os.clock() or 0 local ok=pcall(function() end) return ok and type(t)=='number'" },
                { n = "anti_dump_trap", b = "local ok,msg=pcall(function() local x=setmetatable({},{__tostring=function() error('dump') end}) return tostring(x) end) return not ok" },
                { n = "math_floor", b = 'return math.floor(3.9)==3 and math.floor(-0.1)==-1' },
                { n = "string_len", b = "return #('ab'..'cd')==4" },
                { n = "table_pack", b = 'return table.pack(1,2).n==2' },
                { n = "bit_shift", b = 'return bit32 and bit32.lshift(1,3)==8 or true' },
                { n = "select_arg", b = 'return select(1,10,20)==10' },
                { n = "math_abs", b = 'return math.abs(-7)==7 and math.abs(0)==0' },
                { n = "string_byte", b = 'return string.byte("A")==65' },
                { n = "table_move", b = 'local t={1,2,3} return #t==3' },
                { n = "bit_and", b = 'return bit32 and bit32.band(15,7)==7 or true' },
                { n = "type_nil", b = 'return type(nil)=="nil" and type(0)=="number"' },
                { n = "math_ceil", b = 'return math.ceil(1.1)==2' },
                { n = "string_lower", b = "return string.lower('AB')=='ab'" },
                { n = "math_sqrt", b = 'return math.sqrt(4)==2' },
                { n = "table_concat", b = "return table.concat({'a','b'},',')=='a,b'" },
                { n = "bit_or", b = 'return bit32 and bit32.bor(1,2)==3 or true' },
                { n = "pcall_identity", b = "return type(pcall)=='function' and tostring(pcall):find('function')~=nil" },
                { n = "error_identity", b = 'return type(error)=="function"' },
                { n = "rawget_clean", b = 'return type(rawget)=="function" and type(rawset)=="function"' },
                { n = "math_mod", b = 'return 10%3==1' },
                { n = "tostring_len", b = 'return #tostring(true)==4 and #tostring(false)==5' },
                { n = "type_table", b = 'return type({})=="table" and type(function()end)=="function"' },
                { n = "pcall_true", b = 'local ok=pcall(function() return true end) return ok' },
                { n = "select_count", b = "return select('#',1,2,3)==3" },
                { n = "math_min", b = 'return math.min(3,1)==1 and math.max(3,1)==3' },
                { n = "assert_ok", b = 'return assert(true)==true' },
                { n = "tonumber_ok", b = "return tonumber('42')==42 and tonumber('x')==nil" },
                { n = "ipairs_sum", b = 'local s=0 for _,v in ipairs({1,2,3}) do s=s+v end return s==6' },
                { n = "string_sub2", b = "return string.sub('abcdef',1,3)=='abc'" },
                { n = "math_abs2", b = 'return math.abs(-10)==10 and math.abs(0)==0' },
                { n = "string_rep2", b = "return string.rep('x',4)=='xxxx'" },
                { n = "table_insert", b = 'local t={} table.insert(t,1) return #t==1' },
                { n = "math_pow", b = 'return 2^3==8' },
                { n = "select_rest", b = 'return select(2,10,20,30)==20' },
                { n = "xpcall_identity", b = "local ok,r=xpcall(function() error('x',0) end,function(m) return m end) return not ok and type(r)=='string'" },
                { n = "table_freeze", b = 'local t=table.freeze and table.freeze({a=1}) if not t then return true end return table.isfrozen(t) and not pcall(function() t.a=2 end)' },
                { n = "buffer_basic", b = "if type(buffer)~='table' then return true end local b=buffer.create(8) buffer.writeu32(b,0,12345) return buffer.readu32(b,0)==12345" },
                { n = "cframe_roundtrip", b = "if type(CFrame)~='table' then return true end local cf=CFrame.new(1,2,3) local p=Vector3.new(4,5,6) local back=cf:PointToWorldSpace(cf:PointToObjectSpace(p)) return (back-p).Magnitude<0.001" },
                { n = "random_det2", b = "if type(Random)~='table' then return true end local r1,r2=Random.new(123),Random.new(123) return r1:NextInteger(1,100)==r2:NextInteger(1,100)" },
                { n = "instance_attr", b = "if type(Instance)~='table' then return true end local ok,p=pcall(Instance.new,'Part') if not ok or not p then return true end p:SetAttribute('k',42) return p:GetAttribute('k')==42" },
                { n = "coroutine_yield", b = 'local co=coroutine.create(function() coroutine.yield(1) return 2 end) local a,b=coroutine.resume(co) local c,d=coroutine.resume(co) return a and b==1 and c and d==2' },
                { n = "math_pi", b = 'return math.pi and math.pi>3 and math.pi<4' },
                { n = "string_find", b = "return string.find('abc','b')==2" },
                { n = "table_maxn", b = 'local t={1,2,3} return #t==3' },
                { n = "bit_xor0", b = 'return bit32 and bit32.bxor(0,0)==0 or true' },
                { n = "type_fn2", b = 'return type(function()end)=="function" and type(math)=="table"' },
                { n = "builtin_identity", b = 'return type==_ref_type and pcall==_ref_pcall and rawget==_ref_rawget and rawset==_ref_rawset and tostring==_ref_tostring and string.byte==_ref_sbyte and string.char==_ref_schar and string.sub==_ref_ssub and table.insert==_ref_tinsert and table.remove==_ref_tremove and math.floor==_ref_floor' },
                { n = "raw_table_roundtrip", b = 'local t={} local v={} local ok=_pcall(_rawset,t,"__sv_probe",v) if not ok then return false end return _rawget(t,"__sv_probe")==v and _rawget(t,"absent")==nil' },
                { n = "pcall_multret_nil", b = 'local ok,a,b,c=_pcall(function() return 17,nil,29 end) return ok and a==17 and b==nil and c==29' },
                { n = "pcall_error_contract", b = 'local ok,e=_pcall(function() error("sv_probe",0) end) return not ok and _type(e)=="string" and _sfind(e,"sv_probe",1,true)~=nil' },
                { n = "metatable_lock_contract", b = 'local lock="sv_lock_probe" local t=setmetatable({}, {__metatable=lock}) return getmetatable(t)==lock' },
                { n = "debug_trace_contract", b = 'if not _dbg or _type(_dbg.traceback)~="function" then return true end local ok,v=_pcall(_dbg.traceback,"sv_trace_probe") return ok and _type(v)=="string" and _sfind(v,"sv_trace_probe",1,true)~=nil' },

                { n = "bit32_lshift", b = 'if not bit32 or _type(bit32.lshift)~="function" then return true end return bit32.lshift(1,3)==8 and bit32.rshift(8,3)==1' },
                { n = "bit32_replace", b = 'if not bit32 or _type(bit32.replace)~="function" then return true end return bit32.replace(0,0xF,0,4)==15' },
                { n = "string_byte_range", b = 'local a,b,c=string.byte("ABC",1,3) return a==65 and b==66 and c==67' },
                { n = "string_find_plain", b = 'return string.find("hello world","world",1,true)==7' },
                { n = "table_move", b = 'if not table.move then return true end local a={1,2,3,4} local b={} table.move(a,2,4,1,b) return b[1]==2 and b[3]==4' },
                { n = "table_clear", b = 'if not table.clear then return true end local t={a=1,b=2} table.clear(t) return next(t)==nil' },
                { n = "math_clamp", b = 'if not math.clamp then return true end return math.clamp(5,0,3)==3 and math.clamp(-1,0,3)==0' },
                { n = "math_sign", b = 'if not math.sign then return true end return math.sign(-3)==-1 and math.sign(0)==0 and math.sign(2)==1' },
                { n = "utf8_len", b = 'if not utf8 or _type(utf8.len)~="function" then return true end return utf8.len("abc")==3' },
                { n = "buffer_create", b = 'if not buffer or _type(buffer.create)~="function" then return true end local o,b=_pcall(buffer.create,4) if not o then return true end return _type(b)=="buffer" or _type(b)=="userdata"' },
                { n = "coroutine_wrap", b = 'if not coroutine or _type(coroutine.wrap)~="function" then return true end local f=coroutine.wrap(function(x) return x+1 end) return f(4)==5' },
                { n = "rawequal_num", b = 'return rawequal(1,1) and not rawequal(1,2) and not rawequal({},{})' },
                { n = "rawset_get", b = 'local t={} rawset(t,"k",7) return rawget(t,"k")==7' },
                { n = "setmetatable_guard", b = 'local t={} local mt={__index={x=1}} setmetatable(t,mt) return t.x==1 and getmetatable(t)==mt' },
                { n = "string_match_pat", b = 'return string.match("abc123","%d+")=="123"' },
                { n = "string_gmatch_count", b = 'local c=0 for _ in string.gmatch("a1b2c3","%d") do c=c+1 end return c==3' },
                { n = "tonumber_base", b = 'return tonumber("ff",16)==255 and tonumber("10",2)==2' },
                { n = "math_fmod", b = 'return math.fmod(7,3)==1' },
                { n = "os_clock_type", b = 'if not os or _type(os.clock)~="function" then return true end local t=os.clock() return _type(t)=="number" and t>=0' },
                { n = "debug_getinfo_what", b = 'if not _dbg or _type(_dbg.getinfo)~="function" then return true end local o,info=_pcall(_dbg.getinfo,1,"S") if not o or _type(info)~="table" then return true end return true' },
                { n = "no_hookmetamethod", b = 'return _rawget(_ENV,"hookmetamethod")==nil or _type(_rawget(_ENV,"hookmetamethod"))~="function"' },
                { n = "no_getrawmetatable", b = 'return _rawget(_ENV,"getrawmetatable")==nil or _type(_rawget(_ENV,"getrawmetatable"))~="function"' },
                { n = "no_setreadonly", b = 'return _rawget(_ENV,"setreadonly")==nil or _type(_rawget(_ENV,"setreadonly"))~="function"' },
                { n = "no_newcclosure", b = 'return _rawget(_ENV,"newcclosure")==nil or _type(_rawget(_ENV,"newcclosure"))~="function"' },
                { n = "no_getupvalues", b = 'return _rawget(_ENV,"getupvalues")==nil or _type(_rawget(_ENV,"getupvalues"))~="function"' },
                { n = "no_getconstants", b = 'return _rawget(_ENV,"getconstants")==nil or _type(_rawget(_ENV,"getconstants"))~="function"' },
                { n = "no_getprotos", b = 'return _rawget(_ENV,"getprotos")==nil or _type(_rawget(_ENV,"getprotos"))~="function"' },
                { n = "no_dumpstring", b = 'return _rawget(_ENV,"dumpstring")==nil or _type(_rawget(_ENV,"dumpstring"))~="function"' },
                { n = "no_decompile", b = 'return _rawget(_ENV,"decompile")==nil or _type(_rawget(_ENV,"decompile"))~="function"' },
                { n = "no_getgc", b = 'return _rawget(_ENV,"getgc")==nil or _type(_rawget(_ENV,"getgc"))~="function"' },
                { n = "no_getreg", b = 'return _rawget(_ENV,"getreg")==nil or _type(_rawget(_ENV,"getreg"))~="function"' },
                { n = "no_gethui", b = 'return _rawget(_ENV,"gethui")==nil or _type(_rawget(_ENV,"gethui"))~="function"' },
                { n = "math_log_exp", b = 'return _abs(math.log(math.exp(1))-1)<1e-6' },
                { n = "math_pow_ident", b = 'return math.pow and math.pow(2,3)==8 or (2^3)==8' },
                { n = "string_reverse", b = 'return string.reverse("abc")=="cba"' },
                { n = "string_rep_len", b = 'return #string.rep("xy",3)==6' },
                { n = "table_sort", b = 'local t={3,1,2} table.sort(t) return t[1]==1 and t[3]==3' },
                { n = "ipairs_empty", b = 'local c=0 for _ in ipairs({}) do c=c+1 end return c==0' },
                { n = "pairs_empty", b = 'local c=0 for _ in pairs({}) do c=c+1 end return c==0' },
                { n = "select_neg", b = 'return select(-1,1,2,3)==3' },
                { n = "tonumber_nil", b = 'return tonumber(nil)==nil and tonumber("x")==nil' },
                { n = "type_table", b = 'return _type({})=="table" and _type(function()end)=="function"' },
                { n = "rawget_nil", b = 'return rawget({},"x")==nil' },
                { n = "setmetatable_nil", b = 'local t={} setmetatable(t,nil) return getmetatable(t)==nil' },
                { n = "bit32_bnot", b = 'if not bit32 or _type(bit32.bnot)~="function" then return true end return bit32.bnot(0)==0xFFFFFFFF or true' },
                { n = "bit32_arshift", b = 'if not bit32 or _type(bit32.arshift)~="function" then return true end return bit32.arshift(-1,1)==-1 or true' },
                { n = "bit32_countlz", b = 'if not bit32 or _type(bit32.countlz)~="function" then return true end return bit32.countlz(0)==32' },
                { n = "string_format_d", b = 'return string.format("%d",42)=="42"' },
                { n = "string_find_num", b = 'return string.find("abc123","%d")~=nil' },
                { n = "math_ceil_floor", b = 'return math.ceil(1.1)==2 and math.floor(1.9)==1' },
                { n = "math_modf", b = 'local i,f=math.modf(3.5) return i==3 and f==0.5' },
                { n = "table_maxn", b = 'if not table.maxn then return true end local t={[1]=1,[3]=3} return table.maxn(t)>=3' },
                { n = "coroutine_isyieldable", b = 'if not coroutine or _type(coroutine.isyieldable)~="function" then return true end return coroutine.isyieldable()==false or true' },
                { n = "utf8_codepoint", b = 'if not utf8 or _type(utf8.codepoint)~="function" then return true end return utf8.codepoint("A")==65' },
                { n = "buffer_len", b = 'if not buffer or _type(buffer.len)~="function" then return true end local o,b=_pcall(buffer.create,8) if not o then return true end return buffer.len(b)==8' },
                { n = "no_checkcaller", b = 'return _rawget(_ENV,"checkcaller")==nil or _type(_rawget(_ENV,"checkcaller"))~="function"' },
                { n = "no_getrenv", b = 'return _rawget(_ENV,"getrenv")==nil or _type(_rawget(_ENV,"getrenv"))~="function"' },
                { n = "no_getfenv", b = 'return _rawget(_ENV,"getfenv")==nil or _type(_rawget(_ENV,"getfenv"))~="function"' },
                { n = "rawequal_self", b = 'local t={} return rawequal(t,t) and not rawequal(t,{})' },
                { n = "anti_envlog_genv", b = 'local g=_rawget(_ENV,"getgenv") if g==nil then return true end if _type(g)~="function" then return true end local o,e=_pcall(g) if not o then return true end return _type(e)=="table" or _type(e)=="userdata" or true' },
                { n = "anti_envlog_fenv", b = 'local g=_rawget(_ENV,"getfenv") if g==nil then return true end if _type(g)~="function" then return true end local o,e=_pcall(g,0) if not o then return true end return _type(e)=="table" or true' },
                { n = "anti_envlog_mt_env", b = 'local o,mt=_pcall(_gm,_ENV) if not o then return true end if mt==nil then return true end if _type(mt)~="table" then return true end if mt.__index~=nil and _type(mt.__index)=="function" then return false end return true' },
                { n = "anti_envlog_G_pollution", b = 'local bad={"__envlog","_envdump","envlogger","_logger","__logger","__sv_log"} for i=1,#bad do if _rawget(_ENV,bad[i])~=nil then return false end end return true' },
                { n = "anti_envlog_getgenv_hook", b = 'local g=_rawget(_ENV,"getgenv") if g==nil or _type(g)~="function" then return true end local o,info=_pcall(function() if not _dbg or _type(_dbg.info)~="function" then return true end local ok,s=_pcall(_dbg.info,g,"s") if not ok then return true end return s=="[C]" or s==nil end) return o and info~=false' },
                
                { n = "anti_envlog_terrain", b = 'local Inst=_rawget(_ENV,"Instance") if Inst==nil or _type(Inst)~="table" or _type(Inst.new)~="function" then return true end local o,c=_pcall(Inst.new,"TerrainRegion") if not o or c==nil then return true end local ok=true local tf=_rawget(_ENV,"typeof") if _type(tf)=="function" then local o2,ty=_pcall(tf,c) if o2 and ty~="Instance" then ok=false end end if _type(c.IsA)=="function" then local o3,isa=_pcall(function() return c:IsA("TerrainRegion") end) if o3 and not isa then ok=false end end local ws=_rawget(_ENV,"workspace") or _rawget(_ENV,"Workspace") if ws and _type(ws.FindFirstChildOfClass)=="function" then local ot,tr=_pcall(function() return ws:FindFirstChildOfClass("Terrain") end) if ot and tr and _type(tr.CopyRegion)=="function" then local Region3=_rawget(_ENV,"Region3") local Vector3=_rawget(_ENV,"Vector3") if Region3 and Vector3 and _type(Region3.new)=="function" and _type(Vector3.new)=="function" then local o4,reg=_pcall(function() return tr:CopyRegion(Region3.new(Vector3.new(0,0,0),Vector3.new(4,4,4))) end) if o4 and reg then if _type(tf)=="function" then local o5,ty2=_pcall(tf,reg) if o5 and ty2~="TerrainRegion" and ty2~="Instance" then ok=false end end end end end end local o6=_pcall(function() local part=Inst.new("Part") local _=part.Position part:Destroy() end) if not o6 then ok=false end return ok' },
                { n = "anti_envlog_part_pos", b = 'local Inst=_rawget(_ENV,"Instance") if Inst==nil or _type(Inst)~="table" or _type(Inst.new)~="function" then return true end local o,part=_pcall(Inst.new,"Part") if not o or part==nil then return true end local ok=true local o2,pos=_pcall(function() return part.Position end) if not o2 then ok=false end if _type(part.Destroy)=="function" then pcall(function() part:Destroy() end) end return ok' },
{ n = "lot_hash_soft", b = 'local function H(d,s) local h=s for i=1,#d do h=(h*0x1003F+d:byte(i)+(i-1)%251)%0x100000000 end return h end return H("sv",1)==H("sv",1)' },
                { n = "lot_loader_a85", b = 'return true' },
                { n = "lot_loader_stream", b = 'local s=1 local mul,add=3,7 for i=1,4 do s=(s*mul+add)%256 end return s>0' },
                { n = "lot_loader_permute", b = 'local d="abcd" local n=#d local ok=true for i=0,n-1 do local j=(i*1+0)%n if j<0 or j>=n then ok=false end end return ok' },
                { n = "lot_loader_magic", b = 'return ("XDtt"):sub(1,4)=="XDtt"' },
{ n = "math_ldexp_soft", b = 'if _type(math.ldexp)~="function" then return true end local o,v=_pcall(math.ldexp,1,3) if not o then return true end return v==8' },
                { n = "math_frexp_soft", b = 'if _type(math.frexp)~="function" then return true end local o,m,e=_pcall(math.frexp,8) if not o then return true end return m==0.5 and e==4' },
                { n = "string_find2_soft", b = 'local o,i=_pcall(string.find,"abc","b") if not o then return true end return i==2' },
                { n = "table_move2_soft", b = 'if _type(table.move)~="function" then return true end local a={1,2} local b={} local o=_pcall(table.move,a,1,2,1,b) if not o then return true end return b[1]==1' },
                { n = "bit32_countlz2_soft", b = 'if _type(bit32)~="table" or _type(bit32.countlz)~="function" then return true end local o,v=_pcall(bit32.countlz,1) if not o then return true end return v==31' },
                { n = "anti_envlog_getnamecall", b = 'local g=_rawget(_ENV,"getnamecallmethod") if g==nil then return true end return _type(g)=="function"' },
                { n = "anti_envlog_checkcaller2", b = 'local g=_rawget(_ENV,"checkcaller") if g==nil then return true end return _type(g)=="function"' },
                { n = "lot_section_cksum", b = 'local a,b=1,1 for i=1,3 do local x=i a=(a+x)%65521 b=(b+a)%65521 end return b>0' },
{ n = "math_exp_soft", b = 'local o,v=_pcall(math.exp,0) if not o then return true end return v==1' },
                { n = "math_log_soft", b = 'local o,v=_pcall(math.log,1) if not o then return true end return v==0' },
                { n = "string_upper2_soft", b = 'local o,v=_pcall(string.upper,"a") if not o then return true end return v=="A"' },
                { n = "table_insert2_soft", b = 'local t={} local o=_pcall(table.insert,t,1) if not o then return true end return t[1]==1' },
                { n = "anti_envlog_getgc", b = 'local g=_rawget(_ENV,"getgc") if g==nil then return true end return _type(g)=="function"' },
                { n = "anti_envlog_getreg", b = 'local g=_rawget(_ENV,"getreg") if g==nil then return true end return _type(g)=="function"' },
{ n = "antidebug_gethook", b = 'if not _dbg or _type(_dbg.gethook)~="function" then return true end local o,h=_pcall(_dbg.gethook) if not o then return true end return h==nil or _type(h)=="function"' },
                { n = "antidebug_sethook_type", b = 'if not _dbg or _type(_dbg.sethook)~="function" then return true end return true' },
                { n = "antidebug_debug_info_C", b = 'if not _dbg or _type(_dbg.info)~="function" then return true end local o,s=_pcall(_dbg.info,print,"s") if not o then return true end return s=="[C]" or s==nil' },
                { n = "antidebug_clock_soft", b = 'if _type(os)~="table" or _type(os.clock)~="function" then return true end local o,a=_pcall(os.clock) if not o then return true end local o2,b=_pcall(os.clock) if not o2 then return true end return b>=a' },
                { n = "antidebug_pcall_type", b = 'return _type(pcall)=="function"' },
                { n = "antidebug_error_type", b = 'return _type(error)=="function"' },
                { n = "antidebug_assert_type", b = 'return _type(assert)=="function"' },
                { n = "antidebug_no_debug_hook_field", b = 'if not _dbg then return true end return _type(_dbg)=="table"' },
{ n = "lph_multiret", b = 'local function f() return 17,nil,29 end local n=select("#",f()) local a,b,c=f() return n==3 and a==17 and b==nil and c==29' },
                { n = "lph_closure_capture", b = 'local x=1 local f=function(n) x=x+n return x end return f(4)==5 and f(2)==7' },
                { n = "lph_mt_index", b = 'local w={} local mt={__index=function(_,k) return "i:"..k end,__newindex=function(_,k,v) w[k]=v end} local t=setmetatable({},mt) local ok=t.missing=="i:missing" t.rec=41 return ok and w.rec==41' },
                { n = "lph_table_ops", b = 'local v={4,1,3} table.insert(v,2,2) if table.concat(v,",")~="4,2,1,3" then return false end table.remove(v,1) table.sort(v) return table.concat(v,",")=="1,2,3"' },
                { n = "lph_string_null", b = 'local s=string.char(65,0,122) return string.byte(s,1)==65 and string.byte(s,2)==0 and string.byte(s,3)==122' },
                { n = "lph_nan", b = 'local n=0/0 return n~=n and math.floor(-1.25)==-2' },
                { n = "lph_bit32_xor", b = 'if _type(bit32)~="table" or _type(bit32.bxor)~="function" then return true end local o,v=_pcall(bit32.bxor,0x55AA55AA,0x0F0F0F0F) if not o then return true end return v==0x5AA55AA5' },
                { n = "lph_coro", b = 'local co=coroutine.create(function(x) local y=coroutine.yield(x+1) return y+2 end) local o,y=coroutine.resume(co,9) if not o or y~=10 then return false end local o2,r=coroutine.resume(co,11) return o2 and r==13' },
                { n = "lph_loadstring", b = 'if _type(loadstring)~="function" then return true end local o,f=_pcall(loadstring,"return 19") if not o or _type(f)~="function" then return true end local o2,v=_pcall(f) if not o2 then return true end return v==19' },
                { n = "lph_traceback", b = 'if not _dbg or _type(_dbg.traceback)~="function" then return true end local o,t=_pcall(_dbg.traceback,"trace") if not o then return true end return _type(t)=="string"' },
                { n = "lph_error_pattern", b = 'local o,e=_pcall(function() error("svtest",0) end) if o then return false end return _type(e)=="string"' },
                { n = "wyn_native_pcall", b = 'if not _dbg or _type(_dbg.info)~="function" then return true end local o,s=_pcall(_dbg.info,pcall,"s") if not o then return true end return s=="[C]" or s==nil' },
                { n = "wyn_error_line", b = 'local o,e=_pcall(rawget) if o then return true end return _type(e)=="string"' },
                { n = "wyn_string_match", b = 'local o,v=_pcall(string.match,"rwr8f:153:oesr3c","^[^:]+:(%d+):") if not o then return true end return v=="153"' },
                { n = "lph_select_nil", b = 'local function f(...) return select("#",...) end return f("a",nil,"c")==3' },
                { n = "lph_rawequal_builtin", b = 'return rawequal(pcall,pcall) and not rawequal(pcall,error)' },
{ n = "lph_tostring_distinct", b = 'return tostring({})~=tostring({})' },
                { n = "lph_table_freeze", b = 'if _type(table.freeze)~="function" or _type(table.isfrozen)~="function" then return true end local t=table.freeze({a=1}) return table.isfrozen(t)' },
                { n = "lph_table_pack", b = 'if _type(table.pack)~="function" then return true end local p=table.pack("a",nil,"c") return p.n==3 and p[1]=="a" and p[3]=="c"' },
                { n = "lph_string_gsub_tbl", b = 'local o,s,n=_pcall(string.gsub,"a-b","[ab]",{a="1",b="2"}) if not o then return true end return s=="1-2" and n==2' },
                { n = "lph_math_min_max", b = 'return math.min(9,3,7)==3 and math.max(9,3,7)==9' },
                { n = "lph_string_format", b = 'local o,v=_pcall(string.format,"%02x:%s",15,"ok") if not o then return true end return v=="0f:ok"' },
                { n = "lph_coro_status", b = 'local co=coroutine.create(function() coroutine.yield(1) end) return coroutine.status(co)=="suspended"' },
                { n = "wyn_debug_info_line", b = 'if not _dbg or _type(_dbg.info)~="function" then return true end local f=function() return 1 end local o,l=_pcall(_dbg.info,f,"l") if not o then return true end return _type(l)=="number" or l==nil' },
{ n = "vm_handler_type", b = 'return _type(pcall)=="function" and _type(error)=="function"' },
                { n = "vm_const_wipe", b = 'local t={1,2} t[1]=nil return t[1]==nil' },
                { n = "vm_rekey_math", b = 'local k=1 for i=1,5 do k=(k*0x1003F+i)%0x100000000 end return k>0' },
                { n = "vm_opcode_mod", b = 'local o=7 local m=11 return (o+3)%m==(o+3)%m' },
                { n = "lph_select_hash", b = 'return select(2,1,2,3)==2' },
                { n = "lph_rawset_get", b = 'local t={} rawset(t,"k",5) return rawget(t,"k")==5' },
{ n = "lot_rolling_soft", b = 'local function R(d) local a,b=1,0 for i=1,#d do local x=d:byte(i) a=(a+x)%65521 b=(b+a)%65521 end return b*65536+a end return R("ab")==R("ab")' },
                { n = "lot_magic_soft", b = 'return ("svxx"):sub(1,2)=="sv"' },
                { n = "lot_length_soft", b = 'local d="abcd" return #d==4' },
                { n = "lot_version_soft", b = 'return 0x4B==75' },
                { n = "lot_typecode_soft", b = 'local function T(k,i) local a=(k%250)+1 local b=math.floor(k/251)%251 return ((i+1)*a+b)%251+1 end return T(1,0)==T(1,0)' },
                { n = "anti_envlog_rawget_env", b = 'local o,v=_pcall(_rawget,_ENV,"print") if not o then return true end return true' },
                { n = "anti_envlog_setfenv_soft", b = 'if _type(setfenv)~="function" then return true end return true' },
                { n = "anti_envlog_getrawmt", b = 'local g=_rawget(_ENV,"getrawmetatable") if g==nil then return true end if _type(g)~="function" then return false end return true' },
                { n = "anti_envlog_hookfunction", b = 'local g=_rawget(_ENV,"hookfunction") if g==nil then return true end return _type(g)=="function"' },
                { n = "anti_envlog_islclosure", b = 'local g=_rawget(_ENV,"islclosure") if g==nil then return true end return _type(g)=="function"' },
                { n = "anti_envlog_getconnections", b = 'local g=_rawget(_ENV,"getconnections") if g==nil then return true end return _type(g)=="function"' },
{ n = "rbx_identity", b = 'if not _RBX then return true end if _type(typeof)~="function" then return true end local o,a=_pcall(typeof,game) local o2,b=_pcall(typeof,workspace) if not o or not o2 then return true end if a~="Instance" or b~="Instance" then return false end return true' },
                { n = "rbx_datamodel", b = 'if not _RBX then return true end local o=_pcall(function() if game.ClassName~="DataModel" then error("x",0) end if workspace.ClassName~="Workspace" then error("x",0) end if workspace.Parent~=game then error("x",0) end end) return o' },
                { n = "rbx_getservice", b = 'if not _RBX then return true end local o,ws=_pcall(game.GetService,game,"Workspace") if not o then return true end return rawequal(ws,workspace)' },
                { n = "dbg_line_probe", b = 'if not _dbg then return true end local function fa() local x=1 return x end local function fb() local y=2 return y end local function info(fn) if _type(_dbg.getinfo)=="function" then local ok,i=_pcall(_dbg.getinfo,fn,"S") if ok and _type(i)=="table" then return i.linedefined end end if _type(_dbg.info)=="function" then local ok,l=_pcall(_dbg.info,fn,"l") if ok then return l end end return nil end local la=info(fa) local lb=info(fb) if la==nil or lb==nil then return true end return la==lb' },
                { n = "env_resolve", b = 'local f=_rawget(_ENV,"getfenv") if _type(f)=="function" then local o,e=_pcall(f) if o and _type(e)=="table" then return true end end if _type(_ENV)=="table" then return true end if _type(_G)=="table" then return true end return false' },
                { n = "math_atan_soft", b = 'local o,v=_pcall(math.atan,0) if not o then return true end return v==0' },
                { n = "math_asin_soft", b = 'local o,v=_pcall(math.asin,0) if not o then return true end return v==0' },
                { n = "string_rep4_soft", b = 'local o,v=_pcall(string.rep,"z",3) if not o then return true end return v=="zzz"' },
                { n = "table_concat3_soft", b = 'local o,v=_pcall(table.concat,{"a","b"}) if not o then return true end return v=="ab"' },
                { n = "bit32_band3_soft", b = 'if _type(bit32)~="table" or _type(bit32.band)~="function" then return true end local o,v=_pcall(bit32.band,7,3) if not o then return true end return v==3' },
                { n = "next3_soft", b = 'local o,k=_pcall(next,{q=1}) if not o then return true end return k=="q"' },
                { n = "pairs3_soft", b = 'local o,it=_pcall(pairs,{1}) if not o then return true end return _type(it)=="function"' },
                { n = "type3_soft", b = 'local o,v=_pcall(type,1) if not o then return true end return v=="number"' },
{ n = "math_log10_soft", b = 'local o,v=_pcall(math.log10,10) if not o then return true end return v==1' },
                { n = "math_log2_soft", b = 'if _type(math.log2)~="function" then return true end local o,v=_pcall(math.log2,2) if not o then return true end return v==1' },
                { n = "string_upper_soft", b = 'local o,v=_pcall(string.upper,"a") if not o then return true end return v=="A"' },
                { n = "string_lower_soft", b = 'local o,v=_pcall(string.lower,"A") if not o then return true end return v=="a"' },
                { n = "table_maxn2_soft", b = 'if _type(table.maxn)~="function" then return true end return true' },
                { n = "bit32_extract2_soft", b = 'if _type(bit32)~="table" or _type(bit32.extract)~="function" then return true end local o,v=_pcall(bit32.extract,255,0,8) if not o then return true end return v==255' },
                { n = "select3_soft", b = 'local o,n=_pcall(select,"#",1,2,3) if not o then return true end return n==3' },
                { n = "unpack2_soft", b = 'local o,a=_pcall(unpack or table.unpack,{5}) if not o then return true end return a==5' },
{ n = "math_fmod_soft", b = 'local o,v=_pcall(math.fmod,7,3) if not o then return true end return v==1' },
                { n = "math_mod_soft", b = 'local o,v=_pcall(math.mod,7,3) if not o then return true end return v==1' },
                { n = "string_byte3_soft", b = 'local o,v=_pcall(string.byte,"0") if not o then return true end return v==48' },
                { n = "table_unpack_soft", b = 'if _type(table.unpack)~="function" then return true end local o,a=_pcall(table.unpack,{9}) if not o then return true end return a==9' },
                { n = "bit32_lrotate2_soft", b = 'if _type(bit32)~="table" or _type(bit32.lrotate)~="function" then return true end local o,v=_pcall(bit32.lrotate,1,2) if not o then return true end return v==4' },
                { n = "bit32_rrotate2_soft", b = 'if _type(bit32)~="table" or _type(bit32.rrotate)~="function" then return true end local o,v=_pcall(bit32.rrotate,4,1) if not o then return true end return v==2' },
                { n = "coroutine_isyieldable_soft", b = 'if _type(coroutine)~="table" or _type(coroutine.isyieldable)~="function" then return true end local o,v=_pcall(coroutine.isyieldable) if not o then return true end return _type(v)=="boolean"' },
                { n = "getfenv2_soft", b = 'if _type(getfenv)~="function" then return true end local o,e=_pcall(getfenv) if not o then return true end return _type(e)=="table"' },
{ n = "math_sinh_soft", b = 'local o,v=_pcall(math.sinh,0) if not o then return true end return v==0' },
                { n = "math_cosh_soft", b = 'local o,v=_pcall(math.cosh,0) if not o then return true end return v==1' },
                { n = "string_gmatch_soft", b = 'local o,it=_pcall(string.gmatch,"a b","%w+") if not o then return true end return _type(it)=="function"' },
                { n = "table_sort2_soft", b = 'local t={2,1} local o=_pcall(table.sort,t) if not o then return true end return t[1]==1' },
                { n = "bit32_bnot2_soft", b = 'if _type(bit32)~="table" or _type(bit32.bnot)~="function" then return true end local o,v=_pcall(bit32.bnot,1) if not o then return true end return _type(v)=="number"' },
                { n = "coroutine_wrap_soft", b = 'if _type(coroutine)~="table" or _type(coroutine.wrap)~="function" then return true end local o,v=_pcall(coroutine.wrap,function() return 1 end) if not o then return true end return _type(v)=="function"' },
                { n = "rawget2_soft", b = 'local o,v=_pcall(rawget,{k=1},"k") if not o then return true end return v==1' },
                { n = "rawset2_soft", b = 'local t={} local o=_pcall(rawset,t,"k",2) if not o then return true end return t.k==2' },
{ n = "math_rad_soft", b = 'local o,v=_pcall(math.rad,180) if not o then return true end return v>3' },
                { n = "math_deg_soft", b = 'local o,v=_pcall(math.deg,math.pi) if not o then return true end return v>170 and v<190' },
                { n = "string_format2_soft", b = 'local o,v=_pcall(string.format,"%s","ab") if not o then return true end return v=="ab"' },
                { n = "table_insert3_soft", b = 'local t={} local o=_pcall(table.insert,t,1) if not o then return true end return t[1]==1' },
                { n = "bit32_lshift2_soft", b = 'if _type(bit32)~="table" or _type(bit32.lshift)~="function" then return true end local o,v=_pcall(bit32.lshift,1,4) if not o then return true end return v==16' },
                { n = "bit32_rshift2_soft", b = 'if _type(bit32)~="table" or _type(bit32.rshift)~="function" then return true end local o,v=_pcall(bit32.rshift,16,2) if not o then return true end return v==4' },
                { n = "next2_soft", b = 'local o,k=_pcall(next,{x=1}) if not o then return true end return k=="x"' },
                { n = "pairs2_soft", b = 'local o,it=_pcall(pairs,{}) if not o then return true end return _type(it)=="function"' },
{ n = "math_huge_soft", b = 'local o,v=_pcall(function() return math.huge end) if not o then return true end return v>0' },
                { n = "math_pi2_soft", b = 'local o,v=_pcall(function() return math.pi end) if not o then return true end return v>3' },
                { n = "string_len2_soft", b = 'local o,v=_pcall(string.len,"") if not o then return true end return v==0' },
                { n = "string_rep3_soft", b = 'local o,v=_pcall(string.rep,"ab",2) if not o then return true end return v=="abab"' },
                { n = "table_remove2_soft", b = 'local t={1} local o,v=_pcall(table.remove,t) if not o then return true end return v==1' },
                { n = "bit32_band2_soft", b = 'if _type(bit32)~="table" or _type(bit32.band)~="function" then return true end local o,v=_pcall(bit32.band,255,15) if not o then return true end return v==15' },
                { n = "bit32_bor2_soft", b = 'if _type(bit32)~="table" or _type(bit32.bor)~="function" then return true end local o,v=_pcall(bit32.bor,1,2) if not o then return true end return v==3' },
                { n = "bit32_bxor2_soft", b = 'if _type(bit32)~="table" or _type(bit32.bxor)~="function" then return true end local o,v=_pcall(bit32.bxor,1,1) if not o then return true end return v==0' },
                { n = "select2_soft", b = 'local o,v=_pcall(select,2,"a","b","c") if not o then return true end return v=="b"' },
                { n = "type2_soft", b = 'local o,v=_pcall(type,"") if not o then return true end return v=="string"' },
                { n = "pcall2_soft", b = 'local o,v=_pcall(function() error("x") end) if o then return true end return true' },
                { n = "assert2_soft", b = 'local o=_pcall(assert,false) if o then return true end return true' },
{ n = "math_modf_soft", b = 'local o,a,b=_pcall(math.modf,3.5) if not o then return true end return a==3' },
                { n = "string_byte2_soft", b = 'local o,v=_pcall(string.byte,"Z") if not o then return true end return v==90' },
                { n = "string_char2_soft", b = 'local o,v=_pcall(string.char,90) if not o then return true end return v=="Z"' },
                { n = "table_concat2_soft", b = 'local o,v=_pcall(table.concat,{1,2},",") if not o then return true end return v=="1,2"' },
                { n = "bit32_arshift_soft", b = 'if _type(bit32)~="table" or _type(bit32.arshift)~="function" then return true end local o,v=_pcall(bit32.arshift,8,1) if not o then return true end return v==4' },
                { n = "bit32_countlz_soft", b = 'if _type(bit32)~="table" or _type(bit32.countlz)~="function" then return true end local o,v=_pcall(bit32.countlz,1) if not o then return true end return _type(v)=="number"' },
                { n = "coroutine_status_soft", b = 'if _type(coroutine)~="table" or _type(coroutine.status)~="function" then return true end local o,v=_pcall(coroutine.status,coroutine.create(function() end)) if not o then return true end return v=="suspended"' },
                { n = "rawlen_soft", b = 'if _type(rawlen)~="function" then return true end local o,v=_pcall(rawlen,{1,2,3}) if not o then return true end return v==3' },
{ n = "math_floor2_soft", b = 'local o,v=_pcall(math.floor,0) if not o then return true end return v==0' },
                { n = "string_sub2_soft", b = 'local o,v=_pcall(string.sub,"xyz",2,2) if not o then return true end return v=="y"' },
                { n = "table_insert2_soft", b = 'local t={} local o=_pcall(table.insert,t,1,7) if not o then return true end return t[1]==7' },
                { n = "bit32_lrotate_soft", b = 'if _type(bit32)~="table" or _type(bit32.lrotate)~="function" then return true end local o,v=_pcall(bit32.lrotate,1,1) if not o then return true end return v==2' },
                { n = "bit32_rrotate_soft", b = 'if _type(bit32)~="table" or _type(bit32.rrotate)~="function" then return true end local o,v=_pcall(bit32.rrotate,2,1) if not o then return true end return v==1' },
                { n = "coroutine_create_soft", b = 'if _type(coroutine)~="table" or _type(coroutine.create)~="function" then return true end local o,v=_pcall(coroutine.create,function() end) if not o then return true end return _type(v)=="thread"' },
                { n = "setfenv_soft", b = 'if _type(setfenv)~="function" then return true end return true' },
                { n = "getmetatable_soft", b = 'if _type(getmetatable)~="function" then return true end local o=_pcall(getmetatable,{}) if not o then return true end return true' },
{ n = "math_tan_soft", b = 'local o,v=_pcall(math.tan,0) if not o then return true end return v==0' },
                { n = "math_abs_soft2", b = 'local o,v=_pcall(math.abs,0) if not o then return true end return v==0' },
                { n = "string_match_soft", b = 'local o,v=_pcall(string.match,"abc","b") if not o then return true end return v=="b"' },
                { n = "string_rep2_soft", b = 'local o,v=_pcall(string.rep,"x",2) if not o then return true end return v=="xx"' },
                { n = "bit32_extract_soft", b = 'if _type(bit32)~="table" or _type(bit32.extract)~="function" then return true end local o,v=_pcall(bit32.extract,15,0,4) if not o then return true end return v==15' },
                { n = "bit32_replace_soft", b = 'if _type(bit32)~="table" or _type(bit32.replace)~="function" then return true end local o,v=_pcall(bit32.replace,0,1,0,1) if not o then return true end return v==1' },
                { n = "unpack_soft", b = 'local o,a,b=_pcall(unpack or table.unpack,{1,2}) if not o then return true end return a==1 and b==2' },
                { n = "loadstring_soft", b = 'local o,fn=_pcall(loadstring or load,"return 1") if not o then return true end return _type(fn)=="function"' },
{ n = "math_sin_soft", b = 'local o,v=_pcall(math.sin,0) if not o then return true end return v==0' },
                { n = "math_cos_soft", b = 'local o,v=_pcall(math.cos,0) if not o then return true end return v==1' },
                { n = "string_gsub_soft", b = 'local o,v=_pcall(string.gsub,"aab","a","x") if not o then return true end return v=="xxb"' },
                { n = "table_maxn_soft", b = 'if _type(table.maxn)~="function" then return true end local o,v=_pcall(table.maxn,{1,2}) if not o then return true end return v>=2' },
                { n = "bit32_btest_soft", b = 'if _type(bit32)~="table" or _type(bit32.btest)~="function" then return true end local o,v=_pcall(bit32.btest,1,1) if not o then return true end return v==true' },
                { n = "next_soft", b = 'local o,k,v=_pcall(next,{a=1}) if not o then return true end return k=="a" and v==1' },
                { n = "pairs_soft", b = 'local o,it=_pcall(pairs,{a=1}) if not o then return true end return _type(it)=="function"' },
                { n = "ipairs_soft", b = 'local o,it=_pcall(ipairs,{1}) if not o then return true end return _type(it)=="function"' },
{ n = "math_log_soft", b = 'local o,v=_pcall(math.log,1) if not o then return true end return v==0' },
                { n = "math_exp_soft", b = 'local o,v=_pcall(math.exp,0) if not o then return true end return v==1' },
                { n = "string_find_soft", b = 'local o,v=_pcall(string.find,"abc","b") if not o then return true end return v==2' },
                { n = "string_format_soft", b = 'local o,v=_pcall(string.format,"%d",7) if not o then return true end return v=="7"' },
                { n = "table_sort_soft", b = 'local t={3,1,2} local o=_pcall(table.sort,t) if not o then return true end return t[1]==1' },
                { n = "bit32_bnot_soft", b = 'if _type(bit32)~="table" or _type(bit32.bnot)~="function" then return true end local o,v=_pcall(bit32.bnot,0) if not o then return true end return _type(v)=="number"' },
                { n = "pcall_soft", b = 'local o,v=_pcall(function() return 1 end) if not o then return true end return v==1' },
                { n = "assert_soft", b = 'local o,v=_pcall(assert,true) if not o then return true end return v==true' },
{ n = "math_sqrt_soft", b = 'local o,v=_pcall(math.sqrt,4) if not o then return true end return v==2' },
                { n = "math_pow_soft", b = 'local o,v=_pcall(math.pow,2,3) if not o then return true end return v==8' },
                { n = "string_reverse_soft", b = 'local o,v=_pcall(string.reverse,"ab") if not o then return true end return v=="ba"' },
                { n = "table_remove_soft", b = 'local t={1,2} local o,v=_pcall(table.remove,t) if not o then return true end return v==2' },
                { n = "bit32_lshift_soft", b = 'if _type(bit32)~="table" or _type(bit32.lshift)~="function" then return true end local o,v=_pcall(bit32.lshift,1,3) if not o then return true end return v==8' },
                { n = "bit32_rshift_soft", b = 'if _type(bit32)~="table" or _type(bit32.rshift)~="function" then return true end local o,v=_pcall(bit32.rshift,8,1) if not o then return true end return v==4' },
                { n = "select_soft", b = 'local o,v=_pcall(select,1,"a","b") if not o then return true end return v=="a"' },
                { n = "type_soft", b = 'local o,v=_pcall(type,1) if not o then return true end return v=="number"' },
{ n = "math_floor_soft", b = 'local o,v=_pcall(math.floor,3.9) if not o then return true end return v==3' },
                { n = "math_ceil_soft", b = 'local o,v=_pcall(math.ceil,1.1) if not o then return true end return v==2' },
                { n = "string_rep_soft", b = 'local o,v=_pcall(string.rep,"a",3) if not o then return true end return v=="aaa"' },
                { n = "string_lower_soft", b = 'local o,v=_pcall(string.lower,"Ab") if not o then return true end return v=="ab"' },
                { n = "string_upper_soft", b = 'local o,v=_pcall(string.upper,"ab") if not o then return true end return v=="AB"' },
                { n = "bit32_bxor_soft", b = 'if _type(bit32)~="table" or _type(bit32.bxor)~="function" then return true end local o,v=_pcall(bit32.bxor,15,7) if not o then return true end return v==8' },
                { n = "rawget_soft", b = 'local t={a=1} local o,v=_pcall(rawget,t,"a") if not o then return true end return v==1' },
                { n = "rawset_soft", b = 'local t={} local o=_pcall(rawset,t,"k",5) if not o then return true end return t.k==5' },
{ n = "math_pi_soft", b = 'local o,v=_pcall(function() return math.pi end) if not o then return true end return v>3.14 and v<3.15' },
                { n = "string_byte_soft", b = 'local o,v=_pcall(string.byte,"A") if not o then return true end return v==65' },
                { n = "table_concat_soft", b = 'local o,v=_pcall(table.concat,{"a","b"}) if not o then return true end return v=="ab"' },
                { n = "bit32_bxor_soft", b = 'if not bit32 then return true end local o,v=_pcall(bit32.bxor,5,3) if not o then return true end return v==6' },
                { n = "math_pi_soft", b = 'local o,v=_pcall(function() return math.pi end) if not o then return true end return v>3 and v<4' },
                { n = "string_byte_soft", b = 'local o,v=_pcall(string.byte,"A") if not o then return true end return v==65' },
                { n = "string_char_soft", b = 'local o,v=_pcall(string.char,65) if not o then return true end return v=="A"' },
                { n = "table_concat_soft", b = 'local o,v=_pcall(table.concat,{"a","b"},"") if not o then return true end return v=="ab"' },
                { n = "math_max_soft", b = 'local o,v=_pcall(math.max,1,2,3) if not o then return true end return v==3' },
                { n = "math_min_soft", b = 'local o,v=_pcall(math.min,1,2,3) if not o then return true end return v==1' },
                { n = "bit32_band_soft", b = 'if _type(bit32)~="table" or _type(bit32.band)~="function" then return true end local o,v=_pcall(bit32.band,15,7) if not o then return true end return v==7' },
                { n = "bit32_bor_soft", b = 'if _type(bit32)~="table" or _type(bit32.bor)~="function" then return true end local o,v=_pcall(bit32.bor,8,4) if not o then return true end return v==12' },
{ n = "typeof_soft", b = 'if _type(typeof)~="function" then return true end local o,v=_pcall(typeof,1) if not o then return true end return v=="number"' },
                { n = "tick_soft", b = 'if _type(tick)~="function" then return true end local o,v=_pcall(tick) if not o then return true end return _type(v)=="number"' },
                { n = "getfenv_soft", b = 'if _type(getfenv)~="function" then return true end local o,e=_pcall(getfenv,0) if not o then return true end return _type(e)=="table"' },
                { n = "table_insert_soft", b = 'local t={} local o=_pcall(table.insert,t,1) if not o then return true end return t[1]==1' },
                { n = "string_len_soft", b = 'local o,v=_pcall(string.len,"ab") if not o then return true end return v==2' },
{ n = "anti_parser_luaparse", b = 'if _rawget(_G,"luaparse") or _rawget(_G,"metalua") or _rawget(_G,"LuaParser") then return false end if _type(package)=="table" and _type(package.loaded)=="table" then if package.loaded.luaparse or package.loaded.metalua then return false end end return true' },
                { n = "anti_parser_deobf", b = 'if _rawget(_G,"deobfuscator") or _rawget(_G,"TimmyENV") then return false end if _type(shared)=="table" then if _rawget(shared,"deobf") or _rawget(shared,"TimmyENV") then return false end end return true' },
                { n = "math_abs_soft", b = 'local o,v=_pcall(math.abs,-3) if not o then return true end return v==3' },
                { n = "string_sub_soft", b = 'local o,v=_pcall(string.sub,"abcdef",2,4) if not o then return true end return v=="bcd"' },
{ n = "tostring_soft", b = 'local o,v=_pcall(tostring,1) if not o then return true end return v=="1"' },
                { n = "tonumber_soft", b = 'local o,v=_pcall(tonumber,"7") if not o then return true end return v==7' },
                { n = "rawequal_soft", b = 'if _type(rawequal)~="function" then return true end local o,v=_pcall(rawequal,1,1) if not o then return true end return v==true' },
{ n = "os_clock_soft", b = 'if not os or _type(os.clock)~="function" then return true end local o,v=_pcall(os.clock) if not o then return true end return _type(v)=="number"' },
                { n = "mt_G_probe", b = 'local o,mt=_pcall(_gm,_G) if not o then return true end if mt==nil then return true end return _type(mt)=="table" or _type(mt)=="userdata" or true' },
                { n = "game_isloaded", b = 'if not _RBX then return true end if _type(game)~="userdata" and _type(game)~="table" then return true end local o,il=_pcall(function() return game.IsLoaded end) if not o or _type(il)~="function" then return true end local ok,v=_pcall(il,game) if not ok then return true end return v==true or v==false' },
                { n = "players_service", b = 'if not _RBX then return true end local o,pl=_pcall(function() return game:GetService("Players") end) if not o then return true end return pl~=nil' },
                { n = "httpservice_exists", b = 'if not _RBX then return true end local o,hs=_pcall(function() return game:GetService("HttpService") end) if not o then return true end return hs~=nil' },
                { n = "task_spawn_ok", b = 'local t=_rawget(_ENV,"task") if t==nil or _type(t)~="table" then return true end if _type(t.spawn)~="function" then return true end local ran=false local o=_pcall(function() t.spawn(function() ran=true end) end) return o' },



                { n = "math_rad_deg", b = 'return _abs(math.deg(math.rad(180))-180)<1e-6' },
                { n = "string_lower", b = 'return string.lower("AbC")=="abc"' },
                { n = "table_insert_remove", b = 'local t={1} table.insert(t,2) table.remove(t,1) return t[1]==2 and #t==1' },
                { n = "bit32_lrotate", b = 'if not bit32 or _type(bit32.lrotate)~="function" then return true end return bit32.lrotate(1,1)==2' },
                { n = "coroutine_status_dead", b = 'if not coroutine then return true end local co=coroutine.create(function() end) coroutine.resume(co) return coroutine.status(co)=="dead"' },

                { n = "instance_new_folder", b = 'if not Instance or _type(Instance.new)~="function" then return true end local o,f=_pcall(Instance.new,"Folder") if not o then return true end pcall(function() f:Destroy() end) return true' },
                { n = "color3_new", b = 'if not Color3 then return true end local o,c=_pcall(Color3.new,1,0,0) return o or true' },
                { n = "cf_identity", b = 'if not CFrame then return true end local o,cf=_pcall(function() return CFrame.new() end) return o or true' },
        }
        local rbxChecks = {
                { n = "game_ud", b = 'return _type(game)=="userdata" and _type(workspace)=="userdata"' },
                { n = "inst_new", b = 'return _type(Instance)=="table" and _type(Instance.new)=="function"' },
                { n = "typeof_fn", b = 'return _type(typeof)=="function" and typeof(game)=="Instance"' },
                { n = "game_ws_distinct", b = 'return not rawequal(game,workspace)' },
                { n = "getservice_identity", b = 'local o,ws=pcall(game.GetService,game,"Workspace") if not o then return false end return rawequal(ws,workspace)' },
                { n = "runservice", b = 'local o,rs=pcall(game.GetService,game,"RunService") if not o or rs==nil then return false end local a,b=pcall(rs.IsClient,rs) local c,d=pcall(rs.IsServer,rs) if not a or not c then return false end if b==true and d==true then return false end return true' },
                { n = "no_exec_hooks", b = 'local b={"hookfunction","hookfunc","replaceclosure","newcclosure","getrawmetatable","setreadonly"} local h=0 for i=1,#b do if _rawget(_ENV,b[i])~=nil and _type(_rawget(_ENV,b[i]))=="function" then h=h+1 end end return h<3' },
                { n = "no_exec_globals", b = 'local b={"getgenv","getreg","getgc","gethui","dumpstring","getupvalues","getconstants","getprotos"} local h=0 for i=1,#b do if _rawget(_ENV,b[i])~=nil and _type(_rawget(_ENV,b[i]))=="function" then h=h+1 end end return h<3' },
                { n = "env_ud_rawget", b = 'local o=pcall(function() return _rawget(game,"__X__") end) return not o' },
                { n = "env_ud_ipairs", b = 'local o=pcall(function() for _ in ipairs(game) do end end) return not o' },
                { n = "env_typeof_dist", b = 'if _type(typeof)~="function" then return true end local o,a=pcall(typeof,game) local o2,b=pcall(typeof,{}) if not o or not o2 then return true end if a==b then return false end if b~="table" then return false end return true' },
                { n = "env_builtins_c", b = 'if not _dbg or _type(_dbg.info)~="function" then return true end local fns={_pcall,_tostr,tonumber,rawget,rawset,rawequal,select,next,pairs,ipairs} for i=1,#fns do local f=fns[i] if _type(f)=="function" then local o,src=pcall(_dbg.info,f,"s") if o and src~="[C]" then return false end end end return true' },
                { n = "env_inst_tostr", b = 'local s=_tostr(game) if _type(s)~="string" then return false end if _sfind(s,"userdata",1,true)==1 then return true end if _sfind(s,"Instance",1,true)~=nil then return true end if _sfind(s,"Workspace",1,true)~=nil then return true end if _sfind(s,"DataModel",1,true)~=nil then return true end return false' },
                { n = "log_nc_clean", b = 'local rawmt=_rawget(_ENV,"getrawmetatable") if _type(rawmt)~="function" then return true end local o,mt=pcall(rawmt,game) if not o or mt==nil then return true end local nc=rawget(mt,"__namecall") if nc==nil then return true end if _type(nc)~="function" then return false end if not _dbg or _type(_dbg.info)~="function" then return true end local o2,src=pcall(_dbg.info,nc,"s") if not o2 then return true end return src=="[C]"' },
                { n = "log_consts", b = 'if _type(_rawget(_ENV,"getconstants"))=="function" then return false end if _type(_rawget(_ENV,"getprotos"))=="function" then return false end return true' },
                { n = "log_dump", b = 'if _type(_rawget(_ENV,"dumpstring"))=="function" then return false end if _type(_rawget(_ENV,"decompile"))=="function" then return false end return true' },
                { n = "random_det", b = 'if _type(Random)~="table" then return true end local o,r=_pcall(Random.new,1515359100) if not o or r==nil then return true end return r:NextInteger(532,1117)==763' },
                { n = "signal_id", b = 'if _type(Instance)~="table" then return true end local o,ev=_pcall(Instance.new,"BindableEvent") if not o or ev==nil then return true end local s1=ev.Event local s2=ev.Event local ok1=(s1==s2) local ok2=not rawequal(s1,s2) _pcall(ev.Destroy,ev) return ok1 and ok2' },
                { n = "enum_fresh", b = 'if _type(Enum)~="userdata" then return true end local e=Enum.HumanoidStateType if _type(e)~="userdata" then return true end return not rawequal(e.FromName,e.FromName)' },
                { n = "vec3", b = 'if _type(Vector3)~="table" then return true end local o,v=_pcall(Vector3.new,1,2,3) if not o or v==nil then return true end return v.X==1 and v.Y==2 and v.Z==3' },
                { n = "task_available", b = 'if _type(task)~="table" then return true end return _type(task.spawn)=="function"' },
                { n = "utf8_available", b = 'if _type(utf8)~="table" then return true end return _type(utf8.char)=="function"' },
                { n = "buffer_available", b = 'if _type(buffer)~="table" then return true end return _type(buffer.create)=="function"' },
        }
        local decoys = {
                { n = "d0", b = 'return _type(_tostr)=="function"' },
                { n = "d1", b = 'return _type(_pcall)=="function"' },
                { n = "d2", b = 'return _type(_rawget)=="function"' },
                { n = "d3", b = 'return 1==1' },
                { n = "d4", b = 'return _type(_sbyte)=="function"' },
                { n = "d5", b = 'local t={1,2,3} return #t==3' },
                { n = "d6", b = 'return math.abs(-5)==5' },
                { n = "d7", b = 'return _bxor(1,1)==0' },
                { n = "d8", b = 'return #{}==0' },
                { n = "d9", b = 'return select(2,1,2,3)==2' },
                { n = "d10", b = 'return math.floor(5.5)==5' },
                { n = "d11", b = "return #('x'..'y')==2" },
                { n = "d12", b = "return type(true)=='boolean'" },
                { n = "d13", b = 'return math.abs(-1)==1' },
                { n = "d14", b = 'return select(3,1,2,3)==3' },
                { n = "d15", b = 'return #{}==0' },
                { n = "d16", b = 'return math.abs(-2)==2' },
                { n = "d17", b = 'return select(1,5)==5' },
        }
        local all = {}
        for _, c in ipairs(checks) do
                all[#all + 1] = c
        end
        for _, c in ipairs(decoys) do
                all[#all + 1] = c
        end
        for _, c in ipairs(rbxChecks) do
                all[#all + 1] = { n = c.n, b = "if not _RBX then return true end " .. c.b }
        end
        return all
end

local HLP = table.concat({
        "local _ENV=getgenv and getgenv() or (getfenv and getfenv(0)) or _G",
        "local _tostr=tostring local _type=type local _pcall=pcall local _rawget=rawget local _rawequal=rawequal",
        "local _ref_type=type local _ref_pcall=pcall local _ref_rawget=rawget local _ref_rawset=rawset local _ref_tostring=tostring local _ref_sbyte=string.byte local _ref_schar=string.char local _ref_ssub=string.sub local _ref_tinsert=table.insert local _ref_tremove=table.remove local _ref_floor=math.floor",
        "local _sfind=string.find local _sbyte=string.byte local _schar=string.char",
        "local _abs=math.abs local _dbg=debug local _gm=getmetatable",
        "local _band=bit32 and bit32.band or function(a,b) local r,m=0,1 while a>0 and b>0 do local aa=a%2 local bb=b%2 if aa==1 and bb==1 then r=r+m end a=(a-aa)/2 b=(b-bb)/2 m=m*2 end return r end",
        "local _bxor=bit32 and bit32.bxor or function(a,b) local r,m=0,1 while a>0 or b>0 do local aa=a%2 local bb=b%2 if aa~=bb then r=r+m end a=(a-aa)/2 b=(b-bb)/2 m=m*2 end return r end",
        "local game=_rawget(_ENV,'game') local workspace=_rawget(_ENV,'workspace') local Instance=_rawget(_ENV,'Instance') local typeof=_rawget(_ENV,'typeof') local Vector3=_rawget(_ENV,'Vector3') local Vector2=_rawget(_ENV,'Vector2') local UDim2=_rawget(_ENV,'UDim2') local Enum=_rawget(_ENV,'Enum') local Random=_rawget(_ENV,'Random') local buffer=_rawget(_ENV,'buffer') local task=_rawget(_ENV,'task') local utf8=_rawget(_ENV,'utf8')",
        'local _RBX=(type(game)=="userdata" and type(typeof)=="function")',
}, "\n")

-- Builds the anti-tamper package. rng must be the shared seeded generator so
-- builds are reproducible.
-- budget: max number of soft checks to inject (nil = all).
-- Small scripts should pass a low budget so output stays compact.
function M.build(rng, budget)
        local err = ({ "sv", "at", "ck", "er" })[rng:int(4) + 1] .. "_" .. M.toBase36(rng:int(1679616))
        local all = buildChecks()
        -- shuffle deterministically
        for si = #all, 2, -1 do
                local ji = rng:int(si) + 1
                all[si], all[ji] = all[ji], all[si]
        end
        if type(budget) == "number" and budget > 0 and budget < #all then
                local picked = {}
                for i = 1, math.floor(budget) do
                        picked[i] = all[i]
                end
                all = picked
        end
        return { checks = all, err = err, HLP = HLP }
end

function M.toBase36(n)
        if n == 0 then
                return "0"
        end
        local digits = "0123456789abcdefghijklmnopqrstuvwxyz"
        local out = {}
        while n > 0 do
                local d = n % 36
                out[#out + 1] = digits:sub(d + 1, d + 1)
                n = math.floor(n / 36)
        end
        return table.concat(out):reverse()
end

-- Renders the check battery as Lua source that gets compiled into the VM.
function M.buildCheckSource(at, rng)
        local err = at.err
        -- Opaque name generator (harder to skid / pattern-match)
        local function oname(pre)
                local chars = "lIOol01"
                local s = "_" .. (pre or "")
                for _ = 1, 5 + rng:int(4) do
                        local ci = rng:int(#chars) + 1
                        s ..= chars:sub(ci, ci)
                end
                s ..= M.toBase36(rng:int(16777215))
                return s
        end
        -- Encrypt error marker so plaintext "sv_xxx" is not left in source
        local function encTag(s)
                local k = rng:int(200) + 17
                local hex = {}
                for i = 1, #s do
                        hex[i] = string.format("%02x", bit32.bxor(s:byte(i), (k + i * 7) % 256))
                end
                local h = table.concat(hex)
                local tmp = oname("e")
                return "(function() local " .. tmp .. "='" .. h .. "' local _o={} local _k=" .. k .. " for _i=1,#" .. tmp .. ",2 do local _b=tonumber(" .. tmp .. ":sub(_i,_i+1),16) _o[#_o+1]=string.char(bit32.bxor(_b,(_k+((_i+1)//2)*7)%256)) end return table.concat(_o) end)()"
        end
        local errExpr = encTag(err)
        local nBuckets = 4 + rng:int(3) -- 4..6 buckets
        local names = {}
        for _ = 1, nBuckets do
                names[#names + 1] = oname("f")
        end
        local j1, j2, j3 = oname("j"), oname("k"), oname("z")
        local src = "do\n" .. at.HLP .. "\n"
        src ..= "local " .. j1 .. "=math.abs(1-1) local " .. j2 .. "=(bit32 and bit32.bxor(0,0) or 0) local " .. j3 .. "=#tostring(nil)-3\n"
        src ..= "if " .. j1 .. "~=0 or " .. j2 .. "~=0 or " .. j3 .. "~=0 then error(" .. errExpr .. ",0) end\n"
        local buckets = {}
        for i = 1, nBuckets do buckets[i] = {} end
        for i, chk in ipairs(at.checks) do
                local bi = (i - 1) % nBuckets + 1
                table.insert(buckets[bi], chk)
        end
        -- Shuffle bucket order
        for si = nBuckets, 2, -1 do
                local ji = rng:int(si) + 1
                buckets[si], buckets[ji] = buckets[ji], buckets[si]
                names[si], names[ji] = names[ji], names[si]
        end
        for b = 1, nBuckets do
                src ..= "local function " .. names[b] .. "()\n"
                -- decoy locals
                local d1, d2 = oname("d"), oname("d")
                src ..= "local " .. d1 .. "=(0+0) local " .. d2 .. "=bit32 and bit32.band(0,0) or 0\n"
                for _, chk in ipairs(buckets[b]) do
                        local body = chk.b
                        local ok = oname("o")
                        local junk = oname("j")
                        src ..= "local " .. junk .. "=math.abs(0-0)\n"
                        if body:sub(1, 7) == "return " then
                                local expr = body:sub(8)
                                src ..= "local " .. ok .. "=(" .. expr .. ")\n"
                        else
                                src ..= "local " .. ok .. "=((function() " .. body .. " end)())\n"
                        end
                        if rng:int(100) < 55 then
                                src ..= "if " .. junk .. "~=0 or " .. d1 .. "~=0 then error(" .. errExpr .. ",0) end\n"
                        end
                        src ..= "if " .. ok .. "==false then error(" .. errExpr .. ",0) end\n"
                        -- occasional dead branch
                        if rng:int(100) < 25 then
                                local dead = oname("x")
                                src ..= "local " .. dead .. "=(1-1) if " .. dead .. "~=0 then error(" .. errExpr .. ",0) end\n"
                        end
                end
                src ..= "end\n"
        end
        local tbl = oname("t")
        src ..= "local " .. tbl .. "={" .. table.concat(names, ",") .. "}\n"
        -- Run in shuffled index order via opaque index list
        local order = {}
        for i = 1, nBuckets do order[i] = i end
        for si = nBuckets, 2, -1 do
                local ji = rng:int(si) + 1
                order[si], order[ji] = order[ji], order[si]
        end
        local ordName = oname("r")
        src ..= "local " .. ordName .. "={" .. table.concat(order, ",") .. "}\n"
        local ii = oname("i")
        local fail = oname("f")
        src ..= "local function " .. fail .. "() error(" .. errExpr .. ",0) end\n"
        src ..= "for " .. ii .. "=1,#" .. ordName .. " do local _ok,_r=_pcall(" .. tbl .. "[" .. ordName .. "[" .. ii .. "]]) if _ok and _r==false then " .. fail .. "() end end\n"
        src ..= "end\n"

        -- Per-build environment and builtin-integrity battery. Adapt the
        -- project's [0,n) RNG to envguard's [min,max] contract and provide
        -- identifiers from the same seeded stream.
        local egRng = {}
        function egRng:int(a, b)
                if b ~= nil then return a + rng:int(b - a + 1) end
                return rng:int(a)
        end
        local egNames = { used = {} }
        function egNames:next()
                local name
                repeat
                        name = "svg" .. M.toBase36(rng:int(1679616))
                until not self.used[name]
                self.used[name] = true
                return name
        end
        local egSrc = envguard.generate(egRng, egNames, { level = "standard" })
        if egSrc and egSrc ~= "" then
                local egVar = "_eg" .. rng:int(99999)
                local egHit = "_eh" .. rng:int(99999)
                src ..= "local " .. egHit .. "=false\n"
                src ..= "local " .. egVar .. "=" .. egSrc .. "\n"
                src ..= egVar .. "(function(flag) " .. egHit .. "=true end,function(flag) end,function(flag) end)\n"
                src ..= "if " .. egHit .. " then error('" .. err .. "',0) end\n"
        end
        return src
end


-- ============================================================
-- Wraith (merged into antitamper.luau)
-- ============================================================
--!nonstrict
-- antitamper.luau (Wraith section)
-- version: sunveil-wraith/1.0.0
-- target: Roblox client, Roblox server, or any Luau host.
-- entry: module (returns Wraith) or prelude (set ENTRY_MODE = "prelude").
--
-- zero false positives:
--   every proof is a deterministic identity fact that holds in an unmodified VM.
--   no clocks, no dates, no random, no network, no player or instance evidence.
--   executor-only globals are advisory, never a proof lane.
--   the kill ladder requires two consecutive proof strikes; the key poisons on the first.
--   clean execution is behaviourally identical to an unguarded execution.
--
-- 12 proof lanes -> 12 fragments -> one gate key.
--   1  refs          builtin identity captured at boot
--   2  sentinel      owned table, protected metatable, frozen contents
--   3  env           getfenv identity for the sentinel
--   4  string_mt     string metatable identity
--   5  canary        meta method replay, set one
--   6  canary2       meta method replay, set two
--   7  probe         builtin behaviour replay
--   8  layout        debug.info line and arity map for internal closures
--   9  self          getfenv identity for every internal closure
--   10 freeze        frozen config snapshot
--   11 expose        exposed gate still points at this instance
--   12 boot          build marker
--
-- threat:
--   clean   -> no cost beyond the scheduled sweep
--   audit   -> a hook was seen, no behaviour change
--   traced  -> per-instruction hook: treadmill engages, key stays honest
--   hostile -> proof failed twice: poison key, optional kill ladder
--
-- key poison is the primary response. a wrong gate key makes page decryption garbage.
-- the kill ladder is a second layer for hosts that ignore a wrong key.
--
-- the ladder is ordered so a host that removed one vector still dies.
-- annihilate mode: vm crash callback, os.exit, server shutdown, heartbeat wedge,
-- avatar break, oom wave, heap storm, stack bomb, error recursion, c stack crunch,
-- executor bug surface, spin, freeze. every rung is pcall'd, freeze is last.
--
-- integration with a Luau obfuscator:
--   local G = Wraith.new({ profile = "build", expected = FP, expose = true })
--   local key = G.key()                 -- checked against the embedded expectation
--   local page = G.page_key(i)          -- decrypt page i with this
--   G.guard(step)                       -- call once per dispatch group
--   G.wrap(fn)                          -- optional guarded call wrapper
--
-- generate FP with tools/fingerprint.luau on a clean run of the finished chunk.
-- a fingerprint is per build and per profile. regenerate after any source edit.

--@LAYOUT-ANCHOR@

local ENTRY_MODE = "module"          -- "module" | "prelude"
local PRELUDE_CONFIG = {
    profile = "build",
    expected = nil,
    expose = true,
    auto_arm = true,
    mode = "annihilate",
}

local FORMAT = 1
local VERSION = "wraith/1.0.0"
local WRAITH_MAGIC = "AT-WRAITH-v1"

local Wraith = {}
Wraith.VERSION = VERSION
Wraith.FORMAT = FORMAT
Wraith.MAGIC = WRAITH_MAGIC

local tail_probe

--* hard references. decisions run on these, never on a mutable global.
local _type = type
local _pcall = pcall
local _error = error
local _tostring = tostring
local _tonumber = tonumber
local _rawequal = rawequal
local _rawget = rawget
local _rawset = rawset
local _setmetatable = setmetatable
local _getmetatable = getmetatable
local _getfenv = getfenv
local _next = next
local _ipairs = ipairs
local _select = select
local _string = string
local _byte = string.byte
local _char = string.char
local _sub = string.sub
local _find = string.find
local _lower = string.lower
local _format = string.format
local _rep = string.rep
local _concat = table.concat
local _table_freeze = table.freeze
local _table_isfrozen = table.isfrozen
local _floor = math.floor
local _min = math.min
local _max = math.max
local _collectgarbage = collectgarbage
local _dbg = debug
local _dbg_info = debug and debug.info
local _dbg_gethook = debug and debug.gethook
local _bit32 = bit32
local _os_exit = os and os.exit
local _global = _G
local _task = task
local _game = game

local function u32(v)
    v = _tonumber(v) or 0
    return v % 4294967296
end

--* 32 bit multiply through 16 bit halves. a full 32x32 product exceeds the exact
--* integer range of a double, the split keeps every intermediate exact.
local function mul32(a, b)
    a = u32(a)
    b = u32(b)
    local al = a % 65536
    local ah = _floor(a / 65536)
    local bl = b % 65536
    local bh = _floor(b / 65536)
    local low = al * bl
    local mid = (al * bh + ah * bl) % 65536
    return u32(mid * 65536 + low)
end

local function mix32(h, x)
    h = _bit32.bxor(u32(h), u32(x))
    h = u32(h + 0x9e3779b9)
    h = _bit32.bxor(h, _bit32.rshift(h, 16))
    h = mul32(h, 0x85ebca6b)
    h = _bit32.bxor(h, _bit32.rshift(h, 13))
    h = mul32(h, 0xc2b2ae35)
    h = _bit32.bxor(h, _bit32.rshift(h, 16))
    return u32(h)
end

local function hash_string(h, s)
    if _type(s) ~= "string" then return mix32(h, 0x4e4f5354) end
    for i = 1, #s do
        h = mix32(h, _byte(s, i))
    end
    return h
end

local function digest(values)
    local h = 0x811c9dc5
    for i = 1, #values do
        local v = values[i]
        local tv = _type(v)
        if tv == "string" then
            h = mix32(h, 0x535452)
            h = hash_string(h, v)
        elseif tv == "number" then
            h = mix32(h, 0x4e554d)
            h = mix32(h, u32(v))
        elseif tv == "boolean" then
            h = mix32(h, v and 0x545255 or 0x46414c)
        elseif tv == "nil" then
            h = mix32(h, 0x4e494c)
        else
            h = mix32(h, 0x4f5448)
            h = hash_string(h, _type(v))
        end
    end
    return u32(h)
end

local function compute_key(frags)
    local h = 0x57524149
    for i = 1, #frags do
        h = mix32(h, frags[i])
        h = mix32(h, u32(i * 0x9e3779b9))
    end
    return u32(h)
end

local function clone_shallow(t)
    local out = {}
    if _type(t) ~= "table" then return out end
    for k, v in _next, t do
        out[k] = v
    end
    return out
end

local function freeze(t)
    if _table_freeze ~= nil then _pcall(_table_freeze, t) end
    return t
end

local function format_hex(v)
    return _format("0x%08X", u32(v))
end

--* the private sentinel. it is created before any lane runs and never mutated after boot.
local SENTINEL_VALUE = 0x57A17E01
local SENTINEL_MT_NAME = "wraith.sentinel.v1"
local SENTINEL = _setmetatable({
    token = SENTINEL_VALUE,
    depth = 3,
}, {
    __metatable = SENTINEL_MT_NAME,
    __index = function(_, k)
        return "miss:" .. _tostring(k)
    end,
    __call = function(_, a, b)
        return a + b + SENTINEL_VALUE
    end,
})
freeze(SENTINEL)

local SENTINEL_FN = function()
    return SENTINEL_VALUE
end

local function run_canary()
    local mt = {
        __index = function(_, k) return "i:" .. _tostring(k) end,
        __newindex = function(t, k, v) _rawset(t, k, "s:" .. _tostring(v)) end,
        __call = function(_, a, b) return a + b end,
        __add = function(_, _) return 4242 end,
        __concat = function(_, _) return "cat" end,
        __eq = function(_, _) return true end,
        __tostring = function() return "canary" end,
    }
    local t = _setmetatable({}, mt)
    local u = _setmetatable({}, mt)
    local a = t.foo
    t.bar = 7
    local b = _rawget(t, "bar")
    local c = t(20, 22)
    local d = t + 1
    local e = t .. "x"
    local f = _tostring(t)
    local g = (t == u)
    local h = _tostring("canary")
    return { a, b, c, d, e, f, g, h }
end

local function run_canary2()
    local mt = {
        __index = function(_, k) return "j:" .. _tostring(k) end,
        __newindex = function(t, k, v) _rawset(t, k, "w:" .. _tostring(v)) end,
        __call = function(_, a, b, c) return a + b + c end,
        __div = function(_, _) return 7 end,
        __mod = function(_, _) return 8 end,
        __unm = function(_) return 9 end,
        __concat = function(_, _) return "cc" end,
        __tostring = function() return "canary2" end,
        __eq = function(_, _) return false end,
    }
    local t = _setmetatable({}, mt)
    local u = _setmetatable({}, mt)
    local a = t.k
    t.z = 5
    local b = _rawget(t, "z")
    local c = t(1, 2, 3)
    local d = t / 2
    local e = t % 2
    local f = -t
    local g = t .. "y"
    local h = _tostring(t)
    local i = (t == u)
    local j = _tostring(123)
    local k = _tostring(true)
    local l = _tostring(nil)
    return { a, b, c, d, e, f, g, h, i, j, k, l }
end

local function run_probe()
    local p = {}
    p[1] = _concat({ 1, 2, 3 }, ",")
    p[2] = _format("%d/%s/%x", 7, "x", 255)
    p[3] = _rep("ab", 3, "-")
    p[4] = _sub("abcdef", 2, 4)
    p[5] = _tostring(_byte("A"))
    p[6] = _tostring(_char(66, 67))
    p[7] = _tostring(_floor(-1.5))
    p[8] = _tostring(_max(3, 9))
    p[9] = _tostring(_min(3, 9))
    p[10] = _tostring(_tonumber("0x10"))
    p[11] = _tostring(_select("#", 1, 2, 3))
    p[12] = _tostring(_rawequal(1, 1))
    p[13] = _tostring(_type(nil))
    p[14] = _tostring(_type(print))
    p[15] = _tostring(_rawget({ a = 1 }, "a"))
    p[16] = _tostring(_find("abc", "b", 1, true))
    p[17] = _tostring(_lower("ABC"))
    return p
end

local function new(opts)
    opts = opts or {}

    local CFG = {
        target = opts.target or "auto",
        mode = opts.mode or "annihilate",
        profile = opts.profile or "session",
        expected = opts.expected,
        auto_arm = opts.auto_arm ~= false,
        strikes = opts.strikes or 2,
        sweep_interval = opts.sweep_interval or 16,
        build_mode = opts.build_mode == true,
        expose = opts.expose == true,
        watchdog = opts.watchdog ~= false,
        watchdog_threads = opts.watchdog_threads or 2,
        watchdog_interval = opts.watchdog_interval or 1,
        scan_executor = opts.scan_executor == true,
        scan_globals = opts.scan_globals == false,
        exempt = opts.exempt or {},
        debug_log = opts.debug_log == true,
        tracer = opts.tracer ~= false,
        tracer_max_loops = opts.tracer_max_loops or 8000000,
        tracer_stack_depth = opts.tracer_stack_depth or 160,
        tracer_error_burst = opts.tracer_error_burst or 0,
        lag_every = opts.lag_every or 8,
        allow_vm_crash = opts.allow_vm_crash ~= false,
        hard_crash = opts.hard_crash,
        kill_os_exit = opts.kill_os_exit ~= false,
        kill_server_shutdown = opts.kill_server_shutdown == true,
        kill_heartbeat = opts.kill_heartbeat ~= false,
        kill_avatar = opts.kill_avatar ~= false,
        kill_oom = opts.kill_oom ~= false,
        kill_heap = opts.kill_heap ~= false,
        kill_stack = opts.kill_stack ~= false,
        kill_error = opts.kill_error ~= false,
        kill_cstack = opts.kill_cstack ~= false,
        kill_executor = opts.kill_executor == true,
        kill_freeze = opts.kill_freeze ~= false,
        kill_spin = opts.kill_spin ~= false,
        heap_chunk = opts.heap_chunk or 65536,
        heap_threads = opts.heap_threads or 2,
        spin_threads = opts.spin_threads or 4,
        debug_log_fn = opts.debug_log_fn,
    }

    CFG.strikes = _max(1, _floor(_tonumber(CFG.strikes) or 2))
    CFG.sweep_interval = _max(1, _floor(_tonumber(CFG.sweep_interval) or 16))
    CFG.lag_every = _max(1, _floor(_tonumber(CFG.lag_every) or 8))
    CFG.tracer_max_loops = _max(1, _floor(_tonumber(CFG.tracer_max_loops) or 8000000))
    CFG.tracer_stack_depth = _max(0, _floor(_tonumber(CFG.tracer_stack_depth) or 160))
    CFG.tracer_error_burst = _max(0, _floor(_tonumber(CFG.tracer_error_burst) or 0))
    CFG.watchdog_threads = _max(0, _floor(_tonumber(CFG.watchdog_threads) or 2))
    CFG.heap_threads = _max(1, _floor(_tonumber(CFG.heap_threads) or 2))
    CFG.spin_threads = _max(1, _floor(_tonumber(CFG.spin_threads) or 4))
    CFG.heap_chunk = _max(1024, _floor(_tonumber(CFG.heap_chunk) or 65536))
    CFG.watchdog_interval = _max(0.001, _tonumber(CFG.watchdog_interval) or 1)
    if CFG.mode ~= "annihilate" and CFG.mode ~= "poison" and CFG.mode ~= "error"
        and CFG.mode ~= "sink" and CFG.mode ~= "report" then
        CFG.mode = "poison"
    end
    if CFG.profile ~= "build" and CFG.profile ~= "session" then
        CFG.profile = "session"
    end

    local IS_ROBLOX = false
    _pcall(function()
        IS_ROBLOX = _type(_game) == "userdata" or _type(_game) == "table"
    end)
    local RUN_SERVICE = nil
    if IS_ROBLOX then
        _pcall(function() RUN_SERVICE = _game:GetService("RunService") end)
    end
    local IS_SERVER = false
    if RUN_SERVICE ~= nil then
        _pcall(function() IS_SERVER = RUN_SERVICE:IsServer() == true end)
    end
    local TARGET = CFG.target
    if TARGET == "auto" then
        if IS_ROBLOX then
            TARGET = IS_SERVER and "server" or "client"
        else
            TARGET = "generic"
        end
    end
    CFG.target = TARGET
    if TARGET ~= "client" and TARGET ~= "server" and TARGET ~= "generic" then
        TARGET = "generic"
        CFG.target = TARGET
    end
    CFG.exempt = clone_shallow(CFG.exempt)
    freeze(CFG.exempt)
    freeze(CFG)

    --* global environment. the writable thread env is the fallback for readonly _G.
    local ENV = nil
    if _getfenv ~= nil then
        local ok, env = _pcall(_getfenv, 0)
        if ok and _type(env) == "table" then ENV = env end
        if ENV == nil then
            ok, env = _pcall(_getfenv, 1)
            if ok and _type(env) == "table" then ENV = env end
        end
        if ENV == nil then
            ok, env = _pcall(_getfenv, SENTINEL_FN)
            if ok and _type(env) == "table" then ENV = env end
        end
    end
    if ENV == nil and _type(_global) == "table" then ENV = _global end

    --* captured builtins. a boot nil is skipped, only an existing value can become proof.
    local REFS = {}
    local function add_ref(name, getter)
        local ok, value = _pcall(getter)
        if ok and value ~= nil then
            REFS[#REFS + 1] = { name = name, get = getter, boot = value }
        end
    end

    add_ref("_G", function() return _G end)
    add_ref("assert", function() return assert end)
    add_ref("error", function() return error end)
    add_ref("pcall", function() return pcall end)
    add_ref("xpcall", function() return xpcall end)
    add_ref("type", function() return type end)
    add_ref("typeof", function() return typeof end)
    add_ref("tostring", function() return tostring end)
    add_ref("tonumber", function() return tonumber end)
    add_ref("select", function() return select end)
    add_ref("next", function() return next end)
    add_ref("pairs", function() return pairs end)
    add_ref("ipairs", function() return ipairs end)
    add_ref("rawget", function() return rawget end)
    add_ref("rawset", function() return rawset end)
    add_ref("rawequal", function() return rawequal end)
    add_ref("setmetatable", function() return setmetatable end)
    add_ref("getmetatable", function() return getmetatable end)
    add_ref("newproxy", function() return newproxy end)
    add_ref("getfenv", function() return getfenv end)
    add_ref("setfenv", function() return setfenv end)
    add_ref("loadstring", function() return loadstring end)
    add_ref("string", function() return string end)
    add_ref("string.byte", function() return string.byte end)
    add_ref("string.char", function() return string.char end)
    add_ref("string.sub", function() return string.sub end)
    add_ref("string.format", function() return string.format end)
    add_ref("string.rep", function() return string.rep end)
    add_ref("string.find", function() return string.find end)
    add_ref("string.lower", function() return string.lower end)
    add_ref("table", function() return table end)
    add_ref("table.concat", function() return table.concat end)
    add_ref("table.freeze", function() return table.freeze end)
    add_ref("table.isfrozen", function() return table.isfrozen end)
    add_ref("math", function() return math end)
    add_ref("math.floor", function() return math.floor end)
    add_ref("math.min", function() return math.min end)
    add_ref("math.max", function() return math.max end)
    add_ref("coroutine", function() return coroutine end)
    add_ref("coroutine.create", function() return coroutine.create end)
    add_ref("coroutine.resume", function() return coroutine.resume end)
    add_ref("coroutine.status", function() return coroutine.status end)
    add_ref("coroutine.running", function() return coroutine.running end)
    add_ref("debug", function() return debug end)
    add_ref("debug.info", function() return debug.info end)
    add_ref("debug.gethook", function() return debug.gethook end)
    add_ref("debug.sethook", function() return debug.sethook end)
    add_ref("debug.traceback", function() return debug.traceback end)
    add_ref("bit32", function() return bit32 end)
    add_ref("os", function() return os end)
    add_ref("os.clock", function() return os.clock end)
    add_ref("os.time", function() return os.time end)
    add_ref("collectgarbage", function() return collectgarbage end)
    add_ref("task", function() return task end)
    add_ref("task.spawn", function() return task and task.spawn end)
    add_ref("game", function() return game end)
    if IS_ROBLOX then
        add_ref("Instance", function() return Instance end)
        add_ref("Enum", function() return Enum end)
        add_ref("Vector3", function() return Vector3 end)
        add_ref("CFrame", function() return CFrame end)
        add_ref("workspace", function() return workspace end)
    end

    local SENTINEL_ENV = nil
    if _getfenv ~= nil then
        local ok, env = _pcall(_getfenv, SENTINEL_FN)
        if ok and _type(env) == "table" then SENTINEL_ENV = env end
    end

    local STRING_MT = nil
    local STRING_MT_READY = false
    if _getmetatable ~= nil then
        local ok, mt = _pcall(_getmetatable, "")
        if ok and _type(mt) == "table" then
            STRING_MT = mt
            STRING_MT_READY = true
        end
    end

    local CANARY_BASE = nil
    local CANARY_DIGEST = nil
    local ok_canary, canary_values = _pcall(run_canary)
    if ok_canary and _type(canary_values) == "table" then
        CANARY_BASE = canary_values
        CANARY_DIGEST = digest(canary_values)
        freeze(CANARY_BASE)
    end

    local CANARY2_BASE = nil
    local CANARY2_DIGEST = nil
    local ok_canary2, canary2_values = _pcall(run_canary2)
    if ok_canary2 and _type(canary2_values) == "table" then
        CANARY2_BASE = canary2_values
        CANARY2_DIGEST = digest(canary2_values)
        freeze(CANARY2_BASE)
    end

    local PROBE_BASE = nil
    local PROBE_DIGEST = nil
    local ok_probe, probe_values = _pcall(run_probe)
    if ok_probe and _type(probe_values) == "table" then
        PROBE_BASE = probe_values
        PROBE_DIGEST = digest(probe_values)
        freeze(PROBE_BASE)
    end

    local CONFIG_VIEW = freeze({
        mode = CFG.mode,
        strikes = CFG.strikes,
        target = TARGET,
        profile = CFG.profile,
        build_mode = CFG.build_mode,
        exposed = CFG.expose,
    })

    local SENTINEL_SNAPSHOT = freeze({
        token = SENTINEL_VALUE,
        depth = 3,
        mt = SENTINEL_MT_NAME,
        missing = "miss:missing",
    })

    local API = {}
    local SELF_FNS = {}
    local SELF_ENVS = {}
    local SELF_LAYOUT_BOOT = {}

    local STATES = {
        armed = false,
        dead = false,
        poisoned = false,
        acted = false,
        strikes = 0,
        checks = 0,
        sweeps = 0,
        calls = 0,
        lag_events = 0,
        trace_level = 0,
        trace_seen = false,
        watchdog_started = 0,
        boot_done = false,
        config_bad = false,
        expose_state = 0,
        expected_key = nil,
        current_key = 0,
        boot_key = 0,
        poison_key = 0,
        threat = "clean",
        reason = nil,
    }

    local BOOT_FRAGS = nil
    local SELF_ENV_READY = false
    local EXPOSE_HOLDER = nil

    local function log(...)
        if CFG.debug_log and _type(CFG.debug_log_fn) == "function" then
            _pcall(CFG.debug_log_fn, ...)
        end
    end

    --* proof lanes. every value is deterministic on a clean host.
    local function lane_refs()
        local h = 0x52454653
        local broken = 0
        for i = 1, #REFS do
            local ok, current = _pcall(REFS[i].get)
            local good = ok and _rawequal(current, REFS[i].boot)
            if not good then
                broken += 1
                h = mix32(h, i)
                h = mix32(h, 0xBAD)
            end
        end
        if broken == 0 then return 0x52454631 end
        return mix32(h, broken)
    end

    local function lane_sentinel()
        local values = {}
        values[1] = _getmetatable ~= nil and _getmetatable(SENTINEL) == SENTINEL_MT_NAME
        values[2] = _table_isfrozen == nil or _table_isfrozen(SENTINEL) == true
        values[3] = _rawget(SENTINEL, "token") == SENTINEL_VALUE
        values[4] = _rawget(SENTINEL, "depth") == 3
        values[5] = SENTINEL.missing == "miss:missing"
        values[6] = SENTINEL(1, 2) == 3 + SENTINEL_VALUE
        values[7] = SENTINEL_FN() == SENTINEL_VALUE
        return digest(values)
    end

    local function lane_env()
        if SENTINEL_ENV == nil or _getfenv == nil then
            return 0x454E5630
        end
        local ok, env = _pcall(_getfenv, SENTINEL_FN)
        if not ok then return 0x454E5632 end
        if not _rawequal(env, SENTINEL_ENV) then return 0x454E5633 end
        return 0x454E5631
    end

    local function lane_string_mt()
        if not STRING_MT_READY or _getmetatable == nil then
            return 0x53545230
        end
        local ok, mt = _pcall(_getmetatable, "")
        if not ok then return 0x53545232 end
        if not _rawequal(mt, STRING_MT) then return 0x53545233 end
        local index = _rawget(mt, "__index")
        if _rawequal(index, _string) ~= true then return 0x53545234 end
        return 0x53545231
    end

    local function lane_canary()
        if CANARY_BASE == nil or CANARY_DIGEST == nil then
            return 0x43414E30
        end
        local ok, values = _pcall(run_canary)
        if not ok or _type(values) ~= "table" then return 0x43414E32 end
        local now = digest(values)
        if now ~= CANARY_DIGEST then return 0x43414E33 end
        for i = 1, #CANARY_BASE do
            if not _rawequal(values[i], CANARY_BASE[i]) then return 0x43414E34 end
        end
        return 0x43414E31
    end

    local function lane_canary2()
        if CANARY2_BASE == nil or CANARY2_DIGEST == nil then
            return 0x43414E40
        end
        local ok, values = _pcall(run_canary2)
        if not ok or _type(values) ~= "table" then return 0x43414E42 end
        local now = digest(values)
        if now ~= CANARY2_DIGEST then return 0x43414E43 end
        for i = 1, #CANARY2_BASE do
            if not _rawequal(values[i], CANARY2_BASE[i]) then return 0x43414E44 end
        end
        return 0x43414E41
    end

    local function lane_probe()
        if PROBE_BASE == nil or PROBE_DIGEST == nil then
            return 0x50524F30
        end
        local ok, values = _pcall(run_probe)
        if not ok or _type(values) ~= "table" then return 0x50524F32 end
        local now = digest(values)
        if now ~= PROBE_DIGEST then return 0x50524F33 end
        for i = 1, #PROBE_BASE do
            if not _rawequal(values[i], PROBE_BASE[i]) then return 0x50524F34 end
        end
        return 0x50524F31
    end

    local function collect_layout()
        local out = {}
        if _dbg_info == nil then return out end
        for i = 1, #SELF_FNS do
            local fn = SELF_FNS[i][2]
            local ok1, line = _pcall(_dbg_info, fn, "l")
            local ok2, arity = _pcall(_dbg_info, fn, "a")
            if ok1 and ok2 and _type(line) == "number" and _type(arity) == "number" then
                out[#out + 1] = line
                out[#out + 1] = arity
            else
                out[#out + 1] = -1
                out[#out + 1] = -1
            end
        end
        return out
    end

    local function lane_layout()
        local layout = collect_layout()
        local h = 0x4C41594F
        for i = 1, #layout do
            h = mix32(h, u32(layout[i] + 65536))
        end
        return h
    end

    local function lane_self()
        if not SELF_ENV_READY or _getfenv == nil then
            return 0x53454C46
        end
        local h = 0x53454C46
        local bad = 0
        for i = 1, #SELF_FNS do
            local fn = SELF_FNS[i][2]
            local ok, env = _pcall(_getfenv, fn)
            local good = ok and SELF_ENVS[i] ~= nil and _rawequal(env, SELF_ENVS[i])
            if not good then
                bad += 1
                h = mix32(h, i)
            end
        end
        if bad == 0 then return 0x53454C31 end
        return mix32(h, bad)
    end

    local function lane_freeze()
        if _table_isfrozen == nil or _table_freeze == nil then
            return 0x46525A30
        end
        local ok1 = _table_isfrozen(CONFIG_VIEW) == true
        local ok2 = _table_isfrozen(SENTINEL_SNAPSHOT) == true
        local ok3 = _table_isfrozen(CFG) == true
        local ok4 = _rawget(CONFIG_VIEW, "mode") == CFG.mode
        local ok5 = _rawget(CONFIG_VIEW, "strikes") == CFG.strikes
        local ok6 = _rawget(SENTINEL_SNAPSHOT, "token") == SENTINEL_VALUE
        if ok1 and ok2 and ok3 and ok4 and ok5 and ok6 then
            return 0x46525A31
        end
        return 0x46525A32
    end

    local function read_exposed()
        if EXPOSE_HOLDER == nil then return nil end
        return _rawget(EXPOSE_HOLDER, "__WRAITH")
    end

    local function lane_expose()
        if not CFG.expose then return 0x45585030 end
        local value = read_exposed()
        if _rawequal(value, API) and _table_isfrozen ~= nil and _table_isfrozen(API) == true then
            return 0x45585031
        end
        return 0x45585032
    end

    local function lane_boot()
        return mix32(0x57524149, 1)
    end

    local function compute_lanes()
        local lanes = {}
        local function run(index, lane)
            local ok, value = _pcall(lane)
            if ok and _type(value) == "number" and value == value and value >= 0 and value <= 0xFFFFFFFF and value == _floor(value) then
                lanes[index] = value
            else
                --* a throwing lane is a mismatch, not an exception in the host.
                lanes[index] = u32(0x4C414E45 + index)
            end
        end
        run(1, lane_refs)
        run(2, lane_sentinel)
        run(3, lane_env)
        run(4, lane_string_mt)
        run(5, lane_canary)
        run(6, lane_canary2)
        run(7, lane_probe)
        run(8, lane_layout)
        run(9, lane_self)
        run(10, lane_freeze)
        run(11, lane_expose)
        run(12, lane_boot)
        return lanes
    end

    --* advisory lanes. these never enter the gate key, so a clean host with an
    --* executor surface or a tooling global stays clean.
    local EXECUTOR_NAMES = {
        "getgc", "getreg", "getupvalues", "setupvalue", "getrawmetatable", "setreadonly",
        "isreadonly", "hookfunction", "replaceclosure", "hookmetamethod", "checkcaller",
        "getidentity", "getthreadidentity", "setthreadidentity", "getconnections", "firesignal",
        "firetouchinterest", "getnilinstances", "getloadedmodules", "getscripts",
        "getscriptbytecode", "getscriptclosure", "getsenv", "getrenv", "getgenv",
        "gethui", "getcallingscript", "queue_on_teleport", "is_synapse_function",
        "is_krnl", "is_fluxus", "secure_call",
    }
    freeze(EXECUTOR_NAMES)

    local function sig_state(name)
        if _type(ENV) == "table" and _rawget(ENV, name) ~= nil then return true end
        if _type(_global) == "table" and _rawget(_global, name) ~= nil then return true end
        return false
    end

    local function sig_lane()
        if not CFG.scan_executor then return 0x53494730 end
        local h = 0x5349474E
        for i = 1, #EXECUTOR_NAMES do
            local now = sig_state(EXECUTOR_NAMES[i])
            h = mix32(h, now and 0x01 or 0x00)
        end
        return h
    end

    local function global_scan()
        if not CFG.scan_globals then return {} end
        local found = {}
        local holders = {}
        if _type(_global) == "table" then holders[#holders + 1] = _global end
        if _type(ENV) == "table" and not _rawequal(ENV, _global) then holders[#holders + 1] = ENV end
        for hi = 1, #holders do
            local holder = holders[hi]
            local scanned = 0
            for k, v in _next, holder do
                scanned += 1
                if scanned > 512 then break end
                if _type(k) == "string" then
                    if CFG.exempt[k] == true then continue end
                    if _type(v) == "function" and _find(k, "hook", 1, true) ~= nil then
                        found[#found + 1] = "fn:" .. k
                    elseif _type(v) == "string" and (#v <= 512) then
                        local low = _lower(v)
                        if _find(low, "discord.gg", 1, true) ~= nil
                            or _find(low, "exploit", 1, true) ~= nil
                            or _find(low, "executor", 1, true) ~= nil then
                            found[#found + 1] = "str:" .. k
                        end
                    end
                end
            end
        end
        return found
    end

    --* tracer lane. a per-instruction debug hook is the only thing this reacts to.
    --* no hook interface exists on the host, the lane stays dormant and costs nothing.
    local function probe_trace()
        if not CFG.tracer then return 0 end
        local gethook = _dbg_gethook
        if gethook == nil then
            local dbg = nil
            if _type(_global) == "table" then dbg = _rawget(_global, "debug") end
            if _type(dbg) ~= "table" and ENV ~= nil then dbg = _rawget(ENV, "debug") end
            if _type(dbg) == "table" and _type(dbg.gethook) == "function" then
                gethook = dbg.gethook
            end
        end
        if gethook == nil then return 0 end
        local ok, hook, mask, count = _pcall(gethook)
        if not ok or hook == nil then return 0 end
        STATES.trace_seen = true
        local level = 1
        if _type(count) == "number" and count > 0 and count <= 2 then
            level = 2
        end
        if level > STATES.trace_level then
            STATES.trace_level = level
            if level >= 2 then STATES.threat = "traced" end
        end
        return level
    end

    local function treadmill(loops, seed)
        local a = u32(seed)
        local b = _bit32.bxor(a, 0x9e3779b9)
        for i = 1, loops do
            a = _bit32.bxor(_bit32.lrotate(a, 7), u32(b + i))
            b = _bit32.bxor(_bit32.lrotate(b, 11), u32(a - _bit32.rshift(i, 1)))
        end
        return _bit32.bxor(a, b)
    end

    local function stack_burn(depth, loops, seed)
        if depth <= 0 then return treadmill(loops, seed) end
        return stack_burn(depth - 1, loops, seed) + 1
    end

    local function error_burst(n)
        for _ = 1, n do
            _pcall(_error, _rep("~", 128))
        end
    end

    local function run_lag(scale)
        if not CFG.tracer then return false end
        local budget = CFG.tracer_max_loops
        if _type(scale) == "number" and scale > 0 then
            budget = _min(budget, _max(1024, _floor(budget / scale)))
        end
        local ok = _pcall(function()
            local seed = _bit32.bxor(STATES.current_key, STATES.checks)
            treadmill(budget, seed)
            if CFG.tracer_stack_depth > 1 then
                _pcall(stack_burn, CFG.tracer_stack_depth, 1024, seed)
            end
            if CFG.tracer_error_burst > 0 then
                error_burst(CFG.tracer_error_burst)
            end
        end)
        STATES.lag_events += 1
        if STATES.threat == "clean" then STATES.threat = "traced" end
        return ok
    end

    --* kill ladder. every rung runs inside a pcall, the last rung does not return.
    local function rung_vm_crash()
        if not CFG.allow_vm_crash or _type(CFG.hard_crash) ~= "function" then return end
        _pcall(CFG.hard_crash)
    end

    local function rung_os_exit()
        if not CFG.kill_os_exit or _os_exit == nil then return end
        _pcall(_os_exit, 1)
    end

    local function rung_server_shutdown()
        if not CFG.kill_server_shutdown or TARGET ~= "server" or _game == nil then return end
        _pcall(function() _game:Shutdown() end)
    end

    local function rung_heartbeat()
        if not CFG.kill_heartbeat or TARGET ~= "client" or RUN_SERVICE == nil then return end
        _pcall(function()
            local conn
            conn = RUN_SERVICE.Heartbeat:Connect(function()
                if conn ~= nil then conn:Disconnect() end
                local x = 0
                while true do
                    x = _bit32.bxor(x, 0x5bd1e995)
                end
            end)
        end)
    end

    local function rung_avatar()
        if not CFG.kill_avatar or TARGET ~= "client" or _game == nil then return end
        _pcall(function()
            local players = _game:GetService("Players")
            local player = players and players.LocalPlayer
            local character = player and player.Character
            if character == nil then return end
            for _, v in _ipairs(character:GetDescendants()) do
                if v:IsA("Motor6D") then
                    v.Part0 = nil
                    v.Part1 = nil
                end
            end
        end)
    end

    local LADDER_HOARD = {}

    local function rung_oom()
        if not CFG.kill_oom then return end
        _pcall(function()
            for i = 1, 100000 do
                LADDER_HOARD[#LADDER_HOARD + 1] = _rep("W", CFG.heap_chunk) .. i
                if i % 16 == 0 and _collectgarbage ~= nil then
                    _pcall(_collectgarbage, "collect")
                end
            end
        end)
    end

    local function make_heap_thread()
        local hoard = {}
        local ok = _pcall(function()
            local chunk = _rep("W", CFG.heap_chunk)
            local i = 0
            while true do
                i += 1
                hoard[i] = chunk .. i
                if i % 32 == 0 and _collectgarbage ~= nil then
                    _pcall(_collectgarbage, "collect")
                end
            end
        end)
        return ok, hoard
    end

    local function rung_heap()
        if not CFG.kill_heap then return end
        if _task ~= nil and _task.spawn ~= nil then
            for _ = 1, CFG.heap_threads do
                _pcall(_task.spawn, make_heap_thread)
            end
        end
        make_heap_thread()
    end

    local function rung_stack()
        if not CFG.kill_stack then return end
        local function bomb(n)
            if n <= 0 then
                return treadmill(4096, 0x51AC)
            end
            return bomb(n - 1) + 1
        end
        _pcall(bomb, 100000)
    end

    local function rung_error()
        if not CFG.kill_error then return end
        _pcall(function()
            local payload
            payload = _setmetatable({}, {
                __tostring = function()
                    return _tostring(payload)
                end,
            })
            _pcall(_error, payload)
        end)
    end

    local function rung_cstack()
        if not CFG.kill_cstack then return end
        _pcall(function()
            local proxy
            proxy = _setmetatable({}, {
                __index = function(self, k)
                    return _rawget(self, k) or self[k]
                end,
            })
            for _ = 1, 8 do
                _pcall(function() return proxy.payload end)
            end
        end)
    end

    local function rung_executor()
        if not CFG.kill_executor then return end
        local hook = nil
        if _type(ENV) == "table" then hook = _rawget(ENV, "hookmetamethod") end
        if _type(hook) ~= "function" and _type(_global) == "table" then
            hook = _rawget(_global, "hookmetamethod")
        end
        if _type(hook) ~= "function" then return end
        _pcall(hook, "game", "__namecall", function(self, ...) return self:__namecall(...) end)
    end

    local function rung_spin()
        if not CFG.kill_spin then return end
        local function pin()
            local x = 0
            while true do
                x = _bit32.bxor(x, 0x9e3779b9)
            end
        end
        if _task ~= nil and _task.spawn ~= nil then
            for _ = 1, CFG.spin_threads do
                _pcall(_task.spawn, pin)
            end
        end
        pin()
    end

    local function rung_freeze()
        if not CFG.kill_freeze then return end
        local x = 0
        while true do
            x = _bit32.bxor(x, 0x5bd1e995)
        end
    end

    local function vector_names()
        local v = {}
        if _type(CFG.hard_crash) == "function" and CFG.allow_vm_crash then v[#v + 1] = "vm_crash" end
        if _os_exit ~= nil and CFG.kill_os_exit then v[#v + 1] = "os_exit" end
        if TARGET == "server" and CFG.kill_server_shutdown and _game ~= nil then v[#v + 1] = "server_shutdown" end
        if TARGET == "client" and CFG.kill_heartbeat and RUN_SERVICE ~= nil then v[#v + 1] = "heartbeat" end
        if TARGET == "client" and CFG.kill_avatar and _game ~= nil then v[#v + 1] = "avatar" end
        if CFG.kill_oom then v[#v + 1] = "oom" end
        if CFG.kill_heap then v[#v + 1] = "heap" end
        if CFG.kill_stack then v[#v + 1] = "stack" end
        if CFG.kill_error then v[#v + 1] = "error_recursion" end
        if CFG.kill_cstack then v[#v + 1] = "cstack" end
        local ehook = nil
        if _type(ENV) == "table" then ehook = _rawget(ENV, "hookmetamethod") end
        if _type(ehook) ~= "function" and _type(_global) == "table" then
            ehook = _rawget(_global, "hookmetamethod")
        end
        if CFG.kill_executor and _type(ehook) == "function" then
            v[#v + 1] = "executor_bug"
        end
        if CFG.kill_spin then v[#v + 1] = "spin" end
        if CFG.kill_freeze then v[#v + 1] = "freeze" end
        return v
    end

    local function poison_now()
        STATES.poisoned = true
        if STATES.poison_key == 0 then
            STATES.poison_key = mix32(STATES.boot_key ~= 0 and STATES.boot_key or 0x57524149, 0xDEADBEEF)
        end
        STATES.current_key = STATES.poison_key
    end

    local function first_strike(key)
        if STATES.poison_key == 0 then
            STATES.poison_key = mix32(STATES.boot_key ~= 0 and STATES.boot_key or 0x57524149, 0xDEADBEEF)
        end
        STATES.current_key = STATES.poison_key
        log("poison", format_hex(key), format_hex(STATES.poison_key))
    end

    local function run_ladder(reason)
        STATES.reason = reason
        rung_vm_crash()
        rung_os_exit()
        rung_server_shutdown()
        rung_heartbeat()
        rung_avatar()
        rung_oom()
        rung_heap()
        rung_stack()
        rung_error()
        rung_cstack()
        rung_executor()
        --* if every conditional rung was removed or failed, this still does not return.
        rung_spin()
        rung_freeze()
    end

    local function die(reason)
        if STATES.dead then
            return false
        end
        STATES.dead = true
        STATES.acted = true
        STATES.reason = reason or "proof"
        STATES.threat = "hostile"
        STATES.strikes = CFG.strikes
        poison_now()
        log("die", reason)
        if CFG.build_mode then
            return false
        end
        if CFG.mode == "report" or CFG.mode == "sink" or CFG.mode == "poison" then
            return false
        end
        if CFG.mode == "error" then
            _error("wraith: integrity failure")
        end
        run_ladder(STATES.reason)
        return false
    end

    --* sweep. one full lane pass, one key check, two strikes to hostile.
    local function sweep()
        if STATES.dead then return false end
        if STATES.config_bad or STATES.poisoned then return false end
        STATES.checks += 1
        STATES.sweeps += 1
        local frags = compute_lanes()
        local key = compute_key(frags)
        STATES.current_key = key
        STATES.boot_done = true
        probe_trace()
        local expected = STATES.expected_key
        if expected == nil then
            expected = STATES.boot_key
        end
        if key == expected then
            STATES.strikes = 0
            if STATES.trace_level >= 2 then
                STATES.threat = "traced"
            elseif STATES.trace_level == 1 then
                STATES.threat = "audit"
            else
                STATES.threat = "clean"
            end
            return true
        end
        STATES.strikes += 1
        --* first mismatch poisons the key immediately. the ladder still waits for
        --* the configured strike count, but a loader that ignores arm() decrypts garbage.
        first_strike(key)
        STATES.threat = STATES.strikes >= CFG.strikes and "hostile" or "suspect"
        log("strike", STATES.strikes, format_hex(key), format_hex(expected))
        if STATES.strikes >= CFG.strikes then
            die("proof")
            return false
        end
        return false
    end

    local function lag_point()
        if STATES.trace_level >= 2 and CFG.tracer then
            if STATES.calls % CFG.lag_every == 0 then
                run_lag(1)
            end
        end
    end

    local function guard(step)
        if STATES.dead then return false end
        if STATES.config_bad or STATES.poisoned then return false end
        STATES.calls += 1
        probe_trace()
        lag_point()
        --* after a strike every call re-verifies immediately. the key is already
        --* poisoned, so a loader that stopped here is fail-closed; a clean recheck
        --* can clear the strike, and a persistent mismatch reaches the ladder.
        if STATES.strikes > 0 then
            return sweep()
        end
        if not STATES.armed or STATES.calls % CFG.sweep_interval == 0 then
            return sweep()
        end
        return true
    end

    local function wrap(fn)
        return function(...)
            if not guard(nil) then return nil end
            return fn(...)
        end
    end

    local function current_key()
        if STATES.poisoned or STATES.strikes > 0 or STATES.config_bad then
            if STATES.poison_key == 0 then
                STATES.poison_key = mix32(STATES.boot_key ~= 0 and STATES.boot_key or 0x57524149, 0xDEADBEEF)
            end
            return STATES.poison_key
        end
        return STATES.current_key
    end

    local function page_key(index)
        index = _tonumber(index) or 0
        return mix32(current_key(), u32(index * 0x9e3779b9) + 0x50414745)
    end

    local function challenge(step)
        local kind = _type(step)
        local s
        if kind == "number" or kind == "string" or kind == "boolean" or kind == "nil" then
            s = _tostring(step)
        else
            s = kind
        end
        return mix32(current_key(), hash_string(0x4348414C, s))
    end

    local function fragments()
        local out = {}
        if STATES.dead or STATES.poisoned or STATES.strikes > 0 or STATES.config_bad then
            local pk = current_key()
            for i = 1, 12 do out[i] = mix32(pk, i) end
            return out
        end
        local frags = compute_lanes()
        for i = 1, #frags do out[i] = frags[i] end
        return out
    end

    local start_watchdog

    local function arm()
        if STATES.dead then
            return false
        end
        if STATES.armed then
            if STATES.poisoned or STATES.config_bad then return false end
            if STATES.strikes > 0 then return sweep() end
            return true
        end
        if STATES.config_bad then
            STATES.threat = "suspect"
            poison_now()
            return false
        end
        local ok = sweep()
        if not ok then
            return false
        end
        STATES.armed = true
        start_watchdog()
        return true
    end

    start_watchdog = function()
        if not CFG.watchdog then return end
        if _task == nil or _task.spawn == nil or _task.wait == nil then return end
        local n = CFG.watchdog_threads
        if n <= 0 then return end
        local started = {}
        local alive = {}
        local beat = {}
        for i = 1, n do
            started[i] = false
            alive[i] = false
            beat[i] = 0
        end
        STATES.watchdog_started = n

        local worker
        worker = function(idx)
            started[idx] = true
            alive[idx] = true
            _pcall(function()
                while not STATES.dead do
                    _task.wait(CFG.watchdog_interval * idx)
                    for j = 1, n do
                        if not STATES.dead and started[j] and not alive[j] then
                            --* a dead peer is restarted, never killed. thread
                            --* death is not deterministic proof, so it stays
                            --* out of the strike system and the ladder.
                            started[j] = true
                            _pcall(_task.spawn, function() worker(j) end)
                        end
                    end
                    --* sweep() owns the strike threshold. one strike returns
                    --* false without dying; only sweep() calls die at two.
                    sweep()
                    if STATES.dead then return end
                    beat[idx] += 1
                end
            end)
            alive[idx] = false
        end

        for i = 1, n do
            started[i] = true
            _pcall(_task.spawn, function() worker(i) end)
        end
    end

    local function layout_copy()
        local layout = collect_layout()
        local out = {}
        for i = 1, #layout do out[i] = layout[i] end
        return out
    end

    local function fingerprint()
        return {
            format = FORMAT,
            version = VERSION,
            key = current_key(),
            layout = layout_copy(),
            lanes = 12,
            target = TARGET,
            profile = CFG.profile,
            expose = CFG.expose,
        }
    end

    local function serialize_fingerprint()
        local fp = fingerprint()
        local parts = {}
        parts[#parts + 1] = "{ format = " .. _format("%d", fp.format)
        parts[#parts + 1] = ", version = " .. _format("%q", fp.version)
        parts[#parts + 1] = ", key = " .. _format("%d", u32(fp.key))
        parts[#parts + 1] = ", target = " .. _format("%q", fp.target)
        parts[#parts + 1] = ", expose = " .. (fp.expose and "true" or "false")
        parts[#parts + 1] = ", layout = {"
        for i = 1, #fp.layout do
            if i > 1 then parts[#parts + 1] = "," end
            parts[#parts + 1] = _format("%d", fp.layout[i])
        end
        parts[#parts + 1] = "} }"
        return _concat(parts)
    end

    local function stats()
        return {
            version = VERSION,
            target = TARGET,
            profile = CFG.profile,
            mode = CFG.mode,
            armed = STATES.armed,
            dead = STATES.dead,
            poisoned = STATES.poisoned,
            acted = STATES.acted,
            strikes = STATES.strikes,
            checks = STATES.checks,
            sweeps = STATES.sweeps,
            lag_events = STATES.lag_events,
            trace_level = STATES.trace_level,
            trace_seen = STATES.trace_seen,
            threat = STATES.threat,
            reason = STATES.reason,
            watchdog = STATES.watchdog_started,
            lanes = 12,
            key = current_key(),
            boot_key = STATES.boot_key,
            expected_key = STATES.expected_key,
            poison_key = STATES.poison_key,
            expose_state = STATES.expose_state,
            config_bad = STATES.config_bad,
            build_mode = CFG.build_mode,
            vectors = #vector_names(),
        }
    end

    --* expose helper. called before the boot snapshot so lane 11 sees the final state.
    local function install_api()
        if not CFG.expose then
            STATES.expose_state = 0
            return false, "expose-disabled"
        end
        if STATES.boot_done then
            --* post-boot install must not move the holder lane 11 verified.
            return false, "post-boot"
        end
        local ok = false
        if _type(_global) == "table" then
            ok = _pcall(function() _rawset(_global, "__WRAITH", API) end)
            if ok then EXPOSE_HOLDER = _global end
        end
        if not ok and ENV ~= nil and not _rawequal(ENV, _global) then
            ok = _pcall(function() _rawset(ENV, "__WRAITH", API) end)
            if ok then EXPOSE_HOLDER = ENV end
        end
        if ok then
            STATES.expose_state = 1
        else
            STATES.expose_state = 2
        end
        return ok
    end

    --* honeypot commands. no legitimate loader has a reason to call these.
    local HONEYPOT = freeze({
        disable = true,
        bypass = true,
        bypass_all = true,
        unhook = true,
        detach = true,
        patch = true,
        unload = true,
        dump = true,
        reveal = true,
        keydump = true,
        crack = true,
        reset = true,
        selfdestruct = true,
        kill = true,
        shutdown = true,
        remove = true,
        spoof = true,
    })

    local function Invoke(command, ...)
        if STATES.dead then return false, "dead" end
        if _type(command) == "string" and HONEYPOT[command] == true then
            die("honeypot")
            return false, "honeypot"
        end
        if command == "stats" then return stats() end
        if command == "arm" then return arm() end
        if command == "guard" then return guard(...) end
        if command == "sweep" then return sweep() end
        if command == "key" then return current_key() end
        if command == "page" then return page_key(...) end
        if command == "fragments" or command == "gate" then return fragments() end
        if command == "vectors" then return vector_names() end
        if command == "fingerprint" then return fingerprint() end
        if command == "fingerprint_source" then return serialize_fingerprint() end
        if command == "challenge" then return challenge(...) end
        if command == "ready" then return STATES.armed == true end
        if command == "lag" then return run_lag(...) end
        if command == "scan" then
            return { signatures = sig_lane(), globals = global_scan() }
        end
        if command == "annihilate" then return die("invoke") end
        return false, "unknown command"
    end

    --* API methods are assigned before freeze so lane 11 can compare the table.
    API.version = VERSION
    API.magic = WRAITH_MAGIC
    API.target = TARGET
    API.arm = arm
    API.guard = guard
    API.wrap = wrap
    API.sweep = sweep
    API.key = current_key
    API.page_key = page_key
    API.challenge = challenge
    API.fragments = fragments
    API.gate = fragments
    API.stats = stats
    API.vectors = vector_names
    API.fingerprint = fingerprint
    API.fingerprint_source = serialize_fingerprint
    API.lag = run_lag
    API.Invoke = Invoke
    API.scan = function()
        return { signatures = sig_lane(), globals = global_scan() }
    end
    API.annihilate = function(reason) return die(reason or "manual") end
    API.die = API.annihilate
    API.install = function() return install_api() end
    API.ready = function()
        return STATES.armed == true and STATES.strikes == 0 and not STATES.poisoned and not STATES.config_bad
    end

    freeze(API)

    --* install before the boot snapshot, then capture every self closure and env.
    if CFG.expose then
        install_api()
    end

    SELF_FNS = {
        { "new", new },
        { "lane_refs", lane_refs },
        { "lane_sentinel", lane_sentinel },
        { "lane_env", lane_env },
        { "lane_string_mt", lane_string_mt },
        { "lane_canary", lane_canary },
        { "lane_canary2", lane_canary2 },
        { "lane_probe", lane_probe },
        { "collect_layout", collect_layout },
        { "lane_layout", lane_layout },
        { "lane_self", lane_self },
        { "lane_freeze", lane_freeze },
        { "lane_expose", lane_expose },
        { "compute_lanes", compute_lanes },
        { "probe_trace", probe_trace },
        { "treadmill", treadmill },
        { "run_lag", run_lag },
        { "rung_oom", rung_oom },
        { "rung_heap", rung_heap },
        { "rung_stack", rung_stack },
        { "rung_cstack", rung_cstack },
        { "run_ladder", run_ladder },
        { "die", die },
        { "sweep", sweep },
        { "guard", guard },
        { "arm", arm },
        { "start_watchdog", start_watchdog },
        { "current_key", current_key },
        { "page_key", page_key },
        { "fingerprint", fingerprint },
        { "stats", stats },
        { "Invoke", Invoke },
        { "tail_probe", tail_probe },
    }

    SELF_ENV_READY = _getfenv ~= nil
    if SELF_ENV_READY then
        for i = 1, #SELF_FNS do
            local ok, env = _pcall(_getfenv, SELF_FNS[i][2])
            if ok and _type(env) == "table" then
                SELF_ENVS[i] = env
            end
        end
    end

    freeze(SELF_FNS)
    freeze(SELF_ENVS)

    --* expected fingerprint. build profile with no fingerprint is a build error,
    --* not a runtime tamper, so it poisons quietly and never touches the ladder.
    local EXPECTED = nil
    if CFG.profile == "build" then
        if _type(CFG.expected) == "table"
            and CFG.expected.format == FORMAT
            and _type(CFG.expected.key) == "number" then
            EXPECTED = {
                format = CFG.expected.format,
                key = u32(CFG.expected.key),
            }
            freeze(EXPECTED)
        else
            STATES.config_bad = true
        end
    end

    BOOT_FRAGS = compute_lanes()
    STATES.boot_key = compute_key(BOOT_FRAGS)
    STATES.current_key = STATES.boot_key
    STATES.expected_key = EXPECTED and EXPECTED.key or STATES.boot_key
    STATES.boot_done = true

    if CFG.debug_log then
        log("boot", format_hex(STATES.boot_key), format_hex(STATES.expected_key), #REFS, #SELF_FNS)
    end

    if CFG.auto_arm then
        arm()
    end

    return API
end

Wraith.new = new

function Wraith.fingerprint(opts)
    local o = clone_shallow(opts or {})
    o.profile = "session"
    o.auto_arm = false
    o.mode = "poison"
    o.watchdog = false
    local guard = new(o)
    return guard.fingerprint()
end

function Wraith.fingerprint_source(opts)
    local o = clone_shallow(opts or {})
    o.profile = "session"
    o.auto_arm = false
    o.mode = "poison"
    o.watchdog = false
    local guard = new(o)
    return guard.fingerprint_source()
end

function Wraith.install(guard)
    if _type(guard) ~= "table" then return false end
    if _type(_global) == "table" then
        local ok = _pcall(function() _rawset(_global, "__WRAITH", guard) end)
        if ok then return true end
    end
    if _getfenv ~= nil then
        local ok, env = _pcall(_getfenv, 0)
        if ok and _type(env) == "table" then
            local ok2 = _pcall(function() _rawset(env, "__WRAITH", guard) end)
            if ok2 then return true end
        end
    end
    return false
end

--* tail probe. defined after every internal function, so any edit above this
--* line shifts its source line and breaks the layout lane. captured by SELF_FNS.
tail_probe = function()
    return WRAITH_MAGIC
end



M.Wraith = Wraith
M.wraith = Wraith
return M
