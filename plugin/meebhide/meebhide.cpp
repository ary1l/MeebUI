/**
 * meebhide: an Ashita v4 plugin that truly hides the game's own windows for MeebUI.
 *
 * How (ported from genoxd/ffxi_hide_ui, 0BSD; its engine/game.h and engine/signatures.h):
 *   - The game draws every window through one per-menu draw routine ("menu_draw", thiscall, ECX = the window's
 *     CTkMenuCtrlData, no stack arguments). A 5-byte detour on it marks "a hidden window is drawing" for the length
 *     of that call (nested draws included, as hideui's 32-level mask).
 *   - While that mark is set, the window's draw output is dropped:
 *       mode d3d (default): Ashita's own Direct3DDrawPrimitiveUP plugin callback returns true (blocked).
 *       mode hook: a second detour on the game's draw primitive ("primitive_draw", thiscall, 4 args, ret 0x10)
 *                  returns D3D_OK without drawing, exactly as hideui does.
 *   - The window's +0x77 byte (hideui kMenuMouse) is set 0 while hidden, so clicks pass through it; put back on unhide.
 *   The window itself still runs (opens, closes, takes keys) exactly as shown: only its drawing and mouse hit test stop.
 *   Off until asked (/meebhide compass|arrows on, or the C API), also from hideui:
 *   - compass: a 6-byte detour on the compass draw (no arguments, plain ret); while hidden the original is skipped.
 *   - arrows: a 5-byte detour on the sprite draw (thiscall, 8 arguments, ret 0x20); the target window's two arrow
 *     draws are told apart by their return addresses, and their primitives are dropped as a hidden window's are.
 *
 * A window is named as MeebUI names it: the 8 characters after 'menu    ' in its resource key (window +4 -> +0x46),
 * e.g. menuwind, equip, logwindo. Hidden by name: every instance, until unhidden.
 *
 * MeebUI talks to it through plain C exports (LuaJIT FFI, see modules/ui.lua) or the /meebhide command.
 */

#include "Ashita.h"

#include <Psapi.h>
#include <intrin.h>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

namespace
{
    // ---------------------------------------------------------------------------------------------------------------
    // Game signatures (hideui engine/signatures.h, kSigMenuDraw / kSigPrimitiveDraw) (spaces are stripped before Ashita's FindPattern).
    // Prologues (relocated whole into the trampoline; both position independent):
    //   menu_draw      83 EC 24 | 53 | 55           sub esp,24h; push ebx; push ebp          (5 bytes)
    //   primitive_draw 83 EC 08 | 8D 44 24 00       sub esp,8; lea eax,[esp+0]               (7 bytes)
    // ---------------------------------------------------------------------------------------------------------------
    constexpr const char* kSigMenuDraw      = "83 ec 24 53 55 56 57 8b e9 e8 ?? ?? ?? ?? 66 8b 45 56 33 ff 66 3b c7 7e 05";
    constexpr const char* kSigPrimitiveDraw = "83 ec 08 8d 44 24 00 56 8b f1 8d 4c 24 08 50 51 8b ce e8 ?? ?? ?? ?? 84 c0 0f 84 ?? ?? ?? ?? 53 55 57 8b be 10 08 00 00 8b ce c7 86 10 08 00 00 00 00 00 00 e8 ?? ?? ?? ?? 8b 5c 24 28";
    // hideui kSigCompassDraw / kSigSpriteDraw / kSigTargetArrow / kSigPickArrow (+ kTargetArrowCall, kPickArrowCall,
    // kArrowSpan). Prologues: compass_draw 8B 0D imm32 (mov ecx,[imm32]: absolute, 6 bytes);
    // sprite_draw 83 EC 0C | 53 | 55 (sub esp,0Ch; push ebx; push ebp: 5 bytes).
    constexpr const char* kSigCompassDraw = "8b 0d ?? ?? ?? ?? 85 c9 74 ?? e8 ?? ?? ?? ?? b9 ?? ?? ?? ?? e8 ?? ?? ?? ?? 3c 01 74 ?? 8b 0d ?? ?? ?? ?? e9 ?? ?? ?? ?? c3";
    constexpr const char* kSigSpriteDraw  = "83 ec 0c 53 55 56 8b f1 57 8b 6e 14 8d 4e 04 89 6c 24 18 89 4c 24 14";
    constexpr const char* kSigTargetArrow = "8b 4c 8e 78 68 00 00 80 3f 68 00 00 80 3f 52 50 e8 ?? ?? ?? ?? 8a 86 b8 00 00 00";
    constexpr const char* kSigPickArrow   = "8b 4c 8e 78 52 50 e8 ?? ?? ?? ?? 5f 5e 83 c4 08 c3";
    constexpr uint32_t kTargetArrowCall      = 0x10;
    constexpr uint32_t kPickArrowCall        = 6;
    constexpr uint32_t kArrowSpan            = 0x80;
    constexpr uint32_t kCompassDrawPrologue  = 6;
    constexpr uint32_t kSpriteDrawPrologue   = 5;
    constexpr uint32_t kMenuDrawPrologue      = 5;
    constexpr uint32_t kPrimitiveDrawPrologue = 7;

    // Window (CTkMenuCtrlData) layout: hideui game.h kMenuRes / kResKey / kMenuMouse; MeebUI modules/ui.lua reads the
    // same +4 -> +0x46 name.
    constexpr uint32_t kMenuRes   = 0x04;
    constexpr uint32_t kResKey    = 0x46;
    constexpr uint32_t kMenuMouse = 0x77;
    constexpr uint32_t kKeyLen    = 16;

    // The game's open-window list (MeebUI modules/ui.lua 'list', from XIUI+ native_menu_controller.cpp):
    // pattern + 3 -> manager; manager +0 -> first node; node +0 next, +0x10 window, +0x14 removed.
    constexpr const char* kSigList = "32DBB9????????E8????????85C08944240C74??8D44240CB9????????50E8????????8BF0";

    constexpr uint32_t kMaxHidden = 64;
    constexpr uint32_t kMaxMouse  = 64;

    std::string strip_spaces(const char* s)
    {
        std::string out;
        for (; s && *s; ++s)
            if (*s != ' ')
                out += *s;
        return out;
    }

    // ---------------------------------------------------------------------------------------------------------------
    // A 5+ byte jmp detour. The prologue is known to be whole, position-independent instructions (checked by the
    // signature), so it is copied verbatim into a trampoline that jumps back after it.
    // ---------------------------------------------------------------------------------------------------------------
    struct Detour
    {
        uint8_t* target = nullptr;
        uint8_t* tramp  = nullptr;
        uint8_t saved[16]{};
        uint32_t len = 0;

        bool install(uint8_t* at, uint32_t n, void* hook)
        {
            if (target || !at || n < 5 || n > sizeof(saved))
                return false;
            auto t = static_cast<uint8_t*>(::VirtualAlloc(nullptr, 64, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE));
            if (!t)
                return false;
            std::memcpy(t, at, n);
            t[n] = 0xE9;
            const auto back = static_cast<int32_t>(reinterpret_cast<uintptr_t>(at + n) - reinterpret_cast<uintptr_t>(t + n + 5));
            std::memcpy(t + n + 1, &back, 4);
            ::FlushInstructionCache(::GetCurrentProcess(), t, 64);

            DWORD old = 0;
            if (!::VirtualProtect(at, n, PAGE_EXECUTE_READWRITE, &old))
            {
                ::VirtualFree(t, 0, MEM_RELEASE);
                return false;
            }
            std::memcpy(this->saved, at, n);
            uint8_t patch[16];
            std::memset(patch, 0x90, sizeof(patch));
            patch[0]       = 0xE9;
            const auto rel = static_cast<int32_t>(reinterpret_cast<uintptr_t>(hook) - reinterpret_cast<uintptr_t>(at + 5));
            std::memcpy(patch + 1, &rel, 4);
            std::memcpy(at, patch, n);
            ::VirtualProtect(at, n, old, &old);
            ::FlushInstructionCache(::GetCurrentProcess(), at, n);

            this->target = at;
            this->tramp  = t;
            this->len    = n;
            return true;
        }

        void remove(void)
        {
            if (!this->target)
                return;
            DWORD old = 0;
            if (::VirtualProtect(this->target, this->len, PAGE_EXECUTE_READWRITE, &old))
            {
                std::memcpy(this->target, this->saved, this->len);
                ::VirtualProtect(this->target, this->len, old, &old);
                ::FlushInstructionCache(::GetCurrentProcess(), this->target, this->len);
            }
            // The trampoline is left allocated (64 bytes): a call already inside it when we unpatched must return safely.
            this->target = nullptr;
            this->tramp  = nullptr;
        }
    };

    // ---------------------------------------------------------------------------------------------------------------
    // State. Everything below runs on the game's thread (draws, Ashita commands, addon Lua through FFI); the lock is
    // only a guard against an unexpected caller on another thread.
    // ---------------------------------------------------------------------------------------------------------------
    struct MouseSave
    {
        uint8_t* menu;
        char key[kKeyLen];
        uint8_t saved;
    };

    SRWLOCK g_lock = SRWLOCK_INIT;
    char g_hidden[kMaxHidden][kKeyLen]{}; // full keys: "menu    " + name padded to 8
    uint32_t g_hiddenCount = 0;
    MouseSave g_mouse[kMaxMouse]{};       // windows whose +0x77 we set 0
    uint32_t g_mouseCount = 0;

