--[[
    Aero Route v6 — Single Config Human Edition Final (aalloo_54)
    Упрощённая сборка для ОДНОГО конфига и ОДНОГО режима движения (MoveTo).

    Что изменено в этой версии:
    - Полностью убраны режимы Lerp и Exact и кнопка выбора режима.
    - Оставлен только MoveTo — движение через нативную физику Humanoid:MoveTo
      (настоящая анимация ходьбы/бега, плавные повороты AutoRotate, без рывков и телепортов CFrame).
    - Анти-глюк прыжков: проверка нахождения на земле (FloorMaterial), чтобы не было "двойных прыжков" в воздухе.
    - Плавное упреждение по скорости (UseVelocityFeedforward) и lookahead (MoveToLookahead).
    - Вшиты все настройки конфига aalloo_54 (v6, Slot1).
    - Импорт AERO6C: (с/без "==") и JSON (даже с пустым "name":"") — всегда работают только в MoveTo.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local CoreGui = game:GetService("CoreGui")

local player = Players.LocalPlayer

-- =========================================================
-- 1. ЕДИНЫЙ ВШИТЫЙ КОНФИГ (v6, aalloo_54, только MoveTo)
-- =========================================================
local CONFIG_VERSION = 6
local SINGLE_SLOT = "Slot1"
local DEFAULT_NAME = "aalloo_54"
local LOCKED_MOVE_MODE = "MoveTo"
local CONFIG_FILE = "aero_route_v6_config.json"
local ROUTE_FILE = "aero_route_v6_slot1.json"
local UI_NAME = "AeroRouteV6SingleUI"
local AERO_PREFIX = "AERO6C:"

local DEFAULT_CONFIG = {
    MoveMode = LOCKED_MOVE_MODE,
    LoopPlayback = true,
    SampleInterval = 0.05,
    JumpCooldown = 0.18,
    PositionLerp = 0.35,
    RotationLerp = 0.25,
    MoveToLookahead = 0.14,
    MoveToCatchupDist = 1.25,
    MoveToStopDist = 0.15,
    SnapInMoveTo = false,
    SnapDistanceThreshold = 6,
    UseVelocityFeedforward = true,
    JumpLateTolerance = 0.25,
    EnforceJumpVelocity = true,
    MaxStepDt = 0.1,
    MaxSampleRateHz = 120,
    ExportRateHz = 30,
    ExportYawOnly = true,
    AutoSaveOnStop = true,
    InteractKey = "E",
    PromptSearchRadius = 18,
    PromptDedupeWindow = 0.35,
}

-- В интерфейсе оставлены 21 параметр (MoveMode зафиксирован на MoveTo и скрыт)
local FIELD_META = {
    -- 5 основных параметров (вместе с фиксированным MoveTo входят в AERO6C)
    { key = "LoopPlayback",           kind = "bool",   label = "Зацикливание (Loop)" },
    { key = "SampleInterval",         kind = "number", label = "Интервал записи (с)", min = 0.005, max = 1.0 },
    { key = "JumpCooldown",           kind = "number", label = "Кулдаун прыжка (с)", min = 0.0, max = 5.0 },
    { key = "PositionLerp",           kind = "number", label = "Плавн. доводки (резерв)", min = 0.01, max = 1.0 },
    { key = "RotationLerp",           kind = "number", label = "Плавн. поворота (резерв)", min = 0.01, max = 1.0 },
    -- Плавное человеческое движение MoveTo
    { key = "MoveToLookahead",        kind = "number", label = "Упреждение MoveTo", min = 0.0, max = 2.0 },
    { key = "MoveToCatchupDist",      kind = "number", label = "Дистанция догона", min = 0.1, max = 50.0 },
    { key = "MoveToStopDist",         kind = "number", label = "Дистанция стопа", min = 0.01, max = 10.0 },
    { key = "SnapInMoveTo",           kind = "bool",   label = "Аварийный Snap (выкл=чел.)" },
    { key = "SnapDistanceThreshold",  kind = "number", label = "Порог Snap (студы)", min = 0.5, max = 200.0 },
    { key = "UseVelocityFeedforward", kind = "bool",   label = "Feedforward скорости" },
    -- Прыжки и шаг времени
    { key = "JumpLateTolerance",      kind = "number", label = "Допуск прыжка (с)", min = 0.0, max = 2.0 },
    { key = "EnforceJumpVelocity",    kind = "bool",   label = "Форс скорости прыжка" },
    { key = "MaxStepDt",              kind = "number", label = "Макс. шаг dt (с)", min = 0.01, max = 0.5 },
    -- Запись / экспорт
    { key = "MaxSampleRateHz",        kind = "number", label = "Макс. частота (Гц)", min = 10, max = 240 },
    { key = "ExportRateHz",           kind = "number", label = "Частота экспорта (Гц)", min = 5, max = 120 },
    { key = "ExportYawOnly",          kind = "bool",   label = "Экспорт только Yaw" },
    { key = "AutoSaveOnStop",         kind = "bool",   label = "Автосохранение стопа" },
    -- Взаимодействие
    { key = "InteractKey",            kind = "string", label = "Клавиша Interact" },
    { key = "PromptSearchRadius",     kind = "number", label = "Радиус Prompt", min = 1, max = 100 },
    { key = "PromptDedupeWindow",     kind = "number", label = "Антидубль Prompt (с)", min = 0.05, max = 5.0 },
}

-- =========================================================
-- 2. СОСТОЯНИЕ И БЕЗОПАСНЫЕ ОБЁРТКИ СРЕДЫ
-- =========================================================
local function cloneTable(src)
    local out = {}
    for k, v in pairs(src) do
        out[k] = v
    end
    return out
end

local state = {
    version = CONFIG_VERSION,
    activeSlot = SINGLE_SLOT,
    name = DEFAULT_NAME,
    author = "",
    config = cloneTable(DEFAULT_CONFIG),

    recording = false,
    playing = false,
    samples = {},
    pendingPrompts = {},
    lastPromptTime = {},
    recConn = nil,
    playConn = nil,
    promptConn = nil,
    recStartTime = 0,
    recAccum = 0,
    playTime = 0,
    playIndex = 1,
    lastJumpTime = -10,
    lastMoveTarget = nil,
    lastMoveAt = 0,
    origAutoRotate = nil,
    panelVisible = true,
    activeTab = "main",
    statusText = "Готово: " .. DEFAULT_NAME,
    statusColor = Color3.fromRGB(116, 214, 152),
}

local ui = {
    controls = {},
    dragConns = {},
}

local function getFileAPI()
    local hasWrite = type(writefile) == "function"
    local hasRead = type(readfile) == "function"
    local hasIsFile = type(isfile) == "function"
    return hasWrite and hasRead and hasIsFile
end

local function safeWriteFile(path, content)
    if not getFileAPI() then
        return false
    end
    local ok = pcall(writefile, path, content)
    return ok
end

local function safeReadFile(path)
    if not getFileAPI() then
        return nil
    end
    local okExists, exists = pcall(isfile, path)
    if not okExists or not exists then
        return nil
    end
    local okRead, content = pcall(readfile, path)
    if okRead and type(content) == "string" then
        return content
    end
    return nil
end

local function safeCopyClipboard(text)
    if type(setclipboard) == "function" then
        local ok = pcall(setclipboard, text)
        if ok then return true end
    end
    if type(toclipboard) == "function" then
        local ok = pcall(toclipboard, text)
        if ok then return true end
    end
    return false
end

local function getGuiParent()
    if type(gethui) == "function" then
        local ok, gui = pcall(gethui)
        if ok and gui then return gui end
    end
    local okCore = pcall(function() return CoreGui:GetChildren() end)
    if okCore then
        return CoreGui
    end
    return player:WaitForChild("PlayerGui")
end

-- Удаляем предыдущий UI и останавливаем старые циклы при повторном запуске
local guiParent = getGuiParent()
local oldGui = guiParent:FindFirstChild(UI_NAME)
if oldGui then
    pcall(function() oldGui:Destroy() end)
end
if type(getgenv) == "function" then
    local env = getgenv()
    if env and type(env._AeroRouteV6Cleanup) == "function" then
        pcall(env._AeroRouteV6Cleanup)
    end
end

-- =========================================================
-- 3. BIT-УТИЛИТЫ, CRC32 И BASE64 (С АВТО-PADDING "==")
-- =========================================================
local b32 = bit32

local function fallbackBand(a, b)
    local res, p = 0, 1
    while a > 0 and b > 0 do
        local ra, rb = a % 2, b % 2
        if ra == 1 and rb == 1 then res = res + p end
        a = (a - ra) / 2
        b = (b - rb) / 2
        p = p * 2
    end
    return res
end

local function fallbackBxor(a, b)
    local res, p = 0, 1
    while a > 0 or b > 0 do
        local ra, rb = a % 2, b % 2
        if ra ~= rb then res = res + p end
        a = (a - ra) / 2
        b = (b - rb) / 2
        p = p * 2
    end
    return res
end

local function fallbackRshift(a, n)
    return math.floor(a / (2 ^ n))
end

local function fallbackLshift(a, n)
    return (a * (2 ^ n)) % 4294967296
end

local band = (b32 and b32.band) or fallbackBand
local bxor = (b32 and b32.bxor) or fallbackBxor
local rshift = (b32 and b32.rshift) or fallbackRshift
local lshift = (b32 and b32.lshift) or fallbackLshift

local crcTable = {}
for i = 0, 255 do
    local c = i
    for _ = 1, 8 do
        if band(c, 1) == 1 then
            c = bxor(rshift(c, 1), 0xEDB88320)
        else
            c = rshift(c, 1)
        end
    end
    crcTable[i] = c
end

local function crc32Bytes(str)
    local crc = 0xFFFFFFFF
    for i = 1, #str do
        local byte = string.byte(str, i)
        local idx = band(bxor(crc, byte), 0xFF)
        crc = bxor(rshift(crc, 8), crcTable[idx])
    end
    return bxor(crc, 0xFFFFFFFF)
end

local function u32ToBytesBE(n)
    local b1 = band(rshift(n, 24), 0xFF)
    local b2 = band(rshift(n, 16), 0xFF)
    local b3 = band(rshift(n, 8), 0xFF)
    local b4 = band(n, 0xFF)
    return string.char(b1, b2, b3, b4)
end

local function bytesBEToU32(str, offset)
    offset = offset or 1
    local b1, b2, b3, b4 = string.byte(str, offset, offset + 3)
    if not b4 then return nil end
    return lshift(b1, 24) + lshift(b2, 16) + lshift(b3, 8) + b4
end

local B64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64_MAP = {}
for i = 1, #B64_CHARS do
    B64_MAP[string.sub(B64_CHARS, i, i)] = i - 1
end

local function base64Encode(data)
    local out = {}
    local len = #data
    local i = 1
    while i <= len do
        local b1 = string.byte(data, i) or 0
        local b2 = string.byte(data, i + 1)
        local b3 = string.byte(data, i + 2)
        local n = lshift(b1, 16) + lshift(b2 or 0, 8) + (b3 or 0)

        local c1 = band(rshift(n, 18), 63) + 1
        local c2 = band(rshift(n, 12), 63) + 1
        local c3 = band(rshift(n, 6), 63) + 1
        local c4 = band(n, 63) + 1

        out[#out + 1] = string.sub(B64_CHARS, c1, c1)
        out[#out + 1] = string.sub(B64_CHARS, c2, c2)
        out[#out + 1] = b2 and string.sub(B64_CHARS, c3, c3) or "="
        out[#out + 1] = b3 and string.sub(B64_CHARS, c4, c4) or "="
        i = i + 3
    end
    return table.concat(out)
end

local function base64Decode(input)
    local s = string.gsub(input, "%s+", "")
    s = string.gsub(s, "-", "+")
    s = string.gsub(s, "_", "/")
    s = string.gsub(s, "=+$", "")
    local rem = #s % 4
    if rem == 1 then
        return nil, "Неверная длина Base64"
    elseif rem == 2 then
        s = s .. "=="
    elseif rem == 3 then
        s = s .. "="
    end

    local out = {}
    local i = 1
    local len = #s
    while i <= len do
        local ch1 = string.sub(s, i, i)
        local ch2 = string.sub(s, i + 1, i + 1)
        local ch3 = string.sub(s, i + 2, i + 2)
        local ch4 = string.sub(s, i + 3, i + 3)

        local v1 = B64_MAP[ch1]
        local v2 = B64_MAP[ch2]
        local v3 = (ch3 == "=") and 0 or B64_MAP[ch3]
        local v4 = (ch4 == "=") and 0 or B64_MAP[ch4]
        if v1 == nil or v2 == nil or v3 == nil or v4 == nil then
            return nil, "Недопустимые символы Base64"
        end

        local n = lshift(v1, 18) + lshift(v2, 12) + lshift(v3, 6) + v4
        out[#out + 1] = string.char(band(rshift(n, 16), 0xFF))
        if ch3 ~= "=" then
            out[#out + 1] = string.char(band(rshift(n, 8), 0xFF))
        end
        if ch4 ~= "=" then
            out[#out + 1] = string.char(band(n, 0xFF))
        end
        i = i + 4
    end
    return table.concat(out)
end

-- =========================================================
-- 4. ОЧИСТКА ТЕКСТА, ВАЛИДАЦИЯ, ИМПОРТ И ЭКСПОРТ КОНФИГА
-- =========================================================
local function sanitizeInput(text)
    if type(text) ~= "string" then return "" end
    local s = text
    s = string.gsub(s, "^\239\187\191", "")
    s = string.gsub(s, "\226\128\139", "")
    s = string.gsub(s, "\226\128\140", "")
    s = string.gsub(s, "\226\128\141", "")
    s = string.gsub(s, "\239\187\191", "")
    s = string.gsub(s, "\226\128\156", '"')
    s = string.gsub(s, "\226\128\157", '"')
    s = string.gsub(s, "\194\171", '"')
    s = string.gsub(s, "\194\187", '"')
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

local function clamp(val, minVal, maxVal)
    if minVal and val < minVal then return minVal end
    if maxVal and val > maxVal then return maxVal end
    return val
end

local function coerceBool(val, fallback)
    if type(val) == "boolean" then return val end
    if type(val) == "string" then
        local low = string.lower(val)
        if low == "true" or low == "1" or low == "yes" or low == "on" then return true end
        if low == "false" or low == "0" or low == "no" or low == "off" then return false end
    elseif type(val) == "number" then
        return val ~= 0
    end
    return fallback
end

local function applyConfigPatch(target, patch)
    if type(patch) ~= "table" then return 0 end
    local changed = 0
    for _, meta in ipairs(FIELD_META) do
        local key = meta.key
        local raw = patch[key]
        if raw ~= nil then
            if meta.kind == "bool" then
                target[key] = coerceBool(raw, target[key])
                changed = changed + 1
            elseif meta.kind == "number" then
                local num = tonumber(raw)
                if num then
                    target[key] = clamp(num, meta.min, meta.max)
                    changed = changed + 1
                end
            elseif meta.kind == "string" then
                if type(raw) == "string" and #raw > 0 then
                    target[key] = string.upper(string.sub(raw, 1, 16))
                    changed = changed + 1
                end
            end
        end
    end
    -- Режим всегда зафиксирован на самом естественном MoveTo
    target.MoveMode = LOCKED_MOVE_MODE
    return changed
end

local function buildConfigPayload()
    local cfg = cloneTable(state.config)
    cfg.MoveMode = LOCKED_MOVE_MODE
    return {
        version = CONFIG_VERSION,
        activeSlot = SINGLE_SLOT,
        name = (type(state.name) == "string" and #state.name > 0) and state.name or DEFAULT_NAME,
        author = type(state.author) == "string" and state.author or "",
        config = cfg,
    }
end

local function exportConfigJSON()
    local ok, encoded = pcall(function()
        return HttpService:JSONEncode(buildConfigPayload())
    end)
    if ok then return encoded end
    return nil
end

local function exportAero6C()
    local c = state.config
    local nm = (type(state.name) == "string" and #state.name > 0) and state.name or DEFAULT_NAME
    local jsonStr = string.format(
        '{"c":{"lp":%s,"jc":%s,"rl":%s,"pl":%s,"si":%s,"mm":"%s"},"n":%s}',
        c.LoopPlayback and "true" or "false",
        tostring(c.JumpCooldown),
        tostring(c.RotationLerp),
        tostring(c.PositionLerp),
        tostring(c.SampleInterval),
        LOCKED_MOVE_MODE,
        HttpService:JSONEncode(nm)
    )
    local crc = crc32Bytes(jsonStr)
    local packed = u32ToBytesBE(crc) .. jsonStr
    return AERO_PREFIX .. base64Encode(packed)
end

local function saveConfigToDisk()
    state.config.MoveMode = LOCKED_MOVE_MODE
    local encoded = exportConfigJSON()
    if encoded then
        return safeWriteFile(CONFIG_FILE, encoded)
    end
    return false
end

local function importConfigText(rawText)
    local s = sanitizeInput(rawText)
    if #s == 0 then
        return false, "Поле пустое — вставьте AERO6C: или JSON"
    end

    -- 1) Формат AERO6C:... (с '==' или без '==')
    local upperStart = string.upper(string.sub(s, 1, #AERO_PREFIX))
    if upperStart == AERO_PREFIX then
        local b64Part = string.sub(s, #AERO_PREFIX + 1)
        local rawBytes, b64Err = base64Decode(b64Part)
        if not rawBytes or #rawBytes < 5 then
            return false, "Ошибка Base64: " .. tostring(b64Err or "код обрезан")
        end
        local storedCrc = bytesBEToU32(rawBytes, 1)
        local jsonPart = string.sub(rawBytes, 5)
        local calcCrc = crc32Bytes(jsonPart)
        if storedCrc ~= calcCrc then
            return false, string.format("Несовпадение CRC32 (%08x != %08x)", storedCrc or 0, calcCrc)
        end
        local okJson, parsed = pcall(function()
            return HttpService:JSONDecode(jsonPart)
        end)
        if not okJson or type(parsed) ~= "table" or type(parsed.c) ~= "table" then
            return false, "Повреждённый JSON внутри AERO6C"
        end
        local shortMap = {
            LoopPlayback = parsed.c.lp,
            JumpCooldown = parsed.c.jc,
            RotationLerp = parsed.c.rl,
            PositionLerp = parsed.c.pl,
            SampleInterval = parsed.c.si,
        }
        applyConfigPatch(state.config, shortMap)
        if type(parsed.n) == "string" and #parsed.n > 0 then
            state.name = parsed.n
        else
            state.name = DEFAULT_NAME
        end
        state.activeSlot = SINGLE_SLOT
        saveConfigToDisk()
        return true, "Импорт AERO6C OK (" .. state.name .. ")"
    end

    -- 2) Формат JSON (полный или частичный, принимает пустое name)
    if string.sub(s, 1, 1) == "{" then
        local okJson, parsed = pcall(function()
            return HttpService:JSONDecode(s)
        end)
        if not okJson or type(parsed) ~= "table" then
            return false, "Ошибка синтаксиса JSON"
        end
        local cfgTable = (type(parsed.config) == "table") and parsed.config or parsed
        local count = applyConfigPatch(state.config, cfgTable)
        if count == 0 then
            return false, "В JSON не найдены знакомые параметры v6"
        end
        if type(parsed.name) == "string" and #parsed.name > 0 then
            state.name = parsed.name
        elseif #state.name == 0 then
            state.name = DEFAULT_NAME
        end
        if type(parsed.author) == "string" then
            state.author = parsed.author
        end
        state.activeSlot = SINGLE_SLOT
        saveConfigToDisk()
        return true, string.format("Импорт JSON OK (%d пар., %s)", count, state.name)
    end

    return false, "Неизвестный формат (нужен AERO6C: или JSON)"
end

local function loadConfigFromDisk()
    local content = safeReadFile(CONFIG_FILE)
    if content and #content > 0 then
        local ok = importConfigText(content)
        if ok then
            return true
        end
    end
    return false
end

-- =========================================================
-- 5. СОХРАНЕНИЕ / ЭКСПОРТ / ИМПОРТ МАРШРУТА (Slot1)
-- =========================================================
local function round3(n)
    return math.floor(n * 1000 + 0.5) / 1000
end

local function buildRouteTable(forExport)
    local outSamples = {}
    local source = state.samples
    local minGap = 0
    if forExport and state.config.ExportRateHz and state.config.ExportRateHz > 0 then
        minGap = 1 / state.config.ExportRateHz
    end
    local lastT = -1e9
    local yawOnly = forExport and state.config.ExportYawOnly
    for i = 1, #source do
        local sp = source[i]
        local isSpecial = sp.j or sp.p
        if isSpecial or (sp.t - lastT >= minGap - 0.0001) or i == #source then
            local entry = {
                t = round3(sp.t),
                x = round3(sp.x),
                y = round3(sp.y),
                z = round3(sp.z),
                yw = round3(sp.yw),
            }
            if not yawOnly then
                entry.pt = round3(sp.pt or 0)
                entry.rl = round3(sp.rl or 0)
                entry.vx = round3(sp.vx or 0)
                entry.vy = round3(sp.vy or 0)
                entry.vz = round3(sp.vz or 0)
            end
            if sp.j then entry.j = true end
            if sp.p then entry.p = sp.p end
            outSamples[#outSamples + 1] = entry
            lastT = sp.t
        end
    end
    return {
        version = CONFIG_VERSION,
        slot = SINGLE_SLOT,
        name = state.name,
        samples = outSamples,
    }
end

local function saveRouteToDisk()
    local ok, encoded = pcall(function()
        return HttpService:JSONEncode(buildRouteTable(false))
    end)
    if ok then
        return safeWriteFile(ROUTE_FILE, encoded)
    end
    return false
end

local function loadRouteFromText(rawText)
    local s = sanitizeInput(rawText)
    if #s == 0 then
        return false, "Пустой маршрут"
    end
    local ok, parsed = pcall(function()
        return HttpService:JSONDecode(s)
    end)
    if not ok or type(parsed) ~= "table" or type(parsed.samples) ~= "table" then
        return false, "Неверный JSON маршрута"
    end
    local loaded = {}
    for _, sp in ipairs(parsed.samples) do
        if type(sp) == "table" and tonumber(sp.x) and tonumber(sp.y) and tonumber(sp.z) then
            loaded[#loaded + 1] = {
                t = tonumber(sp.t) or 0,
                x = tonumber(sp.x),
                y = tonumber(sp.y),
                z = tonumber(sp.z),
                yw = tonumber(sp.yw) or 0,
                pt = tonumber(sp.pt) or 0,
                rl = tonumber(sp.rl) or 0,
                vx = tonumber(sp.vx) or 0,
                vy = tonumber(sp.vy) or 0,
                vz = tonumber(sp.vz) or 0,
                j = (sp.j == true) or nil,
                p = (type(sp.p) == "string") and sp.p or nil,
            }
        end
    end
    if #loaded == 0 then
        return false, "В маршруте 0 точек"
    end
    state.samples = loaded
    saveRouteToDisk()
    return true, string.format("Маршрут загружен: %d точек", #loaded)
end

local function loadRouteFromDisk()
    local content = safeReadFile(ROUTE_FILE)
    if content and #content > 0 then
        local ok = loadRouteFromText(content)
        return ok
    end
    return false
end

local function exportRouteJSON()
    local ok, encoded = pcall(function()
        return HttpService:JSONEncode(buildRouteTable(true))
    end)
    if ok then return encoded end
    return nil
end

-- =========================================================
-- 6. ЗАПИСЬ И ЕСТЕСТВЕННОЕ ВОСПРОИЗВЕДЕНИЕ (ТОЛЬКО MoveTo)
-- =========================================================
local function getCharacterParts()
    local char = player.Character
    if not char then return nil, nil end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hrp and hum and hum.Health > 0 then
        return hrp, hum
    end
    return nil, nil
end

local function getEffectiveSampleInterval()
    local cfg = state.config
    local minByHz = (cfg.MaxSampleRateHz and cfg.MaxSampleRateHz > 0) and (1 / cfg.MaxSampleRateHz) or 0.008
    return math.max(cfg.SampleInterval or 0.05, minByHz)
end

local function setStatus(text, isError)
    state.statusText = text
    if isError then
        state.statusColor = Color3.fromRGB(244, 114, 114)
    else
        state.statusColor = Color3.fromRGB(116, 214, 152)
    end
    if ui.statusLabel then
        ui.statusLabel.Text = text
        ui.statusLabel.TextColor3 = state.statusColor
    end
end

local function updateButtons()
    if ui.recordBtn then
        ui.recordBtn.Text = state.recording and "■ Стоп запись" or "● Запись"
        ui.recordBtn.BackgroundColor3 = state.recording and Color3.fromRGB(185, 58, 58) or Color3.fromRGB(48, 54, 68)
    end
    if ui.playBtn then
        ui.playBtn.Text = state.playing and "■ Стоп" or "▶ Старт"
        ui.playBtn.BackgroundColor3 = state.playing and Color3.fromRGB(185, 58, 58) or Color3.fromRGB(44, 138, 92)
    end
    if ui.loopBtn then
        ui.loopBtn.Text = "Цикл: " .. (state.config.LoopPlayback and "ON" or "OFF")
        ui.loopBtn.BackgroundColor3 = state.config.LoopPlayback and Color3.fromRGB(46, 108, 156) or Color3.fromRGB(46, 50, 62)
    end
    if ui.autoSaveBtn then
        ui.autoSaveBtn.Text = "Автосохр.: " .. (state.config.AutoSaveOnStop and "ON" or "OFF")
        ui.autoSaveBtn.BackgroundColor3 = state.config.AutoSaveOnStop and Color3.fromRGB(46, 108, 156) or Color3.fromRGB(46, 50, 62)
    end
    if ui.routeInfoLabel then
        ui.routeInfoLabel.Text = string.format("Slot1: %d точек | Конфиг: %s", #state.samples, state.name)
    end
end

local function findNearestPrompt(originPos, maxRadius, hintText)
    local bestPrompt = nil
    local bestDist = maxRadius + 0.001
    for _, obj in ipairs(workspace:GetDescendants()) do
        if obj:IsA("ProximityPrompt") and obj.Enabled then
            local parent = obj.Parent
            local pos = nil
            if parent and parent:IsA("BasePart") then
                pos = parent.Position
            elseif parent and parent:IsA("Attachment") then
                pos = parent.WorldPosition
            elseif parent and parent:IsA("Model") then
                pos = parent:GetPivot().Position
            end
            if pos then
                local d = (pos - originPos).Magnitude
                if d <= maxRadius then
                    local bonus = 0
                    if hintText and #hintText > 0 and obj.ActionText == hintText then
                        bonus = -2
                    end
                    if d + bonus < bestDist then
                        bestDist = d + bonus
                        bestPrompt = obj
                    end
                end
            end
        end
    end
    return bestPrompt
end

local function triggerNearbyPrompt(hrp, hintText)
    local now = os.clock()
    local dedupe = state.config.PromptDedupeWindow or 0.35
    local key = hintText or "__any"
    if state.lastPromptTime[key] and (now - state.lastPromptTime[key] < dedupe) then
        return
    end
    local prompt = findNearestPrompt(hrp.Position, state.config.PromptSearchRadius or 18, hintText)
    if prompt and type(fireproximityprompt) == "function" then
        state.lastPromptTime[key] = now
        pcall(fireproximityprompt, prompt)
    end
end

local function stopRecording()
    if state.recConn then
        state.recConn:Disconnect()
        state.recConn = nil
    end
    if state.promptConn then
        state.promptConn:Disconnect()
        state.promptConn = nil
    end
    if state.recording then
        state.recording = false
        if state.config.AutoSaveOnStop and #state.samples > 0 then
            local saved = saveRouteToDisk()
            if saved then
                setStatus(string.format("Сохранено Slot1: %d точек", #state.samples), false)
            else
                setStatus(string.format("Записано в память: %d точек", #state.samples), false)
            end
        else
            setStatus(string.format("Запись остановлена: %d точек", #state.samples), false)
        end
    end
    updateButtons()
end

local function stopPlayback()
    if state.playConn then
        state.playConn:Disconnect()
        state.playConn = nil
    end
    if state.playing then
        state.playing = false
        state.lastMoveTarget = nil
        state.lastMoveAt = 0
        local hrp, hum = getCharacterParts()
        if hum and state.origAutoRotate ~= nil then
            hum.AutoRotate = state.origAutoRotate
        end
        state.origAutoRotate = nil
        if hrp and hum then
            pcall(function() hum:MoveTo(hrp.Position) end)
        end
    end
    updateButtons()
end

local function startRecording()
    stopPlayback()
    stopRecording()

    local hrp, hum = getCharacterParts()
    if not hrp or not hum then
        setStatus("Персонаж не найден", true)
        return
    end

    state.samples = {}
    state.pendingPrompts = {}
    state.recording = true
    state.recStartTime = os.clock()
    state.recAccum = getEffectiveSampleInterval()

    state.promptConn = ProximityPromptService.PromptTriggered:Connect(function(prompt, triggeringPlayer)
        if state.recording and triggeringPlayer == player then
            state.pendingPrompts[#state.pendingPrompts + 1] = prompt and prompt.ActionText or ""
        end
    end)

    state.recConn = RunService.Heartbeat:Connect(function(rawDt)
        if not state.recording then return end
        local dt = math.min(rawDt, state.config.MaxStepDt or 0.1)
        state.recAccum = state.recAccum + dt
        local interval = getEffectiveSampleInterval()
        local hasPrompt = #state.pendingPrompts > 0
        if state.recAccum >= interval or hasPrompt then
            local cHrp, cHum = getCharacterParts()
            if not cHrp or not cHum then return end
            state.recAccum = 0
            local rx, ry, rz = cHrp.CFrame:ToEulerAnglesYXZ()
            local vel = cHrp.AssemblyLinearVelocity
            local st = cHum:GetState()
            local isJumping = (st == Enum.HumanoidStateType.Jumping) or cHum.Jump
            local promptHint = nil
            if hasPrompt then
                promptHint = table.remove(state.pendingPrompts, 1)
            end
            state.samples[#state.samples + 1] = {
                t = os.clock() - state.recStartTime,
                x = cHrp.Position.X,
                y = cHrp.Position.Y,
                z = cHrp.Position.Z,
                pt = rx,
                yw = ry,
                rl = rz,
                vx = vel.X,
                vy = vel.Y,
                vz = vel.Z,
                j = isJumping or nil,
                p = promptHint,
            }
            if ui.routeInfoLabel and (#state.samples % 5 == 0) then
                ui.routeInfoLabel.Text = string.format("Запись Slot1: %d точек...", #state.samples)
            end
        end
    end)

    setStatus("Идёт запись маршрута...", false)
    updateButtons()
end

local function sampleAtTime(samples, t)
    local n = #samples
    if n == 0 then return nil, 1 end
    if n == 1 then return samples[1], 1 end
    if t <= samples[1].t then return samples[1], 1 end
    if t >= samples[n].t then return samples[n], n end

    local lo, hi = 1, n
    while hi - lo > 1 do
        local mid = math.floor((lo + hi) / 2)
        if samples[mid].t <= t then
            lo = mid
        else
            hi = mid
        end
    end
    local a = samples[lo]
    local b = samples[hi]
    local span = b.t - a.t
    local alpha = (span > 0.0001) and clamp((t - a.t) / span, 0, 1) or 0
    local dyaw = (b.yw - a.yw + math.pi) % (2 * math.pi) - math.pi
    return {
        t = t,
        x = a.x + (b.x - a.x) * alpha,
        y = a.y + (b.y - a.y) * alpha,
        z = a.z + (b.z - a.z) * alpha,
        yw = a.yw + dyaw * alpha,
        pt = (a.pt or 0) + ((b.pt or 0) - (a.pt or 0)) * alpha,
        rl = (a.rl or 0) + ((b.rl or 0) - (a.rl or 0)) * alpha,
        vx = (a.vx or 0) + ((b.vx or 0) - (a.vx or 0)) * alpha,
        vy = (a.vy or 0) + ((b.vy or 0) - (a.vy or 0)) * alpha,
        vz = (a.vz or 0) + ((b.vz or 0) - (a.vz or 0)) * alpha,
    }, lo
end

local function startPlayback()
    stopRecording()
    stopPlayback()

    if #state.samples == 0 then
        setStatus("Slot1 пуст — сначала запиши маршрут", true)
        return
    end
    local hrp, hum = getCharacterParts()
    if not hrp or not hum then
        setStatus("Персонаж не найден", true)
        return
    end

    state.playing = true
    state.playTime = 0
    state.playIndex = 1
    state.lastJumpTime = -10
    state.lastMoveTarget = nil
    state.lastMoveAt = 0
    state.origAutoRotate = hum.AutoRotate
    state.lastPromptTime = {}
    local totalDuration = math.max(state.samples[#state.samples].t, 0.01)

    state.playConn = RunService.Heartbeat:Connect(function(rawDt)
        if not state.playing then return end
        local cHrp, cHum = getCharacterParts()
        if not cHrp or not cHum then return end

        local cfg = state.config
        local dt = math.min(rawDt, cfg.MaxStepDt or 0.1)
        state.playTime = state.playTime + dt

        if state.playTime >= totalDuration then
            if cfg.LoopPlayback then
                state.playTime = 0
                state.playIndex = 1
                state.lastMoveTarget = nil
                state.lastMoveAt = 0
            else
                stopPlayback()
                setStatus("Воспроизведение завершено", false)
                return
            end
        end

        -- Естественные прыжки (только когда персонаж на земле) и ProximityPrompt
        local lateTol = cfg.JumpLateTolerance or 0.25
        while state.playIndex <= #state.samples and state.samples[state.playIndex].t <= state.playTime do
            local evt = state.samples[state.playIndex]
            if evt.j and (state.playTime - evt.t <= lateTol) then
                local now = os.clock()
                local onGround = (cHum.FloorMaterial ~= Enum.Material.Air)
                if onGround and (now - state.lastJumpTime >= (cfg.JumpCooldown or 0.18)) then
                    state.lastJumpTime = now
                    cHum.Jump = true
                    if cfg.EnforceJumpVelocity then
                        local v = cHrp.AssemblyLinearVelocity
                        local jp = 50
                        if cHum.UseJumpPower then
                            jp = (cHum.JumpPower and cHum.JumpPower > 0) and cHum.JumpPower or 50
                        else
                            local jh = (cHum.JumpHeight and cHum.JumpHeight > 0) and cHum.JumpHeight or 7.2
                            jp = math.sqrt(2 * workspace.Gravity * jh)
                        end
                        if v.Y < jp * 0.65 then
                            cHrp.AssemblyLinearVelocity = Vector3.new(v.X, jp, v.Z)
                        end
                    end
                end
            end
            if evt.p ~= nil then
                triggerNearbyPrompt(cHrp, evt.p)
            end
            state.playIndex = state.playIndex + 1
        end

        -- Нативное человеческое передвижение через Humanoid:MoveTo + AutoRotate
        if not cHum.AutoRotate then
            cHum.AutoRotate = true
        end

        local lookTime = math.min(state.playTime + (cfg.MoveToLookahead or 0.14), totalDuration)
        local targetSample = sampleAtTime(state.samples, lookTime)
        if not targetSample then return end

        local targetPos = Vector3.new(targetSample.x, targetSample.y, targetSample.z)
        if cfg.UseVelocityFeedforward then
            local lead = math.min(cfg.MoveToLookahead or 0.14, 0.25)
            targetPos = targetPos + Vector3.new(targetSample.vx or 0, 0, targetSample.vz or 0) * (lead * 0.35)
        end

        local offset = targetPos - cHrp.Position
        local horizDist = Vector3.new(offset.X, 0, offset.Z).Magnitude
        local fullDist = offset.Magnitude
        local snapThresh = cfg.SnapDistanceThreshold or 6

        -- Аварийный телепорт выключен по умолчанию (SnapInMoveTo = false), чтобы движение было 100% живым
        if cfg.SnapInMoveTo and fullDist >= snapThresh then
            cHrp.CFrame = CFrame.new(targetPos) * CFrame.Angles(0, targetSample.yw or 0, 0)
            state.lastMoveTarget = nil
        elseif horizDist > (cfg.MoveToStopDist or 0.15) then
            -- Обновляем MoveTo при сдвиге цели или раз в 0.5с (чтобы не сработал таймаут Roblox)
            local nowMove = os.clock()
            if (not state.lastMoveTarget) or ((targetPos - state.lastMoveTarget).Magnitude > 0.05) or (nowMove - state.lastMoveAt > 0.5) then
                cHum:MoveTo(targetPos)
                state.lastMoveTarget = targetPos
                state.lastMoveAt = nowMove
            end
        elseif state.lastMoveTarget ~= nil then
            -- Мягкая остановка на точке, без тряски персонажа
            cHum:MoveTo(cHrp.Position)
            state.lastMoveTarget = nil
        end
    end)

    setStatus("Воспроизведение запущено", false)
    updateButtons()
end

-- =========================================================
-- 7. КОМПАКТНЫЙ ТЁМНЫЙ МОБИЛЬНЫЙ ИНТЕРФЕЙС + QUICK-HIDE
-- =========================================================
local function addCorner(inst, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 8)
    c.Parent = inst
    return c
end

local function addStroke(inst, color, thickness)
    local st = Instance.new("UIStroke")
    st.Color = color or Color3.fromRGB(58, 66, 84)
    st.Thickness = thickness or 1
    st.Parent = inst
    return st
end

local function makeButton(parent, text, size, pos, bgColor)
    local b = Instance.new("TextButton")
    b.Size = size
    b.Position = pos or UDim2.new(0, 0, 0, 0)
    b.BackgroundColor3 = bgColor or Color3.fromRGB(46, 52, 66)
    b.BorderSizePixel = 0
    b.Text = text
    b.TextColor3 = Color3.fromRGB(238, 242, 248)
    b.TextSize = 12
    b.Font = Enum.Font.GothamSemibold
    b.AutoButtonColor = true
    b.Parent = parent
    addCorner(b, 7)
    return b
end

local function makeDraggable(dragHandle, targetFrame)
    local dragging = false
    local dragInput = nil
    local dragStart = nil
    local startPos = nil

    dragHandle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = targetFrame.Position
            local endConn
            endConn = input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then
                    dragging = false
                    if endConn then
                        endConn:Disconnect()
                        endConn = nil
                    end
                end
            end)
        end
    end)

    dragHandle.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end)

    local moveConn = UserInputService.InputChanged:Connect(function(input)
        if input == dragInput and dragging and dragStart and startPos then
            local delta = input.Position - dragStart
            targetFrame.Position = UDim2.new(
                startPos.X.Scale,
                startPos.X.Offset + delta.X,
                startPos.Y.Scale,
                startPos.Y.Offset + delta.Y
            )
        end
    end)
    ui.dragConns[#ui.dragConns + 1] = moveConn
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = UI_NAME
screenGui.ResetOnSpawn = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = guiParent

-- Плавающая кнопка быстрого скрытия / показа (AR)
local togglePill = Instance.new("TextButton")
togglePill.Name = "TogglePill"
togglePill.Size = UDim2.new(0, 44, 0, 44)
togglePill.Position = UDim2.new(0, 14, 0.45, 0)
togglePill.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
togglePill.BorderSizePixel = 0
togglePill.Text = "AR"
togglePill.TextColor3 = Color3.fromRGB(116, 214, 152)
togglePill.TextSize = 13
togglePill.Font = Enum.Font.GothamBold
togglePill.Parent = screenGui
addCorner(togglePill, 22)
addStroke(togglePill, Color3.fromRGB(64, 118, 92), 1.5)
makeDraggable(togglePill, togglePill)

-- Основное окно (компактное под телефон)
local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.new(0, 310, 0, 326)
mainFrame.Position = UDim2.new(0.5, -155, 0.5, -163)
mainFrame.BackgroundColor3 = Color3.fromRGB(18, 21, 29)
mainFrame.BorderSizePixel = 0
mainFrame.Parent = screenGui
addCorner(mainFrame, 12)
addStroke(mainFrame, Color3.fromRGB(52, 60, 78), 1.2)

-- Заголовок (drag handle)
local header = Instance.new("Frame")
header.Size = UDim2.new(1, 0, 0, 36)
header.BackgroundColor3 = Color3.fromRGB(24, 28, 39)
header.BorderSizePixel = 0
header.Parent = mainFrame
addCorner(header, 12)
makeDraggable(header, mainFrame)

local headerFix = Instance.new("Frame")
headerFix.Size = UDim2.new(1, 0, 0, 12)
headerFix.Position = UDim2.new(0, 0, 1, -12)
headerFix.BackgroundColor3 = Color3.fromRGB(24, 28, 39)
headerFix.BorderSizePixel = 0
headerFix.Parent = header

local titleLbl = Instance.new("TextLabel")
titleLbl.Size = UDim2.new(1, -78, 1, 0)
titleLbl.Position = UDim2.new(0, 12, 0, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "Aero Route v6 • " .. DEFAULT_NAME
titleLbl.TextColor3 = Color3.fromRGB(238, 242, 248)
titleLbl.TextSize = 13
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = header

local hideBtn = makeButton(header, "—", UDim2.new(0, 28, 0, 24), UDim2.new(1, -64, 0, 6), Color3.fromRGB(40, 46, 60))
local closeBtn = makeButton(header, "×", UDim2.new(0, 28, 0, 24), UDim2.new(1, -32, 0, 6), Color3.fromRGB(130, 48, 52))

-- Статус-бар
local statusLbl = Instance.new("TextLabel")
statusLbl.Size = UDim2.new(1, -20, 0, 22)
statusLbl.Position = UDim2.new(0, 10, 0, 40)
statusLbl.BackgroundColor3 = Color3.fromRGB(26, 30, 42)
statusLbl.BorderSizePixel = 0
statusLbl.Text = state.statusText
statusLbl.TextColor3 = state.statusColor
statusLbl.TextSize = 11
statusLbl.Font = Enum.Font.GothamMedium
statusLbl.TextTruncate = Enum.TextTruncate.AtEnd
statusLbl.Parent = mainFrame
addCorner(statusLbl, 6)
ui.statusLabel = statusLbl

-- 2 вкладки: Управление | Конфиг
local tabBar = Instance.new("Frame")
tabBar.Size = UDim2.new(1, -20, 0, 28)
tabBar.Position = UDim2.new(0, 10, 0, 67)
tabBar.BackgroundTransparency = 1
tabBar.Parent = mainFrame

local tabMainBtn = makeButton(tabBar, "Управление", UDim2.new(0.5, -3, 1, 0), UDim2.new(0, 0, 0, 0), Color3.fromRGB(54, 96, 138))
local tabCfgBtn = makeButton(tabBar, "Конфиг (21)", UDim2.new(0.5, -3, 1, 0), UDim2.new(0.5, 3, 0, 0), Color3.fromRGB(34, 39, 52))

-- Контейнеры вкладок
local mainPage = Instance.new("Frame")
mainPage.Size = UDim2.new(1, -20, 1, -106)
mainPage.Position = UDim2.new(0, 10, 0, 100)
mainPage.BackgroundTransparency = 1
mainPage.Parent = mainFrame

local cfgPage = Instance.new("Frame")
cfgPage.Size = UDim2.new(1, -20, 1, -106)
cfgPage.Position = UDim2.new(0, 10, 0, 100)
cfgPage.BackgroundTransparency = 1
cfgPage.Visible = false
cfgPage.Parent = mainFrame

-- === Вкладка 1: Управление (без выбора режима движения) ===
local routeInfoLbl = Instance.new("TextLabel")
routeInfoLbl.Size = UDim2.new(1, 0, 0, 20)
routeInfoLbl.BackgroundTransparency = 1
routeInfoLbl.Text = string.format("Slot1: %d точек | Конфиг: %s", #state.samples, state.name)
routeInfoLbl.TextColor3 = Color3.fromRGB(168, 178, 198)
routeInfoLbl.TextSize = 11
routeInfoLbl.Font = Enum.Font.Gotham
routeInfoLbl.TextXAlignment = Enum.TextXAlignment.Left
routeInfoLbl.Parent = mainPage
ui.routeInfoLabel = routeInfoLbl

local recordBtn = makeButton(mainPage, "● Запись", UDim2.new(0.5, -4, 0, 38), UDim2.new(0, 0, 0, 24), Color3.fromRGB(48, 54, 68))
local playBtn = makeButton(mainPage, "▶ Старт", UDim2.new(0.5, -4, 0, 38), UDim2.new(0.5, 4, 0, 24), Color3.fromRGB(44, 138, 92))
ui.recordBtn = recordBtn
ui.playBtn = playBtn

local loopBtn = makeButton(mainPage, "Цикл: ON", UDim2.new(0.5, -4, 0, 30), UDim2.new(0, 0, 0, 68), Color3.fromRGB(46, 108, 156))
local autoSaveBtn = makeButton(mainPage, "Автосохр.: ON", UDim2.new(0.5, -4, 0, 30), UDim2.new(0.5, 4, 0, 68), Color3.fromRGB(46, 108, 156))
ui.loopBtn = loopBtn
ui.autoSaveBtn = autoSaveBtn

-- Быстрый импорт/экспорт маршрута Slot1
local routeBox = Instance.new("TextBox")
routeBox.Size = UDim2.new(1, 0, 0, 64)
routeBox.Position = UDim2.new(0, 0, 0, 106)
routeBox.BackgroundColor3 = Color3.fromRGB(26, 30, 42)
routeBox.BorderSizePixel = 0
routeBox.Text = ""
routeBox.PlaceholderText = "Вставь JSON маршрута Slot1 (для переноса между телефонами)..."
routeBox.PlaceholderColor3 = Color3.fromRGB(110, 120, 140)
routeBox.TextColor3 = Color3.fromRGB(232, 236, 244)
routeBox.TextSize = 11
routeBox.Font = Enum.Font.Code
routeBox.ClearTextOnFocus = false
routeBox.TextWrapped = true
routeBox.MultiLine = true
routeBox.TextXAlignment = Enum.TextXAlignment.Left
routeBox.TextYAlignment = Enum.TextYAlignment.Top
routeBox.Parent = mainPage
addCorner(routeBox, 7)
addStroke(routeBox, Color3.fromRGB(48, 56, 72), 1)

local expRouteBtn = makeButton(mainPage, "Экспорт маршрута", UDim2.new(0.5, -4, 0, 32), UDim2.new(0, 0, 0, 178), Color3.fromRGB(46, 52, 66))
local impRouteBtn = makeButton(mainPage, "Импорт маршрута", UDim2.new(0.5, -4, 0, 32), UDim2.new(0.5, 4, 0, 178), Color3.fromRGB(46, 52, 66))

-- === Вкладка 2: Единый конфиг ===
local cfgBox = Instance.new("TextBox")
cfgBox.Size = UDim2.new(1, 0, 0, 46)
cfgBox.Position = UDim2.new(0, 0, 0, 0)
cfgBox.BackgroundColor3 = Color3.fromRGB(26, 30, 42)
cfgBox.BorderSizePixel = 0
cfgBox.Text = ""
cfgBox.PlaceholderText = "Вставь AERO6C: (можно без ==) или JSON (пустое name ок)..."
cfgBox.PlaceholderColor3 = Color3.fromRGB(110, 120, 140)
cfgBox.TextColor3 = Color3.fromRGB(232, 236, 244)
cfgBox.TextSize = 10
cfgBox.Font = Enum.Font.Code
cfgBox.ClearTextOnFocus = false
cfgBox.TextWrapped = true
cfgBox.MultiLine = true
cfgBox.TextXAlignment = Enum.TextXAlignment.Left
cfgBox.TextYAlignment = Enum.TextYAlignment.Top
cfgBox.Parent = cfgPage
addCorner(cfgBox, 7)
addStroke(cfgBox, Color3.fromRGB(48, 56, 72), 1)

local importCfgBtn = makeButton(cfgPage, "Импорт", UDim2.new(0.34, -3, 0, 26), UDim2.new(0, 0, 0, 52), Color3.fromRGB(44, 138, 92))
local copyAeroBtn = makeButton(cfgPage, "AERO6C", UDim2.new(0.33, -3, 0, 26), UDim2.new(0.34, 2, 0, 52), Color3.fromRGB(46, 52, 66))
local copyJsonBtn = makeButton(cfgPage, "JSON", UDim2.new(0.33, -2, 0, 26), UDim2.new(0.67, 4, 0, 52), Color3.fromRGB(46, 52, 66))

local scroll = Instance.new("ScrollingFrame")
scroll.Size = UDim2.new(1, 0, 1, -116)
scroll.Position = UDim2.new(0, 0, 0, 84)
scroll.BackgroundColor3 = Color3.fromRGB(23, 27, 37)
scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 4
scroll.CanvasSize = UDim2.new(0, 0, 0, #FIELD_META * 30 + 8)
scroll.Parent = cfgPage
addCorner(scroll, 7)

local listLayout = Instance.new("UIListLayout")
listLayout.Padding = UDim.new(0, 4)
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Parent = scroll

local listPad = Instance.new("UIPadding")
listPad.PaddingTop = UDim.new(0, 4)
listPad.PaddingLeft = UDim.new(0, 6)
listPad.PaddingRight = UDim.new(0, 6)
listPad.Parent = scroll

local function refreshConfigControls()
    state.config.MoveMode = LOCKED_MOVE_MODE
    for _, meta in ipairs(FIELD_META) do
        local ctrl = ui.controls[meta.key]
        local val = state.config[meta.key]
        if ctrl then
            if meta.kind == "bool" then
                ctrl.Text = val and "ON" or "OFF"
                ctrl.BackgroundColor3 = val and Color3.fromRGB(44, 138, 92) or Color3.fromRGB(72, 50, 56)
            else
                ctrl.Text = tostring(val)
            end
        end
    end
    titleLbl.Text = "Aero Route v6 • " .. state.name
    updateButtons()
end

for idx, meta in ipairs(FIELD_META) do
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, 0, 0, 26)
    row.BackgroundTransparency = 1
    row.LayoutOrder = idx
    row.Parent = scroll

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -86, 1, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = meta.label
    lbl.TextColor3 = Color3.fromRGB(205, 212, 226)
    lbl.TextSize = 11
    lbl.Font = Enum.Font.Gotham
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.TextTruncate = Enum.TextTruncate.AtEnd
    lbl.Parent = row

    if meta.kind == "bool" then
        local b = makeButton(row, "", UDim2.new(0, 78, 0, 22), UDim2.new(1, -78, 0, 2))
        b.MouseButton1Click:Connect(function()
            state.config[meta.key] = not state.config[meta.key]
            refreshConfigControls()
        end)
        ui.controls[meta.key] = b
    else
        local tb = Instance.new("TextBox")
        tb.Size = UDim2.new(0, 78, 0, 22)
        tb.Position = UDim2.new(1, -78, 0, 2)
        tb.BackgroundColor3 = Color3.fromRGB(36, 42, 56)
        tb.BorderSizePixel = 0
        tb.Text = tostring(state.config[meta.key])
        tb.TextColor3 = Color3.fromRGB(238, 242, 248)
        tb.TextSize = 11
        tb.Font = Enum.Font.Code
        tb.ClearTextOnFocus = false
        tb.Parent = row
        addCorner(tb, 6)
        tb.FocusLost:Connect(function()
            if meta.kind == "number" then
                local num = tonumber((string.gsub(tb.Text, ",", ".")))
                if num then
                    state.config[meta.key] = clamp(num, meta.min, meta.max)
                end
            else
                local clean = sanitizeInput(tb.Text)
                if #clean > 0 then
                    state.config[meta.key] = string.upper(string.sub(clean, 1, 16))
                end
            end
            refreshConfigControls()
        end)
        ui.controls[meta.key] = tb
    end
end

local saveCfgBtn = makeButton(cfgPage, "Сохранить", UDim2.new(0.5, -4, 0, 26), UDim2.new(0, 0, 1, -26), Color3.fromRGB(46, 108, 156))
local resetCfgBtn = makeButton(cfgPage, "Сброс (aalloo_54)", UDim2.new(0.5, -4, 0, 26), UDim2.new(0.5, 4, 1, -26), Color3.fromRGB(78, 56, 62))

-- =========================================================
-- 8. ОБРАБОТЧИКИ КНОПОК
-- =========================================================
local function setTab(tab)
    state.activeTab = tab
    mainPage.Visible = (tab == "main")
    cfgPage.Visible = (tab == "cfg")
    tabMainBtn.BackgroundColor3 = (tab == "main") and Color3.fromRGB(54, 96, 138) or Color3.fromRGB(34, 39, 52)
    tabCfgBtn.BackgroundColor3 = (tab == "cfg") and Color3.fromRGB(54, 96, 138) or Color3.fromRGB(34, 39, 52)
end

tabMainBtn.MouseButton1Click:Connect(function() setTab("main") end)
tabCfgBtn.MouseButton1Click:Connect(function() setTab("cfg") end)

local function togglePanel()
    state.panelVisible = not state.panelVisible
    mainFrame.Visible = state.panelVisible
end

togglePill.MouseButton1Click:Connect(togglePanel)
hideBtn.MouseButton1Click:Connect(togglePanel)

local function cleanupAll()
    stopRecording()
    stopPlayback()
    for i = #ui.dragConns, 1, -1 do
        local conn = ui.dragConns[i]
        ui.dragConns[i] = nil
        if conn then
            pcall(function() conn:Disconnect() end)
        end
    end
    pcall(function() screenGui:Destroy() end)
end

if type(getgenv) == "function" then
    local env = getgenv()
    if env then
        env._AeroRouteV6Cleanup = cleanupAll
    end
end

closeBtn.MouseButton1Click:Connect(cleanupAll)

recordBtn.MouseButton1Click:Connect(function()
    if state.recording then
        stopRecording()
    else
        startRecording()
    end
end)

playBtn.MouseButton1Click:Connect(function()
    if state.playing then
        stopPlayback()
        setStatus("Воспроизведение остановлено", false)
    else
        startPlayback()
    end
end)

loopBtn.MouseButton1Click:Connect(function()
    state.config.LoopPlayback = not state.config.LoopPlayback
    saveConfigToDisk()
    refreshConfigControls()
end)

autoSaveBtn.MouseButton1Click:Connect(function()
    state.config.AutoSaveOnStop = not state.config.AutoSaveOnStop
    saveConfigToDisk()
    refreshConfigControls()
end)

importCfgBtn.MouseButton1Click:Connect(function()
    local ok, msg = importConfigText(cfgBox.Text)
    refreshConfigControls()
    setStatus(msg, not ok)
end)

copyAeroBtn.MouseButton1Click:Connect(function()
    local code = exportAero6C()
    cfgBox.Text = code
    if safeCopyClipboard(code) then
        setStatus("AERO6C (с ==) скопирован", false)
    else
        setStatus("AERO6C готов в поле сверху", false)
    end
end)

copyJsonBtn.MouseButton1Click:Connect(function()
    local code = exportConfigJSON()
    if code then
        cfgBox.Text = code
        if safeCopyClipboard(code) then
            setStatus("JSON скопирован", false)
        else
            setStatus("JSON готов в поле сверху", false)
        end
    else
        setStatus("Ошибка кодирования JSON", true)
    end
end)

saveCfgBtn.MouseButton1Click:Connect(function()
    if saveConfigToDisk() then
        setStatus("Сохранено: " .. CONFIG_FILE, false)
    else
        setStatus("Применено в памяти (без записи файла)", false)
    end
end)

resetCfgBtn.MouseButton1Click:Connect(function()
    state.config = cloneTable(DEFAULT_CONFIG)
    state.name = DEFAULT_NAME
    state.author = ""
    saveConfigToDisk()
    refreshConfigControls()
    setStatus("Сброшено к aalloo_54", false)
end)

expRouteBtn.MouseButton1Click:Connect(function()
    if #state.samples == 0 then
        setStatus("Маршрут Slot1 пуст", true)
        return
    end
    local encoded = exportRouteJSON()
    if encoded then
        routeBox.Text = encoded
        if safeCopyClipboard(encoded) then
            setStatus(string.format("Маршрут скопирован (%d т.)", #state.samples), false)
        else
            setStatus("Маршрут выведен в поле сверху", false)
        end
    end
end)

impRouteBtn.MouseButton1Click:Connect(function()
    local ok, msg = loadRouteFromText(routeBox.Text)
    updateButtons()
    setStatus(msg, not ok)
end)

-- =========================================================
-- 9. ИНИЦИАЛИЗАЦИЯ (ОДИН КОНФИГ И ОДИН МАРШРУТ)
-- =========================================================
local loadedCfg = loadConfigFromDisk()
local loadedRoute = loadRouteFromDisk()
refreshConfigControls()

if loadedCfg and loadedRoute then
    setStatus(string.format("Загружены конфиг %s и Slot1 (%d т.)", state.name, #state.samples), false)
elseif loadedCfg then
    setStatus("Загружен конфиг: " .. state.name, false)
elseif loadedRoute then
    setStatus(string.format("Конфиг %s | Slot1: %d т.", state.name, #state.samples), false)
else
    if getFileAPI() then
        saveConfigToDisk()
    end
    setStatus("Вшитый конфиг готов: " .. state.name, false)
end
