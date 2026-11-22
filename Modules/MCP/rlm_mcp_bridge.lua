-- Bounded local mailbox for the public observation-only MCP server.
local async = require("rlm_async")
local engine = require("rlm_engine")
local json = require("rlm_json")
local paths = require("rlm_paths")
local log = require("rlm_log")

local M = { VERSION = "1.0.0" }
local MAX_REQUEST_BYTES = 4096
local MAX_RESPONSE_BYTES = 65536
local driver = rawget(_G, "__RSDW_PUBLIC_MCP_DRIVER")
if type(driver) ~= "table" then
    driver = { owner = nil, generation = 0, mailbox = nil }
    rawset(_G, "__RSDW_PUBLIC_MCP_DRIVER", driver)
end

local allowed_actions = {
    status = true,
    player_status = true,
    scan = true,
    boss_states = true,
}
local categories = {
    chests = true, buried_chests = true, mining = true, trees = true, anima = true,
}
local boss_scopes = { bosses = true, dragons = true, mini_bosses = true, all = true }

local function fresh_service(file, method)
    local path = M.source_path and M.source_path:match("^(.*)[/\\][^/\\]+$")
    path = path and (path .. "\\" .. file) or nil
    local chunk, load_error = path and loadfile(path) or nil
    local ok, service = false, load_error or "module path is unavailable"
    if chunk then ok, service = pcall(chunk) end
    if ok and type(service) == "table" and type(service[method]) == "function" then return service end
    log.warn("MCP read-only service load failed: " .. tostring(service))
    return nil
end

local function dispatch(request)
    if request.action == "status" then
        return {
            connected = true,
            world_ready = engine.local_pawn() ~= nil,
            bridge = M.VERSION,
            module = "1.0.0",
            mode = "read_only",
            actions_enabled = false,
        }
    end
    if request.action == "player_status" then
        if not engine.local_pawn() then return { error = "Enter a playable world to read player status." } end
        local reader = fresh_service("rlm_mcp_player.lua", "read")
        return reader and reader.read() or { error = "Player-status reader is unavailable." }
    end
    if request.action == "boss_states" then
        if not boss_scopes[request.scope]
            or type(request.range_m) ~= "number" or request.range_m % 1 ~= 0
            or request.range_m < 100 or request.range_m > 5000 then
            return { error = "Invalid boss-state request." }
        end
        if not engine.local_pawn() then return { error = "Enter a playable world to inspect bosses." } end
        local reader = fresh_service("rlm_mcp_bosses.lua", "scan")
        return reader and reader.scan(request.scope, request.range_m)
            or { error = "Boss-state reader is unavailable." }
    end
    if request.action == "scan" then
        if not categories[request.category]
            or type(request.range_m) ~= "number" or request.range_m % 1 ~= 0
            or request.range_m < 100 or request.range_m > 1000
            or (request.samples ~= 1 and request.samples ~= 2)
            or type(request.include_emptied) ~= "boolean" then
            return { error = "Invalid nearby-scan request." }
        end
        if not engine.local_pawn() then return { error = "Enter a playable world to scan." } end
        local scanner = fresh_service("rlm_mcp_scan.lua", "sample")
        if not scanner then return { error = "Nearby scanner is unavailable." } end
        local samples = {}
        for index = 1, request.samples do
            samples[index] = scanner.sample(request.category, request.range_m, request.include_emptied)
            if samples[index].error then return samples[index] end
        end
        log.info(("MCP read-only nearby %s: %d sample(s)"):format(request.category, #samples))
        return { category = request.category, range_m = request.range_m, samples = samples }
    end
    return { error = "Unsupported read-only request." }
end

local function valid_request(request)
    return type(request) == "table"
        and type(request.id) == "string" and #request.id == 32
        and request.id:match("^[a-f0-9]+$") ~= nil
        and type(request.expires) == "number"
        and request.expires > os.time() and request.expires <= os.time() + 30
        and allowed_actions[request.action] == true
end

local function process(directory)
    local request_path = paths.join(directory, "dragonwilds-mcp-request.json")
    local claimed = request_path .. ".claimed"
    if not os.rename(request_path, claimed) then return end
    local file = io.open(claimed, "rb")
    local raw = file and file:read(MAX_REQUEST_BYTES + 1) or nil
    if file then file:close() end
    os.remove(claimed)
    if not raw or #raw > MAX_REQUEST_BYTES then return end

    local decoded, request = pcall(json.decode, raw)
    if not decoded or not valid_request(request) then return end
    local ran, result = pcall(dispatch, request)
    if not ran then
        log.warn("MCP read-only request failed: " .. tostring(result))
        result = { error = "The game diagnostic failed. Check UE4SS.log." }
    end
    if request.expires <= os.time() then return end
    local encoded_ok, encoded = pcall(json.encode, result)
    if not encoded_ok or type(encoded) ~= "string" then
        encoded = json.encode({ error = "The diagnostic response could not be encoded." })
    elseif #encoded > MAX_RESPONSE_BYTES then
        encoded = json.encode({ error = "Diagnostic response exceeded the size limit." })
    end
    local destination = paths.join(directory, "dragonwilds-mcp-response-" .. request.id .. ".json")
    local temporary = destination .. ".tmp"
    local output = io.open(temporary, "wb")
    if not output then return end
    local written, closed = output:write(encoded), output:close()
    if not written or not closed or not os.rename(temporary, destination) then os.remove(temporary) end
end

local function schedule(owner, generation)
    return async.after(0.5, function()
        if driver.owner ~= owner or driver.generation ~= generation then return end
        local ok, reason = pcall(process, driver.mailbox)
        if not ok then log.warn("MCP read-only mailbox failed: " .. tostring(reason)) end
        schedule(owner, generation)
    end)
end

function M.claim(locations)
    if type(locations) ~= "table" or type(locations.logs) ~= "string" then
        return nil, "manager log path is unavailable"
    end
    local owner = tostring({})
    driver.owner, driver.generation, driver.mailbox = owner, driver.generation + 1, locations.logs
    os.remove(paths.join(locations.logs, "dragonwilds-mcp-request.json.claimed"))
    local scheduled, reason = schedule(owner, driver.generation)
    if not scheduled then driver.owner = nil; return nil, reason end
    return owner
end

function M.release(owner)
    if driver.owner == owner then
        driver.owner, driver.generation = nil, driver.generation + 1
    end
    return true
end

function M.status()
    return { active = driver.owner ~= nil, mailbox = driver.mailbox, version = M.VERSION }
end

return M