    volatile bool g_enabled  = true;
    volatile bool g_hookMode = false;     // false: d3d callback; true: primitive_draw detour
    uint32_t g_depth         = 0;
    uint32_t g_drawingHidden = 0;         // one bit per nested menu_draw level that is a hidden window

    Detour g_menuDraw;
    Detour g_primDraw;
    uint8_t* g_menuDrawAt = nullptr;
    uint8_t* g_primDrawAt = nullptr;
    uintptr_t g_base = 0, g_size = 0;    // FFXiMain.dll, set by scan()

    Detour g_compassDraw;
    Detour g_spriteDraw;
    volatile bool g_hideCompass = false;
    volatile bool g_hideArrows  = false;
    uint32_t g_drawingArrow     = 0;     // >0 while the target window's sprite draw of an arrow runs
    uintptr_t g_arrowRet[2]{};           // where those two calls return to
    uintptr_t g_listAt   = 0;
    std::string g_why;                    // why the hooks are not in
    void* g_curMenu[32]{};                // the window each nested menu_draw level is drawing (read by the draw probe)

    typedef uint32_t(__fastcall* menu_draw_f)(void* menu, void* edx);
    typedef HRESULT(__fastcall* prim_draw_f)(void* renderer, void* edx, uint32_t a, uint32_t b, uint32_t c, uint32_t d);
    typedef uint32_t(__cdecl* compass_draw_f)(void);
    typedef uint32_t(__fastcall* sprite_draw_f)(void* sprite, void* edx, uint32_t a1, uint32_t a2, uint32_t a3, uint32_t a4,
                                                uint32_t a5, uint32_t a6, uint32_t a7, uint32_t a8);

    bool make_key(const char* name, char key[kKeyLen])
    {
        const auto n = strip_spaces(name);
        if (n.empty() || n.size() > 8)
            return false;
        std::memcpy(key, "menu            ", kKeyLen);
        std::memcpy(key + 8, n.data(), n.size());
        return true;
    }

    // hideui reads both pointers only where can_read says so; here a bad one is caught instead of taking the game down
    // (every frame, for every window). No C++ objects in this function: __try needs that (built /EHa).
    const uint8_t* key_of(const uint8_t* menu)
    {
        if (!menu)
            return nullptr;
        __try
        {
            const auto res = *reinterpret_cast<const uint8_t* const*>(menu + kMenuRes);
            if (!res)
                return nullptr;
            volatile uint8_t probe = res[kResKey + kKeyLen - 1]; // the whole key readable
            (void)probe;
            return res + kResKey;
        }
        __except (EXCEPTION_EXECUTE_HANDLER)
        {
            return nullptr;
        }
    }

    // The target of the E8 call at `at` (nullptr if it isn't one).
    const uint8_t* call_target(const uint8_t* at)
    {
        if (!at || at[0] != 0xE8)
            return nullptr;
        int32_t rel = 0;
        std::memcpy(&rel, at + 1, 4);
        return at + 5 + rel;
    }

    // Whether the primitive now drawing belongs to something hidden (a hidden window, or a hidden target arrow).
    inline bool drop_now(void)
    {
        if (g_drawingArrow)
            return g_hideArrows && g_enabled;
        return g_drawingHidden != 0;
    }

    bool key_hidden(const uint8_t* key)
    {
        for (uint32_t i = 0; i < g_hiddenCount; ++i)
            if (std::memcmp(g_hidden[i], key, kKeyLen) == 0)
                return true;
        return false;
    }

    // While hidden: the window's mouse hit test off (remembering its own value once per instance).
    void mouse_off(uint8_t* menu, const uint8_t* key)
    {
        for (uint32_t i = 0; i < g_mouseCount; ++i)
        {
            if (g_mouse[i].menu == menu)
            {
                if (std::memcmp(g_mouse[i].key, key, kKeyLen) == 0)
                {
                    if (menu[kMenuMouse] != 0)
                        menu[kMenuMouse] = 0;
                    return;
                }
                g_mouse[i] = g_mouse[--g_mouseCount]; // a freed instance's address reused by another window
                break;
            }
        }
        if (g_mouseCount >= kMaxMouse)
            g_mouse[0] = g_mouse[--g_mouseCount]; // full: drop the oldest record (that window keeps 0 until reopened)
        auto& m = g_mouse[g_mouseCount++];
        m.menu  = menu;
        std::memcpy(m.key, key, kKeyLen);
        m.saved          = menu[kMenuMouse];
        menu[kMenuMouse] = 0;
    }

    // Puts the mouse byte back on every live window we turned off that is no longer hidden (all = every one).
    // Only windows found in the game's open-window list are written: a closed one's memory may be gone.
    void mouse_restore(bool all)
    {
        if (g_mouseCount == 0)
            return;
        uint8_t* live[256];
        uint32_t liveCount = 0;
        if (g_listAt)
        {
            const auto mgr = *reinterpret_cast<uint8_t* const*>(g_listAt + 3);
            if (mgr)
            {
                auto node = *reinterpret_cast<uint8_t* const*>(mgr);
                for (uint32_t seen = 0; node && seen < 256; ++seen)
                {
                    const auto next = *reinterpret_cast<uint8_t* const*>(node);
                    const auto win  = *reinterpret_cast<uint8_t* const*>(node + 0x10);
                    if (win && node[0x14] == 0 && liveCount < 256)
                        live[liveCount++] = win;
                    if (next == node)
                        break;
                    node = next;
                }
            }
        }
        for (uint32_t i = 0; i < g_mouseCount;)
        {
            auto& m = g_mouse[i];
            if (!all && key_hidden(reinterpret_cast<const uint8_t*>(m.key)))
            {
                ++i;
                continue;
            }
            for (uint32_t j = 0; j < liveCount; ++j)
            {
                if (live[j] == m.menu)
                {
                    const auto k = key_of(m.menu);
                    if (k && std::memcmp(k, m.key, kKeyLen) == 0)
                        m.menu[kMenuMouse] = m.saved;
                    break;
                }
            }
            g_mouse[i] = g_mouse[--g_mouseCount];
        }
    }

    // ---------------------------------------------------------------------------------------------------------------
    // Hooks.
    // ---------------------------------------------------------------------------------------------------------------
    uint32_t __fastcall hook_menu_draw(void* menu, void* edx)
    {
        const uint32_t level = g_depth < 32 ? 1u << g_depth : 0;
        if (g_depth < 32)
            g_curMenu[g_depth] = menu;
        ++g_depth;
        if (g_enabled && g_hiddenCount)
        {
            ::AcquireSRWLockShared(&g_lock);
            const auto key = key_of(static_cast<const uint8_t*>(menu));
            const bool hide = key && key_hidden(key);
            ::ReleaseSRWLockShared(&g_lock);
            if (hide)
            {
                g_drawingHidden |= level;
                ::AcquireSRWLockExclusive(&g_lock);
                mouse_off(static_cast<uint8_t*>(menu), key);
                ::ReleaseSRWLockExclusive(&g_lock);
            }
        }
        const auto ret = reinterpret_cast<menu_draw_f>(g_menuDraw.tramp)(menu, edx);
        if (g_depth > 0)
            --g_depth;
        if (g_depth < 32)
            g_drawingHidden &= ~(1u << g_depth);
        return ret;
    }

    HRESULT __fastcall hook_prim_draw(void* renderer, void* edx, uint32_t a, uint32_t b, uint32_t c, uint32_t d)
    {
        if (g_hookMode && drop_now())
            return D3D_OK;
        return reinterpret_cast<prim_draw_f>(g_primDraw.tramp)(renderer, edx, a, b, c, d);
    }

    // The compass: skipped whole while hidden (hideui hook_compass_pre returns 1). Nothing it draws, nothing it fades.
    uint32_t __cdecl hook_compass_draw(void)
    {
        if (g_hideCompass && g_enabled)
            return 0;
        return reinterpret_cast<compass_draw_f>(g_compassDraw.tramp)();
    }

    // Every sprite: a compare of the return address, and the arrow mark for the length of the two arrow calls.
    uint32_t __fastcall hook_sprite_draw(void* sprite, void* edx, uint32_t a1, uint32_t a2, uint32_t a3, uint32_t a4,
                                         uint32_t a5, uint32_t a6, uint32_t a7, uint32_t a8)
    {
        const auto ret   = reinterpret_cast<uintptr_t>(_ReturnAddress());
        const bool arrow = ret == g_arrowRet[0] || ret == g_arrowRet[1];
        if (arrow)
            ++g_drawingArrow;
        const auto r = reinterpret_cast<sprite_draw_f>(g_spriteDraw.tramp)(sprite, edx, a1, a2, a3, a4, a5, a6, a7, a8);
        if (arrow && g_drawingArrow)
            --g_drawingArrow;
        return r;
    }

    // ---------------------------------------------------------------------------------------------------------------
    // Setup.
    // ---------------------------------------------------------------------------------------------------------------
    uint8_t* find_one(uintptr_t base, uintptr_t size, const char* sig, const char* name)
    {
        std::string pat;
        for (const char* p = sig; *p; ++p)
            if (*p != ' ')
                pat += *p;
        const auto hit = Ashita::Memory::FindPattern(base, size, pat.c_str(), 0, 0);
        if (!hit)
        {
            g_why = std::string(name) + ": signature not found (client patched, or another hook owns it)";
            return nullptr;
        }
        if (Ashita::Memory::FindPattern(base, size, pat.c_str(), 0, 1))
        {
            g_why = std::string(name) + ": signature matched more than once";
            return nullptr;
        }
        return reinterpret_cast<uint8_t*>(hit);
    }

