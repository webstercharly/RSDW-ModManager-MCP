-- Request-driven, read-only player vitals. No private cheat settings are read.
local engine = require("rlm_engine")

local M = { VERSION = "1.0.0" }

local function finite(value)
    value = tonumber(value)
    return value and value == value and math.abs(value) < math.huge and value or nil
end

local function number_call(object, method)
    return finite(engine.call(object, method))
end

local function number_field(object, name)
    if not engine.is_valid(object) then return nil end
    local ok, value = pcall(function() return object[name] end)
    return ok and finite(value) or nil
end

local function meter(object, current_method, current_field, maximum_method)
    if not engine.is_valid(object) then return { available = false } end
    local current = number_call(object, current_method) or number_field(object, current_field)
    local maximum = number_call(object, maximum_method)
    return {
        available = current ~= nil and maximum ~= nil and maximum > 0,
        current = current,
        maximum = maximum,
        percent = current and maximum and maximum > 0
            and math.max(0, math.min(100, current / maximum * 100)) or nil,
        source = current ~= nil and "component" or nil,
    }
end

local function list_count(list, cap)
    if not list then return 0 end
    local count = 0
    pcall(function() count = #list end)
    if count == 0 then pcall(function() count = list:Num() end) end
    return math.max(0, math.min(tonumber(count) or 0, cap or 64))
end

local function hud_health_fraction()
    if type(FindAllOf) ~= "function" then return nil end
    local ok, widgets = pcall(FindAllOf, "PlayerVitalsWidget")
    if not ok then return nil end
    local fallback
    for index = list_count(widgets, 64), 1, -1 do
        local widget
        pcall(function() widget = widgets[index] end)
        local name = engine.full_name(widget)
        if name ~= "" and not name:find("Default__", 1, true) then
            local health_bar = engine.field_object(widget, { "HealthBar" })
            local fraction = number_field(health_bar, "VitalFillValue")
            if fraction and fraction >= 0 and fraction <= 1 then
                if name:find("/Engine/Transient", 1, true) then return fraction end
                fallback = fallback or fraction
            end
        end
    end
    return fallback
end

local function health_meter(component)
    local result = meter(component, "GetHealth", "CurrentHealth", "GetMaxHealth")
    if result.available then return result end
    local fraction = hud_health_fraction()
    if fraction == nil then return result end
    result.available, result.fraction = true, fraction
    result.percent, result.source = fraction * 100, "hud_vital_fill"
    if result.maximum and result.maximum > 0 then result.current = result.maximum * fraction end
    return result
end

function M.read()
    local pawn = engine.local_pawn()
    if not engine.is_valid(pawn) then return { error = "The local player is unavailable." } end
    local allowed, role = engine.local_generation_allowed()
    return {
        reader_version = M.VERSION,
        world_ready = true,
        network_mode = engine.net_mode(),
        host_or_solo = allowed == true,
        authority_role = role,
        health = health_meter(engine.field_object(pawn, { "HealthComponent", "BP_Components_Health" })),
        hydration = meter(engine.field_object(pawn, { "BP_HydrationComponent", "HydrationComponent" }),
            "GetHydration", "CurrentHydration", "GetMaxHydration"),
        hunger = meter(engine.field_object(pawn, { "BP_SustenanceComponent", "SustenanceComponent" }),
            "GetSustenance", "CurrentSustenance", "GetMaxSustenance"),
        fatigue = meter(engine.field_object(pawn, { "BP_EnduranceComponent", "EnduranceComponent" }),
            "GetEndurance", "CurrentEndurance", "GetMaxEndurance"),
    }
end

return M
