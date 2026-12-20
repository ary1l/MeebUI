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
#include <cstring>
#include <string>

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
        g_spriteDraw.remove();
        g_compassDraw.remove();
        g_primDraw.remove();
        g_menuDraw.remove();
    }

    // Ashita calls this for a plugin with UseDirect3D; the SDK's IPlugin default returns false, which makes
    // /load fail with "Plugin failed to initialize properly for Direct3D" (dev 12-18).
    bool Direct3DInitialize(IDirect3DDevice8* device) override
    {
        UNREFERENCED_PARAMETER(device);
        return true;
    }

    void Direct3DPresent(const RECT*, const RECT*, HWND, const RGNDATA*) override
    {
        if (!m_Pending)
            return;
        m_Pending = false;
        if (!hook_menu())
            print("not active: " + g_why);
        else if (g_hookMode && !hook_prim())
            print("mode hook unavailable (" + g_why + "), using mode d3d");
    }

    bool Direct3DDrawPrimitiveUP(D3DPRIMITIVETYPE, UINT, CONST void*, UINT) override
    {
        return !g_hookMode && drop_now();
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
                print("commands: /meebhide [status|add <name>|remove <name>|clear|on|off|compass on|off|arrows on|off|mode d3d|mode hook]");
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

    // This C API's version: 2 adds meebhide_compass / meebhide_arrows.
    int32_t __cdecl meebhide_abi(void) { return 2; }
    // 1 while the menu_draw hook is in and hiding is on.
    int32_t __cdecl meebhide_ready(void) { return (g_menuDraw.target && g_enabled) ? 1 : 0; }
    // Hide (1) or show (0) a window by its 8-character id. 1 changed, 0 already so, -1 bad name, -2 list full.
    int32_t __cdecl meebhide_set(const char* name, int32_t hidden) { return set_hidden(name, hidden != 0); }
    // Show every window.
    void __cdecl meebhide_clear(void) { clear_hidden(); }
    // Hide (1) or show (0) the compass / the target arrows. 1 done, -1 unavailable (/meebhide says why).
    int32_t __cdecl meebhide_compass(int32_t hidden) { return set_compass(hidden != 0); }
    int32_t __cdecl meebhide_arrows(int32_t hidden) { return set_arrows(hidden != 0); }
}