    bool scan(void)
    {
        const auto mod = ::GetModuleHandleA("FFXiMain.dll");
        MODULEINFO mi{};
        if (!mod || !::GetModuleInformation(::GetCurrentProcess(), mod, &mi, sizeof(mi)))
        {
            g_why = "FFXiMain.dll not found";
            return false;
        }
        const auto base = reinterpret_cast<uintptr_t>(mi.lpBaseOfDll);
        const auto size = static_cast<uintptr_t>(mi.SizeOfImage);
        g_base           = base;
        g_size           = size;
        g_menuDrawAt     = find_one(base, size, kSigMenuDraw, "menu_draw");
        if (!g_menuDrawAt)
            return false;
        g_primDrawAt = find_one(base, size, kSigPrimitiveDraw, "primitive_draw"); // only needed for mode hook
        g_listAt     = Ashita::Memory::FindPattern(base, size, kSigList, 0, 0);
        g_why.clear();
        return true;
    }

    bool hook_menu(void)
    {
        if (g_menuDraw.target)
            return true;
        if (!g_menuDrawAt && !scan())
            return false;
        if (!g_menuDraw.install(g_menuDrawAt, kMenuDrawPrologue, reinterpret_cast<void*>(&hook_menu_draw)))
        {
            g_why = "menu_draw: patch failed";
            return false;
        }
        return true;
    }

    bool hook_prim(void)
    {
        if (g_primDraw.target)
            return true;
        if (!g_primDrawAt)
        {
            if (g_why.empty())
                g_why = "primitive_draw: signature not found";
            return false;
        }
        if (!g_primDraw.install(g_primDrawAt, kPrimitiveDrawPrologue, reinterpret_cast<void*>(&hook_prim_draw)))
        {
            g_why = "primitive_draw: patch failed";
            return false;
        }
        return true;
    }

    bool hook_compass(void)
    {
        if (g_compassDraw.target)
            return true;
        if (!g_base)
            scan(); // sets the module range even when menu_draw is not found
        if (!g_base)
            return false;
        const auto at = find_one(g_base, g_size, kSigCompassDraw, "compass_draw");
        if (!at)
            return false;
        // hideui: the global's imm32 at +2 and again at +31 must agree.
        if (std::memcmp(at + 2, at + 31, 4) != 0)
        {
            g_why = "compass_draw: its two reads of the compass global differ (client patched?)";
            return false;
        }
        if (!g_compassDraw.install(at, kCompassDrawPrologue, reinterpret_cast<void*>(&hook_compass_draw)))
        {
            g_why = "compass_draw: patch failed";
            return false;
        }
        return true;
    }

    bool hook_arrows(void)
    {
        if (g_spriteDraw.target)
            return true;
        if (!g_base)
            scan(); // sets the module range even when menu_draw is not found
        if (!g_base)
            return false;
        const auto sprite = find_one(g_base, g_size, kSigSpriteDraw, "sprite_draw");
        const auto target = sprite ? find_one(g_base, g_size, kSigTargetArrow, "target_arrow") : nullptr;
        const auto pick   = target ? find_one(g_base, g_size, kSigPickArrow, "pick_arrow") : nullptr;
        if (!pick)
            return false;
        // hideui resolve_arrows: both calls must be the sprite draw's, the pick arrow's just after the target arrow's.
        if (call_target(target + kTargetArrowCall) != sprite || call_target(pick + kPickArrowCall) != sprite || pick <= target ||
            pick > target + kArrowSpan)
        {
            g_why = "target_arrow: the two arrow draws are not the sprite draw's calls (client patched?)";
            return false;
        }
        g_arrowRet[0] = reinterpret_cast<uintptr_t>(target + kTargetArrowCall + 5);
        g_arrowRet[1] = reinterpret_cast<uintptr_t>(pick + kPickArrowCall + 5);
        if (!g_spriteDraw.install(sprite, kSpriteDrawPrologue, reinterpret_cast<void*>(&hook_sprite_draw)))
        {
            g_why = "sprite_draw: patch failed";
            return false;
        }
        return true;
    }

    // 1 on, 0 off, -1 the hook could not go in (g_why says why).
    int32_t set_compass(bool hide)
    {
        if (hide && !hook_compass())
            return -1;
        g_hideCompass = hide;
        return 1;
    }

    int32_t set_arrows(bool hide)
    {
        if (hide && !hook_arrows())
            return -1;
        g_hideArrows = hide;
        if (!hide)
            g_drawingArrow = 0;
        return 1;
    }

    // Lua (FFI) and the command both land here.
    int32_t set_hidden(const char* name, bool hide)
    {
        char key[kKeyLen];
        if (!make_key(name, key))
            return -1;
        ::AcquireSRWLockExclusive(&g_lock);
        int32_t changed = 0;
        uint32_t at     = kMaxHidden;
        for (uint32_t i = 0; i < g_hiddenCount; ++i)
            if (std::memcmp(g_hidden[i], key, kKeyLen) == 0)
                at = i;
        if (hide && at == kMaxHidden)
        {
            if (g_hiddenCount < kMaxHidden)
            {
                std::memcpy(g_hidden[g_hiddenCount++], key, kKeyLen);
                changed = 1;
            }
            else
                changed = -2;
        }
        else if (!hide && at != kMaxHidden)
        {
            std::memcpy(g_hidden[at], g_hidden[--g_hiddenCount], kKeyLen);
            mouse_restore(false);
            changed = 1;
        }
        ::ReleaseSRWLockExclusive(&g_lock);
        return changed;
    }

    void clear_hidden(void)
    {
        ::AcquireSRWLockExclusive(&g_lock);
        g_hiddenCount = 0;
        mouse_restore(true);
        ::ReleaseSRWLockExclusive(&g_lock);
    }

    // ---------------------------------------------------------------------------------------------------------------
    // Draw probe (read-only; dev 12-20/21: the Odyssey Izzat bar draws outside every window meebhide can hide).
    // For N frames every draw that reaches Ashita's four device draw callbacks is noted: call type, primitives, vertex
    // format, the screen box of its vertices, texture, render target, the window drawing it (if inside menu_draw),
    // and the game's return addresses found on the stack. Nothing is skipped or changed: each callback returns what
    // it returned before. No new patch on game code (the vertex reads go through the device and SEH guards).
    // `/meebhide probe draw ...` arms it; the file goes to config\addons\meebui\drawprobe.txt.
    // ---------------------------------------------------------------------------------------------------------------
    enum ProbeKind : uint8_t
    {
        kDP = 0,
        kDIP,
        kDPUP,
        kDIPUP
    };
    const char* const kKindName[] = {"DrawPrimitive", "DrawIndexedPrimitive", "DrawPrimitiveUP", "DrawIndexedPrimitiveUP"};
    enum ProbeSpace : uint8_t
    {
        kSpaceRhw = 0, // pre-transformed: x,y are back-buffer pixels
        kSpace3d,      // x,y,z through world*view*projection and the viewport
        kSpaceShader,  // a vertex shader handle: no box
        kSpaceUnread   // vertices not read (no FVF position, novb, lock failed)
    };
    const char* const kSpaceName[] = {"screen", "3d", "shader", "unread"};

    constexpr uint32_t kProbeMaxHits  = 3000;
    constexpr uint32_t kProbeMaxAgg   = 1024;
    constexpr uint32_t kProbeScan     = 32;
    constexpr uint32_t kProbeBt       = 12;
    constexpr uint32_t kProbeMaxVerts = 8192;
    constexpr uint32_t kProbeStack    = 0x10000; // bytes of stack looked at for return addresses

    struct ProbeHit
    {
        uint32_t frame, seq;
        uint8_t kind, space;
        bool boxOk, dropped;
        uint32_t ptype, prims, verts, stride, fvf;
        float box[4];
        void* tex;
        uint32_t texW, texH, texFmt;
        void* rt;
        uint32_t rtW, rtH;
        char win[9];
        uintptr_t scan[kProbeScan];
        uint32_t scanN;
        void* bt[kProbeBt];
        uint32_t btN;
    };
    struct ProbeAgg
    {
        uint8_t kind, space;
        uintptr_t c0;
        char win[9];
        uint32_t count, prims, firstSeq, inRect;
        bool boxOk;
        float box[4];
        void* tex;
    };

    IDirect3DDevice8* g_device = nullptr;
    uint32_t g_probeState      = 0; // 0 idle, 1 armed (starts at the next Present), 2 recording
    uint32_t g_probeFrames = 1, g_probeFrame = 0, g_probeSeq = 0, g_probeTotal = 0, g_probeOver = 0, g_probeFaults = 0;
    bool g_probeVb         = true;
    bool g_probeRuleDrop   = false; // the draw being probed is dropped by a drop rule
    bool g_probeAll        = false;
    float g_probeRect[4]   = {0, 0, 800, 320}; // l, t, r, b in back-buffer pixels
    std::string g_probeHow;
    std::vector<ProbeHit> g_probeHits;
    std::vector<ProbeAgg> g_probeAgg;

