-- Map points (LevelMapDataManager): item and document names, picked-up items
-- and their duplicates, documents already taken, items in boxes. The
-- positions are real ones from the hunter's lodge (on the navigation mesh).
local mock = require("mock")
local S = {}

local HERB_ID, KEY_ID = 114400000, 119281600
local NAMES = { [HERB_ID] = "Green Herb", [KEY_ID] = "Hunter's Lodge Key" }

local function item_point(id, pos, count_now, in_box)
    local ctx = mock.obj({ type = "chainsaw.DropItemContext",
        methods = { ["getItemID()"] = id },
        fields = {
            _SaveCur = mock.obj({ fields = { Count = count_now } }),
            _SaveInit = mock.obj({ fields = { Count = 1 } }),
            ["<Static>k__BackingField"] = mock.obj({ fields = { HasRelation = in_box and true or false } }),
        } })
    return mock.obj({ type = "chainsaw.LevelMapData.PointItem",
        fields = { Context = ctx }, methods = { ["getPosition()"] = pos } })
end

local function file_point(doc_id, pos)
    return mock.obj({ type = "chainsaw.LevelMapData.PointFile",
        methods = { get_DocID = doc_id, ["getPosition()"] = pos } })
end

local function setup(items, files, opened)
    -- Item names: ItemManager.<ItemMessageManager>.getItemNameMsgId -> message.
    mock.singletons["chainsaw.ItemManager"] = mock.obj({ fields = { ["<ItemMessageManager>k__BackingField"] = mock.obj() } })
    mock.typedef("chainsaw.ItemMessageManager"):get_method("getItemNameMsgId").impl = function(_, id) return { item = id } end
    mock.typedef("via.gui.message"):get_method("get(System.Guid)").impl = function(_, guid)
        if guid.item then return NAMES[guid.item] end
        return guid.title
    end
    -- Documents: FileManager.getSingleFileData(id).<TitleGuid>, IsOpenedFile(id).
    mock.singletons["chainsaw.FileManager"] = mock.obj({ methods = {
        getSingleFileData = function(_, id)
            return mock.obj({ fields = { ["<TitleGuid>k__BackingField"] = { title = "Document " .. id } } })
        end,
        IsOpenedFile = function(_, id) return opened[id] == true end,
    } })
    mock.singletons["chainsaw.LevelMapDataManager"] = mock.obj({
        fields = {
            _PointGate = mock.dict({}), _PointGimmick = mock.dict({}), _PointLadder = mock.dict({}),
            _PointItem = mock.dict({ { 4051001, mock.list(items) } }),
            _PointFile = mock.dict({ { 4051001, mock.list(files) } }),
        },
        methods = { get_CurrentSection = mock.list({}) .fields._items },
    })
    local player = mock.obj({ methods = { get_Position = mock.vec(-186.0, 10.0, 76.0) } })
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        ["getPlayerContextRef()"] = player,
        get_EnemyContextList = mock.list({}),
    } })
end

local function names(list)
    local out = {}
    for i, pt in ipairs(list) do out[i] = pt.name end
    return table.concat(out, "; ")
end

function S.items_named_and_taken_ones_left_out(t)
    setup({
        item_point(KEY_ID, mock.vec(-180.1, 11.0, 88.2), 1),     -- duplicate map point
        item_point(KEY_ID, mock.vec(-180.7, 10.0, 85.8), 0),     -- picked up
        item_point(HERB_ID, mock.vec(-194.0, 11.1, 65.6), 1, true),
    }, {}, {})
    local o = require("re4access.orientation")
    o.refresh_now()
    local s = names(o.points_of({ "Item" }, 100))
    t.not_contains(s, "Hunter's Lodge Key", "key and its duplicate gone")
    t.contains(s, "Green Herb, in a box: C aims at the box", "herb in a box")
end

function S.untaken_item_stays(t)
    setup({ item_point(KEY_ID, mock.vec(-180.7, 10.0, 85.8), 1) }, {}, {})
    local o = require("re4access.orientation")
    o.refresh_now()
    t.contains(names(o.points_of({ "Item" }, 100)), "Hunter's Lodge Key")
end

function S.documents_by_title_and_taken_ones_left_out(t)
    setup({}, {
        file_point(35, mock.vec(-186.6, 10.0, 77.1)),
        file_point(38, mock.vec(-180.7, 10.0, 85.8)),
    }, { [38] = true })
    local o = require("re4access.orientation")
    o.refresh_now()
    local s = names(o.points_of({ "Document" }, 100))
    t.contains(s, "Document 35", "titled")
    t.not_contains(s, "Document 38", "taken document gone")
end

function S.points_off_the_mesh_are_dropped(t)
    setup({ item_point(HERB_ID, mock.vec(400, 0, 400), 1) }, {}, {})
    local o = require("re4access.orientation")
    o.refresh_now()
    t.eq(#o.points_of({ "Item" }, 10000), 0, "castle item in the village dropped")
end

function S.points_sorted_nearest_first(t)
    setup({
        item_point(HERB_ID, mock.vec(-194.0, 11.1, 65.6), 1),
        item_point(KEY_ID, mock.vec(-180.7, 10.0, 85.8), 1),
    }, {}, {})
    local o = require("re4access.orientation")
    o.refresh_now()
    local list = o.points_of({ "Item" }, 100)
    t.eq(list[1].name, "Hunter's Lodge Key", "nearest first")
end

return S
