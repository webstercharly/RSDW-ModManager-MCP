-- Public read-only MCP module. All module-owned services live beside this file.
local module_dir = assert(((debug.getinfo(1, "S").source or ""):gsub("^@", "")):match("^(.*)[/\\][^/\\]+$"),
    "could not locate the installed MCP module")
if not package.path:find(module_dir, 1, true) then
    package.path = module_dir .. "\\?.lua;" .. package.path
end

local log = require("rlm_log")
local paths = require("rlm_paths")

local function load_bridge()
    local expected = "1.0.0"
    local path = module_dir .. "\\rlm_mcp_bridge.lua"
    local file = assert(io.open(path, "rb"))
    local body = file:read("*a")
    file:close()
    local service = assert(load(body, "@" .. path, "t"))()
    assert(type(service) == "table" and service.VERSION == expected
        and type(service.claim) == "function", "installed MCP bridge version mismatch")
    service.source_path = path
    package.loaded.rlm_mcp_bridge_public = service
    return service
end

local bridge = load_bridge()
local lease
local last_message = "Read-only. No game actions, console execution or generic reflection are exposed."

local function locations(state)
    if type(state) == "table" and type(state.paths) == "table" then return state.paths end
    return paths.get()
end

local function ensure_started(state)
    if lease then return true end
    local value, reason = bridge.claim(locations(state))
    if not value then
        last_message = "Bridge stopped: " .. tostring(reason)
        return false, reason
    end
    lease = value
    last_message = "Read-only mailbox is active. Register Tools/dragonwilds_mcp.py in your MCP client."
    return true
end

local M = {}

function M.start(state)
    local ok, reason = ensure_started(state)
    if ok then log.info("MCP module 1.0.0 started in read-only mode") end
    return ok, reason
end

function M.activate(state)
    ensure_started(state)
    local status = bridge.status()
    return {
        status = "READ-ONLY MCP  •  " .. (status.active and "CONNECTED" or "STOPPED"),
        detail = last_message,
        rows = {
            { title = "MODE  •  OBSERVATION ONLY", value = "mode",
                detail = "The public server cannot change game state.", compact = true },
            { title = "BRIDGE  •  " .. bridge.VERSION, value = "bridge",
                detail = "Requests are validated, bounded and executed on the game thread.", compact = true },
            { title = "TOOLS  •  7 READ-ONLY", value = "tools",
                detail = "Capabilities, status, player, nearby scans, bosses, profiling and diagnostics.", compact = true },
            { title = "MAILBOX  •  " .. tostring(status.mailbox or "unavailable"), value = "mailbox",
                detail = "Local JSON request/reply files under the manager's update-safe logs folder.", compact = true },
        },
    }
end

function M.select_row() return true end

function M.stop()
    if lease then bridge.release(lease); lease = nil end
    return true
end

function M.shutdown()
    if lease then bridge.release(lease); lease = nil end
    return true
end

return M