    uint32_t verts_for(D3DPRIMITIVETYPE pt, uint32_t prims)
    {
        switch (pt)
        {
            case D3DPT_POINTLIST: return prims;
            case D3DPT_LINELIST: return prims * 2;
            case D3DPT_LINESTRIP: return prims + 1;
            case D3DPT_TRIANGLELIST: return prims * 3;
            case D3DPT_TRIANGLESTRIP:
            case D3DPT_TRIANGLEFAN: return prims + 2;
            default: return 0;
        }
    }

    void mat_mul(const float* a, const float* b, float* o)
    {
        for (int r = 0; r < 4; ++r)
            for (int c = 0; c < 4; ++c)
                o[r * 4 + c] = a[r * 4 + 0] * b[0 * 4 + c] + a[r * 4 + 1] * b[1 * 4 + c] + a[r * 4 + 2] * b[2 * 4 + c] + a[r * 4 + 3] * b[3 * 4 + c];
    }

    // Box of `count` vertices at `p`, `stride` bytes apart: x,y as they are (rhw) or x,y,z through m (row vectors)
    // and the viewport. 1 ok, 0 nothing usable, -1 a read faulted. No C++ objects here (__try).
    int32_t read_box(const uint8_t* p, uint32_t stride, uint32_t count, bool rhw, const float* m, const D3DVIEWPORT8* vp, float* box)
    {
        if (!p || stride < (rhw ? 8u : 12u) || count == 0)
            return 0;
        __try
        {
            bool any = false;
            for (uint32_t i = 0; i < count; ++i)
            {
                const auto v = reinterpret_cast<const float*>(p + static_cast<size_t>(i) * stride);
                float x = v[0], y = v[1];
                if (!rhw)
                {
                    const float X = v[0], Y = v[1], Z = v[2];
                    const float cx = X * m[0] + Y * m[4] + Z * m[8] + m[12];
                    const float cy = X * m[1] + Y * m[5] + Z * m[9] + m[13];
                    const float cw = X * m[3] + Y * m[7] + Z * m[11] + m[15];
                    if (!(cw > 1e-6f))
                        continue; // behind the camera
                    x = static_cast<float>(vp->X) + (1.0f + cx / cw) * static_cast<float>(vp->Width) * 0.5f;
                    y = static_cast<float>(vp->Y) + (1.0f - cy / cw) * static_cast<float>(vp->Height) * 0.5f;
                }
                if (!(x == x) || !(y == y) || x > 1e7f || x < -1e7f || y > 1e7f || y < -1e7f)
                    continue;
                if (!any)
                {
                    box[0] = box[2] = x;
                    box[1] = box[3] = y;
                    any             = true;
                    continue;
                }
                if (x < box[0]) box[0] = x;
                if (y < box[1]) box[1] = y;
                if (x > box[2]) box[2] = x;
                if (y > box[3]) box[3] = y;
            }
            return any ? 1 : 0;
        }
        __except (EXCEPTION_EXECUTE_HANDLER)
        {
            return -1;
        }
    }

    // FFXiMain return addresses on this thread's stack, nearest first: a dword inside FFXiMain's image whose bytes
    // just before it are a call (E8 rel32, or FF /2 in its 2, 3, 4, 6 or 7 byte forms). Stale locals can match too,
    // so it is a list, not one answer. No C++ objects here (__try).
    uint32_t scan_stack(uintptr_t* out, uint32_t max)
    {
        volatile uint32_t n = 0;
        if (!g_base || !g_size)
            return 0;
        __try
        {
            const auto tib = reinterpret_cast<const NT_TIB*>(::NtCurrentTeb());
            const auto sp  = reinterpret_cast<uintptr_t>(&n);
            auto top       = reinterpret_cast<uintptr_t>(tib->StackBase);
            if (top <= sp)
                return 0;
            if (top - sp > kProbeStack)
                top = sp + kProbeStack;
            for (uintptr_t a = (sp + 3) & ~static_cast<uintptr_t>(3); a + 4 <= top && n < max; a += 4)
            {
                const auto v = *reinterpret_cast<const uintptr_t*>(a);
                if (v < g_base + 8 || v >= g_base + g_size)
                    continue;
                const auto c = reinterpret_cast<const uint8_t*>(v);
                const bool call = c[-5] == 0xE8 || (c[-2] == 0xFF && ((c[-1] >> 3) & 7) == 2) || (c[-3] == 0xFF && ((c[-2] >> 3) & 7) == 2) ||
                                  (c[-4] == 0xFF && ((c[-3] >> 3) & 7) == 2) || (c[-6] == 0xFF && ((c[-5] >> 3) & 7) == 2) ||
                                  (c[-7] == 0xFF && ((c[-6] >> 3) & 7) == 2);
                if (!call)
                    continue;
                if (n > 0 && out[n - 1] == v)
                    continue;
                out[n] = v;
                n      = n + 1;
            }
        }
        __except (EXCEPTION_EXECUTE_HANDLER)
        {
        }
        return n;
    }

    // The window meebhide sees drawing now (innermost menu_draw), as its 8-character id; "-" outside any.
    void probe_window(char out[9])
    {
        std::memcpy(out, "-", 2);
        if (g_depth == 0 || !g_menuDraw.target)
            return;
        const auto lvl = (g_depth > 32 ? 32 : g_depth) - 1;
        const auto key = key_of(static_cast<const uint8_t*>(g_curMenu[lvl]));
        if (!key)
        {
            std::memcpy(out, "?", 2);
            return;
        }
        uint32_t n = 0;
        for (; n < 8; ++n)
        {
            const char ch = static_cast<char>(key[8 + n]);
            out[n]        = (ch >= 0x20 && ch < 0x7F) ? ch : '.';
        }
        while (n > 0 && out[n - 1] == ' ')
            --n;
        out[n] = 0;
        if (n == 0)
            std::memcpy(out, "?", 2);
    }

    bool box_in_rect(const float* b)
    {
        return g_probeAll || (b[2] >= g_probeRect[0] && b[0] <= g_probeRect[2] && b[3] >= g_probeRect[1] && b[1] <= g_probeRect[3]);
    }

    // One draw. first/count: the vertices it reads (UP: from `up`; else from stream 0, locked read-only).
    void probe_draw(uint8_t kind, D3DPRIMITIVETYPE pt, uint32_t prims, const void* up, uint32_t upStride, uint32_t first, uint32_t count)
    {
        if (g_probeState != 2 || !g_device)
            return;
        ++g_probeTotal;
        ProbeHit h{};
        h.frame   = g_probeFrame;
        h.seq     = g_probeSeq++;
        h.kind    = kind;
        h.ptype   = static_cast<uint32_t>(pt);
        h.prims   = prims;
        h.dropped = drop_now() || g_probeRuleDrop;
        h.space   = kSpaceUnread;
        if (count > kProbeMaxVerts)
            count = kProbeMaxVerts;
        h.verts = count;
        probe_window(h.win);

        DWORD vs = 0;
        if (FAILED(g_device->GetVertexShader(&vs)))
            vs = 0;
        const bool isFvf = (vs & 1) == 0; // D3D8: shader handles have bit 0 set; FVF codes never do
        const DWORD pos  = vs & D3DFVF_POSITION_MASK;
        h.fvf            = vs;
        bool rhw         = pos == D3DFVF_XYZRHW;
        float m[16]{};
        D3DVIEWPORT8 vp{};
        if (!isFvf)
            h.space = kSpaceShader;
        else if (pos != 0)
        {
            h.space = rhw ? kSpaceRhw : kSpace3d;
            if (!rhw)
            {
                D3DMATRIX w{}, v{}, p{};
                g_device->GetTransform(D3DTS_WORLD, &w);
                g_device->GetTransform(D3DTS_VIEW, &v);
                g_device->GetTransform(D3DTS_PROJECTION, &p);
                g_device->GetViewport(&vp);
                float wv[16];
                mat_mul(&w._11, &v._11, wv);
                mat_mul(wv, &p._11, m);
            }
        }

        if (h.space == kSpaceRhw || h.space == kSpace3d)
        {
            int32_t r = 0;
            if (up)
            {
                h.stride = upStride;
                r        = read_box(static_cast<const uint8_t*>(up) + static_cast<size_t>(first) * upStride, upStride, count, rhw, m, &vp, h.box);
            }
            else if (g_probeVb)
            {
                IDirect3DVertexBuffer8* vb = nullptr;
                UINT stride                = 0;
                if (SUCCEEDED(g_device->GetStreamSource(0, &vb, &stride)) && vb)
                {
                    h.stride = stride;
                    D3DVERTEXBUFFER_DESC d{};
                    BYTE* data = nullptr;
                    const uint64_t off = static_cast<uint64_t>(first) * stride;
                    uint64_t len       = static_cast<uint64_t>(count) * stride;
                    if (stride && SUCCEEDED(vb->GetDesc(&d)) && off < d.Size)
                    {
                        if (off + len > d.Size)
                            len = d.Size - off;
                        if (len >= stride && SUCCEEDED(vb->Lock(static_cast<UINT>(off), static_cast<UINT>(len), &data, D3DLOCK_READONLY | D3DLOCK_NOSYSLOCK)) && data)
                        {
                            r = read_box(data, stride, static_cast<uint32_t>(len / stride), rhw, m, &vp, h.box);
                            vb->Unlock();
                        }
                    }
                    vb->Release();
                }
            }
            if (r < 0)
                ++g_probeFaults;
            h.boxOk = r > 0;
            if (r <= 0 && !up && !g_probeVb)
                h.space = kSpaceUnread;
        }

        IDirect3DBaseTexture8* bt = nullptr;
        if (SUCCEEDED(g_device->GetTexture(0, &bt)) && bt)
        {
            h.tex = bt;
            if (bt->GetType() == D3DRTYPE_TEXTURE)
            {
                D3DSURFACE_DESC d{};
                if (SUCCEEDED(static_cast<IDirect3DTexture8*>(bt)->GetLevelDesc(0, &d)))
                {
                    h.texW   = d.Width;
                    h.texH   = d.Height;
                    h.texFmt = static_cast<uint32_t>(d.Format);
                }
            }
            bt->Release();
        }
        IDirect3DSurface8* rt = nullptr;
        if (SUCCEEDED(g_device->GetRenderTarget(&rt)) && rt)
        {
            h.rt = rt;
            D3DSURFACE_DESC d{};
            if (SUCCEEDED(rt->GetDesc(&d)))
            {
                h.rtW = d.Width;
                h.rtH = d.Height;
            }
            rt->Release();
        }

        h.scanN = scan_stack(h.scan, kProbeScan);
        h.btN   = ::RtlCaptureStackBackTrace(1, kProbeBt, h.bt, nullptr);

        const bool in = h.boxOk && box_in_rect(h.box);
        const uintptr_t c0 = h.scanN ? h.scan[0] : 0;
        ProbeAgg* a        = nullptr;
        for (auto& e : g_probeAgg)
            if (e.kind == h.kind && e.c0 == c0 && e.space == h.space && std::strcmp(e.win, h.win) == 0)
            {
                a = &e;
                break;
            }
        if (!a && g_probeAgg.size() < kProbeMaxAgg)
        {
            ProbeAgg n{};
            n.kind     = h.kind;
            n.space    = h.space;
            n.c0       = c0;
            n.firstSeq = h.seq;
            n.tex      = h.tex;
            std::memcpy(n.win, h.win, sizeof(n.win));
            g_probeAgg.push_back(n);
            a = &g_probeAgg.back();
        }
        if (a)
        {
            ++a->count;
            a->prims += prims;
            if (in)
                ++a->inRect;
            if (h.boxOk)
            {
                if (!a->boxOk)
                {
                    std::memcpy(a->box, h.box, sizeof(a->box));
                    a->boxOk = true;
                }
                else
                {
                    if (h.box[0] < a->box[0]) a->box[0] = h.box[0];
                    if (h.box[1] < a->box[1]) a->box[1] = h.box[1];
                    if (h.box[2] > a->box[2]) a->box[2] = h.box[2];
                    if (h.box[3] > a->box[3]) a->box[3] = h.box[3];
                }
            }
        }
        if (in)
        {
            if (g_probeHits.size() < kProbeMaxHits)
                g_probeHits.push_back(h);
            else
                ++g_probeOver;
        }
    }

