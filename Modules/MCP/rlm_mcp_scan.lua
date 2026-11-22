-- Read-only loaded-actor scans with a short per-request actor-list cache.
local engine = require("rlm_engine")

local M = { VERSION = "1.0.0" }
local REUSE_SECONDS = 5
local MAX_ACTORS_PER_CLASS = 4096
local MAX_RESULTS = 12
local caches = {}
local pawn_key

local definitions = {
    chests = { classes = { "WorldChest", "DungeonChest", "BP_WorldChest_C" }, kind = "chest" },
    buried_chests = { classes = { "DiggableChest", "MultiTypeDiggableChest", "SpectralChest" }, kind = "chest" },
    mining = { classes = { "OreNode", "DestructibleMiningRock" }, kind = "ore" },
    trees = { classes = { "FellableTree" }, kind = "tree" },
    anima = { classes = { "AnimaVent", "BP_AnimaVent_C" }, kind = "anima" },
}

local function finite(value)
    value = tonumber(value)
    return value and value == value and math.abs(value) < math.huge and value or nil
end

local function location(actor)
    local vector = engine.call(actor, "K2_GetActorLocation") or engine.call(actor, "GetActorLocation")
    if not vector then return nil end
    local ok, x, y, z = pcall(function()
        return finite(vector.X), finite(vector.Y), finite(vector.Z)
    end)
    if ok and x and y and z then return { X = x, Y = y, Z = z } end
end

local function distance_meters(left, right)
    local dx, dy, dz = left.X - right.X, left.Y - right.Y, left.Z - right.Z
    return math.sqrt(dx * dx + dy * dy + dz * dz) / 100
end

local function list_count(list)
    if not list then return 0 end
    local count = 0
    pcall(function() count = #list end)
    if count == 0 then pcall(function() count = list:Num() end) end
    return math.max(0, math.min(tonumber(count) or 0, MAX_ACTORS_PER_CLASS))
end

local function enumerate(classes)
    local actors, seen = {}, {}
    for _, class in ipairs(classes) do
        local ok, list = pcall(FindAllOf, class)
        if ok then
            for index = 1, list_count(list) do
                local actor
                pcall(function() actor = list[index] end)
                local key = engine.full_name(actor)
                if key ~= "" and not key:find("Default__", 1, true) and not seen[key] then
                    seen[key] = true
                    actors[#actors + 1] = actor
                end
            end
        end
    end
    return actors
end

local function enum_number(value)
    if finite(value) then return math.floor(finite(value)) end
    if type(value) == "userdata" then
        local ok, inner = pcall(function() return value:get() end)
        if ok and inner ~= value then return enum_number(inner) end
    end
    local text = tostring(value or ""):lower()
    if text:find("unopened", 1, true) then return 0 end
    if text:find("emptied", 1, true) or text:find("empty", 1, true) then return 2 end
    if text:find("opened", 1, true) or text:find("open", 1, true) then return 1 end
end

local function chest_state(actor)
    local state = enum_number(engine.call(actor, "GetChestState"))
    if state == nil and engine.is_valid(actor) then
        local ok, value = pcall(function() return actor.ChestState end)
        if ok then state = enum_number(value) end
    end
    return state ~= nil and math.max(0, math.min(2, state)) or nil
end

local function is_buried_chest(actor)
    local name = engine.full_name(actor):lower()
    if name:find("buried", 1, true) or name:find("diggable", 1, true)
        or name:find("spectralchest", 1, true) then return true end
    local ok, method = pcall(function() return actor.GetDiggingProgress end)
    return ok and method ~= nil
end

local function available(actor, kind)
    if engine.call(actor, "IsHidden") == true then return false end
    if kind == "ore" then
        local value = engine.call(actor, "HasAvailableResources")
        if type(value) == "boolean" then return value end
        local respawn = engine.field_object(actor, { "RespawnComponent" })
        local quantity = respawn and finite(engine.call(respawn, "GetQuantityAvailable"))
        if quantity ~= nil then return quantity > 0 end
    elseif kind == "tree" then
        local stump = engine.call(actor, "IsStump")
        if type(stump) == "boolean" then return not stump end
        local ok, value = pcall(function() return actor.bIsStump end)
        if ok and type(value) == "boolean" then return not value end
    elseif kind == "anima" then
        local charged = engine.call(actor, "IsCharged")
        if type(charged) == "boolean" then return charged end
    end
    return true
end

local function readable_leaf(actor)
    local name = engine.full_name(actor):match("[.:]([^.:]+)$") or "Loaded Actor"
    return name:gsub("^BP_", ""):gsub("_C$", ""):gsub("_", " ")
end

local function label(actor, category, state)
    if category == "chests" then
        return ({ [0] = "Unopened Chest", [1] = "Opened Chest", [2] = "Emptied Chest" })[state]
            or "Chest (State Unknown)"
    end
    if category == "buried_chests" then
        return state == 0 and "Buried Chest (Unopened)"
            or state == 1 and "Buried Chest (Opened)"
            or state == 2 and "Buried Chest (Emptied)" or "Buried Chest (State Unknown)"
    end
    return readable_leaf(actor)
end

local function current_pawn_key(pawn)
    return engine.call(pawn, "GetAddress") or engine.full_name(pawn)
end

function M.sample(category, range_m, include_emptied)
    local definition = definitions[category]
    local pawn = engine.local_pawn()
    local origin = location(pawn)
    if not definition or not origin then return { error = "The local player position is unavailable." } end

    local key = current_pawn_key(pawn)
    if key ~= pawn_key then caches, pawn_key = {}, key end
    local now = engine.real_time_seconds()
    local cache = caches[category]
    local reused = cache ~= nil and now - cache.at < REUSE_SECONDS
    local started = os.clock()
    if not reused then
        cache = { at = now, actors = enumerate(definition.classes) }
        caches[category] = cache
    end

    local rows = {}
    for _, actor in ipairs(cache.actors) do
        if engine.is_valid(actor) then
            local point = location(actor)
            local distance = point and distance_meters(point, origin)
            if distance and distance <= range_m then
                local buried = definition.kind == "chest" and is_buried_chest(actor)
                local category_matches = category == "buried_chests" and buried
                    or category == "chests" and not buried
                    or definition.kind ~= "chest"
                local state = definition.kind == "chest" and chest_state(actor)
                    or (available(actor, definition.kind) and 0 or 2)
                if category_matches and (include_emptied or state ~= 2) then
                    rows[#rows + 1] = {
                        label = label(actor, category, state),
                        distance_m = distance,
                        state = state,
                    }
                end
            end
        end
    end
    table.sort(rows, function(a, b) return a.distance_m < b.distance_m end)
    local returned = math.min(#rows, MAX_RESULTS)
    local nearest = {}
    for index = 1, returned do nearest[index] = rows[index] end
    return {
        cache_hit = reused,
        candidates = #cache.actors,
        elapsed_ms = (os.clock() - started) * 1000,
        returned = returned,
        nearest = nearest,
    }
end

return M
