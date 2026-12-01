// A* path finding on the level's navigation mesh, for the Lua side.
//
// via.navigation.map.NodeInfo objects are native (not managed), so the
// REFramework Lua bindings cannot hold them ("is not a managed object"); this
// file calls the engine methods through the REFramework C API instead
// (observed 2026-11-30):
//   via.navigation.MapHandle.queryClosestNode(via.vec3) -> NodeInfo*
//   NodeInfo.get_ID() -> UInt32, get_Pos() -> via.vec3, get_Enabled() -> Boolean,
//   NodeInfo.queryLinkToNodes() -> NodeInfoList*
//   NodeInfoList.getNodeCount() -> UInt32, getNode(Int32) -> NodeInfo*
//
// Lua: re4access_speech.find_path(map_address, sx, sy, sz, gx, gy, gz [, max_nodes])
//   -> list of {x, y, z} points, walking length, nodes expanded;
//      or nil and a reason.

#include <windows.h>

#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <memory>
#include <queue>
#include <unordered_map>
#include <vector>

extern "C" {
#include "lua.h"
#include "lauxlib.h"
}

#include <reframework/API.h>

namespace {

const REFrameworkPluginInitializeParam* g_param = nullptr;

struct Methods {
    REFrameworkMethodHandle closest = nullptr;
    REFrameworkMethodHandle id = nullptr;
    REFrameworkMethodHandle pos = nullptr;
    REFrameworkMethodHandle enabled = nullptr;
    REFrameworkMethodHandle links = nullptr;
    REFrameworkMethodHandle count = nullptr;
    REFrameworkMethodHandle node = nullptr;
    REFrameworkMethodHandle qlinks = nullptr;     // NodeInfo.queryLinks() -> LinkInfoList
    REFrameworkMethodHandle lcount = nullptr;     // LinkInfoList count
    REFrameworkMethodHandle lget = nullptr;       // LinkInfoList item
    REFrameworkMethodHandle to_node = nullptr;    // LinkInfo.queryToNode()
    REFrameworkMethodHandle all_nodes = nullptr;  // MapHandle.queryNode() -> NodeInfoList
    bool ok = false;
} g_m;

#pragma pack(push, 1)
struct Ret {
    union {
        uint8_t bytes[128];
        uint8_t byte;
        uint32_t dword;
        void* ptr;
        float f3[3];
    };
    bool exception_thrown;
};
#pragma pack(pop)

struct Vec {
    float x, y, z, w;
};

bool call(REFrameworkMethodHandle m, void* self, void** args, unsigned n, Ret& out) {
    std::memset(&out, 0, sizeof(out));
    const auto r = g_param->sdk->method->invoke(m, self, args, n * sizeof(void*), &out, sizeof(out));
    return r == REFRAMEWORK_ERROR_NONE && !out.exception_thrown;
}

bool resolve() {
    if (g_m.ok) return true;
    const auto* tdb = g_param->sdk->tdb;
    auto h = g_param->sdk->functions->get_tdb();
    g_m.closest = tdb->find_method(h, "via.navigation.MapHandle", "queryClosestNode(via.vec3)");
    g_m.id = tdb->find_method(h, "via.navigation.map.NodeInfo", "get_ID");
    g_m.pos = tdb->find_method(h, "via.navigation.map.NodeInfo", "get_Pos");
    g_m.enabled = tdb->find_method(h, "via.navigation.map.NodeInfo", "get_Enabled");
    g_m.links = tdb->find_method(h, "via.navigation.map.NodeInfo", "queryLinkToNodes");
    g_m.count = tdb->find_method(h, "via.navigation.map.NodeInfoList", "getNodeCount");
    g_m.node = tdb->find_method(h, "via.navigation.map.NodeInfoList", "getNode(System.Int32)");
    g_m.qlinks = tdb->find_method(h, "via.navigation.map.NodeInfo", "queryLinks");
    for (const char* n : {"getLinkCount", "queryLinkCount", "get_Count"}) {
        if (!g_m.lcount) g_m.lcount = tdb->find_method(h, "via.navigation.map.LinkInfoList", n);
    }
    for (const char* n : {"getLink(System.Int32)", "getLink(System.UInt32)", "get_Item(System.Int32)"}) {
        if (!g_m.lget) g_m.lget = tdb->find_method(h, "via.navigation.map.LinkInfoList", n);
    }
    g_m.to_node = tdb->find_method(h, "via.navigation.map.LinkInfo", "queryToNode");
    g_m.all_nodes = tdb->find_method(h, "via.navigation.MapHandle", "queryNode");
    g_m.ok = g_m.closest && g_m.id && g_m.pos && g_m.enabled && g_m.links && g_m.count && g_m.node;
    return g_m.ok;
}

// NodeInfo results live in a scratch object that the next query overwrites
// (observed: two different nodes came back at the same address), so every
// node used later is copied into storage owned by this search.
// Copy size: the type's size from the type database, so the copy never reads
// past the object (0 if unknown: then nodes are not copied).
size_t g_node_size = 0;

size_t node_size() {
    if (g_node_size == 0) {
        auto h = g_param->sdk->functions->get_tdb();
        auto t = g_param->sdk->tdb->find_type(h, "via.navigation.map.NodeInfo");
        if (t) {
            size_t sz = g_param->sdk->type_definition->get_size(t);
            if (sz == 0 || sz > 0x1000) sz = g_param->sdk->type_definition->get_valuetype_size(t);
            if (sz > 0 && sz <= 0x1000) g_node_size = sz;
        }
    }
    return g_node_size;
}

struct NodeStore {
    std::vector<std::unique_ptr<uint8_t[]>> blocks;
    void* keep(void* scratch) {
        const size_t size = node_size();
        if (scratch == nullptr || size == 0) return scratch;
        auto b = std::make_unique<uint8_t[]>(size);
        std::memcpy(b.get(), scratch, size);
        void* p = b.get();
        blocks.push_back(std::move(b));
        return p;
    }
};
thread_local NodeStore* g_store = nullptr;

void* keep(void* scratch) {
    return g_store ? g_store->keep(scratch) : scratch;
}

void* closest_node(void* map, const Vec& v) {
    Ret out;
    Vec copy = v;
    void* args[] = {&copy};
    if (!call(g_m.closest, map, args, 1, out)) return nullptr;
    return keep(out.ptr);
}

bool node_info(void* n, uint32_t& id, Vec& p) {
    Ret out;
    if (!call(g_m.id, n, nullptr, 0, out)) return false;
    id = out.dword;
    if (!call(g_m.pos, n, nullptr, 0, out)) return false;
    p = {out.f3[0], out.f3[1], out.f3[2], 0};
    return true;
}

// Neighbour lookup; three ways, the first that yields nodes is kept.
//  0: queryLinkToNodes() returns a pointer to a NodeInfoList
//  1: queryLinkToNodes() returns the NodeInfoList by value in the return buffer
//  2: queryLinks() -> LinkInfoList, each LinkInfo.queryToNode()
int g_mode = -1;

bool enabled_node(void* p) {
    Ret en;
    return !(call(g_m.enabled, p, nullptr, 0, en) && en.byte == 0);
}

void neighbours_mode(int mode, void* n, std::vector<void*>& result) {
    result.clear();
    Ret out;
    if (mode == 0 || mode == 1) {
        if (!call(g_m.links, n, nullptr, 0, out)) return;
        Ret saved = out;
        void* list = mode == 0 ? saved.ptr : (void*)saved.bytes;
        if (list == nullptr) return;
        if (!call(g_m.count, list, nullptr, 0, out)) return;
        const uint32_t count = out.dword;
        for (uint32_t i = 0; i < count && i < 64; ++i) {
            void* args[] = {(void*)(intptr_t)i};
            if (call(g_m.node, list, args, 1, out) && out.ptr != nullptr && enabled_node(out.ptr)) {
                result.push_back(keep(out.ptr));
            }
        }
    } else if (mode == 2) {
        if (!g_m.qlinks || !g_m.lcount || !g_m.lget || !g_m.to_node) return;
        if (!call(g_m.qlinks, n, nullptr, 0, out)) return;
        Ret saved = out;
        for (int byvalue = 0; byvalue < 2 && result.empty(); ++byvalue) {
            void* list = byvalue ? (void*)saved.bytes : saved.ptr;
            if (list == nullptr) continue;
            if (!call(g_m.lcount, list, nullptr, 0, out)) continue;
            const uint32_t count = out.dword;
            for (uint32_t i = 0; i < count && i < 64; ++i) {
                void* args[] = {(void*)(intptr_t)i};
                if (!call(g_m.lget, list, args, 1, out) || out.ptr == nullptr) continue;
                Ret to;
                if (call(g_m.to_node, out.ptr, nullptr, 0, to) && to.ptr != nullptr && to.ptr != n && enabled_node(to.ptr)) {
                    result.push_back(keep(to.ptr));
                }
            }
        }
    }
}

void neighbours(void* n, std::vector<void*>& result) {
    if (g_mode >= 0) {
        neighbours_mode(g_mode, n, result);
        return;
    }
    for (int mode = 0; mode < 3; ++mode) {
        neighbours_mode(mode, n, result);
        if (!result.empty()) {
            g_mode = mode;
            return;
        }
    }
}

float dist(const Vec& a, const Vec& b) {
    const float dx = a.x - b.x, dy = a.y - b.y, dz = a.z - b.z;
    return std::sqrt(dx * dx + dy * dy + dz * dz);
}

int fail(lua_State* L, const char* why) {
    lua_pushnil(L);
    lua_pushstring(L, why);
    return 2;
}

int l_find_path(lua_State* L) {
    if (g_param == nullptr || !resolve()) return fail(L, "navigation methods not found");
    void* map = (void*)(uintptr_t)luaL_checkinteger(L, 1);
    const Vec s{(float)luaL_checknumber(L, 2), (float)luaL_checknumber(L, 3), (float)luaL_checknumber(L, 4), 0};
    const Vec g{(float)luaL_checknumber(L, 5), (float)luaL_checknumber(L, 6), (float)luaL_checknumber(L, 7), 0};
    const int max_nodes = (int)luaL_optinteger(L, 8, 6000);
    if (map == nullptr) return fail(L, "no map");
    NodeStore store;
    g_store = &store;
    struct Reset { ~Reset() { g_store = nullptr; } } reset;

    void* start = closest_node(map, s);
    void* goal = closest_node(map, g);
    if (start == nullptr || goal == nullptr) return fail(L, "no node near start or goal");

    uint32_t start_id = 0, goal_id = 0;
    Vec start_pos{}, goal_pos{};
    if (!node_info(start, start_id, start_pos) || !node_info(goal, goal_id, goal_pos)) {
        return fail(L, "node info failed");
    }

    struct Rec {
        void* ptr;
        Vec pos;
        float g;
        uint32_t from;
        bool closed;
    };
    std::unordered_map<uint32_t, Rec> recs;
    recs.reserve(4096);
    recs[start_id] = {start, start_pos, 0.0f, start_id, false};
    using Item = std::pair<float, uint32_t>;
    std::priority_queue<Item, std::vector<Item>, std::greater<Item>> open;
    open.push({dist(start_pos, goal_pos), start_id});

    std::vector<void*> nbs;
    int expanded = 0;
    bool found = false;
    while (!open.empty()) {
        const uint32_t cur = open.top().second;
        open.pop();
        Rec& rc = recs[cur];
        if (rc.closed) continue;
        rc.closed = true;
        if (cur == goal_id) {
            found = true;
            break;
        }
        if (++expanded > max_nodes) break;
        const Vec cur_pos = rc.pos;
        const float cur_g = rc.g;
        neighbours(rc.ptr, nbs);
        for (void* nb : nbs) {
            uint32_t nid = 0;
            Vec npos{};
            if (!node_info(nb, nid, npos)) continue;
            const float cost = cur_g + dist(cur_pos, npos);
            auto it = recs.find(nid);
            if (it == recs.end()) {
                recs[nid] = {nb, npos, cost, cur, false};
                open.push({cost + dist(npos, goal_pos), nid});
            } else if (!it->second.closed && cost < it->second.g) {
                it->second.g = cost;
                it->second.from = cur;
                open.push({cost + dist(npos, goal_pos), nid});
            }
        }
    }
    if (!found) {
        lua_pushnil(L);
        lua_pushfstring(L, "no path after %d nodes", expanded);
        return 2;
    }

    std::vector<Vec> rev;
    for (uint32_t id = goal_id;; id = recs[id].from) {
        rev.push_back(recs[id].pos);
        if (id == start_id || rev.size() > 100000) break;
    }
    lua_createtable(L, (int)rev.size(), 0);
    int i = 1;
    for (auto it = rev.rbegin(); it != rev.rend(); ++it, ++i) {
        lua_createtable(L, 0, 3);
        lua_pushnumber(L, it->x);
        lua_setfield(L, -2, "x");
        lua_pushnumber(L, it->y);
        lua_setfield(L, -2, "y");
        lua_pushnumber(L, it->z);
        lua_setfield(L, -2, "z");
        lua_rawseti(L, -2, i);
    }
    lua_pushnumber(L, recs[goal_id].g);
    lua_pushinteger(L, expanded);
    return 3;
}

// Diagnostics: re4access_speech.nav_debug(map_address, x, y, z) -> text.
int l_nav_debug(lua_State* L) {
    if (g_param == nullptr || !resolve()) return fail(L, "navigation methods not found");
    void* map = (void*)(uintptr_t)luaL_checkinteger(L, 1);
    const Vec v{(float)luaL_checknumber(L, 2), (float)luaL_checknumber(L, 3), (float)luaL_checknumber(L, 4), 0};
    char buf[1024];
    int len = 0;
    NodeStore store;
    g_store = &store;
    struct Reset { ~Reset() { g_store = nullptr; } } reset;
    void* node = closest_node(map, v);
    len += snprintf(buf + len, sizeof(buf) - len, "node=%p", node);
    if (node) {
        uint32_t id = 0;
        Vec p{};
        const bool ok = node_info(node, id, p);
        len += snprintf(buf + len, sizeof(buf) - len, " info=%d id=%u pos=(%.1f,%.1f,%.1f)", ok, id, p.x, p.y, p.z);
        Ret out;
        const bool lok = call(g_m.links, node, nullptr, 0, out);
        len += snprintf(buf + len, sizeof(buf) - len, " links ok=%d ptr=%p bytes=", lok, out.ptr);
        for (int i = 0; i < 24; ++i) len += snprintf(buf + len, sizeof(buf) - len, "%02x", out.bytes[i]);
        Ret saved = out;
        if (lok && out.ptr) {
            Ret c;
            const bool cok = call(g_m.count, out.ptr, nullptr, 0, c);
            len += snprintf(buf + len, sizeof(buf) - len, " count(ptr) ok=%d n=%u", cok, c.dword);
        }
        // If the list is a value type, its data is in the return buffer itself.
        Ret c2;
        const bool c2ok = call(g_m.count, saved.bytes, nullptr, 0, c2);
        len += snprintf(buf + len, sizeof(buf) - len, " count(bytes) ok=%d n=%u", c2ok, c2.dword);
        Ret en;
        const bool eok = call(g_m.enabled, node, nullptr, 0, en);
        len += snprintf(buf + len, sizeof(buf) - len, " enabled ok=%d v=%u", eok, en.byte);
        std::vector<void*> nb;
        for (int mode = 0; mode < 3; ++mode) {
            neighbours_mode(mode, node, nb);
            len += snprintf(buf + len, sizeof(buf) - len, " mode%d=%zu", mode, nb.size());
        }
        len += snprintf(buf + len, sizeof(buf) - len, " nodesize=%zu", node_size());
        len += snprintf(buf + len, sizeof(buf) - len, " linkapi=%d%d%d%d", g_m.qlinks != nullptr,
                        g_m.lcount != nullptr, g_m.lget != nullptr, g_m.to_node != nullptr);
    }
    lua_pushstring(L, buf);
    return 1;
}

// re4access_speech.nav_nodes(map_address, x, y, z, radius [, max])
//   -> list of {x, y, z} positions of the map's nodes within radius (2D) of
//      the point, nearest first is not guaranteed; plus the map's total count.
// The node links could not be read (empty lists), so the Lua side builds its
// own graph from these positions.
int l_nav_nodes(lua_State* L) {
    if (g_param == nullptr || !resolve() || g_m.all_nodes == nullptr) return fail(L, "queryNode not found");
    void* map = (void*)(uintptr_t)luaL_checkinteger(L, 1);
    const float cx = (float)luaL_checknumber(L, 2), cy = (float)luaL_checknumber(L, 3), cz = (float)luaL_checknumber(L, 4);
    const float radius = (float)luaL_checknumber(L, 5);
    const int max_out = (int)luaL_optinteger(L, 6, 2000);
    (void)cy;
    if (map == nullptr) return fail(L, "no map");
    Ret out;
    if (!call(g_m.all_nodes, map, nullptr, 0, out) || out.ptr == nullptr) return fail(L, "queryNode failed");
    Ret saved = out;
    void* list = saved.ptr;
    if (!call(g_m.count, list, nullptr, 0, out)) {
        list = (void*)saved.bytes;  // returned by value
        if (!call(g_m.count, list, nullptr, 0, out)) return fail(L, "node count failed");
    }
    const uint32_t count = out.dword;
    lua_createtable(L, 0, 0);
    int n = 0;
    for (uint32_t i = 0; i < count && n < max_out; ++i) {
        void* args[] = {(void*)(intptr_t)i};
        if (!call(g_m.node, list, args, 1, out) || out.ptr == nullptr) continue;
        Ret pr;
        if (!call(g_m.pos, out.ptr, nullptr, 0, pr)) continue;
        const float dx = pr.f3[0] - cx, dz = pr.f3[2] - cz;
        if (dx * dx + dz * dz > radius * radius) continue;
        lua_createtable(L, 0, 3);
        lua_pushnumber(L, pr.f3[0]);
        lua_setfield(L, -2, "x");
        lua_pushnumber(L, pr.f3[1]);
        lua_setfield(L, -2, "y");
        lua_pushnumber(L, pr.f3[2]);
        lua_setfield(L, -2, "z");
        lua_rawseti(L, -2, ++n);
    }
    lua_pushinteger(L, count);
    return 2;
}

}  // namespace

void pathfind_init(const REFrameworkPluginInitializeParam* param) {
    g_param = param;
}

// Adds find_path to the table on top of the Lua stack.
void pathfind_register(lua_State* L) {
    lua_pushcfunction(L, l_find_path);
    lua_setfield(L, -2, "find_path");
    lua_pushcfunction(L, l_nav_debug);
    lua_setfield(L, -2, "nav_debug");
    lua_pushcfunction(L, l_nav_nodes);
    lua_setfield(L, -2, "nav_nodes");
}
