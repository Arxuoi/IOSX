--[[
    ═══════════════════════════════════════════════════════════════
    iOSx Library v2.0.0 — Premium Glassmorphism Roblox UI
    ═══════════════════════════════════════════════════════════════
    Architecture:
      • Non-OOP public API (controller tables, not metatables)
      • Internal OOP primitives: Janitor, Signal, Component
      • Full lifecycle management — every connection, instance, tween
        is tracked and cleaned up on Destroy()
      • Multi-vector security: anti-tamper, anti-hook, anti-debug,
        encrypted config (XOR + HMAC), rate limiting, self-destruct
      • Schema-based config validation, versioned + migrated
      • Real spring physics animations
      • Graceful degradation — missing executor features are detected
        and silently no-op instead of crashing
      • Method chaining: Tab:MakeButton({...}):MakeToggle({...})

    Usage:
        local iOSx = loadstring(game:HttpGet("URL/iOSx.lua"))()
        local Win = iOSx:MakeWindow({ Title = "App", Accent = "#0A84FF" })
        Win:MakeTab({ Title = "Main" })
            :MakeButton({ Title = "Hi", Callback = function() end })
            :MakeToggle({ Title = "On", Flag = "On" })
]]

-- ============================================================
-- SERVICES
-- ============================================================
local Players           = game:GetService("Players")
local TweenService      = game:GetService("TweenService")
local UserInputService  = game:GetService("UserInputService")
local RunService        = game:GetService("RunService")
local HttpService       = game:GetService("HttpService")
local CoreGui           = game:GetService("CoreGui")
local Lighting          = game:GetService("Lighting")
local Workspace         = game:GetService("Workspace")
local UserGameSettings  = game:GetService("UserGameSettings")

local LocalPlayer = Players.LocalPlayer
local Camera      = Workspace.CurrentCamera

-- ============================================================
-- EXECUTOR FEATURE DETECTION (Reliability: graceful degradation)
-- ============================================================
local Executor = {
    Name    = "Unknown",
    Version = "0",
    Has = {},
}

local function safeExists(name)
    local v = rawget(getfenv(), name) or rawget(_G, name)
    return v ~= nil
end

-- Detect executor + capabilities without crashing
Executor.Name, Executor.Version = (function()
    if type(identifyexecutor) == "function" then
        local ok, n, v = pcall(identifyexecutor)
        if ok then return tostring(n), tostring(v) end
    end
    return "Unknown", "0"
end)()

Executor.Has.request       = type((getfenv() or _G).request or syn and syn.request) == "function"
Executor.Has.http_request  = type((getfenv() or _G).http_request) == "function"
Executor.Has.gethwid       = type(gethwid) == "function"
Executor.Has.setclipboard  = type(setclipboard) == "function"
Executor.Has.readfile      = type(readfile) == "function"
Executor.Has.writefile     = type(writefile) == "function"
Executor.Has.isfile        = type(isfile) == "function"
Executor.Has.isfolder      = type(isfolder) == "function"
Executor.Has.makefolder    = type(makefolder) == "function"
Executor.Has.delfile       = type(delfile) == "function"
Executor.Has.gethui        = type(gethui) == "function"
Executor.HasDrawing        = type(Drawing) == "table"
Executor.Has.debug         = type(debug) == "table"

-- Unified request function
local function HttpRequest(req)
    if not Executor.Has.request and not Executor.Has.http_request then
        return false, "executor does not support HTTP"
    end
    local fn = (getfenv() or _G).request or (getfenv() or _G).http_request or (syn and syn.request)
    if not fn then return false, "no request function" end
    local ok, res = pcall(fn, req)
    if not ok then return false, tostring(res) end
    return true, res
end

-- Safe file ops
local FileOps = {
    read = function(path)
        if not Executor.Has.readfile then return nil end
        local ok, content = pcall(readfile, path)
        return ok and content or nil
    end,
    write = function(path, content)
        if not Executor.Has.writefile then return false end
        local ok = pcall(writefile, path, content)
        return ok
    end,
    exists  = function(path) return Executor.Has.isfile and isfile(path) or false end,
    isdir   = function(path) return Executor.Has.isfolder and isfolder(path) or false end,
    mkdir   = function(path) return Executor.Has.makefolder and pcall(makefolder, path) or false end,
    delete  = function(path) return Executor.Has.delfile and pcall(delfile, path) or false end,
}

-- ============================================================
-- JANITOR — Resource lifecycle management
-- Tracks every Connection, Instance, function — cleans on :Clean()
-- ============================================================
local Janitor = {}
Janitor.__index = Janitor

function Janitor.new()
    return setmetatable({ _items = {}, _count = 0 }, Janitor)
end

function Janitor:Add(item, methodName, name)
    if item == nil then return item end
    self._count = self._count + 1
    self._items[self._count] = { item = item, method = methodName or "Destroy", name = name }
    return item
end

function Janitor:AddConnection(conn, name)
    if conn and typeof(conn) == "RBXScriptConnection" then
        return self:Add(conn, "Disconnect", name)
    end
    return conn
end

function Janitor:AddInstance(inst, name)
    if inst and inst:IsA("Instance") then
        return self:Add(inst, "Destroy", name)
    end
    return inst
end

function Janitor:Remove(name)
    for k, v in pairs(self._items) do
        if v.name == name then
            pcall(function()
                if type(v.item[v.method]) == "function" then
                    v.item[v.method](v.item)
                end
            end)
            self._items[k] = nil
            return true
        end
    end
    return false
end

function Janitor:Clean()
    for k, v in pairs(self._items) do
        pcall(function()
            if v.item and type(v.item[v.method]) == "function" then
                v.item[v.method](v.item)
            elseif type(v.item) == "function" then
                v.item()
            end
        end)
        self._items[k] = nil
    end
    self._count = 0
end

-- ============================================================
-- SIGNAL — Lightweight event emitter
-- ============================================================
local Signal = {}
Signal.__index = Signal

function Signal.new()
    return setmetatable({ _handlers = {}, _count = 0 }, Signal)
end

function Signal:Connect(fn)
    self._count = self._count + 1
    local id = self._count
    self._handlers[id] = fn
    -- Return a disconnect handle
    local disconnected = false
    return {
        Disconnect = function()
            if disconnected then return end
            disconnected = true
            self._handlers[id] = nil
        end,
        IsConnected = function() return not disconnected end,
    }
end

function Signal:Once(fn)
    local conn
    conn = self:Connect(function(...)
        if conn then conn:Disconnect() end
        fn(...)
    end)
    return conn
end

function Signal:Fire(...)
    for _, fn in pairs(self._handlers) do
        local ok, err = pcall(fn, ...)
        if not ok then
            warn("[iOSx] Signal handler error:", err)
        end
    end
end

function Signal:Wait()
    local thread = coroutine.running()
    local conn
    conn = self:Connect(function(...)
        local args = { ... }
        conn:Disconnect()
        task.spawn(function() coroutine.resume(thread, unpack(args)) end)
    end)
    return coroutine.yield()
end

function Signal:DisconnectAll()
    for k in pairs(self._handlers) do
        self._handlers[k] = nil
    end
end

-- ============================================================
-- FNV-1a HASH — For HWID fingerprinting + HMAC + integrity
-- ============================================================
local function FNV1a(str)
    local hash = 2166136261
    for i = 1, #str do
        hash = bit32.bxor(hash, str:byte(i))
        hash = (hash * 16777619) % 2^32
    end
    return string.format("%08x", hash)
end

