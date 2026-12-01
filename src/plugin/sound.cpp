// Sound cues for the Lua side, through XAudio2 (part of Windows 10/11).
//
// Cues are generated (tone, click, noise) or loaded from a WAV file that
// replaces the generated sound: reframework/data/re4access_sounds/<name>.wav
// (PCM 16-bit, mono or stereo). Mono sources are panned left/right.
//
// Lua (table re4access_speech):
//   sound_play(name, wave, freq, ms, volume, pan)      one shot
//   sound_loop(id, name, wave, freq, ms, volume, pan)  start or replace a looping voice
//   sound_update(id, volume, pan, pitch)               change a looping voice
//   sound_stop(id)                                     stop a looping voice
//   sound_status() -> text
// wave: "sine", "square", "click", "noise". pan: -1 left .. 1 right.
// pitch: frequency ratio for loops (1 = as generated).

#include <windows.h>
#include <xaudio2.h>

#include <cmath>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

extern "C" {
#include "lua.h"
#include "lauxlib.h"
}

namespace {

constexpr UINT32 RATE = 44100;

IXAudio2* g_xa = nullptr;
IXAudio2MasteringVoice* g_master = nullptr;
UINT32 g_out_channels = 2;
std::string g_status = "not started";
std::wstring g_sound_dir;
std::mutex g_mutex;

struct Clip {
    WAVEFORMATEX fmt{};
    std::vector<uint8_t> data;
};

struct Voice {
    IXAudio2SourceVoice* v = nullptr;
    std::shared_ptr<Clip> clip;
    bool loop = false;
};

std::vector<Voice> g_oneshots;
std::map<std::string, Voice> g_loops;
std::map<std::string, std::shared_ptr<Clip>> g_wav_cache;  // name -> clip or null if no file

bool init() {
    if (g_xa) return true;
    CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    HRESULT hr = XAudio2Create(&g_xa, 0, XAUDIO2_DEFAULT_PROCESSOR);
    if (FAILED(hr)) {
        char b[64];
        snprintf(b, sizeof(b), "XAudio2Create failed 0x%08lx", (unsigned long)hr);
        g_status = b;
        g_xa = nullptr;
        return false;
    }
    hr = g_xa->CreateMasteringVoice(&g_master);
    if (FAILED(hr)) {
        char b[64];
        snprintf(b, sizeof(b), "mastering voice failed 0x%08lx", (unsigned long)hr);
        g_status = b;
        return false;
    }
    XAUDIO2_VOICE_DETAILS d{};
    g_master->GetVoiceDetails(&d);
    g_out_channels = d.InputChannels;
    g_status = "ready, " + std::to_string(g_out_channels) + " output channels";
    return true;
}

std::shared_ptr<Clip> generate(const std::string& wave, double freq, double ms) {
    auto c = std::make_shared<Clip>();
    c->fmt.wFormatTag = WAVE_FORMAT_PCM;
    c->fmt.nChannels = 1;
    c->fmt.nSamplesPerSec = RATE;
    c->fmt.wBitsPerSample = 16;
    c->fmt.nBlockAlign = 2;
    c->fmt.nAvgBytesPerSec = RATE * 2;
    const size_t n = (size_t)(RATE * ms / 1000.0);
    c->data.resize(n * 2);
    auto* s = (int16_t*)c->data.data();
    uint32_t seed = 12345;
    const size_t fade = std::min<size_t>(n / 4, RATE / 200);  // up to 5 ms fade in/out, no clicks
    for (size_t i = 0; i < n; ++i) {
        const double t = (double)i / RATE;
        double x = 0;
        if (wave == "square") {
            x = std::sin(2 * 3.14159265358979 * freq * t) >= 0 ? 0.6 : -0.6;
        } else if (wave == "noise") {
            seed = seed * 1664525u + 1013904223u;
            x = ((seed >> 9) / (double)(1u << 23)) * 2 - 1;
            x *= 0.7;
        } else if (wave == "click") {
            seed = seed * 1664525u + 1013904223u;
            const double noise = ((seed >> 9) / (double)(1u << 23)) * 2 - 1;
            x = (0.6 * std::sin(2 * 3.14159265358979 * freq * t) + 0.4 * noise) * std::exp(-t * 60.0);
        } else {
            x = std::sin(2 * 3.14159265358979 * freq * t);
        }
        double env = 1.0;
        if (wave != "click" && fade > 0) {
            if (i < fade) env = (double)i / fade;
            if (n - i < fade) env = std::min(env, (double)(n - i) / fade);
        }
        s[i] = (int16_t)std::lround(std::max(-1.0, std::min(1.0, x * env)) * 30000);
    }
    return c;
}

// WAV override for a cue name, or null. Results are cached (also misses).
std::shared_ptr<Clip> load_wav(const std::string& name) {
    auto it = g_wav_cache.find(name);
    if (it != g_wav_cache.end()) return it->second;
    std::shared_ptr<Clip> result;
    if (!g_sound_dir.empty()) {
        std::wstring path = g_sound_dir + L"\\" + std::wstring(name.begin(), name.end()) + L".wav";
        std::ifstream f(path, std::ios::binary);
        if (f) {
            std::vector<uint8_t> buf((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
            if (buf.size() > 12 && memcmp(buf.data(), "RIFF", 4) == 0 && memcmp(buf.data() + 8, "WAVE", 4) == 0) {
                size_t pos = 12;
                auto c = std::make_shared<Clip>();
                bool have_fmt = false, have_data = false;
                while (pos + 8 <= buf.size()) {
                    const uint32_t size = *(uint32_t*)(buf.data() + pos + 4);
                    const uint8_t* body = buf.data() + pos + 8;
                    if (pos + 8 + size > buf.size()) break;
                    if (memcmp(buf.data() + pos, "fmt ", 4) == 0 && size >= 16) {
                        memcpy(&c->fmt, body, 16);
                        c->fmt.cbSize = 0;
                        have_fmt = c->fmt.wFormatTag == WAVE_FORMAT_PCM && c->fmt.wBitsPerSample == 16 &&
                                   (c->fmt.nChannels == 1 || c->fmt.nChannels == 2);
                    } else if (memcmp(buf.data() + pos, "data", 4) == 0) {
                        c->data.assign(body, body + size);
                        have_data = true;
                    }
                    pos += 8 + size + (size & 1);
                }
                if (have_fmt && have_data) result = c;
            }
        }
    }
    g_wav_cache[name] = result;
    return result;
}

void apply_pan(IXAudio2SourceVoice* v, const Clip& clip, double pan, double volume) {
    pan = std::max(-1.0, std::min(1.0, pan));
    // Equal-power panning for mono sources.
    const double a = (pan + 1) * 0.25 * 3.14159265358979;
    const float l = (float)std::cos(a), r = (float)std::sin(a);
    std::vector<float> m(clip.fmt.nChannels * g_out_channels, 0.0f);
    if (clip.fmt.nChannels == 1) {
        m[0] = l;
        if (g_out_channels > 1) m[1] = r;
    } else {
        m[0] = l;                                      // left in -> left out
        if (g_out_channels > 1) m[g_out_channels + 1] = r;  // right in -> right out
    }
    v->SetOutputMatrix(nullptr, clip.fmt.nChannels, g_out_channels, m.data());
    v->SetVolume((float)std::max(0.0, std::min(1.0, volume)));
}

void sweep() {
    for (size_t i = 0; i < g_oneshots.size();) {
        XAUDIO2_VOICE_STATE st{};
        g_oneshots[i].v->GetState(&st, XAUDIO2_VOICE_NOSAMPLESPLAYED);
        if (st.BuffersQueued == 0) {
            g_oneshots[i].v->DestroyVoice();
            g_oneshots.erase(g_oneshots.begin() + i);
        } else {
            ++i;
        }
    }
}

IXAudio2SourceVoice* start_voice(const std::shared_ptr<Clip>& clip, bool loop, double volume, double pan) {
    IXAudio2SourceVoice* v = nullptr;
    if (FAILED(g_xa->CreateSourceVoice(&v, &clip->fmt, 0, 4.0f))) return nullptr;
    XAUDIO2_BUFFER b{};
    b.AudioBytes = (UINT32)clip->data.size();
    b.pAudioData = clip->data.data();
    b.Flags = XAUDIO2_END_OF_STREAM;
    if (loop) b.LoopCount = XAUDIO2_LOOP_INFINITE;
    v->SubmitSourceBuffer(&b);
    apply_pan(v, *clip, pan, volume);
    v->Start();
    return v;
}

std::shared_ptr<Clip> clip_for(lua_State* L, int first) {
    const std::string name = luaL_checkstring(L, first);
    const std::string wave = luaL_optstring(L, first + 1, "sine");
    const double freq = luaL_optnumber(L, first + 2, 880);
    const double ms = luaL_optnumber(L, first + 3, 80);
    auto wav = load_wav(name);
    return wav ? wav : generate(wave, freq, ms);
}

int l_play(lua_State* L) {
    std::lock_guard lk{g_mutex};
    if (!init()) { lua_pushboolean(L, 0); return 1; }
    sweep();
    auto clip = clip_for(L, 1);
    const double volume = luaL_optnumber(L, 5, 0.7), pan = luaL_optnumber(L, 6, 0);
    if (g_oneshots.size() > 24) { lua_pushboolean(L, 0); return 1; }  // too many at once
    IXAudio2SourceVoice* v = start_voice(clip, false, volume, pan);
    if (v) g_oneshots.push_back({v, clip, false});
    lua_pushboolean(L, v ? 1 : 0);
    return 1;
}

int l_loop(lua_State* L) {
    std::lock_guard lk{g_mutex};
    if (!init()) { lua_pushboolean(L, 0); return 1; }
    const std::string id = luaL_checkstring(L, 1);
    auto clip = clip_for(L, 2);
    const double volume = luaL_optnumber(L, 6, 0.5), pan = luaL_optnumber(L, 7, 0);
    auto it = g_loops.find(id);
    if (it != g_loops.end()) {
        it->second.v->DestroyVoice();
        g_loops.erase(it);
    }
    IXAudio2SourceVoice* v = start_voice(clip, true, volume, pan);
    if (v) g_loops[id] = {v, clip, true};
    lua_pushboolean(L, v ? 1 : 0);
    return 1;
}

int l_update(lua_State* L) {
    std::lock_guard lk{g_mutex};
    const std::string id = luaL_checkstring(L, 1);
    auto it = g_loops.find(id);
    if (it == g_loops.end()) { lua_pushboolean(L, 0); return 1; }
    const double volume = luaL_optnumber(L, 2, 0.5), pan = luaL_optnumber(L, 3, 0), pitch = luaL_optnumber(L, 4, 1);
    apply_pan(it->second.v, *it->second.clip, pan, volume);
    it->second.v->SetFrequencyRatio((float)std::max(0.25, std::min(4.0, pitch)));
    lua_pushboolean(L, 1);
    return 1;
}

int l_stop(lua_State* L) {
    std::lock_guard lk{g_mutex};
    const std::string id = luaL_checkstring(L, 1);
    auto it = g_loops.find(id);
    if (it != g_loops.end()) {
        it->second.v->DestroyVoice();
        g_loops.erase(it);
    }
    return 0;
}

int l_status(lua_State* L) {
    std::lock_guard lk{g_mutex};
    init();
    lua_pushstring(L, g_status.c_str());
    return 1;
}

}  // namespace

void sound_set_dir(const std::wstring& dir) {
    g_sound_dir = dir;
}

// Adds the sound functions to the table on top of the Lua stack.
void sound_register(lua_State* L) {
    lua_pushcfunction(L, l_play);
    lua_setfield(L, -2, "sound_play");
    lua_pushcfunction(L, l_loop);
    lua_setfield(L, -2, "sound_loop");
    lua_pushcfunction(L, l_update);
    lua_setfield(L, -2, "sound_update");
    lua_pushcfunction(L, l_stop);
    lua_setfield(L, -2, "sound_stop");
    lua_pushcfunction(L, l_status);
    lua_setfield(L, -2, "sound_status");
}