    // ---------------------------------------------------------------------------------------------------------------
    // Drop rules (opt-in, session only, nothing saved; none by default = nothing changes). For something the game draws
    // outside every window (dev 12-21 probe: the Odyssey Izzat bar, screen-space DrawPrimitiveUP sprites at 40,82-112,90
    // plus digits above, drawn outside any menu_draw). Only screen-space (XYZRHW) DrawPrimitiveUP outside every window
    // is ever looked at. A draw is dropped when one of the listed FFXiMain return addresses is on the stack (caller
    // rule), or when its whole box lies inside the drop rect (rect rule).
    // ---------------------------------------------------------------------------------------------------------------
    constexpr uint32_t kMaxDropCallers = 8;
    uint32_t g_dropCallers[kMaxDropCallers]{}; // FFXiMain.dll offsets
    uint32_t g_dropCallerCount = 0;
    bool g_dropRectOn          = false;
    float g_dropRect[4]{}; // l, t, r, b

    // The Odyssey Izzat bar: the return address in FFXiMain after the call that draws the content gauge (bar and number).
    // Found by dev's draw probes 12-22, tested: `/meebhide drop 221AE3` hid the whole bar and nothing else seen.
    // A fixed offset: checked to sit right after a call before it is used; a client patch that moves it just turns
    // the rule off (meebhide_izzat returns -1). /meebhide bytes 221AE3 dumps the code there to build a signature.
    constexpr uint32_t kIzzatCaller = 0x221AE3;
    bool g_dropIzzat                = false;

    bool read_code(uintptr_t at, uint8_t* out, uint32_t n)
    {
        __try
        {
            std::memcpy(out, reinterpret_cast<const void*>(at), n);
            return true;
        }
        __except (EXCEPTION_EXECUTE_HANDLER)
        {
            return false;
        }
    }

    bool after_call(uint32_t off)
    {
        if (!g_base || off < 8 || off >= g_size)
            return false;
        __try
        {
            const auto c = reinterpret_cast<const uint8_t*>(g_base + off);
            return c[-5] == 0xE8 || (c[-2] == 0xFF && ((c[-1] >> 3) & 7) == 2) || (c[-3] == 0xFF && ((c[-2] >> 3) & 7) == 2) ||
                   (c[-6] == 0xFF && ((c[-5] >> 3) & 7) == 2);
        }
        __except (EXCEPTION_EXECUTE_HANDLER)
        {
            return false;
        }
    }

    // 1 on, 0 off, -1 the Izzat caller is not where it was (client patched?).
    int32_t set_izzat(bool on)
    {
        if (on)
        {
            if (!g_base)
                scan();
            if (!after_call(kIzzatCaller))
            {
                g_dropIzzat = false;
                return -1;
            }
        }
        g_dropIzzat = on;
        return 1;
    }

    constexpr uint32_t kDropStack = 0x10000; // bytes of stack a caller rule looks through (no candidate cap)

    // Whether any of the drop callers is a return address on this thread's stack. Unlike scan_stack there is no cap on
    // candidates: stale FFXiMain values in Ashita's frames vary frame to frame and pushed the real one past a cap
    // (dev 12-22: a 24-candidate scan made the bar flash). No C++ objects here (__try).
    bool stack_has_caller(void)
    {
        volatile uint32_t mark = 0;
        if (!g_base || !g_size)
            return false;
        __try
        {
            const auto tib = reinterpret_cast<const NT_TIB*>(::NtCurrentTeb());
            const auto sp  = reinterpret_cast<uintptr_t>(&mark);
            auto top       = reinterpret_cast<uintptr_t>(tib->StackBase);
            if (top <= sp)
                return false;
            if (top - sp > kDropStack)
                top = sp + kDropStack;
            for (uintptr_t a = (sp + 3) & ~static_cast<uintptr_t>(3); a + 4 <= top; a += 4)
            {
                const auto v = *reinterpret_cast<const uintptr_t*>(a);
                if (v < g_base + 8 || v >= g_base + g_size)
                    continue;
                const auto off = static_cast<uint32_t>(v - g_base);
                if (g_dropIzzat && off == kIzzatCaller)
                    return true;
                for (uint32_t j = 0; j < g_dropCallerCount; ++j)
                    if (off == g_dropCallers[j])
                        return true;
            }
        }
        __except (EXCEPTION_EXECUTE_HANDLER)
        {
        }
        return false;
    }

    bool rule_drop(D3DPRIMITIVETYPE pt, uint32_t prims, const void* data, uint32_t stride)
    {
        if ((!g_dropCallerCount && !g_dropRectOn && !g_dropIzzat) || !g_enabled || g_depth != 0 || !g_device || !data)
            return false;
        DWORD vs = 0;
        if (FAILED(g_device->GetVertexShader(&vs)) || (vs & 1) || (vs & D3DFVF_POSITION_MASK) != D3DFVF_XYZRHW)
            return false;
        if (g_dropRectOn)
        {
            float b[4]{};
            if (read_box(static_cast<const uint8_t*>(data), stride, verts_for(pt, prims), true, nullptr, nullptr, b) > 0 && b[0] >= g_dropRect[0] &&
                b[1] >= g_dropRect[1] && b[2] <= g_dropRect[2] && b[3] <= g_dropRect[3])
                return true;
        }
        return (g_dropCallerCount || g_dropIzzat) && stack_has_caller();
    }

    std::string hex(uintptr_t v)
    {
        char b[16];
        std::snprintf(b, sizeof(b), "%08X", static_cast<uint32_t>(v));
        return b;
    }

