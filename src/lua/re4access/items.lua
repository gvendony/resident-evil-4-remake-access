-- Item names from item ids, through the game's own message table:
-- ItemManager.<ItemMessageManager>.getItemNameMsgId(id) -> Guid -> via.gui.message.get.
-- Observed 2026-11-29: 117600000 Gunpowder, 117606400 Resources (S).
local M = {}
local cache = {}

local get_msg = sdk.find_type_definition("via.gui.message"):get_method("get(System.Guid)")
local name_id = sdk.find_type_definition("chainsaw.ItemMessageManager"):get_method("getItemNameMsgId")

function M.name(id)
    if id == nil then return nil end
    if cache[id] ~= nil then return cache[id] or nil end
    local name = nil
    pcall(function()
        local im = sdk.get_managed_singleton("chainsaw.ItemManager")
        local imm = im:get_field("<ItemMessageManager>k__BackingField")
        local guid = name_id:call(imm, id)
        local s = get_msg:call(nil, guid)
        if s and s ~= "" then name = s end
    end)
    cache[id] = name or false
    return name
end

-- Documents (files) by DocID (LevelMapData.PointFile:get_DocID):
-- FileManager.getSingleFileData(id).<TitleGuid> -> message; IsOpenedFile(id)
-- is true once the player has it. Observed 2026-11-30 in the hunter's lodge:
-- DocIDs 35 and 38 (38 taken, found by examining the crucifix).
local doc_cache = {}

function M.document_title(doc_id)
    if doc_id == nil then return nil end
    if doc_cache[doc_id] ~= nil then return doc_cache[doc_id] or nil end
    local title = nil
    pcall(function()
        local fm = sdk.get_managed_singleton("chainsaw.FileManager")
        local data = fm:call("getSingleFileData", doc_id)
        local guid = data:get_field("<TitleGuid>k__BackingField")
        local s = get_msg:call(nil, guid)
        if s and s ~= "" then title = s end
    end)
    doc_cache[doc_id] = title or false
    return title
end

function M.document_taken(doc_id)
    local ok, v = pcall(function()
        return sdk.get_managed_singleton("chainsaw.FileManager"):call("IsOpenedFile", doc_id)
    end)
    return ok and v == true
end

-- "Gunpowder 5, Resources (S) 1" for a chainsaw.ItemCraftRecipe, or nil.
function M.recipe_materials(recipe)
    local parts, order, sum = {}, {}, {}
    local ok = pcall(function()
        for _, m in ipairs(recipe:get_field("_RequiredItems"):get_elements()) do
            local id, n = m:get_field("_ItemID"), m:get_field("_RequiredNum")
            local name = M.name(id) or ("item " .. tostring(id))
            if sum[name] == nil then order[#order + 1] = name end
            sum[name] = (sum[name] or 0) + n  -- "Green Herb 1, Green Herb 1" -> "Green Herb 2"
        end
    end)
    for _, name in ipairs(order) do parts[#parts + 1] = name .. " " .. tostring(sum[name]) end
    if not ok or #parts == 0 then return nil end
    return table.concat(parts, ", ")
end

return M
