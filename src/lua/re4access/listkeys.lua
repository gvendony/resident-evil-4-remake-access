-- Keys for the mod's own lists (tracker X, target list Y).
-- 2026-12-20: the plugin no longer has a keyboard hook. Inside the game
-- process it never got a key while the game had focus, and with it loaded
-- NVDA's commands did not work in the game; so the keys are read by edge
-- detection and the game sees them too.
-- The plugin's keyboard hook (capture_keys / poll_keys) takes the keys from
-- the game and queues them. If the hook delivers nothing (observed
-- 2026-11-30: the item list opened but the arrows did nothing), the keys are
-- also read by edge detection (reframework:is_key_down); then the game sees
-- them too. A key swallowed by the hook is not seen by is_key_down, so a key
-- is never handled twice in practice; same-frame duplicates are dropped.
local log = require("re4access.log")
local M = {}

local active = nil        -- list of vk
local prev = {}

local function native()
    local n = re4access_speech
    if n and n.capture_keys and n.poll_keys then return n end
    return nil
end

local function info_text()
    local n = native()
    if n and n.capture_info then
        local i = n.capture_info()
        return string.format("hooked=%s error=%s events=%s swallowed=%s",
            tostring(i.hooked), tostring(i.error), tostring(i.events), tostring(i.swallowed))
    end
    return "no capture_info"
end

function M.start(keys, who)
    active = keys
    RE4ACCESS_LIST_OPEN = true   -- other modules leave these keys alone meanwhile
    prev = {}
    for _, vk in ipairs(keys) do prev[vk] = reframework:is_key_down(vk) end
    local n = native()
    if n then
        -- Drop presses queued before the list opened (2026-12-01: an arrow
        -- from earlier jumped the new list to its last entry at once).
        pcall(n.poll_keys)
        n.capture_keys(keys)
        pcall(n.poll_keys)
    end
    log.info((who or "list") .. ": keys start, " .. info_text())
end

function M.stop(who)
    if active == nil then return end
    active = nil
    RE4ACCESS_LIST_OPEN = nil
    local n = native()
    if n then n.capture_keys(nil) end
    log.info((who or "list") .. ": keys stop, " .. info_text())
end

-- Key-downs since the last call.
function M.poll()
    local out, seen = {}, {}
    local n = native()
    if n then
        for _, vk in ipairs(n.poll_keys()) do
            out[#out + 1] = vk
            seen[vk] = true
        end
    end
    if active then
        for _, vk in ipairs(active) do
            local down = reframework:is_key_down(vk)
            if down and not prev[vk] and not seen[vk] then out[#out + 1] = vk end
            prev[vk] = down
        end
    end
    return out
end

return M
