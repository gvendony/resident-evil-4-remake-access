-- GitHub updater (config check_updates, default on; key config update_key,
-- default F11). Asked for 2026-12-01.
-- A while after the game starts, the latest release of the public repository
-- is read from the GitHub API. When it is newer than this version, the mod
-- says so once. The update key then downloads the release's checksums and
-- installer (through the plugin: update_fetch / update_poll), checks the
-- installer's SHA-256 against SHA256SUMS.txt, and hands it to update_launch:
-- the installer runs after the game has closed (Windows asks for permission
-- then). The key also checks again on demand.
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local clock = require("re4access.clock")
local M = {}

M.VERSION = require("re4access.version")
local REPO = "gvendony/resident-evil-4-remake-access"
local API = "https://api.github.com/repos/" .. REPO .. "/releases/latest"
local START_DELAY = 20     -- seconds after loading before the automatic check
local KEYS = { F11 = 0x7A, F12 = 0x7B, F10 = 0x79, F9 = 0x78 }

-- state: idle, checking, current (up to date), available, sums, downloading, ready, failed
local st = { state = "idle", auto_done = false, manual = false, loaded_at = nil }
local was_down = false

local function native()
    local n = re4access_speech
    if n and n.update_fetch and n.update_poll and n.update_launch then return n end
    return nil
end

-- true when version a is newer than version b ("0.1.10" > "0.1.9").
function M.newer(a, b)
    local pa, pb = {}, {}
    for d in tostring(a):gmatch("%d+") do pa[#pa + 1] = tonumber(d) end
    for d in tostring(b):gmatch("%d+") do pb[#pb + 1] = tonumber(d) end
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x ~= y then return x > y end
    end
    return false
end

-- The release fields the updater needs, from the GitHub API's JSON.
function M.parse_release(body)
    local tag = body:match('"tag_name"%s*:%s*"v?([%d%.]+)"')
    local setup, sums
    for url in body:gmatch('"browser_download_url"%s*:%s*"([^"]+)"') do
        if url:find("/RE4Access%-Setup%-[%d%.]+%.exe$") then setup = url end
        if url:find("/SHA256SUMS%.txt$") then sums = url end
    end
    return tag, setup, sums
end

-- The checksum of a file in SHA256SUMS.txt ("<hex>  <name>" lines).
function M.checksum_of(sums, name)
    for line in sums:gmatch("[^\r\n]+") do
        local h, n = line:match("^(%x+)%s+%*?(.-)%s*$")
        if h and n == name then return h:upper() end
    end
    return nil
end

local function fail(what)
    log.warn("updater: " .. what)
    st.state = "failed"
    if st.manual then speech.say("Update failed: " .. what, true) end
end

local function check(manual)
    local n = native()
    if not n then return end
    st.manual = manual
    if n.update_fetch(API) then
        st.state = "checking"
        if manual then speech.say("Checking for updates", true) end
    end
end

local function on_result(n, r)
    if st.state == "checking" then
        if not r.ok then return fail("check: " .. tostring(r.error)) end
        local tag, setup, sums = M.parse_release(r.body or "")
        if not tag then return fail("check: no version in the answer") end
        log.info("updater: latest " .. tag .. ", this " .. M.VERSION)
        if M.newer(tag, M.VERSION) and setup and sums then
            st.state, st.latest, st.setup_url, st.sums_url = "available", tag, setup, sums
            local key = config.get("update_key")
            local how = (key and key ~= "") and ("Press " .. key) or "Open the settings menu and choose Update now"
            speech.say(string.format("RE4 Access %s is available. %s to download it; it installs after you close the game", tag, how), st.manual)
        else
            st.state = "current"
            if st.manual then speech.say("RE4 Access " .. M.VERSION .. " is up to date", true) end
        end
    elseif st.state == "sums" then
        if not r.ok then return fail("checksums: " .. tostring(r.error)) end
        st.setup_name = st.setup_url:match("([^/]+)$")
        st.expected = M.checksum_of(r.body or "", st.setup_name)
        if not st.expected then return fail("no checksum for " .. st.setup_name) end
        if n.update_fetch(st.setup_url, st.setup_name) then st.state = "downloading" end
    elseif st.state == "downloading" then
        if not r.ok then return fail("download: " .. tostring(r.error)) end
        if tostring(r.sha256):upper() ~= st.expected then
            return fail("the downloaded installer does not match its checksum")
        end
        local launched, info = n.update_launch(r.path)
        if not launched then return fail("the installer could not be started (" .. tostring(info) .. ")") end
        st.state = "ready"
        log.info("updater: " .. st.setup_name .. " downloaded and verified, installs after the game closes (" .. tostring(info) .. ")")
        speech.say("Update downloaded. It installs when you close the game; Windows will ask for permission", true)
    end
end

local function on_key()
    local s = st.state
    if s == "available" then
        local n = native()
        st.manual = true
        if n and n.update_fetch(st.sums_url) then
            st.state = "sums"
            speech.say("Downloading RE4 Access " .. st.latest, true)
        end
    elseif s == "checking" or s == "sums" or s == "downloading" then
        speech.say("Please wait, the update is still downloading", true)
    elseif s == "ready" then
        speech.say("The update installs when you close the game", true)
    else
        check(true)
    end
end

M.on_key = on_key

function M.on_frame()
    local n = native()
    if not n then return end
    local t = clock.now()
    st.loaded_at = st.loaded_at or t
    local fg = re4access_speech.is_foreground and re4access_speech.is_foreground()
    local vk = KEYS[config.get("update_key") or "F11"]
    if vk then
        local down = reframework:is_key_down(vk)
        if down and not was_down and fg and not RE4ACCESS_LIST_OPEN then on_key() end
        was_down = down
    end
    if not st.auto_done and config.get("check_updates") ~= false and t - st.loaded_at >= START_DELAY then
        st.auto_done = true
        if st.state == "idle" then check(false) end
    end
    local r = n.update_poll()
    if r then
        local ok, err = pcall(on_result, n, r)
        if not ok then fail(tostring(err)) end
    end
end

M._state = st
return M
