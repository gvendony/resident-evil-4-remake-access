-- RE4 Access load probe. Writes to reframework/data/re4access_probe.txt.
local lines = {}
local function log(s)
    lines[#lines + 1] = os.date("%H:%M:%S") .. " " .. s
    fs.write("re4access_probe.txt", table.concat(lines, "\n") .. "\n")
end

log("probe loaded, " .. tostring(_VERSION))
local ok, name = pcall(function() return reframework:get_game_name() end)
log("game: " .. tostring(ok and name or "unknown"))

local frames = 0
local reported = false
re.on_frame(function()
    frames = frames + 1
    if not reported and frames >= 600 then
        reported = true
        log("600 frames reached")
    end
end)
