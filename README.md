# MeebUI

One HUD for FFXI on **Ashita v4**, saved per character.

![In game: target bar, AAEV strip, party list, GEO bubble and member rings; the bar at the top is MeebSwap's](docs/meebui.png)

## Features

- **Party list** ([details](docs/party.md)): party and alliances, HP / MP / TP, buffs, recasts on hover.
- **Target bar** ([details](docs/bar.md)): target, sub-target, pet; mob debuffs with timers, TH, skillchain window.
- **Treasure pool**, **Sortie radar**, **Minimap** ([details](docs/minimap.md)) with the Vana'diel clock and weather.
- **Rings, cursor, GEO bubbles** ([details](docs/ring.md)) and **AAEV**, an auto-attack chart ([details](docs/aaev.md)).
- **Hotbars** ([details](docs/hotbars.md)): keyboard and controller, recasts, skillchain hints.
- **meebChat:** chat window with tabs, battle log, colours and saved logs (`/mchat`).
- **Look** ([details](docs/settings.md)): colour presets, shapes, UI scale; can hide the game's own frames.

Built in (off until ticked in Settings; unload the old addon if you had it):

| Part | Command | Replaces |
|---|---|---|
| Battle log | `/bmod` | simplelog |
| RoE | `/roe` | roe |
| Einherjar | `/ejenter` `/ejlamps` `/ejexit` | einherjar |
| Vanish | `/vanish` | vanish |
| Autojoin | `/autojoin` | autojoin |
| Hivemind | `/hm` | hivemind |
| Tourist | `/tourist` | tourist |
| ZoneLines | `/zl` | zonelines |
| Job Change | `/jc war/nin` | jobchange |

Also replaces targethud and customtarget.

## Install

1. Put this repository in `Ashita/addons/meebui/` (keep `libs/gdifonts`).
2. `/addon load meebui`, then `/meebui` (or `/mui`) for Settings.
3. Updates and pictures: the MeebSuite app (from [MeebSwap](https://github.com/ary1l/meebSwap)). Without it, copy the
   newest [release](https://github.com/ary1l/MeebUI/releases) over `addons/meebui/` and take the
   [assets zip](https://github.com/ary1l/MeebUI/archive/refs/heads/assets.zip) into `addons/meebui/assets/`.

meebhide plugin (optional, off by default): MeebUI ships a small Ashita plugin that makes the game windows a meeb
menu replaces stop drawing and stop taking clicks. Turn on Settings > Look & game UI > meeb menus > "Load the meebhide
plugin" (or `/mui meebhide on`): MeebUI copies it to `Ashita/plugins/` and loads it. To have it from the start of every
game, add `/load meebhide` to your Ashita boot script (`scripts/default.txt` unless your launcher profile names
another), next to the other `/load` lines. It needs a recent Ashita v4.

Coming from goomui: your settings carry over on first load (`/meebui carryover` repeats it), and an old
`/addon load goomui` is switched to MeebUI.

## Commands

`/meebui` settings · `/meebui move` move windows · `/meebui bug` report a bug · [all commands](docs/commands.md) ·
[settings and files](docs/settings.md)

## Troubleshooting

| Problem | Check |
|---|---|
| Unloads with an error | an old file is still in `addons/meebui/` |
| `EXCEPTION_ACCESS_VIOLATION` | `/addon load meebui` prints the step that crashed: report it |
| "... off until reload" | only that part stopped; report the lines printed with it |
| Two party lists / none | unload the other party list addon / `/meebui setup` |

**Report a bug:** `/meebui bug`. Sent: version, zone, job, what's on, errors since load. No names or email.

## Credits

- **Party list:** Tylas (XivParty, MIT); Tirem (Ashita port; hide-UI signatures with Velyn)
- **Target bar:** aryl (targetbar). **Rings:** Broguypal (targetring). **Cursor:** Jyouya (customtarget)
- **Sortie radar:** Psyn (sortieradar). **AAEV:** darkewaffle
- **Minimap:** XIUI+ (Team-XIUI, GPL-3.0-or-later) research; map art Remapster (AkadenTK, CC BY-SA 4.0:
  `assets/minimap`, see NOTICES.txt there); drawn maps: Xenonsmurf's FFXI Navmesh Builder (GPL-3.0, after Vulture's dat.cs)
- **Sheol / Odyssey:** Marian Arlt, Deridjian (sheolhelper, BSD-3-Clause): floor pictures (`assets/sheol`, see NOTICES.txt
  there), placed with LandSandBoat's zone meshes (InoUno's ximeshes); resistances (data and notice in `modules/sheol.lua`)
- **Debuffs:** XIUI (GPL-3.0; from mousseng's XITools): `modules/debuffs.lua`, `mobdebuff.lua`, `mobdebuff_data.lua`
- **Battle log:** Byrth (Battlemod), Spike2D (SimpleLog, MIT: `modules/chatlog/LICENSE`)
- **RoE:** Cair, Commandobill (roe, MIT); Thorny (objective names)
- **Vanish:** Broguypal (vanish, BSD-3-Clause; notice in `modules/vanish.lua`)
- **Hivemind:** Broguypal (hivemind, BSD-3-Clause; notice in `modules/hivemind.lua`)
- **Job Change:** Sammeh and Akaden (Windower JobChange, BSD; notice in `modules/jobchange.lua`), ported to Ashita
- **ZoneLines:** SQLCommit (zonelines, MIT, `modules/zl/LICENSE`); its labels use Thorny's gdifonts (`modules/zl/gdifonts`)
- **Tourist:** Bryenne [Sylph] (tourist; zoning lookup by Kenshi), ported with her permission; its data files keep their own terms (`modules/tourist_zonelines.lua`, `modules/tourist_subtitles.lua`)
- **Title names:** Windower Resources (BSD; notice in `modules/titles_data.lua`)
- **Game windows:** XIUI+ (native window table), sruon (Ashita4-MenuManager, MIT), genoxd (ffxi_hide_ui) research
- **Custom hotbar icons:** @hulnivar (`assets/icons/custom`)
- **Status icons:** Heals (statustimers). **Spell cost box:** CowXIUI (cowrevenge), UIBegone (DragoHorse) research
- **Ashita:** atom0s (XiPackets, SDK; recast, equipmon, crosshair, hideparty, status icon patterns); Thorny (gdifonts,
  LuAshitacast lookups, AbsorbMonitor for the Absorb-TP row)
