-- While a list or the settings menu is open, the finder ignores its keys.
local S = {}

function S.finder_keys_check_the_open_list(t)
    local f = io.open("src/lua/re4access/orientation.lua", "r")
    local src = f:read("*a")
    f:close()
    local n = select(2, src:gsub("return edge and not RE4ACCESS_LIST_OPEN", ""))
    t.eq(n, 2, "both key readers")
end

return S