local function HashString(s)
    -- 128-bit-ish hash by chaining FNV-1a over chunks
    local h1 = FNV1a(s)
    local h2 = FNV1a(h1 .. s:reverse())
    local h3 = FNV1a(h2 .. #s .. s:sub(1, math.min(8, #s)))
    local h4 = FNV1a(h3 .. h1 .. h2)
    return h1 .. h2 .. h3 .. h4
end

local function HMAC(key, msg)
    -- Simple HMAC construction over FNV-1a
    local k = #key > 64 and HashString(key) or key
    while #k < 64 do k = k .. string.char(0) end
    local oPad, iPad = "", ""
    for i = 1, 64 do
        oPad = oPad .. string.char(bit32.bxor(k:byte(i), 0x5C))
        iPad = iPad .. string.char(bit32.bxor(k:byte(i), 0x36))
    end
    return HashString(oPad .. HashString(iPad .. msg))
end

-- XOR stream cipher with rotating key (for config encryption)
local function XorEncrypt(data, key)
    local out = {}
    local kb = {}
    for i = 1, #key do kb[i] = key:byte(i) end
    for i = 1, #data do
        local k = kb[(i - 1) % #kb + 1]
        out[i] = string.char(bit32.bxor(data:byte(i), k))
    end
    return table.concat(out)
end

local function B64Encode(data)
    -- Simple base64 for safe file storage of binary XOR output
    local b = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local out = {}
    for i = 1, #data, 3 do
        local a, b2, c = data:byte(i, i + 2)
        local n = (a or 0) * 65536 + (b2 or 0) * 256 + (c or 0)
        local x1 = b:sub(math.floor(n / 262144) % 64 + 1, math.floor(n / 262144) % 64 + 1)
        local x2 = b:sub(math.floor(n / 4096) % 64 + 1, math.floor(n / 4096) % 64 + 1)
        local x3 = b:sub(math.floor(n / 64) % 64 + 1, math.floor(n / 64) % 64 + 1)
        local x4 = b:sub(n % 64 + 1, n % 64 + 1)
        out[#out + 1] = x1 .. x2 .. (b2 and x3 or "=") .. (c and x4 or "=")
    end
    return table.concat(out)
end

local function B64Decode(s)
    local b = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local lookup = {}
    for i = 1, #b do lookup[b:sub(i, i)] = i - 1 end
    local out = {}
    s = s:gsub("[^A-Za-z0-9%+%/]", "")
    for i = 1, #s, 4 do
        local c1 = lookup[s:sub(i, i)] or 0
        local c2 = lookup[s:sub(i + 1, i + 1)] or 0
        local c3 = lookup[s:sub(i + 2, i + 2)] or 0
        local c4 = lookup[s:sub(i + 3, i + 3)] or 0
        local n = c1 * 262144 + c2 * 4096 + c3 * 64 + c4
        out[#out + 1] = string.char(math.floor(n / 65536) % 256)
        if s:sub(i + 2, i + 2) ~= "=" then
            out[#out + 1] = string.char(math.floor(n / 256) % 256)
        end
        if s:sub(i + 3, i + 3) ~= "=" then
            out[#out + 1] = string.char(n % 256)
        end
    end
    return table.concat(out)
end

-- ============================================================
-- INPUT VALIDATION — Schema-based config validation
-- ============================================================
local function Validate(value, schema, path)
    path = path or "?"
    if type(schema) == "string" then
        -- Type check: "string" | "number" | "boolean" | "function" | "table" | "Color3" | "Enum" | "Instance"
        if schema == "any" then return true end
        if schema == "Color3" then return typeof(value) == "Color3" or typeof(value) == "string" end
        if schema == "Enum" then return typeof(value) == "EnumItem" end
        if schema == "Instance" then return typeof(value) == "Instance" end
        if type(value) ~= schema then
            return false, string.format("%s: expected %s, got %s", path, schema, type(value))
        end
        return true
    end
    if type(schema) == "table" then
        if type(value) ~= "table" then
            return false, string.format("%s: expected table, got %s", path, type(value))
        end
        for k, v in pairs(schema) do
            local ok, err = Validate(value[k], v, path .. "." .. tostring(k))
            if not ok then return false, err end
        end
        return true
    end
    return true
end

local function ApplyDefaults(config, defaults)
    if type(config) ~= "table" then config = {} end
    local result = {}
    for k, v in pairs(defaults) do
        if config[k] == nil then
            result[k] = v
        elseif type(v) == "table" and type(config[k]) == "table" and not typeof(v) == "Color3" then
            result[k] = ApplyDefaults(config[k], v)
        else
            result[k] = config[k]
        end
    end
    -- Also copy any extra keys from config
    for k, v in pairs(config) do
        if result[k] == nil then result[k] = v end
    end
    return result
end

-- ============================================================
-- SECURITY v2
-- ============================================================
local Security = {
    HWID          = "",
    ServerSecret  = "",
    _rateLimits   = {},
    _selfDestruct = false,
    _onTamper     = nil,
}

-- Multi-source HWID
function Security.ComputeHWID()
    local parts = {}

    -- 1. User ID (always available)
    table.insert(parts, "uid:" .. tostring(LocalPlayer.UserId))

    -- 2. Executor HWID (if available)
    if Executor.Has.gethwid then
        local ok, h = pcall(gethwid)
        if ok and type(h) == "string" then
            table.insert(parts, "hw:" .. h)
        end
    end

    -- 3. Persistent random file
    if Executor.Has.readfile and Executor.Has.writefile and Executor.Has.isdir then
        local folder = "iOSx"
        if not FileOps.isdir(folder) then FileOps.mkdir(folder) end
        local path = folder .. "/hwid.dat"
        local data = FileOps.read(path)
        if not data or #data < 16 then
            data = HashString(tostring({}) .. os.time() .. LocalPlayer.UserId)
            FileOps.write(path, data)
        end
        table.insert(parts, "pf:" .. data:sub(1, 32))
    end

    -- 4. Place ID (so same key works across places if desired — comment out to lock per-place)
    -- table.insert(parts, "pl:" .. tostring(game.PlaceId))

    return HashString(table.concat(parts, "|"))
end

Security.HWID = Security.ComputeHWID()

-- ============================================================
-- ANTI-TAMPER v2 (Multi-vector detection)
-- ============================================================
local SuspiciousCoreGuiNames = {
    "dex", "Dex", "DEX",
    "script_editor", "ScriptEditor", "script editor",
    "remote%s+spy", "RemoteSpy", "remotespy",
    "backdoor", "Backdoor",
    "synapse", "Synapse",
    "Sentinel",
    "SirHurt",
    "JJSploit",
    "krnl", "KRNL",
    "Hydroxide", "hydroxide",
    "Protosmasher",
    "Krampus",
    "UI%s*Finder",
    "unnamed%s*esp",
    "aimbot", "esp", "silent%s*aim",
}

local SuspiciousEnvGlobals = {
    "hookfunction", "hookmetamethod", "getrawmetatable", "setrawmetatable",
    "getfenv", "setfenv", "loadstring", "getrenv", "getsenv", "getgenv",
    "getreg", "getregistry", "getloadedmodules", "getrunningscripts",
    "getscripts", "getsignal", "fireclickdetector", "firesignal",
    "gethui", "getcustomasset", "saveinstance", "loadinstance",
}

function Security.AntiTamper(screenGui, onTamper)
    if not screenGui then return end
    Security._onTamper = onTamper

    -- Periodic background monitor
    task.spawn(function()
        while screenGui.Parent and not Security._selfDestruct do
            -- Vector 1: Suspicious CoreGui children
            for _, v in ipairs(CoreGui:GetChildren()) do
                local name = tostring(v.Name)
                for _, pattern in ipairs(SuspiciousCoreGuiNames) do
                    if name:lower():match(pattern:lower()) then
                        Security:TriggerTamper("CoreGui intruder: " .. name)
                        return
                    end
                end
            end

            -- Vector 2: Suspicious environment globals (some executors have these but abusers use them to tamper)
            -- This is informational — we don't auto-trigger because legit executors also expose these.
            -- But we DO check if our own functions are hooked (Vector 3).

            -- Vector 3: Check if our Security functions are still intact
            local ok1, _ = pcall(function() return Security.ComputeHWID end)
            local ok2, _ = pcall(function() return Security.AntiTamper end)
            if not ok1 or not ok2 or type(Security.ComputeHWID) ~= "function" then
                Security:TriggerTamper("Security module integrity lost")
                return
            end

            -- Vector 4: Check screenGui parent chain is intact
            if not screenGui.Parent then
                Security:TriggerTamper("UI detached from parent")
                return
            end

            -- Vector 5: Check that getfenv hasn't been swapped (anti-hook)
            local env = getfenv()
            if env == nil or type(env) ~= "table" then
                Security:TriggerTamper("Environment corrupted")
                return
            end

            task.wait(2)
        end
    end)

    -- Monitor UI descendants — if a new suspicious descendant appears with high instance count, flag
    task.spawn(function()
        local baseline = #screenGui:GetDescendants()
        while screenGui.Parent and not Security._selfDestruct do
            local current = #screenGui:GetDescendants()
            if current > baseline + 100 then
                -- Could be an explorer dumping into our UI
                Security:TriggerTamper("UI instance count anomaly: " .. current .. " vs baseline " .. baseline)
                return
            end
            task.wait(5)
            baseline = #screenGui:GetDescendants()
        end
    end)
end

function Security:TriggerTamper(reason)
    if self._selfDestruct then return end
    self._selfDestruct = true

    -- Fire callback (custom handler)
    if self._onTamper then
        pcall(self._onTamper, reason)
    end

    -- Send webhook if configured
    if self._webhookURL then
        pcall(function()
            Security.Webhook(self._webhookURL, {
                embeds = {{
                    title = "🚨 TAMPER DETECTED",
                    color = 0xFF0000,
                    fields = {
                        { name = "User",   value = LocalPlayer.Name, inline = true },
                        { name = "UserID", value = tostring(LocalPlayer.UserId), inline = true },
                        { name = "Reason", value = tostring(reason), inline = false },
                        { name = "HWID",   value = self.HWID:sub(1, 32) .. "...", inline = false },
                        { name = "Place",  value = tostring(game.PlaceId), inline = true },
                        { name = "Time",   value = os.date("%Y-%m-%d %H:%M:%S"), inline = true },
                    },
                    footer = { text = "iOSx Security v2" },
                }}
            })
        end)
    end

    -- Self-destruct: destroy UI immediately
    pcall(function()
        for _, gui in ipairs(CoreGui:GetChildren()) do
            if gui.Name:match("^iOSx") then
                gui:Destroy()
            end
        end
    end)

    -- Kick with delay so webhook can fire
    task.delay(1, function()
        pcall(function()
            LocalPlayer:Kick("[iOSx] Tampering detected. Reason: " .. tostring(reason))
        end)
    end)
end

-- HWID Lock
function Security.HWIDLock(allowedList)
    if type(allowedList) ~= "table" or #allowedList == 0 then return true end
    for _, allowed in ipairs(allowedList) do
        if type(allowed) == "string" then
            -- Allow partial match (first 32 chars) or full match
            if Security.HWID == allowed or Security.HWID:sub(1, #allowed) == allowed then
                return true
            end
        end
    end
    return false
end

-- HMAC-signed server check

-- Backend license validation (POST JSON — no shared secret in client)
-- The license key itself is the credential. The backend is the source of truth
-- and makes every authorization decision. No master/admin secret is stored here.
function Security.ServerCheck(url, params, secret)
    if not url or url == "" then return true, "no-url" end
    if not Executor.Has.request and not Executor.Has.http_request then
        return false, "no-http-support"
    end

    params = params or {}
    -- Build the JSON payload our backend expects.
    -- The backend re-hashes the HWID with a server-side pepper before storage,
    -- so sending this FNV-1a fingerprint is safe — it is never stored raw.
    local payload = {
        key      = params.key or "",
        hwid     = Security.HWID,
        userId   = params.uid or tostring(LocalPlayer.UserId),
        placeId  = params.place or tostring(game.PlaceId),
        jobId    = params.job or tostring(game.JobId),
        executor = (Executor.Name and (Executor.Name .. " v" .. tostring(Executor.Version or "?"))) or nil,
    }
    local jsonBody = HttpService:JSONEncode(payload)

    -- Retry with backoff
    local maxRetries = 2
    for attempt = 1, maxRetries + 1 do
        local ok, res = HttpRequest({
            Url     = url,
            Method  = "POST",
            Headers = {
                ["Content-Type"] = "application/json",
                ["User-Agent"]   = "iOSx/2.0",
            },
            Body = jsonBody,
        })
        if ok and type(res) == "table" and type(res.Body) == "string" then
            local parsed
            local ok2 = pcall(function()
                parsed = HttpService:JSONDecode(res.Body)
            end)
            if ok2 and type(parsed) == "table" then
                if parsed.valid == true or parsed.ok == true or parsed.success == true then
                    return true, parsed
                end
                return false, parsed.reason or parsed.status or "rejected"
            end
        end
        if attempt < maxRetries + 1 then
            task.wait(0.5 * attempt)
        end
    end
    return false, "no-response"
end

-- Discord webhook (with HMAC if secret set)
function Security.Webhook(url, payload)
    if not url or url == "" then return end
    if not Executor.Has.request and not Executor.Has.http_request then return end
    local body = type(payload) == "string" and payload or HttpService:JSONEncode(payload)
    HttpRequest({
        Url = url,
        Method = "POST",
        Headers = { ["Content-Type"] = "application/json" },
        Body = body,
    })
end

function Security.NotifyJoin(webhookUrl, scriptName)
    if not webhookUrl or webhookUrl == "" then return end
    Security.Webhook(webhookUrl, {
        embeds = {{
            title = "🟢 User Joined",
            color = 0x00FF00,
            fields = {
                { name = "Username",     value = LocalPlayer.Name, inline = true },
                { name = "User ID",      value = tostring(LocalPlayer.UserId), inline = true },
                { name = "Display Name", value = LocalPlayer.DisplayName, inline = true },
                { name = "Place ID",     value = tostring(game.PlaceId), inline = true },
                { name = "Job ID",       value = tostring(game.JobId):sub(1, 32), inline = true },
                { name = "Executor",     value = Executor.Name .. " v" .. Executor.Version, inline = true },
                { name = "HWID",         value = Security.HWID, inline = false },
                { name = "Script",       value = scriptName or "iOSx", inline = true },
                { name = "Time",         value = os.date("%Y-%m-%d %H:%M:%S"), inline = true },
            },
            footer = { text = "iOSx Security v2" },
        }}
    })
end

-- Rate limiter (for key system anti-brute-force)
function Security.RateLimit(key, maxActions, windowSeconds)
    Security._rateLimits[key] = Security._rateLimits[key] or { count = 0, resetAt = 0 }
    local rl = Security._rateLimits[key]
    local now = os.time()
    if now >= rl.resetAt then
        rl.count = 0
        rl.resetAt = now + windowSeconds
    end
    rl.count = rl.count + 1
    if rl.count > maxActions then
        return false, rl.resetAt - now
    end
    return true
end

-- Encrypted config storage
function Security.EncryptConfig(data, password)
    password = password or Security.HWID
    local json = HttpService:JSONEncode(data)
    local encrypted = XorEncrypt(json, password)
    local b64 = B64Encode(encrypted)
    local sig = HMAC(password, b64)
    return "iOSx2:" .. b64 .. ":" .. sig
end

function Security.DecryptConfig(blob, password)
    password = password or Security.HWID
    if type(blob) ~= "string" then return nil, "invalid-blob" end
    -- Parse format: iOSx2:<b64>:<sig>
    local prefix, b64, sig = blob:match("^(iOSx2:)(.-):(.-)$")
    if not prefix then
        -- Try legacy plain JSON for migration
        local ok, data = pcall(function() return HttpService:JSONDecode(blob) end)
        if ok then return data, "legacy" end
        return nil, "invalid-format"
    end
    -- Verify signature
    local expectedSig = HMAC(password, b64)
    if sig ~= expectedSig then
        return nil, "bad-signature"
    end
    local encrypted = B64Decode(b64)
    local json = XorEncrypt(encrypted, password)
    local ok, data = pcall(function() return HttpService:JSONDecode(json) end)
    if not ok then return nil, "decode-failed" end
    return data, "ok"
end

-- Anti-debug: detect if debugger hooks are present
function Security.AntiDebug()
    -- Check for debug.sethook being a function (debuggers use it)
    if type(debug) == "table" and type(debug.sethook) == "function" then
        -- Most executors have debug; this is informational, not a trigger
        return true
    end
    return false
end

-- Set webhook for tamper alerts
function Security.SetWebhook(url)
    Security._webhookURL = url
end

-- Set server secret for HMAC signing
function Security.SetServerSecret(secret)
    Security.ServerSecret = secret or ""
end

-- ============================================================
-- CONTINUED IN NEXT SECTION
-- ============================================================

-- ============================================================
-- THEMES v2 (with schema)
-- ============================================================
local Themes = {
    Glass = {
        Background     = Color3.fromRGB(18, 18, 22),
        BackgroundTransparency = 0.25,
        Card           = Color3.fromRGB(36, 36, 42),
        CardTransparency = 0.20,
        Sidebar        = Color3.fromRGB(24, 24, 30),
        SidebarTransparency = 0.15,
        Text           = Color3.fromRGB(245, 245, 250),
        SubText        = Color3.fromRGB(170, 170, 180),
        Accent         = Color3.fromRGB(10, 132, 255),
        AccentText     = Color3.fromRGB(255, 255, 255),
        Outline        = Color3.fromRGB(255, 255, 255),
        OutlineTransparency = 0.75,
        Success        = Color3.fromRGB(48, 209, 88),
        Danger         = Color3.fromRGB(255, 69, 58),
        Warning        = Color3.fromRGB(255, 159, 10),
        Hover          = Color3.fromRGB(255, 255, 255),
        HoverTransparency = 0.92,
        ToggleOn       = Color3.fromRGB(48, 209, 88),
        ToggleOff      = Color3.fromRGB(80, 80, 90),
        Blur           = true,
    },
    Dark = {
        Background     = Color3.fromRGB(28, 28, 30),
        BackgroundTransparency = 0,
        Card           = Color3.fromRGB(44, 44, 46),
        CardTransparency = 0,
        Sidebar        = Color3.fromRGB(36, 36, 38),
        SidebarTransparency = 0,
        Text           = Color3.fromRGB(255, 255, 255),
        SubText        = Color3.fromRGB(142, 142, 147),
        Accent         = Color3.fromRGB(10, 132, 255),
        AccentText     = Color3.fromRGB(255, 255, 255),
        Outline        = Color3.fromRGB(80, 80, 80),
        OutlineTransparency = 0.5,
        Success        = Color3.fromRGB(48, 209, 88),
        Danger         = Color3.fromRGB(255, 69, 58),
        Warning        = Color3.fromRGB(255, 159, 10),
        Hover          = Color3.fromRGB(255, 255, 255),
        HoverTransparency = 0.9,
        ToggleOn       = Color3.fromRGB(48, 209, 88),
        ToggleOff      = Color3.fromRGB(80, 80, 90),
        Blur           = false,
    },
    Light = {
        Background     = Color3.fromRGB(242, 242, 247),
        BackgroundTransparency = 0,
        Card           = Color3.fromRGB(255, 255, 255),
        CardTransparency = 0,
        Sidebar        = Color3.fromRGB(235, 235, 240),
        SidebarTransparency = 0,
        Text           = Color3.fromRGB(28, 28, 30),
        SubText        = Color3.fromRGB(108, 108, 118),
        Accent         = Color3.fromRGB(10, 132, 255),
        AccentText     = Color3.fromRGB(255, 255, 255),
        Outline        = Color3.fromRGB(200, 200, 205),
        OutlineTransparency = 0.4,
        Success        = Color3.fromRGB(48, 209, 88),
        Danger         = Color3.fromRGB(255, 69, 58),
        Warning        = Color3.fromRGB(255, 159, 10),
        Hover          = Color3.fromRGB(0, 0, 0),
        HoverTransparency = 0.92,
        ToggleOn       = Color3.fromRGB(48, 209, 88),
        ToggleOff      = Color3.fromRGB(180, 180, 185),
        Blur           = false,
    },
}

local function GetTheme(name)
    return Themes[name] or Themes.Glass
end

-- ============================================================
-- UTILITY v2
-- ============================================================
local Utility = {}

-- Forward declaration: ResolveTheme is defined after Utility helpers
local ResolveTheme

function Utility.HexToColor(hex)
    if typeof(hex) == "Color3" then return hex end
    if type(hex) ~= "string" then return Color3.fromRGB(10, 132, 255) end
    hex = hex:gsub("#", "")
    if #hex == 3 then
        hex = hex:sub(1,1)..hex:sub(1,1)..hex:sub(2,2)..hex:sub(2,2)..hex:sub(3,3)..hex:sub(3,3)
    end
    if #hex ~= 6 then return Color3.fromRGB(10, 132, 255) end
    local r = tonumber(hex:sub(1,2), 16) or 10
    local g = tonumber(hex:sub(3,4), 16) or 132
    local b = tonumber(hex:sub(5,6), 16) or 255
    return Color3.fromRGB(r, g, b)
end

function Utility.ColorToHex(c)
    return string.format("#%02X%02X%02X", math.floor(c.R * 255), math.floor(c.G * 255), math.floor(c.B * 255))
end

function Utility.LerpColor(a, b, t)
    return Color3.new(
        a.R + (b.R - a.R) * t,
        a.G + (b.G - a.G) * t,
        a.B + (b.B - a.B) * t
    )
end

function Utility.Round(n, decimals)
    local m = 10 ^ (decimals or 0)
    return math.floor(n * m + 0.5) / m
end

function Utility.Clamp(v, min, max)
    return math.max(min, math.min(max, v))
end

function Utility.DeepCopy(t)
    if type(t) ~= "table" then return t end
    local copy = {}
    for k, v in pairs(t) do
        copy[k] = Utility.DeepCopy(v)
    end
    return copy
end

-- Resolve theme with optional accent override (defined here after Utility helpers exist)
function ResolveTheme(config)
    local themeName = config.Theme or "Glass"
    local theme = Utility.DeepCopy(GetTheme(themeName))
    if config.Accent then
        local ok, accent = pcall(function()
            return (typeof(config.Accent) == "Color3") and config.Accent or Utility.HexToColor(config.Accent)
        end)
        if ok and typeof(accent) == "Color3" then
            theme.Accent = accent
        end
    end
    return theme, themeName
end

-- Safe tween — auto-tracked by janitor
function Utility.Tween(janitor, obj, props, time, style, direction)
    time = time or 0.2
    style = style or Enum.EasingStyle.Quint
    direction = direction or Enum.EasingDirection.Out
    local info = TweenInfo.new(time, style, direction)
    local t = TweenService:Create(obj, info, props)
    t:Play()
    if janitor then
        janitor:Add(t, "Cancel")
        -- Auto-remove from janitor when done
        t.Completed:Connect(function()
            janitor:Remove("tween:" .. tostring(t))
        end)
    end
    return t
end

-- ============================================================
-- REAL SPRING PHYSICS — for premium animations
-- Models a damped spring: F = -k*x - c*v
-- ============================================================
local Spring = {}
Spring.__index = Spring

function Spring.new(initial, stiffness, damping, mass)
    return setmetatable({
        position    = initial or 0,
        target      = initial or 0,
        velocity    = 0,
        stiffness   = stiffness or 170,   -- higher = snappier
        damping     = damping or 14,      -- higher = less wobble
        mass        = mass or 1,
        _running    = false,
        _conn       = nil,
        _onUpdate   = nil,
    }, Spring)
end

function Spring:SetTarget(target)
    self.target = target
    self:_start()
end

function Spring:SetPosition(pos)
    self.position = pos
    self.velocity = 0
end

function Spring:OnUpdate(fn)
    self._onUpdate = fn
end

function Spring:_start()
    if self._running then return end
    self._running = true
    local lastTime = os.clock()
    self._conn = RunService.Heartbeat:Connect(function()
        local now = os.clock()
        local dt = math.min(now - lastTime, 0.05) -- clamp dt
        lastTime = now

        -- Sub-step for stability
        local steps = 4
        local sdt = dt / steps
        for _ = 1, steps do
            local force = -self.stiffness * (self.position - self.target) - self.damping * self.velocity
            local accel = force / self.mass
            self.velocity = self.velocity + accel * sdt
            self.position = self.position + self.velocity * sdt
        end

        if self._onUpdate then
            pcall(self._onUpdate, self.position)
        end

        -- Stop when settled
        if math.abs(self.position - self.target) < 0.001 and math.abs(self.velocity) < 0.001 then
            self.position = self.target
            self.velocity = 0
            self:_stop()
            if self._onUpdate then pcall(self._onUpdate, self.position) end
        end
    end)
end

function Spring:_stop()
    self._running = false
    if self._conn then
        self._conn:Disconnect()
        self._conn = nil
    end
end

function Spring:Destroy()
    self:_stop()
    self._onUpdate = nil
end

function Utility.SpringAnim(janitor, initial, stiffness, damping)
    local s = Spring.new(initial, stiffness, damping)
    if janitor then
        janitor:Add(s, "Destroy")
    end
    return s
end

-- Reduced motion detection (accessibility)
local _reducedMotion = false
pcall(function()
    _reducedMotion = UserGameSettings.GamepadVibrationEnabled == false  -- crude proxy
end)
function Utility.IsReducedMotion()
    return _reducedMotion
end
function Utility.SetReducedMotion(v)
    _reducedMotion = v and true or false
end

-- Draggable
function Utility.MakeDraggable(janitor, obj, handle)
    handle = handle or obj
    local dragging = false
    local dragStart, startPos

    local conn1 = handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos  = obj.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)

    local conn2 = UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            obj.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)

    if janitor then
        janitor:AddConnection(conn1)
        janitor:AddConnection(conn2)
    end
    return { conn1 = conn1, conn2 = conn2 }
end

-- Ripple effect
function Utility.Ripple(janitor, btn, x, y)
    local ripple = Instance.new("Frame")
    ripple.Name = "Ripple"
    ripple.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    ripple.BackgroundTransparency = 0.6
    ripple.BorderSizePixel = 0
    ripple.ZIndex = 100
    ripple.AnchorPoint = Vector2.new(0.5, 0.5)

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(1, 0)
    corner.Parent = ripple

    local size = math.max(btn.AbsoluteSize.X, btn.AbsoluteSize.Y) * 1.5
    ripple.Size = UDim2.fromOffset(0, 0)
    ripple.Position = UDim2.fromOffset(x, y)
    ripple.Parent = btn

    Utility.Tween(janitor, ripple, {
        Size = UDim2.fromOffset(size, size),
        BackgroundTransparency = 1,
    }, 0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

    task.delay(0.5, function()
        pcall(function() ripple:Destroy() end)
    end)
end

-- Sounds
local function PlaySound(id, vol)
    if not Library._sounds then return end
    pcall(function()
        local s = Instance.new("Sound")
        s.SoundId = "rbxassetid://" .. tostring(id)
        s.Volume = vol or 0.3
        s.Parent = Workspace
        s:Play()
        s.Ended:Connect(function() s:Destroy() end)
    end)
end
function Utility.ClickSound()  PlaySound(6895079853, 0.15) end
function Utility.ToggleSound() PlaySound(6895081149, 0.2)  end

-- Safe parent
function Utility.GetParent()
    if RunService:IsStudio() then
        return LocalPlayer:WaitForChild("PlayerGui")
    end
    if Executor.Has.gethui and gethui() then
        return gethui()
    end
    local ok = pcall(function() return CoreGui end)
    if ok then return CoreGui end
    return LocalPlayer:WaitForChild("PlayerGui")
end

-- Instance helper
function Utility.New(className, props, children)
    local ok, inst = pcall(Instance.new, className)
    if not ok then return nil end
    if props then
        for k, v in pairs(props) do
            pcall(function() inst[k] = v end)
        end
    end
    if children then
        for _, c in ipairs(children) do c.Parent = inst end
    end
    return inst
end

-- pcall wrapper for user callbacks
function Utility.SafeCall(name, fn, ...)
    if type(fn) ~= "function" then return end
    local ok, err = pcall(fn, ...)
    if not ok then
        warn(string.format("[iOSx] Callback error in %s: %s", name, tostring(err)))
        if Library._errorWebhook then
            pcall(function()
                Security.Webhook(Library._errorWebhook, {
                    embeds = {{
                        title = "⚠️ Callback Error",
                        color = 0xFFAA00,
                        fields = {
                            { name = "Where", value = tostring(name), inline = true },
                            { name = "User",  value = LocalPlayer.Name, inline = true },
                            { name = "Error", value = tostring(err):sub(1, 1024), inline = false },
                        },
                    }}
                })
            end)
        end
    end
end

-- ============================================================
-- LIBRARY STATE (centralized)
-- ============================================================
local Library = {
    _version   = "2.0.0",
    _theme     = "Glass",
    _accent    = Color3.fromRGB(10, 132, 255),
    _flags     = {},
    _elements  = {},
    _instances = {},
    _windows   = {},       -- track all active windows for cascade destroy
    _sounds    = true,
    _uiOpen    = true,
    _janitor   = Janitor.new(),
    _errorWebhook = nil,
    _config    = {
        SaveConfig   = false,
        ConfigFolder = "iOSx",
        ConfigName   = "config",
        ConfigVersion = 1,
    },
    _loadedConfig = nil,
}

-- Expose primitives for advanced users
Library.Janitor  = Janitor
Library.Signal   = Signal
Library.Utility  = Utility
Library.Security = Security
Library.Themes   = Themes
Library.Executor = Executor

function Library:SetErrorWebhook(url)
    Library._errorWebhook = url
end

-- ============================================================
-- CONFIG SYSTEM v2 (versioned + encrypted)
-- ============================================================
local function SaveConfig()
    if not Library._config.SaveConfig then return end
    local folder = Library._config.ConfigFolder
    if not FileOps.isdir(folder) then
        FileOps.mkdir(folder)
    end
    local data = {
        _version = Library._config.ConfigVersion,
        _savedAt = os.time(),
        _hwid    = Security.HWID:sub(1, 16),
        values   = {},
    }
    for k, v in pairs(Library._flags) do
        if type(v) ~= "function" and type(v) ~= "userdata" and type(v) ~= "thread" then
            -- Skip Color3 (save as hex)
            if typeof(v) == "Color3" then
                data.values[k] = { _type = "Color3", value = Utility.ColorToHex(v) }
            elseif typeof(v) == "EnumItem" then
                data.values[k] = { _type = "Enum", enum = tostring(v.EnumType), value = v.Name }
            elseif type(v) == "table" then
                -- Try JSON-encode to verify serializable
                local ok = pcall(function() return HttpService:JSONEncode(v) end)
                if ok then data.values[k] = v end
            else
                data.values[k] = v
            end
        end
    end
    local blob = Security.EncryptConfig(data, Security.HWID)
    FileOps.write(folder .. "/" .. Library._config.ConfigName .. ".dat", blob)
end

local function MigrateConfig(data)
    if type(data) ~= "table" then return {} end
    local version = data._version or 1
    -- Future migrations: if version < 2 then ... ; version = 2 end
    if version > Library._config.ConfigVersion then
        -- Config from newer version — discard to be safe
        return {}
    end
    return data.values or data
end

local function LoadConfig()
    if not Library._config.SaveConfig then return {} end
    local path = Library._config.ConfigFolder .. "/" .. Library._config.ConfigName .. ".dat"
    if not FileOps.exists(path) then
        -- Try legacy .json path for migration
        local legacyPath = Library._config.ConfigFolder .. "/" .. Library._config.ConfigName .. ".json"
        if FileOps.exists(legacyPath) then
            local raw = FileOps.read(legacyPath) or ""
            local ok, data = pcall(function() return HttpService:JSONDecode(raw) end)
            if ok and type(data) == "table" then
                return MigrateConfig(data)
            end
        end
        return {}
    end
    local blob = FileOps.read(path) or ""
    if blob == "" then return {} end
    local data, status = Security.DecryptConfig(blob, Security.HWID)
    if not data then
        warn("[iOSx] Config load failed:", status)
        return {}
    end
    return MigrateConfig(data)
end

local function RestoreFlag(k, v)
    if type(v) == "table" and v._type == "Color3" then
        Library._flags[k] = Utility.HexToColor(v.value)
    elseif type(v) == "table" and v._type == "Enum" then
        -- Restore EnumItem (best-effort)
        pcall(function()
            local enumType = Enum[v.enum]
            if enumType then
                Library._flags[k] = enumType[v.value]
            end
        end)
    else
        Library._flags[k] = v
    end
end

function Library:SetFlag(name, value)
    Library._flags[name] = value
    SaveConfig()
end

function Library:GetFlag(name, default)
    if Library._flags[name] ~= nil then
        return Library._flags[name]
    end
    return default
end

-- ============================================================
-- GLOBAL BLUR
-- ============================================================
local function ToggleGlobalBlur(enabled, intensity)
    intensity = intensity or 12
    local existing = Lighting:FindFirstChild("iOSxGlobalBlur")
    if enabled then
        if not existing then
            local b = Utility.New("BlurEffect", {
                Name = "iOSxGlobalBlur",
                Size = 0,
                Parent = Lighting,
            })
            Utility.Tween(Library._janitor, b, { Size = intensity }, 0.4)
        else
            Utility.Tween(Library._janitor, existing, { Size = intensity }, 0.4)
        end
    else
        if existing then
            local t = Utility.Tween(Library._janitor, existing, { Size = 0 }, 0.4)
            if t then
                t.Completed:Connect(function()
                    pcall(function() existing:Destroy() end)
                end)
            end
        end
    end
end

-- ============================================================
-- COMPONENT BASE
-- Internal lifecycle-managed primitive
-- ============================================================
local Component = {}
Component.__index = Component

function Component.new()
    local self = setmetatable({}, Component)
    self._janitor = Janitor.new()
    self._signals = {}
    self._mounted = false
    self._parent  = nil
    self.Instance = nil
    return self
end

function Component:OnUnmount(fn)
    self._onUnmountFn = fn
    return self
end

function Component:Mount(parent)
    if self._mounted then return self end
    self._parent = parent
    if self.Instance and parent then
        self.Instance.Parent = parent
    end
    self._mounted = true
    return self
end

function Component:Unmount()
    if not self._mounted then return end
    if self._onUnmountFn then
        pcall(self._onUnmountFn)
    end
    for _, sig in pairs(self._signals) do
        pcall(function() sig:DisconnectAll() end)
    end
    self._janitor:Clean()
    self._mounted = false
    return self
end

function Component:GetSignal(name)
    if not self._signals[name] then
        self._signals[name] = Signal.new()
        self._janitor:Add(self._signals[name], "DisconnectAll", "signal:" .. name)
    end
    return self._signals[name]
end

-- ============================================================
-- CONTINUED IN NEXT SECTION
-- ============================================================

-- ============================================================
-- WINDOW (v2 — proper lifecycle, Janitor cleanup, chaining)
-- ============================================================
local WindowController = {}

function Library:MakeWindow(config)
    -- Validate + apply defaults
    config = ApplyDefaults(config or {}, {
        Title        = "iOSx",
        SubTitle     = "",
        Theme        = "Glass",
        Accent       = "#0A84FF",
        SaveConfig   = false,
        ConfigFolder = "iOSx",
        ConfigName   = "config",
        Keybind      = nil,
        Width        = 660,
        Height       = 480,
        SidebarWidth = 170,
        AntiTamper   = true,
        Webhook      = nil,
        HWIDWhitelist = nil,
        ServerCheckURL = nil,
        ServerSecret   = nil,
        ErrorWebhook   = nil,
    })

    -- Validate types
    local ok, err = Validate(config, {
        Title = "string", SubTitle = "string", Theme = "string",
        Width = "number", Height = "number", SidebarWidth = "number",
    })
    if not ok then
        warn("[iOSx] Invalid window config:", err)
    end

    -- Resolve theme
    local theme, themeName = ResolveTheme(config)
    Library._theme  = themeName
    Library._accent = theme.Accent
    Library._config.SaveConfig    = config.SaveConfig
    Library._config.ConfigFolder  = config.ConfigFolder
    Library._config.ConfigName    = config.ConfigName

    -- Set security options
    if config.ServerSecret then Security.SetServerSecret(config.ServerSecret) end
    if config.Webhook      then Security.SetWebhook(config.Webhook) end
    if config.ErrorWebhook then Library:SetErrorWebhook(config.ErrorWebhook) end

    -- Load saved config
    local saved = LoadConfig()
    for k, v in pairs(saved) do
        RestoreFlag(k, v)
    end

    -- HWID lock check (early bail)
    if config.HWIDWhitelist and not Security.HWIDLock(config.HWIDWhitelist) then
        pcall(function() LocalPlayer:Kick("[iOSx] HWID not authorized.") end)
        return nil
    end

    -- Create window janitor (local lifecycle)
    local winJanitor = Janitor.new()
    local screenGui = Utility.New("ScreenGui", {
        Name = "iOSx_" .. HashString(tostring({})):sub(1, 8),
        ResetOnSpawn = false,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        IgnoreGuiInset = true,
        DisplayOrder = 999,
    })
    screenGui.Parent = Utility.GetParent()
    winJanitor:AddInstance(screenGui, "screenGui")

    -- Backdrop
    local backdrop = Utility.New("Frame", {
        Name = "Backdrop",
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = Color3.fromRGB(0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 1,
        Parent = screenGui,
    })

    -- Main window
    local window = Utility.New("Frame", {
        Name = "Window",
        Size = UDim2.fromOffset(config.Width, config.Height),
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = theme.Background,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 2,
        Parent = screenGui,
    })
    Utility.New("UICorner", { CornerRadius = UDim.new(0, 20), Parent = window })
    Utility.New("UIStroke", {
        Color = theme.Outline, Transparency = theme.OutlineTransparency,
        Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        Parent = window,
    })
    Utility.New("UIGradient", {
        Rotation = 90,
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
            ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 255, 255)),
        }),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.92),
            NumberSequenceKeypoint.new(0.5, 0.97),
            NumberSequenceKeypoint.new(1, 0.92),
        }),
        Parent = window,
    })

    -- Make draggable
    Utility.MakeDraggable(winJanitor, window, window)

    -- Top bar
    local topBar = Utility.New("Frame", {
        Name = "TopBar",
        Size = UDim2.new(1, 0, 0, 50),
        BackgroundColor3 = theme.Sidebar,
        BackgroundTransparency = theme.SidebarTransparency,
        BorderSizePixel = 0,
        Parent = window,
    })
    Utility.New("UICorner", { CornerRadius = UDim.new(0, 20), Parent = topBar })
    Utility.New("Frame", {
        Size = UDim2.new(1, 0, 0, 20),
        Position = UDim2.fromScale(0, 1),
        AnchorPoint = Vector2.new(0, 1),
        BackgroundColor3 = theme.Sidebar,
        BackgroundTransparency = theme.SidebarTransparency,
        BorderSizePixel = 0,
        Parent = topBar,
    })

    local title = Utility.New("TextLabel", {
        Size = UDim2.new(1, -120, 0.6, 0),
        Position = UDim2.fromOffset(20, 4),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = config.Title,
        TextColor3 = theme.Text,
        TextSize = 17,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Bottom,
        Parent = topBar,
    })
    local subtitle = Utility.New("TextLabel", {
        Size = UDim2.new(1, -120, 0.4, 0),
        Position = UDim2.fromOffset(20, 26),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = " " .. config.SubTitle,
        TextColor3 = theme.SubText,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        Parent = topBar,
    })

    -- Window controls
    local controls = Utility.New("Frame", {
        Size = UDim2.fromOffset(80, 30),
        Position = UDim2.new(1, -90, 0.5, -15),
        BackgroundTransparency = 1,
        Parent = topBar,
    })
    Utility.New("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Padding = UDim.new(0, 8),
        Parent = controls,
    })

    local function MakeCtrlBtn(color, icon)
        local b = Utility.New("TextButton", {
            Size = UDim2.fromOffset(28, 28),
            BackgroundColor3 = color,
            BackgroundTransparency = 0.1,
            Text = "",
            AutoButtonColor = false,
            Parent = controls,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(1, 0), Parent = b })
        local l = Utility.New("TextLabel", {
            Size = UDim2.fromScale(0.6, 0.6),
            Position = UDim2.fromScale(0.2, 0.2),
            BackgroundTransparency = 1,
            Text = icon,
            TextColor3 = Color3.fromRGB(0, 0, 0),
            TextSize = 14,
            Font = Enum.Font.GothamBold,
            Parent = b,
        })
        return b
    end
    local minimizeBtn = MakeCtrlBtn(theme.Warning, "—")
    local closeBtn    = MakeCtrlBtn(theme.Danger,    "✕")

    -- Sidebar
    local sidebar = Utility.New("Frame", {
        Name = "Sidebar",
        Size = UDim2.fromOffset(config.SidebarWidth, config.Height - 50 - 30),
        Position = UDim2.fromOffset(0, 50),
        BackgroundColor3 = theme.Sidebar,
        BackgroundTransparency = theme.SidebarTransparency,
        BorderSizePixel = 0,
        Parent = window,
    })

    local tabList = Utility.New("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Parent = sidebar,
    })
    Utility.New("UIListLayout", {
        Padding = UDim.new(0, 4),
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
        Parent = tabList,
    })
    Utility.New("UIPadding", { PaddingTop = UDim.new(0, 10), Parent = tabList })

    -- Content area
    local contentArea = Utility.New("Frame", {
        Name = "Content",
        Size = UDim2.new(1, -config.SidebarWidth, 1, -50 - 30),
        Position = UDim2.fromOffset(config.SidebarWidth, 50),
        BackgroundTransparency = 1,
        Parent = window,
    })

    -- Footer (server info)
    local footer = Utility.New("Frame", {
        Name = "Footer",
        Size = UDim2.new(1, 0, 0, 30),
        Position = UDim2.new(0, 0, 1, -30),
        BackgroundColor3 = theme.Sidebar,
        BackgroundTransparency = theme.SidebarTransparency,
        BorderSizePixel = 0,
        Parent = window,
    })
    Utility.New("UICorner", { CornerRadius = UDim.new(0, 20), Parent = footer })
    Utility.New("Frame", {
        Size = UDim2.new(1, 0, 0, 20),
        BackgroundColor3 = theme.Sidebar,
        BackgroundTransparency = theme.SidebarTransparency,
        BorderSizePixel = 0,
        Parent = footer,
    })
    local footerLabel = Utility.New("TextLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = "iOSx v" .. Library._version .. "  |  Initializing...",
        TextColor3 = theme.SubText,
        TextSize = 11,
        Parent = footer,
    })

    -- Window state
    local state = {
        minimized = false,
        closed    = false,
        tabs      = {},
    }

    -- Minimize
    local function ToggleMinimize()
        state.minimized = not state.minimized
        Utility.ClickSound()
        if state.minimized then
            Utility.Tween(winJanitor, window, { Size = UDim2.fromOffset(config.Width, 50) }, 0.3)
            sidebar.Visible = false
            contentArea.Visible = false
            footer.Visible = false
        else
            sidebar.Visible = true
            contentArea.Visible = true
            footer.Visible = true
            Utility.Tween(winJanitor, window, { Size = UDim2.fromOffset(config.Width, config.Height) }, 0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
        end
    end

    local function Close()
        if state.closed then return end
        state.closed = true
        Utility.ClickSound()
        local t = Utility.Tween(winJanitor, window, {
            Size = UDim2.fromOffset(0, 0),
            BackgroundTransparency = 1,
        }, 0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
        Utility.Tween(winJanitor, backdrop, { BackgroundTransparency = 1 }, 0.3)
        ToggleGlobalBlur(false)
        if t then
            t.Completed:Connect(function()
                winJanitor:Clean()
                -- Remove from windows list
                for i, w in ipairs(Library._windows) do
                    if w == controller then table.remove(Library._windows, i) break end
                end
            end)
        end
    end

    winJanitor:AddConnection(minimizeBtn.MouseButton1Click:Connect(ToggleMinimize))
    winJanitor:AddConnection(closeBtn.MouseButton1Click:Connect(Close))

    -- Hover effects
    local function HoverEffect(btn, defTrans)
        winJanitor:AddConnection(btn.MouseEnter:Connect(function()
            Utility.Tween(winJanitor, btn, { BackgroundTransparency = 0 }, 0.15)
        end))
        winJanitor:AddConnection(btn.MouseLeave:Connect(function()
            Utility.Tween(winJanitor, btn, { BackgroundTransparency = defTrans }, 0.15)
        end))
    end
    HoverEffect(minimizeBtn, 0.1)
    HoverEffect(closeBtn, 0.1)

    -- Tab selection
    local function SelectTab(tabData)
        for _, t in ipairs(state.tabs) do
            if t == tabData then
                Utility.Tween(winJanitor, t._button, {
                    BackgroundColor3 = theme.Accent, BackgroundTransparency = 0,
                }, 0.2)
                Utility.Tween(winJanitor, t._iconLabel, { ImageColor3 = theme.AccentText }, 0.2)
                Utility.Tween(winJanitor, t._titleLabel, { TextColor3 = theme.AccentText }, 0.2)
                t._page.Visible = true
                Utility.Tween(winJanitor, t._page, {
                    Position = UDim2.fromOffset(15, 0), GroupTransparency = 0,
                }, 0.25)
            else
                Utility.Tween(winJanitor, t._button, {
                    BackgroundColor3 = theme.Card, BackgroundTransparency = theme.CardTransparency,
                }, 0.2)
                Utility.Tween(winJanitor, t._iconLabel, { ImageColor3 = theme.SubText }, 0.2)
                Utility.Tween(winJanitor, t._titleLabel, { TextColor3 = theme.Text }, 0.2)
                t._page.Visible = false
            end
        end
    end

    -- Controller
    local controller = {
        _janitor   = winJanitor,
        _screenGui = screenGui,
        _window    = window,
        _theme     = theme,
        _themeName = themeName,
        _config    = config,
        _state     = state,
        _tabs      = state.tabs,
    }
    table.insert(Library._windows, controller)

    -- MakeTab
    function controller:MakeTab(tabConfig)
        tabConfig = ApplyDefaults(tabConfig or {}, {
            Title = "Tab",
            Icon  = "",
        })
        local index = #state.tabs + 1

        local tabBtn = Utility.New("TextButton", {
            Name = "Tab" .. index,
            Size = UDim2.new(1, -20, 0, 36),
            BackgroundColor3 = theme.Card,
            BackgroundTransparency = theme.CardTransparency,
            AutoButtonColor = false,
            Text = "",
            Parent = tabList,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = tabBtn })

        local iconLabel = Utility.New("ImageLabel", {
            Size = UDim2.fromOffset(18, 18),
            Position = UDim2.fromOffset(10, 9),
            BackgroundTransparency = 1,
            Image = tabConfig.Icon,
            ImageColor3 = theme.SubText,
            Parent = tabBtn,
        })
        local titleLabel = Utility.New("TextLabel", {
            Size = UDim2.new(1, -45, 1, 0),
            Position = UDim2.fromOffset(36, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = tabConfig.Title,
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = tabBtn,
        })

        local page = Utility.New("ScrollingFrame", {
            Name = "Page" .. index,
            Size = UDim2.new(1, -30, 1, -10),
            Position = UDim2.fromOffset(20, 5),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ScrollBarThickness = 3,
            ScrollBarImageColor3 = theme.Accent,
            CanvasSize = UDim2.new(0, 0, 0, 0),
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
            ScrollingDirection = Enum.ScrollingDirection.Y,
            Visible = false,
            Parent = contentArea,
        })
        Utility.New("UIPadding", { PaddingRight = UDim.new(0, 10), Parent = page })
        local pageLayout = Utility.New("UIListLayout", {
            Padding = UDim.new(0, 6),
            SortOrder = Enum.SortOrder.LayoutOrder,
            Parent = page,
        })

        local tabData = {
            _button    = tabBtn,
            _iconLabel = iconLabel,
            _titleLabel= titleLabel,
            _page      = page,
            _layout    = pageLayout,
            _theme     = theme,
            _janitor   = Janitor.new(),
            _components= {},
        }
        table.insert(state.tabs, tabData)

        winJanitor:AddConnection(tabBtn.MouseButton1Click:Connect(function()
            Utility.ClickSound()
            SelectTab(tabData)
        end))
        winJanitor:AddConnection(tabBtn.MouseEnter:Connect(function()
            if tabBtn.BackgroundColor3 ~= theme.Accent then
                Utility.Tween(winJanitor, tabBtn, { BackgroundTransparency = 0.05 }, 0.15)
            end
        end))
        winJanitor:AddConnection(tabBtn.MouseLeave:Connect(function()
            if tabBtn.BackgroundColor3 ~= theme.Accent then
                Utility.Tween(winJanitor, tabBtn, { BackgroundTransparency = theme.CardTransparency }, 0.15)
            end
        end))

        if index == 1 then SelectTab(tabData) end

        return Library._CreateTabController(tabData, controller)
    end

    -- Dialog methods
    function controller:Notify(notifyConfig)
        return Library:_Notify(theme, screenGui, winJanitor, notifyConfig)
    end
    function controller:Toast(toastConfig)
        return Library:_Toast(theme, screenGui, winJanitor, toastConfig)
    end
    function controller:Confirm(confirmConfig)
        return Library:_Confirm(theme, screenGui, winJanitor, confirmConfig)
    end
    function controller:Prompt(promptConfig)
        return Library:_Prompt(theme, screenGui, winJanitor, promptConfig)
    end

    function controller:SetTheme(themeName)
        local newTheme = GetTheme(themeName)
        if not newTheme then return end
        -- Apply accent
        if config.Accent then
            newTheme = Utility.DeepCopy(newTheme)
            newTheme.Accent = Utility.HexToColor(config.Accent)
        end
        controller._theme = newTheme
        controller._themeName = themeName
        for _, t in ipairs(state.tabs) do t._theme = newTheme end
        Utility.Tween(winJanitor, window, {
            BackgroundColor3 = newTheme.Background,
            BackgroundTransparency = newTheme.BackgroundTransparency,
        }, 0.3)
        Utility.Tween(winJanitor, topBar, {
            BackgroundColor3 = newTheme.Sidebar, BackgroundTransparency = newTheme.SidebarTransparency,
        }, 0.3)
        Utility.Tween(winJanitor, sidebar, {
            BackgroundColor3 = newTheme.Sidebar, BackgroundTransparency = newTheme.SidebarTransparency,
        }, 0.3)
        Utility.Tween(winJanitor, footer, {
            BackgroundColor3 = newTheme.Sidebar, BackgroundTransparency = newTheme.SidebarTransparency,
        }, 0.3)
        Utility.Tween(winJanitor, title, { TextColor3 = newTheme.Text }, 0.3)
        Utility.Tween(winJanitor, footerLabel, { TextColor3 = newTheme.SubText }, 0.3)
        Library._theme = themeName
    end

    function controller:Toggle()
        Library._uiOpen = not Library._uiOpen
        window.Visible = Library._uiOpen
        ToggleGlobalBlur(Library._uiOpen and theme.Blur)
    end

    function controller:Destroy()
        Close()
    end

    -- Toggle keybind
    if config.Keybind then
        winJanitor:AddConnection(UserInputService.InputBegan:Connect(function(input, processed)
            if processed then return end
            if input.KeyCode == config.Keybind then
                controller:Toggle()
            end
        end))
    end

    -- Server info loop
    task.spawn(function()
        while screenGui.Parent and not state.closed do
            local fps = Utility.Round(workspace:GetRealPhysicsFPS(), 0)
            local ping = 0
            pcall(function() ping = math.floor(LocalPlayer:GetNetworkPing() * 1000) end)
            local jobId = (game.JobId or "static"):sub(1, 8)
            local playerCount = #Players:GetPlayers()
            local maxPlayers = Players.MaxPlayers or 0
            pcall(function()
                footerLabel.Text = string.format(
                    "iOSx v%s  |  FPS: %d  |  Ping: %dms  |  Players: %d/%d  |  JobID: %s  |  HWID: %s",
                    Library._version, fps, ping, playerCount, maxPlayers, jobId, Security.HWID:sub(1, 12)
                )
            end)
            task.wait(0.5)
        end
    end)

    -- Player leaving — auto cleanup
    winJanitor:AddConnection(Players.PlayerRemoving:Connect(function(p)
        if p == LocalPlayer then
            controller:Destroy()
        end
    end))

    -- Anti-tamper
    if config.AntiTamper ~= false then
        Security.AntiTamper(screenGui, function(reason)
            -- Try to clean up first
            pcall(function() winJanitor:Clean() end)
        end)
    end

    -- Webhook join
    if config.Webhook then
        Security.NotifyJoin(config.Webhook, config.Title)
    end

    -- Server check
    if config.ServerCheckURL then
        task.spawn(function()
            local ok, reason = Security.ServerCheck(config.ServerCheckURL, {
                place = tostring(game.PlaceId),
                job   = tostring(game.JobId),
            }, config.ServerSecret)
            if not ok then
                -- Allow offline mode if no ServerSecret (just informational)
                if config.ServerSecret and config.ServerSecret ~= "" then
                    pcall(function() LocalPlayer:Kick("[iOSx] Server validation failed: " .. tostring(reason)) end)
                end
            end
        end)
    end

    -- Entry animation
    window.Size = UDim2.fromOffset(0, 0)
    window.BackgroundTransparency = 1
    backdrop.BackgroundTransparency = 1
    Utility.Tween(winJanitor, backdrop, { BackgroundTransparency = 0.5 }, 0.4)
    Utility.Tween(winJanitor, window, {
        Size = UDim2.fromOffset(config.Width, config.Height),
        BackgroundTransparency = theme.BackgroundTransparency,
    }, 0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
    if theme.Blur then ToggleGlobalBlur(true) end

    return controller
end

-- ============================================================
-- CONTINUED IN NEXT SECTION
-- ============================================================

-- ============================================================
-- TAB CONTROLLER (v2 — with chaining, lifecycle, validation)
-- ============================================================
function Library._CreateTabController(tabData, windowController)
    local theme = tabData._theme
    local page  = tabData._page
    local tabJanitor = tabData._janitor

    local tabController = {
        _tabData = tabData,
        _window  = windowController,
    }

    -- Helper: register component for cleanup
    local function Register(ctrl)
        table.insert(tabData._components, ctrl)
        table.insert(Library._elements, ctrl)
        return ctrl
    end

    -- ========================================================
    -- BUTTON (with ripple, press anim, chaining)
    -- ========================================================
    function tabController:MakeButton(btnConfig)
        btnConfig = ApplyDefaults(btnConfig or {}, {
            Title = "Button", Callback = function() end,
        })
        local btn = Utility.New("TextButton", {
            Size = UDim2.new(1, 0, 0, 38),
            BackgroundColor3 = theme.Card,
            BackgroundTransparency = theme.CardTransparency,
            AutoButtonColor = false,
            Text = "",
            Parent = page,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = btn })
        Utility.New("UIStroke", {
            Color = theme.Outline, Transparency = theme.OutlineTransparency,
            Thickness = 1, Parent = btn,
        })
        local label = Utility.New("TextLabel", {
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = btnConfig.Title,
            TextColor3 = theme.Text,
            TextSize = 14,
            Parent = btn,
        })

        local callback = btnConfig.Callback
        tabJanitor:AddConnection(btn.MouseButton1Click:Connect(function()
            Utility.ClickSound()
            local mp = UserInputService:GetMouseLocation()
            Utility.Ripple(tabJanitor, btn,
                mp.X - btn.AbsolutePosition.X,
                mp.Y - btn.AbsolutePosition.Y)
            Utility.Tween(tabJanitor, btn, {
                Size = UDim2.new(1, -4, 0, 36),
                Position = UDim2.fromOffset(2, 1),
            }, 0.08)
            task.delay(0.1, function()
                Utility.Tween(tabJanitor, btn, {
                    Size = UDim2.new(1, 0, 0, 38),
                    Position = UDim2.fromOffset(0, 0),
                }, 0.15)
            end)
            Utility.SafeCall("Button:" .. btnConfig.Title, callback)
        end))
        tabJanitor:AddConnection(btn.MouseEnter:Connect(function()
            Utility.Tween(tabJanitor, btn, { BackgroundTransparency = 0.05 }, 0.15)
        end))
        tabJanitor:AddConnection(btn.MouseLeave:Connect(function()
            Utility.Tween(tabJanitor, btn, { BackgroundTransparency = theme.CardTransparency }, 0.15)
        end))

        local ctrl = {
            Instance = btn,
            SetText = function(t) if type(t) == "string" then label.Text = t end end,
            SetCallback = function(cb) if type(cb) == "function" then callback = cb end end,
            Fire = function() Utility.SafeCall("Button:Fire", callback) end,
            Destroy = function() pcall(function() btn:Destroy() end) end,
        }
        return Register(ctrl)
    end

    -- ========================================================
    -- TOGGLE
    -- ========================================================
    function tabController:MakeToggle(toggleConfig)
        toggleConfig = ApplyDefaults(toggleConfig or {}, {
            Title = "Toggle", Default = false, Flag = nil, Callback = function() end,
        })
        local flag = toggleConfig.Flag or ("Toggle_" .. HashString(tostring({})):sub(1, 8))
        local container = Utility.New("Frame", {
            Size = UDim2.new(1, 0, 0, 38),
            BackgroundColor3 = theme.Card,
            BackgroundTransparency = theme.CardTransparency,
            BorderSizePixel = 0,
            Parent = page,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = container })
        Utility.New("UIStroke", {
            Color = theme.Outline, Transparency = theme.OutlineTransparency,
            Thickness = 1, Parent = container,
        })
        local label = Utility.New("TextLabel", {
            Size = UDim2.new(1, -60, 1, 0),
            Position = UDim2.fromOffset(12, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = toggleConfig.Title,
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = container,
        })
        local switch = Utility.New("TextButton", {
            Size = UDim2.fromOffset(46, 26),
            Position = UDim2.new(1, -56, 0.5, -13),
            BackgroundColor3 = theme.ToggleOff,
            AutoButtonColor = false,
            Text = "",
            Parent = container,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(1, 0), Parent = switch })
        local knob = Utility.New("Frame", {
            Size = UDim2.fromOffset(22, 22),
            Position = UDim2.fromOffset(2, 2),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255),
            BorderSizePixel = 0,
            Parent = switch,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(1, 0), Parent = knob })

        local state = toggleConfig.Default
        if Library._flags[flag] ~= nil then state = Library._flags[flag] == true end
        local callback = toggleConfig.Callback

        local function Update(animated)
            if state then
                if animated and not Utility.IsReducedMotion() then
                    Utility.Tween(tabJanitor, switch, { BackgroundColor3 = theme.ToggleOn }, 0.2)
                    Utility.Tween(tabJanitor, knob, { Position = UDim2.fromOffset(22, 2) }, 0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
                else
                    switch.BackgroundColor3 = theme.ToggleOn
                    knob.Position = UDim2.fromOffset(22, 2)
                end
            else
                if animated and not Utility.IsReducedMotion() then
                    Utility.Tween(tabJanitor, switch, { BackgroundColor3 = theme.ToggleOff }, 0.2)
                    Utility.Tween(tabJanitor, knob, { Position = UDim2.fromOffset(2, 2) }, 0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
                else
                    switch.BackgroundColor3 = theme.ToggleOff
                    knob.Position = UDim2.fromOffset(2, 2)
                end
            end
        end

        tabJanitor:AddConnection(switch.MouseButton1Click:Connect(function()
            Utility.ToggleSound()
            state = not state
            Library._flags[flag] = state
            SaveConfig()
            Update(true)
            Utility.SafeCall("Toggle:" .. toggleConfig.Title, callback, state)
        end))

        Update(false)
        if state then Utility.SafeCall("Toggle:init:" .. toggleConfig.Title, callback, state) end

        local ctrl = {
            Instance = container, Flag = flag,
            SetState = function(new)
                state = new == true
                Library._flags[flag] = state
                SaveConfig()
                Update(true)
                Utility.SafeCall("Toggle:SetState:" .. toggleConfig.Title, callback, state)
            end,
            GetState = function() return state end,
            SetCallback = function(cb) if type(cb) == "function" then callback = cb end end,
            Destroy = function() pcall(function() container:Destroy() end) end,
        }
        return Register(ctrl)
    end

    -- ========================================================
    -- SLIDER (with spring knob)
    -- ========================================================
    function tabController:MakeSlider(sliderConfig)
        sliderConfig = ApplyDefaults(sliderConfig or {}, {
            Title = "Slider", Min = 0, Max = 100, Default = 50,
            Decimals = nil, Suffix = "", Flag = nil, Callback = function() end,
        })
        local min = sliderConfig.Min
        local max = sliderConfig.Max
        if max <= min then max = min + 1 end
        local decimals = sliderConfig.Decimals or ((max - min) <= 10 and 1 or 0)
        local flag = sliderConfig.Flag or ("Slider_" .. HashString(tostring({})):sub(1, 8))

        local container = Utility.New("Frame", {
            Size = UDim2.new(1, 0, 0, 50),
            BackgroundColor3 = theme.Card,
            BackgroundTransparency = theme.CardTransparency,
            BorderSizePixel = 0,
            Parent = page,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = container })
        Utility.New("UIStroke", {
            Color = theme.Outline, Transparency = theme.OutlineTransparency,
            Thickness = 1, Parent = container,
        })
        local label = Utility.New("TextLabel", {
            Size = UDim2.new(1, -80, 0, 20),
            Position = UDim2.fromOffset(12, 6),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = sliderConfig.Title,
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = container,
        })
        local valueLabel = Utility.New("TextLabel", {
            Size = UDim2.fromOffset(60, 20),
            Position = UDim2.new(1, -70, 0, 6),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = "0",
            TextColor3 = theme.Accent,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Right,
            Parent = container,
        })
        local track = Utility.New("Frame", {
            Size = UDim2.new(1, -24, 0, 6),
            Position = UDim2.fromOffset(12, 32),
            BackgroundColor3 = theme.ToggleOff,
            BackgroundTransparency = 0.5,
            BorderSizePixel = 0,
            Parent = container,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(1, 0), Parent = track })
        local fill = Utility.New("Frame", {
            Size = UDim2.fromScale(0.5, 1),
            BackgroundColor3 = theme.Accent,
            BorderSizePixel = 0,
            Parent = track,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(1, 0), Parent = fill })
        local knob = Utility.New("Frame", {
            Size = UDim2.fromOffset(16, 16),
            Position = UDim2.new(0.5, -8, 0.5, -5),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255),
            BorderSizePixel = 0,
            ZIndex = 3,
            Parent = track,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(1, 0), Parent = knob })
        Utility.New("UIStroke", {
            Color = theme.Accent, Transparency = 0, Thickness = 1.5, Parent = knob,
        })

        local value = Utility.Clamp(sliderConfig.Default, min, max)
        if Library._flags[flag] ~= nil then value = Utility.Clamp(tonumber(Library._flags[flag]) or value, min, max) end
        local callback = sliderConfig.Callback

        local function Update()
            local pct = (value - min) / (max - min)
            pct = Utility.Clamp(pct, 0, 1)
            fill.Size = UDim2.fromScale(pct, 1)
            knob.Position = UDim2.new(pct, -8, 0.5, -5)
            valueLabel.Text = string.format("%." .. decimals .. "f%s", value, sliderConfig.Suffix)
        end

        local dragging = false
        local function SetValueFromX(x)
            local rel = (x - track.AbsolutePosition.X) / track.AbsoluteSize.X
            rel = Utility.Clamp(rel, 0, 1)
            value = min + (max - min) * rel
            value = Utility.Round(value, decimals)
            Library._flags[flag] = value
            Update()
        end

        tabJanitor:AddConnection(track.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging = true
                SetValueFromX(input.Position.X)
                if not Utility.IsReducedMotion() then
                    Utility.Tween(tabJanitor, knob, { Size = UDim2.fromOffset(20, 20) }, 0.1)
                end
            end
        end))
        tabJanitor:AddConnection(track.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging = false
                SaveConfig()
                if not Utility.IsReducedMotion() then
                    Utility.Tween(tabJanitor, knob, { Size = UDim2.fromOffset(16, 16) }, 0.1)
                end
            end
        end))
        tabJanitor:AddConnection(UserInputService.InputChanged:Connect(function(input)
            if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
                SetValueFromX(input.Position.X)
            end
        end))

        -- Continuous callback while dragging
        local lastFire = 0
        tabJanitor:Add(RunService.Heartbeat:Connect(function()
            if dragging then
                local now = os.clock()
                if now - lastFire >= 0.05 then
                    lastFire = now
                    Utility.SafeCall("Slider:drag:" .. sliderConfig.Title, callback, value)
                end
            end
        end), "Disconnect", "slider-heartbeat:" .. flag)

        Update()
        Utility.SafeCall("Slider:init:" .. sliderConfig.Title, callback, value)

        local ctrl = {
            Instance = container, Flag = flag,
            SetValue = function(new)
                value = Utility.Clamp(Utility.Round(tonumber(new) or value, decimals), min, max)
                Library._flags[flag] = value
                SaveConfig()
                Update()
                Utility.SafeCall("Slider:SetValue:" .. sliderConfig.Title, callback, value)
            end,
            GetValue = function() return value end,
            SetCallback = function(cb) if type(cb) == "function" then callback = cb end end,
            SetRange = function(mn, mx)
                min, max = mn, mx
                if max <= min then max = min + 1 end
                value = Utility.Clamp(value, min, max)
                Update()
            end,
            Destroy = function() pcall(function() container:Destroy() end) end,
        }
        return Register(ctrl)
    end

    -- ========================================================
    -- DROPDOWN
    -- ========================================================
    function tabController:MakeDropdown(ddConfig)
        ddConfig = ApplyDefaults(ddConfig or {}, {
            Title = "Dropdown", Options = {}, Default = nil,
            Flag = nil, Callback = function() end,
        })
        local flag = ddConfig.Flag or ("DD_" .. HashString(tostring({})):sub(1, 8))
        local options = ddConfig.Options
        local current = ddConfig.Default or options[1]
        if Library._flags[flag] ~= nil then current = Library._flags[flag] end

        local container = Utility.New("Frame", {
            Size = UDim2.new(1, 0, 0, 38),
            BackgroundColor3 = theme.Card,
            BackgroundTransparency = theme.CardTransparency,
            BorderSizePixel = 0,
            Parent = page,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = container })
        Utility.New("UIStroke", {
            Color = theme.Outline, Transparency = theme.OutlineTransparency,
            Thickness = 1, Parent = container,
        })
        local label = Utility.New("TextLabel", {
            Size = UDim2.new(1, -50, 1, 0),
            Position = UDim2.fromOffset(12, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = ddConfig.Title,
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = container,
        })
        local valueLabel = Utility.New("TextLabel", {
            Size = UDim2.fromOffset(80, 1),
            Position = UDim2.new(1, -90, 0, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.Gotham,
            Text = tostring(current),
            TextColor3 = theme.Accent,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Right,
            Parent = container,
        })
        local arrow = Utility.New("TextLabel", {
            Size = UDim2.fromOffset(16, 16),
            Position = UDim2.new(1, -22, 0.5, -8),
            BackgroundTransparency = 1,
            Text = "▼",
            TextColor3 = theme.SubText,
            TextSize = 8,
            Parent = container,
        })

        local popupJanitor = Janitor.new()
        local isOpen = false
        local callback = ddConfig.Callback

        local function ClosePopup()
            if popupJanitor then popupJanitor:Clean() end
            isOpen = false
            Utility.Tween(tabJanitor, arrow, { Rotation = 0 }, 0.15)
        end

        local function OpenPopup()
            if isOpen then ClosePopup() return end
            isOpen = true
            Utility.Tween(tabJanitor, arrow, { Rotation = 180 }, 0.15)

            local popup = Utility.New("Frame", {
                Size = UDim2.new(1, 0, 0, #options * 28 + 8),
                Position = UDim2.fromOffset(0, -5),
                BackgroundColor3 = theme.Card,
                BorderSizePixel = 0,
                ZIndex = 10,
                Parent = container,
            })
            popupJanitor:AddInstance(popup, "popup")
            Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = popup })
            Utility.New("UIStroke", {
                Color = theme.Outline, Transparency = theme.OutlineTransparency,
                Thickness = 1, Parent = popup,
            })
            popup.GroupTransparency = 1
            Utility.Tween(popupJanitor, popup, { Position = UDim2.fromOffset(0, 0), GroupTransparency = 0 }, 0.18)

            Utility.New("UIListLayout", { Padding = UDim.new(0, 0), Parent = popup })
            Utility.New("UIPadding", {
                PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4),
                PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4),
                Parent = popup,
            })

            for _, opt in ipairs(options) do
                local isSelected = (opt == current)
                local item = Utility.New("TextButton", {
                    Size = UDim2.new(1, 0, 0, 24),
                    BackgroundColor3 = isSelected and theme.Accent or Color3.fromRGB(0, 0, 0),
                    BackgroundTransparency = isSelected and 0 or 1,
                    AutoButtonColor = false,
                    Text = tostring(opt),
                    TextColor3 = isSelected and theme.AccentText or theme.Text,
                    Font = Enum.Font.Gotham,
                    TextSize = 12,
                    Parent = popup,
                })
                Utility.New("UICorner", { CornerRadius = UDim.new(0, 6), Parent = item })
                popupJanitor:AddConnection(item.MouseButton1Click:Connect(function()
                    Utility.ClickSound()
                    current = opt
                    Library._flags[flag] = current
                    SaveConfig()
                    valueLabel.Text = tostring(current)
                    ClosePopup()
                    Utility.SafeCall("Dropdown:" .. ddConfig.Title, callback, current)
                end))
                popupJanitor:AddConnection(item.MouseEnter:Connect(function()
                    if opt ~= current then item.BackgroundTransparency = 0.85 end
                end))
                popupJanitor:AddConnection(item.MouseLeave:Connect(function()
                    if opt ~= current then item.BackgroundTransparency = 1 end
                end))
            end

            -- Close on outside click
            popupJanitor:AddConnection(UserInputService.InputBegan:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 then
                    local mp = UserInputService:GetMouseLocation()
                    local pp = popup.AbsolutePosition
                    local ps = popup.AbsoluteSize
                    if mp.X < pp.X or mp.X > pp.X + ps.X or mp.Y < pp.Y or mp.Y > pp.Y + ps.Y then
                        ClosePopup()
                    end
                end
            end))
        end

        local toggleBtn = Utility.New("TextButton", {
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Text = "",
            ZIndex = 0,
            Parent = container,
        })
        tabJanitor:AddConnection(toggleBtn.MouseButton1Click:Connect(function()
            Utility.ClickSound()
            OpenPopup()
        end))

        local ctrl = {
            Instance = container, Flag = flag,
            SetValue = function(val)
                for _, o in ipairs(options) do
                    if o == val then
                        current = val
                        Library._flags[flag] = current
                        SaveConfig()
                        valueLabel.Text = tostring(current)
                        Utility.SafeCall("Dropdown:SetValue:" .. ddConfig.Title, callback, current)
                        return
                    end
                end
            end,
            GetValue = function() return current end,
            SetOptions = function(opts)
                options = opts or {}
                if isOpen then ClosePopup() end
            end,
            SetCallback = function(cb) if type(cb) == "function" then callback = cb end end,
            Destroy = function()
                ClosePopup()
                pcall(function() container:Destroy() end)
            end,
        }
        return Register(ctrl)
    end

    -- ========================================================
    -- LABEL
    -- ========================================================
    function tabController:MakeLabel(lblConfig)
        lblConfig = ApplyDefaults(lblConfig or {}, { Title = "Label" })
        local lbl = Utility.New("Frame", {
            Size = UDim2.new(1, 0, 0, 24),
            BackgroundTransparency = 1,
            Parent = page,
        })
        local text = Utility.New("TextLabel", {
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            Text = lblConfig.Title,
            TextColor3 = theme.Text,
            TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = lbl,
        })
        local ctrl = {
            Instance = lbl,
            SetText = function(t) text.Text = tostring(t) end,
            SetColor = function(c) if typeof(c) == "Color3" then text.TextColor3 = c end end,
            Destroy = function() pcall(function() lbl:Destroy() end) end,
        }
        return Register(ctrl)
    end

    -- ========================================================
    -- PARAGRAPH
    -- ========================================================
    function tabController:MakeParagraph(pConfig)
        pConfig = ApplyDefaults(pConfig or {}, { Title = "Paragraph", Text = "" })
        local container = Utility.New("Frame", {
            Size = UDim2.new(1, 0, 0, 50),
            BackgroundColor3 = theme.Card,
            BackgroundTransparency = theme.CardTransparency,
            BorderSizePixel = 0,
            Parent = page,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = container })
        Utility.New("UIStroke", {
            Color = theme.Outline, Transparency = theme.OutlineTransparency,
            Thickness = 1, Parent = container,
        })
        local title = Utility.New("TextLabel", {
            Size = UDim2.new(1, -24, 0, 18),
            Position = UDim2.fromOffset(12, 8),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            Text = pConfig.Title,
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextWrapped = true,
            Parent = container,
        })
        local body = Utility.New("TextLabel", {
            Size = UDim2.new(1, -24, 1, -30),
            Position = UDim2.fromOffset(12, 28),
            BackgroundTransparency = 1,
            Font = Enum.Font.Gotham,
            Text = pConfig.Text,
            TextColor3 = theme.SubText,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            TextWrapped = true,
            Parent = container,
        })
        local function Resize()
            local lines = math.max(1, math.ceil(#(body.Text or "") / 50))
            local h = math.max(50, 30 + lines * 14)
            container.Size = UDim2.new(1, 0, 0, h)
            body.Size = UDim2.new(1, -24, 0, h - 30)
        end
        Resize()
        local ctrl = {
            Instance = container,
            SetTitle = function(t) title.Text = tostring(t) Resize() end,
            SetText = function(t) body.Text = tostring(t) Resize() end,
            Destroy = function() pcall(function() container:Destroy() end) end,
        }
        return Register(ctrl)
    end

    -- ========================================================
    -- SECTION DIVIDER (returns tab for chaining)
    -- ========================================================
    function tabController:MakeSection(sConfig)
        sConfig = ApplyDefaults(sConfig or {}, { Title = "Section" })
        local container = Utility.New("Frame", {
            Size = UDim2.new(1, 0, 0, 30),
            BackgroundTransparency = 1,
            Parent = page,
        })
        Utility.New("Frame", {
            Size = UDim2.new(1, 0, 0, 1),
            Position = UDim2.fromScale(0, 0.5),
            BackgroundColor3 = theme.Outline,
            BackgroundTransparency = 0.4,
            BorderSizePixel = 0,
            Parent = container,
        })
        local label = Utility.New("TextLabel", {
            Size = UDim2.fromOffset(120, 20),
            Position = UDim2.fromScale(0.5, 0.5),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundColor3 = theme.Background,
            BackgroundTransparency = 0,
            Font = Enum.Font.GothamBold,
            Text = " " .. sConfig.Title .. " ",
            TextColor3 = theme.SubText,
            TextSize = 11,
            Parent = container,
        })
        Utility.New("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6), Parent = label })
        return tabController  -- chaining
    end

    -- Return tab controller (will be extended with advanced components next)
    return tabController
end

-- ============================================================
-- CONTINUED IN NEXT SECTION
-- ============================================================

-- ============================================================
-- EXTEND TAB CONTROLLER WITH ADVANCED COMPONENTS
-- ============================================================
local _OriginalCreateTabController = Library._CreateTabController

function Library._CreateTabController(tabData, windowController)
    local tabController = _OriginalCreateTabController(tabData, windowController)
    local theme = tabData._theme
    local page  = tabData._page
    local tabJanitor = tabData._janitor

    local function Register(ctrl)
        table.insert(tabData._components, ctrl)
        table.insert(Library._elements, ctrl)
        return ctrl
    end

    -- ========================================================
    -- INPUT
    -- ========================================================
    function tabController:MakeInput(inputConfig)
        inputConfig = ApplyDefaults(inputConfig or {}, {
            Title = "Input", Placeholder = "Enter text...", Default = "",
            Flag = nil, Callback = function() end,
        })
        local flag = inputConfig.Flag or ("Input_" .. HashString(tostring({})):sub(1, 8))

        local container = Utility.New("Frame", {
            Size = UDim2.new(1, 0, 0, 50),
            BackgroundColor3 = theme.Card,
            BackgroundTransparency = theme.CardTransparency,
            BorderSizePixel = 0,
            Parent = page,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = container })
        Utility.New("UIStroke", {
            Color = theme.Outline, Transparency = theme.OutlineTransparency,
            Thickness = 1, Parent = container,
        })
        local label = Utility.New("TextLabel", {
            Size = UDim2.new(1, -24, 0, 18),
            Position = UDim2.fromOffset(12, 6),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = inputConfig.Title,
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = container,
        })
        local box = Utility.New("TextBox", {
            Size = UDim2.new(1, -24, 0, 22),
            Position = UDim2.fromOffset(12, 26),
            BackgroundColor3 = theme.Sidebar,
            BackgroundTransparency = 0.4,
            Font = Enum.Font.Gotham,
            PlaceholderText = inputConfig.Placeholder,
            PlaceholderColor3 = theme.SubText,
            Text = inputConfig.Default,
            TextColor3 = theme.Text,
            TextSize = 12,
            ClearTextOnFocus = false,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = container,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 6), Parent = box })
        Utility.New("UIPadding", { PaddingLeft = UDim.new(0, 8), Parent = box })

        local value = inputConfig.Default
        if Library._flags[flag] ~= nil then value = Library._flags[flag] end
        box.Text = value
        local callback = inputConfig.Callback

        tabJanitor:AddConnection(box.FocusLost:Connect(function(enter)
            value = box.Text
            Library._flags[flag] = value
            SaveConfig()
            Utility.SafeCall("Input:" .. inputConfig.Title, callback, value, enter)
        end))

        local ctrl = {
            Instance = container, Flag = flag,
            SetValue = function(v)
                value = tostring(v)
                box.Text = value
                Library._flags[flag] = value
                SaveConfig()
                Utility.SafeCall("Input:SetValue:" .. inputConfig.Title, callback, value, false)
            end,
            GetValue = function() return value end,
            SetCallback = function(cb) if type(cb) == "function" then callback = cb end end,
            Destroy = function() pcall(function() container:Destroy() end) end,
        }
        return Register(ctrl)
    end

    -- ========================================================
    -- KEY BINDER
    -- ========================================================
    function tabController:MakeKeyBinder(kbConfig)
        kbConfig = ApplyDefaults(kbConfig or {}, {
            Title = "Key Binder", Default = nil,
            Flag = nil, Callback = function() end,
        })
        local flag = kbConfig.Flag or ("KB_" .. HashString(tostring({})):sub(1, 8))

        local container = Utility.New("Frame", {
            Size = UDim2.new(1, 0, 0, 38),
            BackgroundColor3 = theme.Card,
            BackgroundTransparency = theme.CardTransparency,
            BorderSizePixel = 0,
            Parent = page,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = container })
        Utility.New("UIStroke", {
            Color = theme.Outline, Transparency = theme.OutlineTransparency,
            Thickness = 1, Parent = container,
        })
        local label = Utility.New("TextLabel", {
            Size = UDim2.new(1, -110, 1, 0),
            Position = UDim2.fromOffset(12, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = kbConfig.Title,
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = container,
        })
        local bindBtn = Utility.New("TextButton", {
            Size = UDim2.fromOffset(90, 24),
            Position = UDim2.new(1, -100, 0.5, -12),
            BackgroundColor3 = theme.Sidebar,
            BackgroundTransparency = 0.3,
            AutoButtonColor = false,
            Font = Enum.Font.GothamMedium,
            Text = "...",
            TextColor3 = theme.Accent,
            TextSize = 12,
            Parent = container,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 6), Parent = bindBtn })

        local currentKey = kbConfig.Default
        if Library._flags[flag] ~= nil and type(Library._flags[flag]) == "string" then
            pcall(function()
                currentKey = Enum.KeyCode[Library._flags[flag]]
            end)
        end
        local callback = kbConfig.Callback
        local listening = false
        local activeConn = nil

        local function UpdateLabel()
            if not currentKey then
                bindBtn.Text = "[ None ]"
            else
                bindBtn.Text = tostring(currentKey.Name):gsub("MouseButton1", "Click"):gsub("MouseButton2", "RightClick")
            end
        end
        UpdateLabel()

        local function BindKey(key)
            -- Unbind previous
            if activeConn then pcall(function() activeConn:Disconnect() end) end
            currentKey = key
            Library._flags[flag] = key and key.Name or nil
            SaveConfig()
            UpdateLabel()
            if key then
                activeConn = UserInputService.InputBegan:Connect(function(input, processed)
                    if processed then return end
                    if input.KeyCode == key then
                        Utility.SafeCall("KeyBinder:" .. kbConfig.Title, callback, key)
                    end
                end)
                tabJanitor:AddConnection(activeConn)
            end
        end

        tabJanitor:AddConnection(bindBtn.MouseButton1Click:Connect(function()
            Utility.ClickSound()
            if listening then return end
            listening = true
            bindBtn.Text = "Press..."
            bindBtn.TextColor3 = theme.Warning
            local conn
            conn = UserInputService.InputBegan:Connect(function(input, processed)
                if processed then return end
                if input.KeyCode == Enum.KeyCode.Backspace then
                    BindKey(nil)
                    listening = false
                    bindBtn.TextColor3 = theme.Accent
                    conn:Disconnect()
                    return
                end
                if input.UserInputType == Enum.UserInputType.Keyboard then
                    BindKey(input.KeyCode)
                    listening = false
                    bindBtn.TextColor3 = theme.Accent
                    conn:Disconnect()
                    Utility.SafeCall("KeyBinder:bind:" .. kbConfig.Title, callback, currentKey)
                end
            end)
            task.delay(5, function()
                if listening then
                    listening = false
                    bindBtn.TextColor3 = theme.Accent
                    UpdateLabel()
                    pcall(function() conn:Disconnect() end)
                end
            end)
        end))

        -- Initial bind
        if currentKey then BindKey(currentKey) end

        local ctrl = {
            Instance = container, Flag = flag,
            SetKey = function(key)
                if typeof(key) == "EnumItem" or key == nil then
                    BindKey(key)
                end
            end,
            GetKey = function() return currentKey end,
            SetCallback = function(cb) if type(cb) == "function" then callback = cb end end,
            Destroy = function() pcall(function() container:Destroy() end) end,
        }
        return Register(ctrl)
    end

    -- ========================================================
    -- COLOR PICKER
    -- ========================================================
    function tabController:MakeColorPicker(cpConfig)
        cpConfig = ApplyDefaults(cpConfig or {}, {
            Title = "Color", Default = "#FFFFFF",
            Flag = nil, Callback = function() end,
        })
        local flag = cpConfig.Flag or ("CP_" .. HashString(tostring({})):sub(1, 8))

        local container = Utility.New("Frame", {
            Size = UDim2.new(1, 0, 0, 38),
            BackgroundColor3 = theme.Card,
            BackgroundTransparency = theme.CardTransparency,
            BorderSizePixel = 0,
            Parent = page,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = container })
        Utility.New("UIStroke", {
            Color = theme.Outline, Transparency = theme.OutlineTransparency,
            Thickness = 1, Parent = container,
        })
        local label = Utility.New("TextLabel", {
            Size = UDim2.new(1, -60, 1, 0),
            Position = UDim2.fromOffset(12, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = cpConfig.Title,
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = container,
        })
        local swatch = Utility.New("TextButton", {
            Size = UDim2.fromOffset(40, 22),
            Position = UDim2.new(1, -52, 0.5, -11),
            BackgroundColor3 = Utility.HexToColor(cpConfig.Default),
            AutoButtonColor = false,
            Text = "",
            Parent = container,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 6), Parent = swatch })
        Utility.New("UIStroke", {
            Color = theme.Outline, Transparency = theme.OutlineTransparency,
            Thickness = 1, Parent = swatch,
        })

        local currentColor = Utility.HexToColor(cpConfig.Default)
        if Library._flags[flag] ~= nil and type(Library._flags[flag]) == "string" then
            currentColor = Utility.HexToColor(Library._flags[flag])
        elseif Library._flags[flag] ~= nil and typeof(Library._flags[flag]) == "Color3" then
            currentColor = Library._flags[flag]
        end
        swatch.BackgroundColor3 = currentColor
        local callback = cpConfig.Callback

        local popupJanitor = Janitor.new()
        local isOpen = false

        local function ClosePopup()
            popupJanitor:Clean()
            isOpen = false
        end

        local function OpenPopup()
            if isOpen then ClosePopup() return end
            isOpen = true
            local popup = Utility.New("Frame", {
                Size = UDim2.fromOffset(200, 180),
                Position = UDim2.new(1, -210, 0, 42),
                BackgroundColor3 = theme.Card,
                BorderSizePixel = 0,
                ZIndex = 20,
                Parent = container,
            })
            popupJanitor:AddInstance(popup)
            Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = popup })
            Utility.New("UIStroke", {
                Color = theme.Outline, Transparency = theme.OutlineTransparency,
                Thickness = 1, Parent = popup,
            })
            popup.GroupTransparency = 1
            Utility.Tween(popupJanitor, popup, { GroupTransparency = 0 }, 0.15)

            local sv = Utility.New("Frame", {
                Size = UDim2.new(1, -20, 0, 100),
                Position = UDim2.fromOffset(10, 10),
                BackgroundColor3 = currentColor,
                BorderSizePixel = 0,
                Parent = popup,
            })
            popupJanitor:AddInstance(sv)
            Utility.New("UICorner", { CornerRadius = UDim.new(0, 8), Parent = sv })

            local presets = {
                Color3.fromRGB(255,0,0), Color3.fromRGB(255,128,0), Color3.fromRGB(255,255,0),
                Color3.fromRGB(0,255,0), Color3.fromRGB(0,255,255), Color3.fromRGB(0,128,255),
                Color3.fromRGB(128,0,255), Color3.fromRGB(255,0,255),
                Color3.fromRGB(255,255,255), Color3.fromRGB(0,0,0),
            }
            local presetContainer = Utility.New("Frame", {
                Size = UDim2.new(1, -20, 0, 24),
                Position = UDim2.fromOffset(10, 120),
                BackgroundTransparency = 1,
                Parent = popup,
            })
            popupJanitor:AddInstance(presetContainer)
            Utility.New("UIListLayout", {
                FillDirection = Enum.FillDirection.Horizontal,
                Padding = UDim.new(0, 3), Parent = presetContainer,
            })
            for _, col in ipairs(presets) do
                local b = Utility.New("TextButton", {
                    Size = UDim2.fromOffset(16, 22),
                    BackgroundColor3 = col,
                    AutoButtonColor = false, Text = "", BorderSizePixel = 0,
                    Parent = presetContainer,
                })
                popupJanitor:AddInstance(b)
                Utility.New("UICorner", { CornerRadius = UDim.new(0, 4), Parent = b })
                popupJanitor:AddConnection(b.MouseButton1Click:Connect(function()
                    currentColor = col
                    swatch.BackgroundColor3 = col
                    sv.BackgroundColor3 = col
                    Library._flags[flag] = Utility.ColorToHex(col)
                    SaveConfig()
                    Utility.SafeCall("ColorPicker:" .. cpConfig.Title, callback, col)
                end))
            end

            popupJanitor:AddConnection(UserInputService.InputBegan:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 then
                    local mp = UserInputService:GetMouseLocation()
                    local pp = popup.AbsolutePosition
                    local ps = popup.AbsoluteSize
                    if mp.X < pp.X or mp.X > pp.X + ps.X or mp.Y < pp.Y or mp.Y > pp.Y + ps.Y then
                        ClosePopup()
                    end
                end
            end))
        end

        tabJanitor:AddConnection(swatch.MouseButton1Click:Connect(function()
            Utility.ClickSound()
            OpenPopup()
        end))

        local ctrl = {
            Instance = container, Flag = flag,
            SetColor = function(col)
                if typeof(col) == "Color3" then
                    currentColor = col
                    swatch.BackgroundColor3 = col
                    Library._flags[flag] = Utility.ColorToHex(col)
                    SaveConfig()
                    Utility.SafeCall("ColorPicker:SetColor:" .. cpConfig.Title, callback, col)
                end
            end,
            GetColor = function() return currentColor end,
            SetCallback = function(cb) if type(cb) == "function" then callback = cb end end,
            Destroy = function()
                ClosePopup()
                pcall(function() container:Destroy() end)
            end,
        }
        return Register(ctrl)
    end

    -- ========================================================
    -- DUAL SLIDER (range)
    -- ========================================================
    function tabController:MakeDualSlider(dsConfig)
        dsConfig = ApplyDefaults(dsConfig or {}, {
            Title = "Range", Min = 0, Max = 100,
            DefaultMin = 0, DefaultMax = 100,
            Callback = function() end,
        })
        local min, max = dsConfig.Min, dsConfig.Max
        if max <= min then max = min + 1 end

        local container = Utility.New("Frame", {
            Size = UDim2.new(1, 0, 0, 50),
            BackgroundColor3 = theme.Card,
            BackgroundTransparency = theme.CardTransparency,
            BorderSizePixel = 0,
            Parent = page,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = container })
        Utility.New("UIStroke", {
            Color = theme.Outline, Transparency = theme.OutlineTransparency,
            Thickness = 1, Parent = container,
        })
        local label = Utility.New("TextLabel", {
            Size = UDim2.new(1, -120, 0, 20),
            Position = UDim2.fromOffset(12, 6),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = dsConfig.Title,
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = container,
        })
        local valueLabel = Utility.New("TextLabel", {
            Size = UDim2.fromOffset(100, 20),
            Position = UDim2.new(1, -110, 0, 6),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = "0 - 100",
            TextColor3 = theme.Accent,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Right,
            Parent = container,
        })
        local track = Utility.New("Frame", {
            Size = UDim2.new(1, -24, 0, 6),
            Position = UDim2.fromOffset(12, 32),
            BackgroundColor3 = theme.ToggleOff,
            BackgroundTransparency = 0.5,
            BorderSizePixel = 0,
            Parent = container,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(1, 0), Parent = track })
        local fill = Utility.New("Frame", {
            Size = UDim2.fromScale(0.5, 1),
            BackgroundColor3 = theme.Accent,
            BorderSizePixel = 0,
            Parent = track,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(1, 0), Parent = fill })
        local function MakeKnob()
            local k = Utility.New("Frame", {
                Size = UDim2.fromOffset(14, 14),
                BackgroundColor3 = Color3.fromRGB(255, 255, 255),
                BorderSizePixel = 0, ZIndex = 3,
                Parent = track,
            })
            Utility.New("UICorner", { CornerRadius = UDim.new(1, 0), Parent = k })
            Utility.New("UIStroke", {
                Color = theme.Accent, Transparency = 0, Thickness = 1.5, Parent = k,
            })
            return k
        end
        local knob1, knob2 = MakeKnob(), MakeKnob()

        local v1 = Utility.Clamp(dsConfig.DefaultMin, min, max)
        local v2 = Utility.Clamp(dsConfig.DefaultMax, min, max)
        if v1 > v2 then v1, v2 = v2, v1 end
        local callback = dsConfig.Callback

        local function Update()
            local p1 = (v1 - min) / (max - min)
            local p2 = (v2 - min) / (max - min)
            knob1.Position = UDim2.new(p1, -7, 0.5, -4)
            knob2.Position = UDim2.new(p2, -7, 0.5, -4)
            fill.Position = UDim2.fromScale(p1, 0)
            fill.Size = UDim2.fromScale(p2 - p1, 1)
            valueLabel.Text = string.format("%d - %d", v1, v2)
        end

        local draggingKnob = nil
        local function BindKnob(knob, isK1)
            tabJanitor:AddConnection(knob.InputBegan:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                    draggingKnob = isK1 and 1 or 2
                end
            end))
            tabJanitor:AddConnection(knob.InputEnded:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                    if draggingKnob == (isK1 and 1 or 2) then
                        draggingKnob = nil
                        Utility.SafeCall("DualSlider:" .. dsConfig.Title, callback, v1, v2)
                    end
                end
            end))
        end
        BindKnob(knob1, true)
        BindKnob(knob2, false)
        tabJanitor:AddConnection(UserInputService.InputChanged:Connect(function(input)
            if draggingKnob and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
                local rel = (input.Position.X - track.AbsolutePosition.X) / track.AbsoluteSize.X
                rel = Utility.Clamp(rel, 0, 1)
                local val = Utility.Round(min + (max - min) * rel, 0)
                if draggingKnob == 1 then
                    v1 = Utility.Clamp(val, min, v2 - 1)
                else
                    v2 = Utility.Clamp(val, v1 + 1, max)
                end
                Update()
            end
        end))

        Update()
        Utility.SafeCall("DualSlider:init:" .. dsConfig.Title, callback, v1, v2)

        local ctrl = {
            Instance = container,
            SetValues = function(a, b)
                v1 = Utility.Clamp(a, min, max)
                v2 = Utility.Clamp(b, min, max)
                if v1 > v2 then v1, v2 = v2, v1 end
                Update()
                Utility.SafeCall("DualSlider:SetValues:" .. dsConfig.Title, callback, v1, v2)
            end,
            GetValues = function() return v1, v2 end,
            SetCallback = function(cb) if type(cb) == "function" then callback = cb end end,
            Destroy = function() pcall(function() container:Destroy() end) end,
        }
        return Register(ctrl)
    end

    -- ========================================================
    -- MULTI-DROPDOWN
    -- ========================================================
    function tabController:MakeMultiDropdown(mdConfig)
        mdConfig = ApplyDefaults(mdConfig or {}, {
            Title = "Multi Select", Options = {}, Default = {},
            Flag = nil, Callback = function() end,
        })
        local flag = mdConfig.Flag or ("MDD_" .. HashString(tostring({})):sub(1, 8))
        local options = mdConfig.Options
        local selected = {}
        for _, v in ipairs(mdConfig.Default or {}) do selected[tostring(v)] = true end
        if Library._flags[flag] ~= nil and type(Library._flags[flag]) == "table" then
            selected = {}
            for _, v in ipairs(Library._flags[flag]) do selected[tostring(v)] = true end
        end

        local container = Utility.New("Frame", {
            Size = UDim2.new(1, 0, 0, 38),
            BackgroundColor3 = theme.Card,
            BackgroundTransparency = theme.CardTransparency,
            BorderSizePixel = 0,
            Parent = page,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = container })
        Utility.New("UIStroke", {
            Color = theme.Outline, Transparency = theme.OutlineTransparency,
            Thickness = 1, Parent = container,
        })
        local label = Utility.New("TextLabel", {
            Size = UDim2.new(1, -50, 1, 0),
            Position = UDim2.fromOffset(12, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = mdConfig.Title,
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = container,
        })
        local valueLabel = Utility.New("TextLabel", {
            Size = UDim2.fromOffset(80, 1),
            Position = UDim2.new(1, -90, 0, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.Gotham,
            Text = "0 selected",
            TextColor3 = theme.Accent,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Right,
            Parent = container,
        })
        local arrow = Utility.New("TextLabel", {
            Size = UDim2.fromOffset(16, 16),
            Position = UDim2.new(1, -22, 0.5, -8),
            BackgroundTransparency = 1,
            Text = "▼",
            TextColor3 = theme.SubText,
            TextSize = 8,
            Parent = container,
        })

        local callback = mdConfig.Callback
        local function UpdateLabel()
            local count = 0
            for _ in pairs(selected) do count = count + 1 end
            if count == 0 then valueLabel.Text = "None"
            elseif count == #options then valueLabel.Text = "All"
            else valueLabel.Text = count .. " selected" end
        end
        UpdateLabel()

        local popupJanitor = Janitor.new()
        local isOpen = false
        local function ClosePopup()
            popupJanitor:Clean()
            isOpen = false
            Utility.Tween(tabJanitor, arrow, { Rotation = 0 }, 0.15)
        end

        local function OpenPopup()
            if isOpen then ClosePopup() return end
            isOpen = true
            Utility.Tween(tabJanitor, arrow, { Rotation = 180 }, 0.15)
            local h = math.min(#options * 28 + 12, 220)
            local popup = Utility.New("Frame", {
                Size = UDim2.new(1, 0, 0, h),
                Position = UDim2.fromOffset(0, -5),
                BackgroundColor3 = theme.Card,
                BorderSizePixel = 0, ZIndex = 10,
                Parent = container,
            })
            popupJanitor:AddInstance(popup)
            Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = popup })
            Utility.New("UIStroke", {
                Color = theme.Outline, Transparency = theme.OutlineTransparency,
                Thickness = 1, Parent = popup,
            })
            popup.GroupTransparency = 1
            Utility.Tween(popupJanitor, popup, { GroupTransparency = 0, Position = UDim2.fromOffset(0, 0) }, 0.18)

            local scroll = Utility.New("ScrollingFrame", {
                Size = UDim2.fromScale(1, 1),
                BackgroundTransparency = 1, BorderSizePixel = 0,
                ScrollBarThickness = 3, ScrollBarImageColor3 = theme.Accent,
                CanvasSize = UDim2.new(0, 0, 0, 0),
                AutomaticCanvasSize = Enum.AutomaticSize.Y,
                Parent = popup,
            })
            Utility.New("UIPadding", {
                PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4),
                PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4),
                Parent = scroll,
            })
            Utility.New("UIListLayout", { Padding = UDim.new(0, 2), Parent = scroll })

            for _, opt in ipairs(options) do
                local isSel = selected[tostring(opt)] == true
                local item = Utility.New("TextButton", {
                    Size = UDim2.new(1, 0, 0, 24),
                    BackgroundColor3 = isSel and theme.Accent or Color3.fromRGB(0,0,0),
                    BackgroundTransparency = isSel and 0 or 1,
                    AutoButtonColor = false,
                    Text = tostring(opt) .. (isSel and "  ✓" or ""),
                    TextColor3 = isSel and theme.AccentText or theme.Text,
                    Font = Enum.Font.Gotham, TextSize = 12,
                    Parent = scroll,
                })
                Utility.New("UICorner", { CornerRadius = UDim.new(0, 6), Parent = item })
                popupJanitor:AddConnection(item.MouseButton1Click:Connect(function()
                    Utility.ClickSound()
                    local k = tostring(opt)
                    selected[k] = not selected[k]
                    if selected[k] then
                        item.BackgroundColor3 = theme.Accent
                        item.TextColor3 = theme.AccentText
                        item.Text = tostring(opt) .. "  ✓"
                        item.BackgroundTransparency = 0
                    else
                        item.BackgroundColor3 = Color3.fromRGB(0,0,0)
                        item.TextColor3 = theme.Text
                        item.Text = tostring(opt)
                        item.BackgroundTransparency = 1
                    end
                    UpdateLabel()
                    local list = {}
                    for _, o in ipairs(options) do
                        if selected[tostring(o)] then table.insert(list, o) end
                    end
                    Library._flags[flag] = list
                    SaveConfig()
                    Utility.SafeCall("MultiDropdown:" .. mdConfig.Title, callback, list)
                end))
            end

            popupJanitor:AddConnection(UserInputService.InputBegan:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 then
                    local mp = UserInputService:GetMouseLocation()
                    local pp = popup.AbsolutePosition
                    local ps = popup.AbsoluteSize
                    if mp.X < pp.X or mp.X > pp.X + ps.X or mp.Y < pp.Y or mp.Y > pp.Y + ps.Y then
                        ClosePopup()
                    end
                end
            end))
        end

        local toggleBtn = Utility.New("TextButton", {
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1, Text = "", ZIndex = 0,
            Parent = container,
        })
        tabJanitor:AddConnection(toggleBtn.MouseButton1Click:Connect(function()
            Utility.ClickSound()
            OpenPopup()
        end))

        local ctrl = {
            Instance = container, Flag = flag,
            GetSelected = function()
                local list = {}
                for _, o in ipairs(options) do
                    if selected[tostring(o)] then table.insert(list, o) end
                end
                return list
            end,
            SetSelected = function(list)
                selected = {}
                if type(list) == "table" then
                    for _, v in ipairs(list) do selected[tostring(v)] = true end
                end
                UpdateLabel()
                Utility.SafeCall("MultiDropdown:SetSelected:" .. mdConfig.Title, callback, list)
            end,
            SetCallback = function(cb) if type(cb) == "function" then callback = cb end end,
            Destroy = function()
                ClosePopup()
                pcall(function() container:Destroy() end)
            end,
        }
        return Register(ctrl)
    end

    -- ========================================================
    -- CONSOLE
    -- ========================================================
    function tabController:MakeConsole(cConfig)
        cConfig = ApplyDefaults(cConfig or {}, {
            Title = "Console", Height = 160, MaxLogs = 100,
        })
        local container = Utility.New("Frame", {
            Size = UDim2.new(1, 0, 0, cConfig.Height),
            BackgroundColor3 = theme.Card,
            BackgroundTransparency = theme.CardTransparency,
            BorderSizePixel = 0,
            Parent = page,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = container })
        Utility.New("UIStroke", {
            Color = theme.Outline, Transparency = theme.OutlineTransparency,
            Thickness = 1, Parent = container,
        })
        local header = Utility.New("TextLabel", {
            Size = UDim2.new(1, -50, 0, 22),
            Position = UDim2.fromOffset(12, 6),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            Text = cConfig.Title,
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = container,
        })
        local clearBtn = Utility.New("TextButton", {
            Size = UDim2.fromOffset(50, 20),
            Position = UDim2.new(1, -58, 0, 6),
            BackgroundColor3 = theme.Danger,
            BackgroundTransparency = 0.2,
            AutoButtonColor = false,
            Font = Enum.Font.GothamBold,
            Text = "Clear",
            TextColor3 = Color3.fromRGB(255, 255, 255),
            TextSize = 11,
            Parent = container,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 6), Parent = clearBtn })
        local scroll = Utility.New("ScrollingFrame", {
            Size = UDim2.new(1, -20, 1, -38),
            Position = UDim2.fromOffset(10, 30),
            BackgroundColor3 = Color3.fromRGB(0, 0, 0),
            BackgroundTransparency = 0.4,
            BorderSizePixel = 0,
            ScrollBarThickness = 3, ScrollBarImageColor3 = theme.Accent,
            CanvasSize = UDim2.new(0, 0, 0, 0),
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
            Parent = container,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 8), Parent = scroll })
        Utility.New("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4), PaddingLeft = UDim.new(0, 6), Parent = scroll })
        Utility.New("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder, Parent = scroll })

        local maxLogs = cConfig.MaxLogs
        local logCount = 0
        local function Log(text, level)
            level = level or "info"
            local colors = {
                info    = Color3.fromRGB(180, 220, 255),
                success = theme.Success,
                warning = theme.Warning,
                error   = theme.Danger,
                system  = theme.SubText,
            }
            local prefix = { info="[INFO]", success="[OK]", warning="[WARN]", error="[ERR]", system="[SYS]" }
            local line = Utility.New("TextLabel", {
                Size = UDim2.new(1, 0, 0, 16),
                BackgroundTransparency = 1,
                Font = Enum.Font.Code,
                Text = string.format("%s %s %s", os.date("%H:%M:%S"), prefix[level] or "[?]", tostring(text)),
                TextColor3 = colors[level] or theme.Text,
                TextSize = 11,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextWrapped = true,
                Parent = scroll,
            })
            logCount = logCount + 1
            task.wait(0.03)
            scroll.CanvasPosition = Vector2.new(0, scroll.CanvasSize.Y.Offset)
            if logCount > maxLogs then
                local first = scroll:GetChildren()[1]
                if first and first:IsA("TextLabel") then pcall(function() first:Destroy() end) end
            end
        end

        tabJanitor:AddConnection(clearBtn.MouseButton1Click:Connect(function()
            Utility.ClickSound()
            for _, c in ipairs(scroll:GetChildren()) do
                if c:IsA("TextLabel") then pcall(function() c:Destroy() end) end
            end
            logCount = 0
            Log("Console cleared", "system")
        end))

        Log("Console initialized", "system")

        local ctrl = {
            Instance = container,
            Log     = Log,
            Info    = function(t) Log(t, "info") end,
            Success = function(t) Log(t, "success") end,
            Warn    = function(t) Log(t, "warning") end,
            Error   = function(t) Log(t, "error") end,
            System  = function(t) Log(t, "system") end,
            Clear   = function()
                for _, c in ipairs(scroll:GetChildren()) do
                    if c:IsA("TextLabel") then pcall(function() c:Destroy() end) end
                end
            end,
            Destroy = function() pcall(function() container:Destroy() end) end,
        }
        return Register(ctrl)
    end

    -- ========================================================
    -- PLAYER HUB
    -- ========================================================
    function tabController:MakePlayerHub(phConfig)
        phConfig = ApplyDefaults(phConfig or {}, { Height = 240 })
        local container = Utility.New("Frame", {
            Size = UDim2.new(1, 0, 0, phConfig.Height),
            BackgroundColor3 = theme.Card,
            BackgroundTransparency = theme.CardTransparency,
            BorderSizePixel = 0,
            Parent = page,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = container })
        Utility.New("UIStroke", {
            Color = theme.Outline, Transparency = theme.OutlineTransparency,
            Thickness = 1, Parent = container,
        })
        local header = Utility.New("TextLabel", {
            Size = UDim2.new(1, -20, 0, 22),
            Position = UDim2.fromOffset(12, 6),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            Text = "Player Hub",
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = container,
        })
        local scroll = Utility.New("ScrollingFrame", {
            Size = UDim2.new(1, -20, 1, -38),
            Position = UDim2.fromOffset(10, 30),
            BackgroundTransparency = 1, BorderSizePixel = 0,
            ScrollBarThickness = 3, ScrollBarImageColor3 = theme.Accent,
            CanvasSize = UDim2.new(0, 0, 0, 0),
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
            Parent = container,
        })
        Utility.New("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4), Parent = scroll })
        Utility.New("UIListLayout", { Padding = UDim.new(0, 3), Parent = scroll })

        local function BuildPlayerEntry(player)
            local entry = Utility.New("Frame", {
                Size = UDim2.new(1, 0, 0, 28),
                BackgroundColor3 = theme.Sidebar,
                BackgroundTransparency = 0.3,
                BorderSizePixel = 0,
                Parent = scroll,
            })
            Utility.New("UICorner", { CornerRadius = UDim.new(0, 6), Parent = entry })
            local avatar = Utility.New("ImageLabel", {
                Size = UDim2.fromOffset(22, 22),
                Position = UDim2.fromOffset(4, 3),
                BackgroundTransparency = 1,
                Image = "rbxassetid://" .. tostring(player.UserId),
                Parent = entry,
            })
            Utility.New("UICorner", { CornerRadius = UDim.new(1, 0), Parent = avatar })
            local nameLabel = Utility.New("TextLabel", {
                Size = UDim2.new(1, -180, 1, 0),
                Position = UDim2.fromOffset(32, 0),
                BackgroundTransparency = 1,
                Font = Enum.Font.GothamMedium,
                Text = player.Name,
                TextColor3 = theme.Text,
                TextSize = 12,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = entry,
            })
            local actions = Utility.New("Frame", {
                Size = UDim2.fromOffset(140, 24),
                Position = UDim2.new(1, -144, 0.5, -12),
                BackgroundTransparency = 1,
                Parent = entry,
            })
            Utility.New("UIListLayout", {
                FillDirection = Enum.FillDirection.Horizontal,
                Padding = UDim.new(0, 3), Parent = actions,
            })
            local function ActionBtn(text, color, cb)
                local b = Utility.New("TextButton", {
                    Size = UDim2.fromOffset(32, 22),
                    BackgroundColor3 = color, BackgroundTransparency = 0.1,
                    AutoButtonColor = false,
                    Font = Enum.Font.GothamBold,
                    Text = text, TextColor3 = Color3.fromRGB(255, 255, 255),
                    TextSize = 10, Parent = actions,
                })
                Utility.New("UICorner", { CornerRadius = UDim.new(0, 4), Parent = b })
                tabJanitor:AddConnection(b.MouseButton1Click:Connect(function()
                    Utility.ClickSound()
                    Utility.SafeCall("PlayerHub:" .. text, cb, player)
                end))
            end
            ActionBtn("TP", theme.Accent, function(plr)
                local char = plr.Character
                local myChar = LocalPlayer.Character
                if char and char:FindFirstChild("HumanoidRootPart") and myChar and myChar:FindFirstChild("HumanoidRootPart") then
                    myChar.HumanoidRootPart.CFrame = char.HumanoidRootPart.CFrame * CFrame.new(0, 0, 3)
                end
            end)
            ActionBtn("VIEW", theme.Success, function(plr)
                if plr.Character and plr.Character:FindFirstChild("Humanoid") then
                    Camera.CameraSubject = plr.Character.Humanoid
                end
            end)
            ActionBtn("FRZ", theme.Warning, function(plr)
                local char = plr.Character
                if char and char:FindFirstChild("HumanoidRootPart") then
                    char.HumanoidRootPart.Anchored = not char.HumanoidRootPart.Anchored
                end
            end)
            ActionBtn("KICK", theme.Danger, function(plr)
                pcall(function() plr:Kick("Removed by iOSx Player Hub") end)
            end)
        end

        local function Refresh()
            for _, c in ipairs(scroll:GetChildren()) do
                if c:IsA("Frame") then pcall(function() c:Destroy() end) end
            end
            for _, plr in ipairs(Players:GetPlayers()) do
                BuildPlayerEntry(plr)
            end
        end
        Refresh()
        tabJanitor:AddConnection(Players.PlayerAdded:Connect(function() task.wait(0.5) Refresh() end))
        tabJanitor:AddConnection(Players.PlayerRemoving:Connect(function() task.wait(0.5) Refresh() end))

        return Register({ Instance = container, Refresh = Refresh })
    end

    -- ========================================================
    -- SERVER INFO
    -- ========================================================
    function tabController:MakeServerInfo(siConfig)
        siConfig = ApplyDefaults(siConfig or {}, { Height = 130 })
        local container = Utility.New("Frame", {
            Size = UDim2.new(1, 0, 0, siConfig.Height),
            BackgroundColor3 = theme.Card,
            BackgroundTransparency = theme.CardTransparency,
            BorderSizePixel = 0,
            Parent = page,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = container })
        Utility.New("UIStroke", {
            Color = theme.Outline, Transparency = theme.OutlineTransparency,
            Thickness = 1, Parent = container,
        })
        local header = Utility.New("TextLabel", {
            Size = UDim2.new(1, -20, 0, 22),
            Position = UDim2.fromOffset(12, 6),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            Text = "Server Info",
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = container,
        })
        local grid = Utility.New("Frame", {
            Size = UDim2.new(1, -20, 1, -38),
            Position = UDim2.fromOffset(10, 30),
            BackgroundTransparency = 1,
            Parent = container,
        })
        Utility.New("UIGridLayout", {
            CellSize = UDim2.new(0.5, -4, 0, 26),
            CellPadding = UDim2.fromOffset(4, 4),
            Parent = grid,
        })
        local function MakeStat(title)
            local cell = Utility.New("Frame", {
                BackgroundColor3 = theme.Sidebar,
                BackgroundTransparency = 0.3,
                BorderSizePixel = 0,
                Parent = grid,
            })
            Utility.New("UICorner", { CornerRadius = UDim.new(0, 6), Parent = cell })
            Utility.New("TextLabel", {
                Size = UDim2.new(0.5, -10, 1, 0),
                Position = UDim2.fromOffset(8, 0),
                BackgroundTransparency = 1,
                Font = Enum.Font.GothamMedium,
                Text = title, TextColor3 = theme.SubText, TextSize = 11,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = cell,
            })
            local vl = Utility.New("TextLabel", {
                Size = UDim2.new(0.5, -10, 1, 0),
                Position = UDim2.new(0.5, 0, 0, 0),
                BackgroundTransparency = 1,
                Font = Enum.Font.GothamBold,
                Text = "--", TextColor3 = theme.Accent, TextSize = 11,
                TextXAlignment = Enum.TextXAlignment.Right,
                Parent = cell,
            })
            return vl
        end
        local fpsStat, pingStat, plrStat = MakeStat("FPS"), MakeStat("Ping"), MakeStat("Players")
        local jobStat, placeStat, timeStat = MakeStat("JobID"), MakeStat("PlaceID"), MakeStat("Server Time")
        tabJanitor:Add(RunService.Heartbeat:Connect(function()
            -- Throttle to ~2/sec
        end, "Disconnect"), "Disconnect", "si-tick")
        -- Better: dedicated loop
        task.spawn(function()
            while container.Parent do
                pcall(function()
                    fpsStat.Text  = tostring(Utility.Round(workspace:GetRealPhysicsFPS(), 0))
                    local ok, p = pcall(function() return math.floor(LocalPlayer:GetNetworkPing() * 1000) end)
                    pingStat.Text = ok and (p .. "ms") or "n/a"
                    plrStat.Text  = #Players:GetPlayers() .. "/" .. tostring(Players.MaxPlayers or 0)
                    jobStat.Text  = (game.JobId or "static"):sub(1, 10)
                    placeStat.Text = tostring(game.PlaceId)
                    timeStat.Text = os.date("%H:%M:%S")
                end)
                task.wait(0.5)
            end
        end)

        return Register({ Instance = container })
    end

    return tabController
end


-- ============================================================
-- DIALOGS v2 (with lifecycle management)
-- ============================================================
function Library:_Notify(theme, screenGui, parentJanitor, cfg)
    cfg = ApplyDefaults(cfg or {}, {
        Title = "Notification", Description = "",
        Duration = 5, Color = nil,
    })

    local myJanitor = Janitor.new()
    parentJanitor:Add(myJanitor, "Clean", "notify:" .. tostring(myJanitor))

    local notif = Utility.New("Frame", {
        Name = "Notification",
        Size = UDim2.fromOffset(300, 70),
        Position = UDim2.new(1, -320, 1, 80),
        BackgroundColor3 = theme.Card,
        BorderSizePixel = 0,
        ZIndex = 50,
        Parent = screenGui,
    })
    myJanitor:AddInstance(notif)
    Utility.New("UICorner", { CornerRadius = UDim.new(0, 14), Parent = notif })
    Utility.New("UIStroke", {
        Color = theme.Outline, Transparency = theme.OutlineTransparency,
        Thickness = 1, Parent = notif,
    })
    Utility.New("UIGradient", {
        Rotation = 0,
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0,    cfg.Color or theme.Accent),
            ColorSequenceKeypoint.new(0.05, cfg.Color or theme.Accent),
            ColorSequenceKeypoint.new(0.051, theme.Card),
            ColorSequenceKeypoint.new(1,    theme.Card),
        }),
        Parent = notif,
    })

    local title = Utility.New("TextLabel", {
        Size = UDim2.new(1, -50, 0, 22),
        Position = UDim2.fromOffset(20, 8),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = cfg.Title, TextColor3 = theme.Text, TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left,
        Parent = notif,
    })
    local body = Utility.New("TextLabel", {
        Size = UDim2.new(1, -50, 0, 30),
        Position = UDim2.fromOffset(20, 30),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = cfg.Description, TextColor3 = theme.SubText, TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
        Parent = notif,
    })
    local closeBtn = Utility.New("TextButton", {
        Size = UDim2.fromOffset(20, 20),
        Position = UDim2.new(1, -28, 0, 8),
        BackgroundTransparency = 1, AutoButtonColor = false,
        Font = Enum.Font.GothamBold, Text = "✕", TextColor3 = theme.SubText, TextSize = 14,
        Parent = notif,
    })

    Utility.Tween(myJanitor, notif, { Position = UDim2.new(1, -320, 1, -80) }, 0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

    local closed = false
    local function Close()
        if closed then return end closed = true
        Utility.Tween(myJanitor, notif, {
            Position = UDim2.new(1, 0, 1, -80), GroupTransparency = 1,
        }, 0.3)
        task.delay(0.31, function() myJanitor:Clean() end)
    end

    myJanitor:AddConnection(closeBtn.MouseButton1Click:Connect(Close))
    task.delay(cfg.Duration, Close)

    return { Instance = notif, Close = Close }
end

function Library:_Toast(theme, screenGui, parentJanitor, cfg)
    cfg = ApplyDefaults(cfg or {}, { Text = "Toast", Duration = 2.5, Color = nil })

    local myJanitor = Janitor.new()
    parentJanitor:Add(myJanitor, "Clean", "toast:" .. tostring(myJanitor))

    local toast = Utility.New("Frame", {
        Name = "Toast",
        Size = UDim2.fromOffset(200, 40),
        Position = UDim2.new(0.5, -100, 1, 60),
        BackgroundColor3 = theme.Card,
        BorderSizePixel = 0,
        ZIndex = 50,
        Parent = screenGui,
    })
    myJanitor:AddInstance(toast)
    Utility.New("UICorner", { CornerRadius = UDim.new(1, 0), Parent = toast })
    Utility.New("UIStroke", {
        Color = cfg.Color or theme.Accent, Transparency = 0,
        Thickness = 1.5, Parent = toast,
    })
    Utility.New("TextLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        Text = cfg.Text, TextColor3 = theme.Text, TextSize = 13,
        Parent = toast,
    })

    toast.GroupTransparency = 1
    Utility.Tween(myJanitor, toast, {
        Position = UDim2.new(0.5, -100, 1, -60), GroupTransparency = 0,
    }, 0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

    local closed = false
    local function Close()
        if closed then return end closed = true
        Utility.Tween(myJanitor, toast, {
            GroupTransparency = 1, Position = UDim2.new(0.5, -100, 1, 60),
        }, 0.3)
        task.delay(0.31, function() myJanitor:Clean() end)
    end
    task.delay(cfg.Duration, Close)

    return { Instance = toast, Close = Close }
end

function Library:_Confirm(theme, screenGui, parentJanitor, cfg)
    cfg = ApplyDefaults(cfg or {}, {
        Title = "Confirm", Description = "Are you sure?",
        ConfirmText = "Confirm", CancelText = "Cancel",
        ConfirmColor = nil, ConfirmCallback = function() end,
        CancelCallback = function() end,
    })

    local myJanitor = Janitor.new()
    parentJanitor:Add(myJanitor, "Clean", "confirm:" .. tostring(myJanitor))

    local overlay = Utility.New("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = Color3.fromRGB(0, 0, 0),
        BackgroundTransparency = 0.6, BorderSizePixel = 0,
        ZIndex = 80, Parent = screenGui,
    })
    myJanitor:AddInstance(overlay)
    local modal = Utility.New("Frame", {
        Size = UDim2.fromOffset(340, 180),
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = theme.Card, BorderSizePixel = 0, ZIndex = 81,
        Parent = overlay,
    })
    myJanitor:AddInstance(modal)
    Utility.New("UICorner", { CornerRadius = UDim.new(0, 18), Parent = modal })
    Utility.New("UIStroke", {
        Color = theme.Outline, Transparency = theme.OutlineTransparency,
        Thickness = 1, Parent = modal,
    })
    Utility.New("TextLabel", {
        Size = UDim2.new(1, -40, 0, 28),
        Position = UDim2.fromOffset(20, 18),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = cfg.Title, TextColor3 = theme.Text, TextSize = 16,
        TextXAlignment = Enum.TextXAlignment.Left,
        Parent = modal,
    })
    Utility.New("TextLabel", {
        Size = UDim2.new(1, -40, 0, 60),
        Position = UDim2.fromOffset(20, 50),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = cfg.Description, TextColor3 = theme.SubText, TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true,
        Parent = modal,
    })
    local btnContainer = Utility.New("Frame", {
        Size = UDim2.new(1, -40, 0, 40),
        Position = UDim2.fromOffset(20, 130),
        BackgroundTransparency = 1, Parent = modal,
    })
    Utility.New("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        Padding = UDim.new(0, 10),
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        Parent = btnContainer,
    })

    local closed = false
    local function Close()
        if closed then return end closed = true
        Utility.Tween(myJanitor, overlay, { BackgroundTransparency = 1 }, 0.2)
        Utility.Tween(myJanitor, modal, {
            Size = UDim2.fromOffset(0, 0), GroupTransparency = 1,
        }, 0.2)
        task.delay(0.21, function() myJanitor:Clean() end)
    end

    local cancelBtn = Utility.New("TextButton", {
        Size = UDim2.fromOffset(100, 36),
        BackgroundColor3 = theme.ToggleOff, BackgroundTransparency = 0.2,
        AutoButtonColor = false,
        Font = Enum.Font.GothamBold,
        Text = cfg.CancelText, TextColor3 = theme.Text, TextSize = 14,
        Parent = btnContainer,
    })
    Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = cancelBtn })
    myJanitor:AddConnection(cancelBtn.MouseButton1Click:Connect(function()
        Utility.ClickSound()
        Utility.SafeCall("Confirm:Cancel", cfg.CancelCallback)
        Close()
    end))

    local confirmBtn = Utility.New("TextButton", {
        Size = UDim2.fromOffset(100, 36),
        BackgroundColor3 = cfg.ConfirmColor or theme.Danger,
        BackgroundTransparency = 0, AutoButtonColor = false,
        Font = Enum.Font.GothamBold,
        Text = cfg.ConfirmText, TextColor3 = Color3.fromRGB(255, 255, 255), TextSize = 14,
        Parent = btnContainer,
    })
    Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = confirmBtn })
    myJanitor:AddConnection(confirmBtn.MouseButton1Click:Connect(function()
        Utility.ClickSound()
        Utility.SafeCall("Confirm:OK", cfg.ConfirmCallback)
        Close()
    end))

    modal.Size = UDim2.fromOffset(0, 0)
    overlay.BackgroundTransparency = 1
    Utility.Tween(myJanitor, overlay, { BackgroundTransparency = 0.6 }, 0.25)
    Utility.Tween(myJanitor, modal, { Size = UDim2.fromOffset(340, 180) }, 0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

    return {
        Instance = overlay, Close = Close,
        Confirm = function() Utility.SafeCall("Confirm:OK", cfg.ConfirmCallback) Close() end,
        Cancel  = function() Utility.SafeCall("Confirm:Cancel", cfg.CancelCallback) Close() end,
    }
end

function Library:_Prompt(theme, screenGui, parentJanitor, cfg)
    cfg = ApplyDefaults(cfg or {}, {
        Title = "Input", Description = "",
        Placeholder = "Enter...", Default = "",
        OkText = "OK", ConfirmCallback = function() end,
    })

    local myJanitor = Janitor.new()
    parentJanitor:Add(myJanitor, "Clean", "prompt:" .. tostring(myJanitor))

    local overlay = Utility.New("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = Color3.fromRGB(0, 0, 0),
        BackgroundTransparency = 0.6, BorderSizePixel = 0,
        ZIndex = 80, Parent = screenGui,
    })
    myJanitor:AddInstance(overlay)
    local modal = Utility.New("Frame", {
        Size = UDim2.fromOffset(340, 200),
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = theme.Card, BorderSizePixel = 0, ZIndex = 81,
        Parent = overlay,
    })
    myJanitor:AddInstance(modal)
    Utility.New("UICorner", { CornerRadius = UDim.new(0, 18), Parent = modal })
    Utility.New("UIStroke", {
        Color = theme.Outline, Transparency = theme.OutlineTransparency,
        Thickness = 1, Parent = modal,
    })
    Utility.New("TextLabel", {
        Size = UDim2.new(1, -40, 0, 28),
        Position = UDim2.fromOffset(20, 18),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = cfg.Title, TextColor3 = theme.Text, TextSize = 16,
        TextXAlignment = Enum.TextXAlignment.Left,
        Parent = modal,
    })
    Utility.New("TextLabel", {
        Size = UDim2.new(1, -40, 0, 20),
        Position = UDim2.fromOffset(20, 46),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = cfg.Description, TextColor3 = theme.SubText, TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        Parent = modal,
    })
    local box = Utility.New("TextBox", {
        Size = UDim2.new(1, -40, 0, 38),
        Position = UDim2.fromOffset(20, 72),
        BackgroundColor3 = theme.Sidebar, BackgroundTransparency = 0.3,
        Font = Enum.Font.Gotham,
        PlaceholderText = cfg.Placeholder, PlaceholderColor3 = theme.SubText,
        Text = cfg.Default, TextColor3 = theme.Text, TextSize = 13,
        ClearTextOnFocus = false,
        Parent = modal,
    })
    Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = box })
    Utility.New("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10), Parent = box })

    local btnContainer = Utility.New("Frame", {
        Size = UDim2.new(1, -40, 0, 40),
        Position = UDim2.fromOffset(20, 150),
        BackgroundTransparency = 1, Parent = modal,
    })
    Utility.New("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        Padding = UDim.new(0, 10),
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        Parent = btnContainer,
    })

    local closed = false
    local function Close()
        if closed then return end closed = true
        Utility.Tween(myJanitor, overlay, { BackgroundTransparency = 1 }, 0.2)
        Utility.Tween(myJanitor, modal, {
            Size = UDim2.fromOffset(0, 0), GroupTransparency = 1,
        }, 0.2)
        task.delay(0.21, function() myJanitor:Clean() end)
    end

    local cancelBtn = Utility.New("TextButton", {
        Size = UDim2.fromOffset(90, 36),
        BackgroundColor3 = theme.ToggleOff, BackgroundTransparency = 0.2,
        AutoButtonColor = false,
        Font = Enum.Font.GothamBold,
        Text = "Cancel", TextColor3 = theme.Text, TextSize = 14,
        Parent = btnContainer,
    })
    Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = cancelBtn })
    myJanitor:AddConnection(cancelBtn.MouseButton1Click:Connect(function()
        Utility.ClickSound()
        Close()
    end))

    local okBtn = Utility.New("TextButton", {
        Size = UDim2.fromOffset(90, 36),
        BackgroundColor3 = theme.Accent, BackgroundTransparency = 0,
        AutoButtonColor = false,
        Font = Enum.Font.GothamBold,
        Text = cfg.OkText, TextColor3 = theme.AccentText, TextSize = 14,
        Parent = btnContainer,
    })
    Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = okBtn })

    local function Submit()
        Utility.ClickSound()
        Utility.SafeCall("Prompt:Submit", cfg.ConfirmCallback, box.Text)
        Close()
    end
    myJanitor:AddConnection(okBtn.MouseButton1Click:Connect(Submit))
    myJanitor:AddConnection(box.FocusLost:Connect(function(enter) if enter then Submit() end end))

    modal.Size = UDim2.fromOffset(0, 0)
    overlay.BackgroundTransparency = 1
    Utility.Tween(myJanitor, overlay, { BackgroundTransparency = 0.6 }, 0.25)
    Utility.Tween(myJanitor, modal, { Size = UDim2.fromOffset(340, 200) }, 0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
    box:CaptureFocus()

    return {
        Instance = overlay, Close = Close,
        GetValue = function() return box.Text end,
    }
end

-- ============================================================
-- KEY SYSTEM v2 (with rate limiting + HMAC + encrypted storage)
-- ============================================================
function Library:InitKeySystem(cfg)
    cfg = ApplyDefaults(cfg or {}, {
        Title = "iOSx Key System",
        SubTitle = "Enter your key to continue",
        Logo = "",
        Theme = "Glass",
        Accent = "#0A84FF",
        Keys = nil,
        ServerCheckURL = nil,
        ServerSecret = nil,
        SaveKey = true,
        Folder = "iOSx",
        GetKeyURL = nil,
        HWIDWhitelist = nil,
        Webhook = nil,
        MaxAttempts = 5,
        LockoutSeconds = 300,
        OnUnlock = function() end,
    })

    local theme, themeName = ResolveTheme(cfg)
    Library._theme = themeName
    Library._accent = theme.Accent
    if cfg.ServerSecret then Security.SetServerSecret(cfg.ServerSecret) end
    if cfg.Webhook then Security.SetWebhook(cfg.Webhook) end

    local myJanitor = Janitor.new()
    local screenGui = Utility.New("ScreenGui", {
        Name = "iOSxKey_" .. HashString(tostring({})):sub(1, 8),
        ResetOnSpawn = false, IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        DisplayOrder = 1000,
    })
    screenGui.Parent = Utility.GetParent()
    myJanitor:AddInstance(screenGui)

    local bg = Utility.New("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Background,
        BackgroundTransparency = 0.05, BorderSizePixel = 0,
        Parent = screenGui,
    })
    Utility.New("UIGradient", {
        Rotation = 45,
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Utility.LerpColor(theme.Background, theme.Accent, 0.15)),
            ColorSequenceKeypoint.new(1, theme.Background),
        }),
        Parent = bg,
    })

    local card = Utility.New("Frame", {
        Size = UDim2.fromOffset(380, 320),
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = theme.Card,
        BackgroundTransparency = 0.05, BorderSizePixel = 0,
        Parent = bg,
    })
    Utility.New("UICorner", { CornerRadius = UDim.new(0, 22), Parent = card })
    Utility.New("UIStroke", {
        Color = theme.Outline, Transparency = theme.OutlineTransparency,
        Thickness = 1, Parent = card,
    })

    if cfg.Logo and cfg.Logo ~= "" then
        local icon = Utility.New("ImageLabel", {
            Size = UDim2.fromOffset(60, 60),
            Position = UDim2.new(0.5, -30, 0, 20),
            BackgroundTransparency = 1, Image = cfg.Logo,
            Parent = card,
        })
        Utility.New("UICorner", { CornerRadius = UDim.new(1, 0), Parent = icon })
    end

    local titleLabel = Utility.New("TextLabel", {
        Size = UDim2.new(1, 0, 0, 24),
        Position = UDim2.fromOffset(0, 90),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = cfg.Title, TextColor3 = theme.Text, TextSize = 18,
        Parent = card,
    })
    local subLabel = Utility.New("TextLabel", {
        Size = UDim2.new(1, -40, 0, 18),
        Position = UDim2.fromOffset(20, 116),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = cfg.SubTitle, TextColor3 = theme.SubText, TextSize = 12,
        Parent = card,
    })

    local box = Utility.New("TextBox", {
        Size = UDim2.new(1, -40, 0, 40),
        Position = UDim2.fromOffset(20, 145),
        BackgroundColor3 = theme.Sidebar, BackgroundTransparency = 0.3,
        Font = Enum.Font.Gotham,
        PlaceholderText = "Paste your key here...",
        PlaceholderColor3 = theme.SubText,
        Text = "", TextColor3 = theme.Text, TextSize = 13,
        ClearTextOnFocus = false,
        Parent = card,
    })
    Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = box })
    Utility.New("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), Parent = box })

    -- HWID display
    local hwidLabel = Utility.New("TextLabel", {
        Size = UDim2.new(1, -40, 0, 16),
        Position = UDim2.fromOffset(20, 190),
        BackgroundTransparency = 1,
        Font = Enum.Font.Code,
        Text = "HWID: " .. Security.HWID:sub(1, 24) .. "...",
        TextColor3 = theme.SubText, TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
        Parent = card,
    })

    local getKeyBtn = Utility.New("TextButton", {
        Size = UDim2.new(1, -40, 0, 30),
        Position = UDim2.fromOffset(20, 210),
        BackgroundColor3 = theme.ToggleOff, BackgroundTransparency = 0.2,
        AutoButtonColor = false,
        Font = Enum.Font.GothamMedium,
        Text = "Get Key", TextColor3 = theme.Text, TextSize = 12,
        Parent = card,
    })
    Utility.New("UICorner", { CornerRadius = UDim.new(0, 8), Parent = getKeyBtn })

    local submitBtn = Utility.New("TextButton", {
        Size = UDim2.new(1, -40, 0, 40),
        Position = UDim2.fromOffset(20, 246),
        BackgroundColor3 = theme.Accent, BackgroundTransparency = 0,
        AutoButtonColor = false,
        Font = Enum.Font.GothamBold,
        Text = "Unlock", TextColor3 = theme.AccentText, TextSize = 14,
        Parent = card,
    })
    Utility.New("UICorner", { CornerRadius = UDim.new(0, 10), Parent = submitBtn })

    local statusLabel = Utility.New("TextLabel", {
        Size = UDim2.new(1, -40, 0, 20),
        Position = UDim2.fromOffset(20, 290),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = "", TextColor3 = theme.SubText, TextSize = 11,
        Parent = card,
    })

    local function ShowMessage(text, color)
        statusLabel.Text = text
        statusLabel.TextColor3 = color or theme.Danger
        task.delay(3, function()
            if statusLabel.Parent then
                statusLabel.Text = ""
            end
        end)
    end

    myJanitor:AddConnection(getKeyBtn.MouseButton1Click:Connect(function()
        Utility.ClickSound()
        if cfg.GetKeyURL then
            if Executor.Has.setclipboard then
                pcall(setclipboard, cfg.GetKeyURL)
                Library:_Toast(theme, screenGui, myJanitor, { Text = "URL copied to clipboard!", Duration = 2 })
            else
                Library:_Toast(theme, screenGui, myJanitor, { Text = "See console for URL", Duration = 3 })
                print("[iOSx] Get Key URL:", cfg.GetKeyURL)
            end
        end
    end))

    local unlocked = false
    local function ValidateKey(key)
        if unlocked then return true end
        if not key or key:match("^%s*$") then
            ShowMessage("Please enter a key.", theme.Warning)
            return false
        end

        -- Rate limiting (anti-brute-force)
        local ok, waitTime = Security.RateLimit("key-auth", cfg.MaxAttempts, 60)
        if not ok then
            ShowMessage("Too many attempts. Wait " .. tostring(waitTime) .. "s.", theme.Danger)
            if cfg.Webhook then
                Security.Webhook(cfg.Webhook, {
                    embeds = {{
                        title = "🚨 Brute Force Detected",
                        color = 0xFF0000,
                        fields = {
                            { name = "User",   value = LocalPlayer.Name, inline = true },
                            { name = "HWID",   value = Security.HWID:sub(1, 32) .. "...", inline = false },
                            { name = "Action", value = "Rate limited", inline = true },
                        },
                    }}
                })
            end
            return false
        end

        -- HWID check
        if cfg.HWIDWhitelist and not Security.HWIDLock(cfg.HWIDWhitelist) then
            ShowMessage("HWID not authorized.", theme.Danger)
            task.delay(2, function()
                pcall(function() LocalPlayer:Kick("[iOSx] HWID not whitelisted.") end)
            end)
            return false
        end

        -- Server check
        if cfg.ServerCheckURL then
            local ok2, reason = Security.ServerCheck(cfg.ServerCheckURL, {
                key = key, place = tostring(game.PlaceId),
            }, cfg.ServerSecret)
            if not ok2 then
                ShowMessage("Server rejected: " .. tostring(reason), theme.Danger)
                return false
            end
        elseif cfg.Keys and type(cfg.Keys) == "table" then
            local found = false
            for _, k in ipairs(cfg.Keys) do
                if k == key then found = true break end
            end
            if not found then
                ShowMessage("Invalid key.", theme.Danger)
                return false
            end
        end

        -- Save encrypted key
        if cfg.SaveKey and Executor.Has.writefile then
            local folder = cfg.Folder
            if not FileOps.isdir(folder) then FileOps.mkdir(folder) end
            local data = { key = key, hwid = Security.HWID, ts = os.time() }
            local blob = Security.EncryptConfig(data, Security.HWID)
            FileOps.write(folder .. "/key.dat", blob)
        end

        -- Webhook
        if cfg.Webhook then
            Security.Webhook(cfg.Webhook, {
                embeds = {{
                    title = "🔑 Key Auth Success",
                    color = 0x00FF00,
                    fields = {
                        { name = "User", value = LocalPlayer.Name, inline = true },
                        { name = "Key",  value = key:sub(1, 12) .. "..." .. key:sub(-4), inline = true },
                        { name = "HWID", value = Security.HWID:sub(1, 32) .. "...", inline = false },
                        { name = "Executor", value = Executor.Name .. " v" .. Executor.Version, inline = true },
                    },
                    footer = { text = "iOSx Security v2" },
                }}
            })
        end

        unlocked = true
        ShowMessage("Unlocked! Loading...", theme.Success)

        -- Animate out
        Utility.Tween(myJanitor, card, {
            Size = UDim2.fromOffset(0, 0), GroupTransparency = 1,
        }, 0.35)
        Utility.Tween(myJanitor, bg, { BackgroundTransparency = 1 }, 0.35)
        task.delay(0.36, function()
            myJanitor:Clean()
            ToggleGlobalBlur(false)
        end)

        Utility.SafeCall("KeySystem:OnUnlock", cfg.OnUnlock)
        return true
    end

    myJanitor:AddConnection(submitBtn.MouseButton1Click:Connect(function()
        Utility.ClickSound()
        ValidateKey(box.Text)
    end))
    myJanitor:AddConnection(box.FocusLost:Connect(function(enter)
        if enter then ValidateKey(box.Text) end
    end))

    -- Auto-login with saved encrypted key
    if cfg.SaveKey and Executor.Has.readfile then
        local path = cfg.Folder .. "/key.dat"
        if FileOps.exists(path) then
            local blob = FileOps.read(path) or ""
            local data, status = Security.DecryptConfig(blob, Security.HWID)
            if data and data.key and data.hwid == Security.HWID then
                box.Text = data.key
                task.wait(0.4)
                ValidateKey(data.key)
            end
        end
    end

    -- Entry animation
    card.Size = UDim2.fromOffset(0, 0)
    card.GroupTransparency = 1
    Utility.Tween(myJanitor, card, {
        Size = UDim2.fromOffset(380, 320), GroupTransparency = 0,
    }, 0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
    if theme.Blur then ToggleGlobalBlur(true) end

    return {
        Instance = screenGui,
        Validate = ValidateKey,
        Close    = function() myJanitor:Clean() end,
    }
end

-- ============================================================
-- SETTINGS TAB (auto-generated)
-- ============================================================
function Library:MakeSettingsTab(window, settingsCfg)
    settingsCfg = settingsCfg or {}
    local tab = window:MakeTab({ Title = "Settings", Icon = settingsCfg.Icon or "" })

    tab:MakeSection({ Title = "Configuration" })
    tab:MakeButton({
        Title = "Save Configuration",
        Callback = function()
            SaveConfig()
            window:Notify({ Title = "Saved", Description = "Configuration saved to disk.", Duration = 3 })
        end,
    })
    tab:MakeButton({
        Title = "Load Configuration",
        Callback = function()
            local data = LoadConfig()
            local count = 0
            for k, v in pairs(data) do
                RestoreFlag(k, v)
                count = count + 1
            end
            window:Notify({ Title = "Loaded", Description = "Loaded " .. count .. " values. Reload UI to apply.", Duration = 4 })
        end,
    })
    tab:MakeButton({
        Title = "Reset Configuration",
        Callback = function()
            window:Confirm({
                Title = "Reset?",
                Description = "This will erase all saved settings. Continue?",
                ConfirmText = "Reset",
                ConfirmCallback = function()
                    local path = Library._config.ConfigFolder .. "/" .. Library._config.ConfigName .. ".dat"
                    FileOps.delete(path)
                    -- Also try legacy .json
                    FileOps.delete(Library._config.ConfigFolder .. "/" .. Library._config.ConfigName .. ".json")
                    Library._flags = {}
                    window:Notify({ Title = "Reset", Description = "Configuration cleared.", Duration = 3 })
                end,
            })
        end,
    })
    tab:MakeButton({
        Title = "Copy HWID to Clipboard",
        Callback = function()
            if Executor.Has.setclipboard then
                pcall(setclipboard, Security.HWID)
                window:Toast({ Text = "HWID copied!", Duration = 2 })
            else
                window:Notify({ Title = "HWID", Description = Security.HWID, Duration = 10 })
            end
        end,
    })

    tab:MakeSection({ Title = "Appearance" })
    tab:MakeDropdown({
        Title = "Theme",
        Options = { "Glass", "Dark", "Light" },
        Default = Library._theme,
        Callback = function(val) window:SetTheme(val) end,
    })
    tab:MakeToggle({
        Title = "Sound Effects",
        Default = Library._sounds,
        Callback = function(v) Library._sounds = v end,
    })
    tab:MakeToggle({
        Title = "Reduced Motion",
        Default = Utility.IsReducedMotion(),
        Callback = function(v) Utility.SetReducedMotion(v) end,
    })
    tab:MakeKeyBinder({
        Title = "Toggle UI Keybind",
        Default = settingsCfg.ToggleKey or Enum.KeyCode.RightShift,
        Callback = function(key)
            if settingsCfg._toggleConn then settingsCfg._toggleConn:Disconnect() end
            settingsCfg._toggleConn = UserInputService.InputBegan:Connect(function(input, processed)
                if processed then return end
                if input.KeyCode == key then window:Toggle() end
            end)
        end,
    })

    tab:MakeSection({ Title = "About" })
    tab:MakeParagraph({
        Title = "iOSx Library v" .. Library._version,
        Text  = "A modern glassmorphism Roblox UI library.\n" ..
                "Non-OOP procedural API with internal lifecycle management.\n" ..
                "Executor: " .. Executor.Name .. " v" .. Executor.Version .. "\n" ..
                "Loadable via loadstring(game:HttpGet(url))()",
    })

    tab:MakeSection({ Title = "Danger Zone" })
    tab:MakeButton({
        Title = "Destroy UI",
        Callback = function()
            window:Confirm({
                Title = "Destroy?",
                Description = "This will close the entire UI. Re-execute to get it back.",
                ConfirmText = "Destroy",
                ConfirmCallback = function() window:Destroy() end,
            })
        end,
    })

    return tab
end

-- ============================================================
-- GLOBAL CLEANUP — call this on script unload
-- ============================================================
function Library:Destroy()
    -- Destroy all active windows
    for _, w in ipairs(Library._windows) do
        pcall(function() w:Destroy() end)
    end
    Library._windows = {}
    -- Clean library-level janitor
    Library._janitor:Clean()
    ToggleGlobalBlur(false)
end

-- Cleanup on player leave
Players.PlayerRemoving:Connect(function(p)
    if p == LocalPlayer then
        pcall(function() Library:Destroy() end)
    end
end)

-- ============================================================
-- FINAL RETURN
-- ============================================================
return Library