    // module.dll+offset for any code address (Ashita, d3d8, the game...).
    std::string where(uintptr_t a)
    {
        HMODULE mod = nullptr;
        if (!a || !::GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, reinterpret_cast<LPCSTR>(a), &mod) || !mod)
            return hex(a);
        char path[MAX_PATH]{};
        ::GetModuleFileNameA(mod, path, MAX_PATH);
        const char* name = std::strrchr(path, '\\');
        name             = name ? name + 1 : path;
        char b[32];
        std::snprintf(b, sizeof(b), "+0x%X", static_cast<uint32_t>(a - reinterpret_cast<uintptr_t>(mod)));
        return std::string(name) + b;
    }

    std::string ffxi_off(uintptr_t a)
    {
        char b[40];
        std::snprintf(b, sizeof(b), "FFXiMain.dll+0x%X", static_cast<uint32_t>(a - g_base));
        return b;
    }

    std::string box_str(bool ok, const float* b)
    {
        if (!ok)
            return "-";
        char s[64];
        std::snprintf(s, sizeof(s), "%.0f,%.0f-%.0f,%.0f", b[0], b[1], b[2], b[3]);
        return s;
    }

    void back_buffer_size(uint32_t& w, uint32_t& h)
    {
        w = h = 0;
        IDirect3DSurface8* bb = nullptr;
        if (g_device && SUCCEEDED(g_device->GetBackBuffer(0, D3DBACKBUFFER_TYPE_MONO, &bb)) && bb)
        {
            D3DSURFACE_DESC d{};
            if (SUCCEEDED(bb->GetDesc(&d)))
            {
                w = d.Width;
                h = d.Height;
            }
            bb->Release();
        }
    }

    // Writes the file; returns its path ("" if it could not be opened).
    std::string probe_write(const char* install)
    {
        std::string dir = install ? install : "";
        if (!dir.empty() && dir.back() != '\\' && dir.back() != '/')
            dir += '\\';
        for (const char* part : {"config\\", "config\\addons\\", "config\\addons\\meebui\\"})
            ::CreateDirectoryA((dir + part).c_str(), nullptr);
        const std::string path = dir + "config\\addons\\meebui\\drawprobe.txt";
        FILE* f                = std::fopen(path.c_str(), "w");
        if (!f)
            return "";
        uint32_t bw = 0, bh = 0;
        back_buffer_size(bw, bh);
        SYSTEMTIME t{};
        ::GetLocalTime(&t);
        std::fprintf(f, "# meebhide draw probe %04u-%02u-%02u %02u:%02u:%02u (read-only: nothing was skipped or changed)\n", t.wYear, t.wMonth, t.wDay,
                     t.wHour, t.wMinute, t.wSecond);
        std::fprintf(f, "# frames %u | rect %s | %s | back buffer %ux%u | FFXiMain.dll at %s | vertex buffers %s\n", g_probeFrames,
                     g_probeAll ? "all" : box_str(true, g_probeRect).c_str(), g_probeHow.c_str(), bw, bh, hex(g_base).c_str(),
                     g_probeVb ? "read" : "not read (novb)");
        std::fprintf(f, "# draws seen %u | in rect %u (listed %u%s) | read faults %u | meebhide %s, hidden windows %u\n", g_probeTotal,
                     static_cast<uint32_t>(g_probeHits.size()) + g_probeOver, static_cast<uint32_t>(g_probeHits.size()),
                     g_probeOver ? ", rest cut" : "", g_probeFaults, g_menuDraw.target ? "active" : "not active", g_hiddenCount);
        std::fprintf(f, "# box: x1,y1-x2,y2 in back-buffer pixels (space screen = pre-transformed, 3d = through the camera). win: the window\n"
                        "# meebhide saw drawing (- = outside any window's draw). drop 1: meebhide blocks it now. caller: FFXiMain return\n"
                        "# addresses on the stack, nearest first. stack: the plain back trace (may stop early).\n\n");

        std::fprintf(f, "## Draws in the rect, in draw order\n");
        for (const auto& h : g_probeHits)
        {
            std::fprintf(f, "f%u #%u %s type %u prims %u verts %u stride %u fvf %s space %s box %s win %s drop %u tex %s %ux%u fmt %u rt %s %ux%u\n",
                         h.frame, h.seq, kKindName[h.kind], h.ptype, h.prims, h.verts, h.stride, hex(h.fvf).c_str(), kSpaceName[h.space],
                         box_str(h.boxOk, h.box).c_str(), h.win, h.dropped ? 1u : 0u, hex(reinterpret_cast<uintptr_t>(h.tex)).c_str(), h.texW,
                         h.texH, h.texFmt, hex(reinterpret_cast<uintptr_t>(h.rt)).c_str(), h.rtW, h.rtH);
            std::string c = "   caller:";
            for (uint32_t i = 0; i < h.scanN; ++i)
                c += " " + ffxi_off(h.scan[i]);
            if (h.scanN == 0)
                c += " none found";
            std::fprintf(f, "%s\n", c.c_str());
            std::string s = "   stack:";
            for (uint32_t i = 0; i < h.btN; ++i)
                s += " " + where(reinterpret_cast<uintptr_t>(h.bt[i]));
            std::fprintf(f, "%s\n", s.c_str());
        }
        if (g_probeHits.empty())
            std::fprintf(f, "(none: no draw with readable vertices touched the rect)\n");

        std::fprintf(f, "\n## Every draw of the probe, grouped by call + first caller + window (first draw order)\n");
        for (const auto& a : g_probeAgg)
            std::fprintf(f, "#%u %s caller %s win %s space %s count %u prims %u in-rect %u box %s tex %s\n", a.firstSeq, kKindName[a.kind],
                         a.c0 ? ffxi_off(a.c0).c_str() : "none", a.win, kSpaceName[a.space], a.count, a.prims, a.inRect,
                         box_str(a.boxOk, a.box).c_str(), hex(reinterpret_cast<uintptr_t>(a.tex)).c_str());
        if (g_probeAgg.size() >= kProbeMaxAgg)
            std::fprintf(f, "(group list full at %u: later new groups not listed)\n", kProbeMaxAgg);
        std::fclose(f);
        return path;
    }

    // Rect of radius r around the mouse, in back-buffer pixels. False (why set) if it can't be worked out.
    bool mouse_rect(float r, std::string& why)
    {
        if (!g_device)
        {
            why = "no device yet";
            return false;
        }
        D3DDEVICE_CREATION_PARAMETERS cp{};
        g_device->GetCreationParameters(&cp);
        const HWND hw = cp.hFocusWindow;
        POINT pt{};
        RECT cr{};
        if (!hw || !::GetCursorPos(&pt) || !::ScreenToClient(hw, &pt) || !::GetClientRect(hw, &cr) || cr.right <= 0 || cr.bottom <= 0)
        {
            why = "could not read the mouse position";
            return false;
        }
        uint32_t bw = 0, bh = 0;
        back_buffer_size(bw, bh);
        const float sx = bw ? static_cast<float>(bw) / static_cast<float>(cr.right) : 1.0f;
        const float sy = bh ? static_cast<float>(bh) / static_cast<float>(cr.bottom) : 1.0f;
        const float x  = static_cast<float>(pt.x) * sx;
        const float y  = static_cast<float>(pt.y) * sy;
        g_probeRect[0] = x - r;
        g_probeRect[1] = y - r;
        g_probeRect[2] = x + r;
        g_probeRect[3] = y + r;
        char b[128];
        std::snprintf(b, sizeof(b), "mouse at %ld,%ld of %ldx%ld window -> %.0f,%.0f, radius %.0f", pt.x, pt.y, cr.right, cr.bottom, x, y, r);
        g_probeHow = b;
        return true;
    }
} // namespace

// -------------------------------------------------------------------------------------------------------------------
// The plugin.
// -------------------------------------------------------------------------------------------------------------------
class MeebHide final : public IPlugin
{
    IAshitaCore* m_AshitaCore = nullptr;
    bool m_Pending            = true; // hooks go in on the first Present (the game's thread, between frames)

    void print(const std::string& s) const
    {
        if (m_AshitaCore)
            m_AshitaCore->GetChatManager()->Write(1, false, (Ashita::Chat::Header("meebhide") + Ashita::Chat::Message(s)).c_str());
    }

    static std::string off_str(uint32_t o)
    {
        char b[24];
        std::snprintf(b, sizeof(b), "%X", o);
        return b;
    }

    // "120871", "0x120871" or "FFXiMain.dll+0x120871" -> offset; false if not inside FFXiMain.
    static bool parse_off(std::string t, uint32_t& out)
    {
        const auto plus = t.find('+');
        if (plus != std::string::npos)
            t = t.substr(plus + 1);
        char* end      = nullptr;
        const auto v   = std::strtoul(t.c_str(), &end, 16);
        if (t.empty() || !end || *end != 0 || v == 0 || (g_size && v >= g_size))
            return false;
        out = static_cast<uint32_t>(v);
        return true;
    }

    // /meebhide bytes <offset>: 48 bytes before and 16 after FFXiMain+offset, to build a signature (read only).
    void bytes_command(const std::string& a)
    {
        uint32_t off = 0;
        if (!g_base)
            scan();
        if (!parse_off(a, off) || off < 48 || off + 16 > g_size)
        {
            print("bytes: give an FFXiMain offset in hex, e.g. /meebhide bytes 221AE3");
            return;
        }
        uint8_t buf[64]{};
        if (!read_code(g_base + off - 48, buf, sizeof(buf)))
        {
            print("bytes: could not read there");
            return;
        }
        for (uint32_t line = 0; line < 4; ++line)
        {
            std::string t = "FFXiMain+" + off_str(off - 48 + line * 16) + ":";
            for (uint32_t i = 0; i < 16; ++i)
            {
                char b[4];
                std::snprintf(b, sizeof(b), " %02X", buf[line * 16 + i]);
                t += b;
            }
            print(t + (line == 2 ? "  <- the next line starts at the offset" : ""));
        }
    }

