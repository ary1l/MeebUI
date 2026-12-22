# meebhide

An Ashita v4 plugin that truly hides the game's own windows for MeebUI: the window stops drawing (its frame and
every part, which the visibility bytes MeebUI writes leave behind: the main menu's edge lines at the right of the
screen, Equipment's slot boxes) and stops taking mouse clicks. The window still runs as the game wants: it opens,
closes and takes keys exactly as if shown.

Ported from [genoxd/ffxi_hide_ui](https://github.com/genoxd/ffxi_hide_ui) (0BSD), a Windower 4 library:

- a 5-byte detour on the game's per-window draw (hideui's `menu_draw` signature) marks when a hidden window draws;
- that window's draw calls are dropped: by default through Ashita's own `Direct3DDrawPrimitiveUP` plugin callback
  (`mode d3d`), or with hideui's own second detour on the game's draw primitive (`mode hook`);
- the window's mouse byte (+0x77, hideui's `kMenuMouse`) is 0 while hidden and put back after.

Without the plugin MeebUI works as before. With it loaded, every game window MeebUI hides (`U.game_windows_vis` in
`modules/ui.lua`) is also hidden by the plugin.

## Get the DLL

Each push that changes `plugin/meebhide/` builds it on GitHub (workflow `meebhide`, MSVC, 32-bit). On GitHub:
Actions > meebhide > the newest run > Artifacts > `meebhide` (a zip holding `meebhide.dll`). The workflow can also be
run by hand there (Run workflow).

Build it yourself (Visual Studio 2022 with C++, CMake 3.20+):

```
git clone https://github.com/AshitaXI/Ashita-v4beta.git
cmake -S plugin/meebhide -B build -A Win32 -DASHITA_SDK=<path>/Ashita-v4beta/plugins/sdk
cmake --build build --config Release
```

Output: `build/Release/meebhide.dll`.

## Use

Put `meebhide.dll` in Ashita's `plugins/` folder, then in game `/load meebhide` (or add `/load meebhide` to the
startup script). MeebUI picks it up by itself.

The DLL is built against the newest Ashita v4 SDK. If `/load meebhide` says the plugin can't load, update Ashita
first.

Worth checking in game: hideui also hooks the game's mouse mode and menu input for hidden prompts; meebhide only turns
off the window's mouse byte. A hidden window that takes the pointer may still switch the cursor out of world mode.

```
/meebhide                 status: active or why not, on/off, mode, hidden windows
/meebhide add <name>      hide a window by its id (menuwind, equip, logwindo...; /mchat probe lists open ones)
/meebhide remove <name>   show it again
/meebhide clear           show every window
/meebhide off | on        stop / start hiding (kill switch)
/meebhide compass on|off  hide / show the compass (off until asked)
/meebhide arrows on|off   hide / show the target arrows (off until asked)
/meebhide mode hook       disabled (crashed the game 12-20); prints a note and stays in mode d3d
/meebhide mode d3d        the default: Ashita's DrawPrimitiveUP callback drops a hidden window's draws
/meebhide probe draw [x y w h | mouse [radius] | all] [frames N] [novb]
                          read-only draw probe (below); /meebhide probe stop cancels, /meebhide probe = state
/unload meebhide          everything back as the game had it
```

## Draw probe (read-only)

For something the game draws outside any window meebhide can hide (the Odyssey Izzat bar), `/meebhide probe draw`
notes every draw call of the next frame (or `frames N`, up to 10) that reaches Ashita's four device draw callbacks
(DrawPrimitive, DrawIndexedPrimitive, DrawPrimitiveUP, DrawIndexedPrimitiveUP). Nothing is skipped or changed, and
no game code is patched for it. The file is `config\addons\meebui\drawprobe.txt` under Ashita's folder:

- draws whose vertices touch the rect, in draw order: call type, primitive type and count, vertex count, stride,
  FVF, screen box (back-buffer pixels), texture (pointer, size, format), render target, the window meebhide saw
  drawing (if inside a window's draw), whether meebhide blocks it, FFXiMain return addresses found on the stack
  (nearest first) and the plain back trace;
- every draw of the probe grouped by call type + first FFXiMain return address + window, with counts and a box.

Rect: default 0,0 to 800,320 (top left); `x y w h` (or `x,y,w,h`) in back-buffer pixels; `mouse [radius]` (24 by
default) around the pointer, scaled from the window to the back buffer; `all` for the whole screen. `novb` skips
reading vertex buffers (DrawPrimitive / DrawIndexedPrimitive boxes then show `-`) in case locking one misbehaves.

## Drop rules (opt-in, not saved)

For something the game draws outside every window (the Odyssey Izzat bar: screen-space DrawPrimitiveUP sprites
outside any menu_draw, found with the draw probe). Only screen-space DrawPrimitiveUP outside every window is looked
at; none by default, and `/unload meebhide` or `drop clear` ends them.

```
/meebhide drop                     list the rules
/meebhide drop <offset>            drop draws with FFXiMain.dll+<offset> (hex) among the return addresses on the stack
/meebhide drop remove <offset>     remove one
/meebhide drop rect x y w h        drop draws whose whole box lies inside the rect (back-buffer pixels)
/meebhide drop rect off            rect rule off
/meebhide drop clear               every rule off
/meebhide izzat on|off             the Odyssey Izzat bar (FFXiMain+221AE3 on the stack; MeebUI's gauge hiding uses it)
/meebhide bytes <offset>           48 bytes before and 16 after FFXiMain+<offset> (to build a signature)
```

The probe lists up to 32 return addresses per draw and marks dropped draws `drop 1`.

## C API (for LuaJIT FFI)

Undecorated cdecl exports (`meebhide.def`):

| export | does |
|---|---|
| `int32_t meebhide_abi(void)` | 3 (2 before izzat, 1 before compass and arrows) |
| `int32_t meebhide_ready(void)` | 1 while the draw hook is in and hiding is on |
| `int32_t meebhide_set(const char* name, int32_t hidden)` | 1 changed, 0 already so, -1 bad name, -2 list full (64) |
| `void meebhide_clear(void)` | show every window |
| `int32_t meebhide_compass(int32_t hidden)` | 1 done, -1 unavailable (`/meebhide` says why) |
| `int32_t meebhide_arrows(int32_t hidden)` | 1 done, -1 unavailable |
| `int32_t meebhide_izzat(int32_t hidden)` | 1 done, -1 its draw call is not where it was (client patched?) |

A name is the window's 8-character id (the part after `menu    ` in its resource key); trailing spaces don't matter.
Hidden by name: every instance, until shown again.
