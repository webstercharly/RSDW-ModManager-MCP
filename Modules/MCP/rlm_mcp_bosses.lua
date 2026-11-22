-- Request-driven inspection of loaded, catalogued bosses. No combat actions.
local engine = require("rlm_engine")
local catalog = require("rlm_mcp_boss_catalog")
local log = require("rlm_log")

local M = { VERSION = "1.0.0" }
local groups = {
    bosses = { ["Bosses"] = true },
    dragons = { ["Dragons"] = true },
    mini_bosses = { ["Mini Bosses"] = true },
    all = { ["Bosses"] = true, ["Dragons"] = true, ["Mini Bosses"] = true },
}

local function location(actor)
    local value = engine.call(actor, "K2_GetActorLocation") or engine.call(actor, "GetActorLocation")
    if not value then return nil end
    local ok, x, y, z = pcall(function()
        return tonumber(value.X), tonumber(value.Y), tonumber(value.Z)
    end)
    if ok and x and y and z then return { X = x, Y = y, Z = z } end
end

local function distance(a, b)
    local dx, dy, dz = a.X - b.X, a.Y - b.Y, a.Z - b.Z
    return math.sqrt(dx * dx + dy * dy + dz * dz) / 100
end

local function list_count(list)
    local count = 0
    pcall(function() count = #list end)
    if count == 0 then pcall(function() count = list:Num() end) end
    return math.max(0, math.min(tonumber(count) or 0, 2048))
end

local function power_level(actor)
    if not engine.is_valid(actor) then return nil end
    local ok, value = pcall(function() return actor.PowerLevel end)
    return ok and tonumber(value) or nil
end

function M.scan(scope, range_m)
    local allowed = groups[scope]
    local origin = location(engine.local_pawn())
    if not allowed or not origin then return { error = "The local player position is unavailable." } end
    local started = os.clock()
    local ok, actors = pcall(FindAllOf, "BP_DominionAICharacter_C")
    if not ok then return { error = "The loaded-creature scan is unavailable." } end

    local rows, seen, matched = {}, {}, 0
    local scanned = list_count(actors)
    for index = 1, scanned do
        local actor
        pcall(function() actor = actors[index] end)
        local full_name = engine.full_name(actor)
        local class = full_name:match("^(%S+)")
        local entry = class and catalog[class]
        if entry and allowed[entry[2]] and not seen[full_name]
            and engine.call(actor, "IsHidden") ~= true then
            seen[full_name], matched = true, matched + 1
            local point = location(actor)
            local meters = point and distance(point, origin)
            if meters and meters <= range_m then
                rows[#rows + 1] = {
                    name = entry[1], group = entry[2], class = class,
                    state = "loaded", distance_m = meters,
                    power_level = power_level(actor),
                    weakness = entry[3], resistance = entry[4], immunity = entry[5],
                }
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.distance_m == b.distance_m then return a.name < b.name end
        return a.distance_m < b.distance_m
    end)
    for index = #rows, 25, -1 do rows[index] = nil end
    local elapsed = (os.clock() - started) * 1000
    log.info(("MCP read-only boss states %s: %d loaded, %d returned, %.0f ms")
        :format(scope, matched, #rows, elapsed))
    return {
        scope = scope, range_m = range_m, scanned_actors = scanned,
        matched_loaded = matched, returned = #rows, elapsed_ms = elapsed,
        bosses = rows, health = "not_reported_until_a_live-safe_read_route_is_verified",
    }
end

return M