    // /meebhide drop [<caller> | remove <caller> | rect x y w h | rect off | clear]
    void drop_command(const std::vector<std::string>& args)
    {
        const std::string a = args.size() > 2 ? args[2] : "";
        if (a.empty())
        {
            std::string c;
            for (uint32_t i = 0; i < g_dropCallerCount; ++i)
                c += " " + off_str(g_dropCallers[i]);
            print(std::string("izzat ") + (g_dropIzzat ? "hidden" : "shown") + " | drop rules (screen sprites outside every window; not saved): callers" + (c.empty() ? std::string(" none") : c) + " | rect " +
                  (g_dropRectOn ? box_str(true, g_dropRect) : std::string("off")));
            print("/meebhide drop <FFXiMain offset> | drop remove <offset> | drop rect x y w h | drop rect off | drop clear");
            return;
        }
        if (_stricmp(a.c_str(), "clear") == 0)
        {
            g_dropCallerCount = 0;
            g_dropRectOn      = false;
            print("drop rules cleared");
            return;
        }
        if (_stricmp(a.c_str(), "rect") == 0)
        {
            std::string rest;
            for (size_t i = 3; i < args.size(); ++i)
                rest += " " + args[i];
            for (auto& ch : rest)
                if (ch == ',')
                    ch = ' ';
            if (rest.find("off") != std::string::npos)
            {
                g_dropRectOn = false;
                print("drop rect off");
                return;
            }
            float v[4]{};
            if (std::sscanf(rest.c_str(), "%f %f %f %f", &v[0], &v[1], &v[2], &v[3]) != 4 || v[2] <= 0 || v[3] <= 0)
            {
                print("drop rect: x y w h in back-buffer pixels (w and h above 0), or drop rect off");
                return;
            }
            g_dropRect[0] = v[0];
            g_dropRect[1] = v[1];
            g_dropRect[2] = v[0] + v[2];
            g_dropRect[3] = v[1] + v[3];
            g_dropRectOn  = true;
            print("drop rect " + box_str(true, g_dropRect) + ": screen sprites outside every window wholly inside it are dropped");
            return;
        }
        const bool remove = _stricmp(a.c_str(), "remove") == 0;
        uint32_t off      = 0;
        if (!parse_off(remove ? (args.size() > 3 ? args[3] : "") : a, off))
        {
            print("drop: give an FFXiMain offset in hex, e.g. /meebhide drop 120871");
            return;
        }
        uint32_t at = kMaxDropCallers;
        for (uint32_t i = 0; i < g_dropCallerCount; ++i)
            if (g_dropCallers[i] == off)
                at = i;
        if (remove)
        {
            if (at != kMaxDropCallers)
                g_dropCallers[at] = g_dropCallers[--g_dropCallerCount];
            print("drop caller removed: " + off_str(off));
            return;
        }
        if (at == kMaxDropCallers)
        {
            if (g_dropCallerCount >= kMaxDropCallers)
            {
                print("drop: list full (8)");
                return;
            }
            g_dropCallers[g_dropCallerCount++] = off;
        }
        print("drop caller " + off_str(off) + ": screen sprites outside every window with it on the stack are dropped");
    }

    // /meebhide probe [draw] [x y w h | x,y,w,h | mouse [radius] | all] [frames N] [novb] | probe stop
    void probe_command(const std::vector<std::string>& args)
    {
        std::string rest;
        for (size_t i = 2; i < args.size(); ++i)
            rest += " " + args[i];
        for (auto& ch : rest)
            if (ch == ',')
                ch = ' ';
        std::vector<std::string> tok;
        {
            std::string cur;
            for (const char ch : rest + " ")
            {
                if (ch == ' ' || ch == '\t')
                {
                    if (!cur.empty())
                        tok.push_back(cur);
                    cur.clear();
                }
                else
                    cur += ch;
            }
        }
        if (tok.empty())
        {
            const char* st[] = {"idle", "armed (starts next frame)", "recording"};
            print(std::string("draw probe: ") + st[g_probeState > 2 ? 0 : g_probeState] +
                  ". /meebhide probe draw [x y w h | mouse [radius] | all] [frames N] [novb]; /meebhide probe stop");
            return;
        }
        if (_stricmp(tok[0].c_str(), "stop") == 0 || _stricmp(tok[0].c_str(), "cancel") == 0)
        {
            g_probeState = 0;
            g_probeHits.clear();
            g_probeAgg.clear();
            print("draw probe stopped, nothing written");
            return;
        }
        if (g_probeState != 0)
        {
            print("draw probe already running (/meebhide probe stop to cancel)");
            return;
        }
        bool mouse = false, all = false, novb = false;
        uint32_t frames = 1;
        std::vector<float> nums;
        for (size_t i = 0; i < tok.size(); ++i)
        {
            const auto& t = tok[i];
            if (_stricmp(t.c_str(), "draw") == 0)
                continue;
            if (_stricmp(t.c_str(), "mouse") == 0)
                mouse = true;
            else if (_stricmp(t.c_str(), "all") == 0)
                all = true;
            else if (_stricmp(t.c_str(), "novb") == 0)
                novb = true;
            else if (_stricmp(t.c_str(), "frames") == 0 && i + 1 < tok.size())
            {
                const long n = std::strtol(tok[++i].c_str(), nullptr, 10);
                frames       = n < 1 ? 1 : (n > 10 ? 10 : static_cast<uint32_t>(n));
            }
            else
            {
                char* end     = nullptr;
                const float v = std::strtof(t.c_str(), &end);
                if (!end || *end != 0)
                {
                    print("draw probe: what is '" + t + "'? /meebhide probe draw [x y w h | mouse [radius] | all] [frames N] [novb]");
                    return;
                }
                nums.push_back(v);
            }
        }
        g_probeAll = all;
        if (all)
            g_probeHow = "whole screen";
        else if (mouse)
        {
            std::string why;
            if (!mouse_rect(nums.empty() ? 24.0f : (nums[0] < 1 ? 1 : nums[0]), why))
            {
                print("draw probe: " + why);
                return;
            }
        }
        else if (nums.size() == 4 && nums[2] > 0 && nums[3] > 0)
        {
            g_probeRect[0] = nums[0];
            g_probeRect[1] = nums[1];
            g_probeRect[2] = nums[0] + nums[2];
            g_probeRect[3] = nums[1] + nums[3];
            g_probeHow     = "rect given";
        }
        else if (nums.empty())
        {
            g_probeRect[0] = 0;
            g_probeRect[1] = 0;
            g_probeRect[2] = 800;
            g_probeRect[3] = 320;
            g_probeHow     = "default rect (top left)";
        }
        else
        {
            print("draw probe: a rect is 4 numbers, x y w h (w and h above 0)");
            return;
        }
        g_probeVb     = !novb;
        g_probeFrames = frames;
        g_probeState  = 1;
        char b[160];
        std::snprintf(b, sizeof(b), "draw probe armed: %u frame(s), rect %s%s", frames, all ? "all" : box_str(true, g_probeRect).c_str(),
                      novb ? ", vertex buffers not read" : "");
        print(b);
    }

public:
    const char* GetName(void) const override { return "meebhide"; }
    const char* GetAuthor(void) const override { return "MeebSuite (ported from genoxd/ffxi_hide_ui)"; }
    const char* GetDescription(void) const override { return "Hides the game's own windows for MeebUI (draw and mouse)."; }
    const char* GetLink(void) const override { return "https://github.com/genoxd/ffxi_hide_ui"; }
    double GetVersion(void) const override { return 1.0; }
    uint32_t GetFlags(void) const override
    {
        return static_cast<uint32_t>(Ashita::PluginFlags::UseCommands) | static_cast<uint32_t>(Ashita::PluginFlags::UseDirect3D);
    }

    bool Initialize(IAshitaCore* core, ILogManager* log, uint32_t id) override
    {
        UNREFERENCED_PARAMETER(log);
        UNREFERENCED_PARAMETER(id);
        m_AshitaCore = core;
        return true;
    }

    void Release(void) override
    {
        clear_hidden();
        g_hideCompass = false;
        g_hideArrows  = false;
        g_dropCallerCount = 0;
        g_dropRectOn      = false;
        g_dropIzzat       = false;
        g_spriteDraw.remove();
        g_compassDraw.remove();
        g_primDraw.remove();
        g_menuDraw.remove();
    }

    // Ashita calls this for a plugin with UseDirect3D; the SDK's IPlugin default returns false, which makes
    // /load fail with "Plugin failed to initialize properly for Direct3D" (dev 12-18).
    bool Direct3DInitialize(IDirect3DDevice8* device) override
    {
        g_device = device;
        return true;
    }

    void Direct3DPresent(const RECT*, const RECT*, HWND, const RGNDATA*) override
    {
        // Draw probe: armed -> recording from this Present; after N frames the file is written here.
        if (g_probeState == 1)
        {
            g_probeHits.clear();
            g_probeAgg.clear();
            g_probeHits.reserve(256);
            g_probeAgg.reserve(256);
            g_probeFrame = g_probeSeq = g_probeTotal = g_probeOver = g_probeFaults = 0;
            g_probeState = 2;
        }
        else if (g_probeState == 2 && ++g_probeFrame >= g_probeFrames)
        {
            g_probeState    = 0;
            const auto path = probe_write(m_AshitaCore ? m_AshitaCore->GetInstallPath() : "");
            char b[160];
            std::snprintf(b, sizeof(b), "draw probe done: %u draws, %u in the rect. ", g_probeTotal,
                          static_cast<uint32_t>(g_probeHits.size()) + g_probeOver);
            print(path.empty() ? std::string(b) + "Could not write the file." : std::string(b) + "Written to " + path);
            g_probeHits.clear();
            g_probeHits.shrink_to_fit();
            g_probeAgg.clear();
            g_probeAgg.shrink_to_fit();
        }
        if (!m_Pending)
            return;
        m_Pending = false;
        if (!hook_menu())
            print("not active: " + g_why);
        else if (g_hookMode && !hook_prim())
            print("mode hook unavailable (" + g_why + "), using mode d3d");
    }

    // The probe only looks (probe_draw returns nothing): each of these returns what it did before the probe.
    bool Direct3DDrawPrimitive(D3DPRIMITIVETYPE type, UINT startVertex, UINT primCount) override
    {
        if (g_probeState == 2)
            probe_draw(kDP, type, primCount, nullptr, 0, startVertex, verts_for(type, primCount));
        return false;
    }

    bool Direct3DDrawIndexedPrimitive(D3DPRIMITIVETYPE type, UINT minIndex, UINT numVertices, UINT startIndex, UINT primCount) override
    {
        UNREFERENCED_PARAMETER(startIndex);
        if (g_probeState == 2 && g_device)
        {
            IDirect3DIndexBuffer8* ib = nullptr;
            UINT base                 = 0;
            if (SUCCEEDED(g_device->GetIndices(&ib, &base)) && ib)
                ib->Release();
            probe_draw(kDIP, type, primCount, nullptr, 0, base + minIndex, numVertices);
        }
        return false;
    }

    bool Direct3DDrawPrimitiveUP(D3DPRIMITIVETYPE type, UINT primCount, CONST void* data, UINT stride) override
    {
        const bool ruleDrop = !g_hookMode && rule_drop(type, primCount, data, stride);
        if (g_probeState == 2)
        {
            g_probeRuleDrop = ruleDrop;
            probe_draw(kDPUP, type, primCount, data, stride, 0, verts_for(type, primCount));
            g_probeRuleDrop = false;
        }
        return (!g_hookMode && drop_now()) || ruleDrop;
    }

    bool Direct3DDrawIndexedPrimitiveUP(D3DPRIMITIVETYPE type, UINT minIndex, UINT numVertices, UINT primCount, CONST void* indexData,
                                        D3DFORMAT indexFormat, CONST void* data, UINT stride) override
    {
        UNREFERENCED_PARAMETER(indexData);
        UNREFERENCED_PARAMETER(indexFormat);
        if (g_probeState == 2)
            probe_draw(kDIPUP, type, primCount, data, stride, minIndex, numVertices);
        return false;
    }

    bool HandleCommand(int32_t mode, const char* command, bool injected) override
    {
        UNREFERENCED_PARAMETER(mode);
        UNREFERENCED_PARAMETER(injected);
        std::vector<std::string> args;
        if (Ashita::Commands::GetCommandArgs(command, &args) == 0)
            return false;
        HANDLECOMMAND("/meebhide")
        {
            const std::string sub = args.size() > 1 ? args[1] : "status";
            const std::string arg = args.size() > 2 ? args[2] : "";
            if (_stricmp(sub.c_str(), "add") == 0 || _stricmp(sub.c_str(), "hide") == 0)
            {
                const auto r = set_hidden(arg.c_str(), true);
                print(r < 0 ? "name must be 1 to 8 characters (as /mchat probe lists them)" : "hidden: " + arg);
            }
            else if (_stricmp(sub.c_str(), "remove") == 0 || _stricmp(sub.c_str(), "show") == 0)
            {
                set_hidden(arg.c_str(), false);
                print("shown: " + arg);
            }
            else if (_stricmp(sub.c_str(), "clear") == 0)
            {
                clear_hidden();
                print("every window shown");
            }
            else if (_stricmp(sub.c_str(), "on") == 0 || _stricmp(sub.c_str(), "off") == 0)
            {
                g_enabled = _stricmp(sub.c_str(), "on") == 0;
                if (!g_enabled)
                    g_drawingHidden = 0;
                print(g_enabled ? "on" : "off (nothing hidden until /meebhide on)");
            }
            else if (_stricmp(sub.c_str(), "compass") == 0 || _stricmp(sub.c_str(), "arrows") == 0)
            {
                const bool compass = _stricmp(sub.c_str(), "compass") == 0;
                const bool hide    = _stricmp(arg.c_str(), "off") != 0 && _stricmp(arg.c_str(), "show") != 0;
                const auto r       = compass ? set_compass(hide) : set_arrows(hide);
                if (r < 0)
                    print(sub + " unavailable: " + g_why);
                else
                    print(sub + (hide ? " hidden" : " shown"));
            }
            else if (_stricmp(sub.c_str(), "izzat") == 0)
            {
                const bool on = _stricmp(arg.c_str(), "off") != 0 && _stricmp(arg.c_str(), "show") != 0;
                const auto r  = set_izzat(on);
                print(r < 0 ? "izzat: the gauge's draw call is not where it was (client updated?): /meebhide bytes 221AE3 and send it"
                            : (on ? "izzat bar hidden (drawn outside windows; FFXiMain+221AE3)" : "izzat bar shown"));
            }
            else if (_stricmp(sub.c_str(), "bytes") == 0)
            {
                bytes_command(arg);
            }
            else if (_stricmp(sub.c_str(), "drop") == 0)
            {
                drop_command(args);
            }
            else if (_stricmp(sub.c_str(), "probe") == 0)
            {
                probe_command(args);
            }
            else if (_stricmp(sub.c_str(), "mode") == 0)
            {
                if (_stricmp(arg.c_str(), "hook") == 0)
                {
                    // dev 12-20 in Odyssey: switching to hook mode crashed the game at once. Off until it is understood.
                    print("mode hook is disabled: it crashed the game (12-20). Staying in mode d3d.");
                }
                else if (false)
                {
                    if (hook_prim())
                    {
                        g_hookMode = true;
                        print("mode hook: the game's draw primitive is skipped");
                    }
                    else
                        print("mode hook unavailable: " + g_why);
                }
                else
                {
                    g_hookMode = false;
                    print("mode d3d: Ashita's DrawPrimitiveUP callback blocks the draw");
                }
            }
            else
            {
                std::string names;
                ::AcquireSRWLockShared(&g_lock);
                for (uint32_t i = 0; i < g_hiddenCount; ++i)
                    names += " " + strip_spaces(std::string(g_hidden[i] + 8, 8).c_str());
                ::ReleaseSRWLockShared(&g_lock);
                print(std::string(g_menuDraw.target ? "active" : ("not active: " + (g_why.empty() ? std::string("waiting for first frame") : g_why))) +
                      " | " + (g_enabled ? "on" : "off") + " | mode " + (g_hookMode ? "hook" : "d3d") + " | hidden:" + (names.empty() ? " none" : names) +
                      " | compass " + (g_hideCompass ? "hidden" : "shown") + " | arrows " + (g_hideArrows ? "hidden" : "shown"));
                print("commands: /meebhide [status|add <name>|remove <name>|clear|on|off|compass on|off|arrows on|off|mode d3d|probe draw ...|drop ...|izzat on|off|bytes <offset>]");
            }
            return true;
        }
        return false;
    }
};

// -------------------------------------------------------------------------------------------------------------------
// Exports, named undecorated by meebhide.def: Ashita's three, and MeebUI's C API (cdecl).
// -------------------------------------------------------------------------------------------------------------------
extern "C"
{
    IPlugin* __stdcall expCreatePlugin(const char* args)
    {
        UNREFERENCED_PARAMETER(args);
        return new MeebHide();
    }
    void __stdcall expDestroyPlugin(void* instance)
    {
        delete static_cast<MeebHide*>(instance);
    }
    double __stdcall expGetInterfaceVersion(void)
    {
        return ASHITA_INTERFACE_VERSION;
    }

    // This C API's version: 2 adds meebhide_compass / meebhide_arrows; 3 adds meebhide_izzat.
    int32_t __cdecl meebhide_abi(void) { return 3; }
    // 1 while the menu_draw hook is in and hiding is on.
    int32_t __cdecl meebhide_ready(void) { return (g_menuDraw.target && g_enabled) ? 1 : 0; }
    // Hide (1) or show (0) a window by its 8-character id. 1 changed, 0 already so, -1 bad name, -2 list full.
    int32_t __cdecl meebhide_set(const char* name, int32_t hidden) { return set_hidden(name, hidden != 0); }
    // Show every window.
    void __cdecl meebhide_clear(void) { clear_hidden(); }
    // Hide (1) or show (0) the compass / the target arrows. 1 done, -1 unavailable (/meebhide says why).
    int32_t __cdecl meebhide_compass(int32_t hidden) { return set_compass(hidden != 0); }
    int32_t __cdecl meebhide_arrows(int32_t hidden) { return set_arrows(hidden != 0); }
    // Hide (1) or show (0) the Odyssey Izzat bar (drawn outside every window). 1 done, -1 not found (client patched?).
    int32_t __cdecl meebhide_izzat(int32_t hidden) { return set_izzat(hidden != 0); }
}
