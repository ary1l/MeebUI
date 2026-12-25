# Settings

[← Back to the README](../README.md)

`/meebui` opens Settings; changes save per character as you make them. Hover a page's name to outline its part on
screen, and hover an option to see what it does. Numbers: type one or use - and +; right-click the box for the default.

The first time on a PC, a short *Welcome* window helps with colours, text size and moving the party list. Delete
`config/addons/meebui/welcome.txt` to see it again.

## Files

Per character, `Ashita/config/addons/meebui/<Name>_<id>/` (before login: `.../meebui/defaults/`):

| File | Module |
|---|---|
| `settings.lua` | party list |
| `bar.lua` | target bar, look, and which parts are on |
| `ring.lua` | rings and GEO |
| `aaev.lua` | AAEV |
| `minimap.lua` | minimap |
| `hotbar.lua` | hotbars |
| `roe.lua` | RoE profiles |
| `vanish.lua` | Vanish |
| `autojoin.lua` | Autojoin |
| `tourist.lua` | Tourist |
| `hivemind.lua` | Hivemind |
| `meebchat.lua` | meebChat |
| `zonelines.lua` | ZoneLines |
| `chatlog\` | battle log (SimpleLog's files) |

For every character on this PC, in `Ashita/config/addons/meebui/`, once you pick one: `allfont.lua` (every window's font, Settings
> Look & game UI > Look > Font), `chatfont.lua` (meebChat's own, Settings > meebChat > Window > Font) and `barfont.lua`
(the target bar's own, Settings > Target bar > Target > Font). meebChat and the target bar use every window's font until
they have their own. Delete one, or `/meebui font reset`, for the default font.

## Starter settings

A new character's files start from MeebUI's defaults with the **starter** laid over them: one player's own settings,
scaled to your screen. A character that already has its files keeps them.

- **Where:** `Ashita/config/addons/meebui/starter.lua` when there is one, else `starter.lua` in the addon folder
  (shipped with MeebUI).
- **Make one:** `/meebui starter save` on the character whose settings you want to share. It writes
  `config/addons/meebui/starter.lua`: the screen size, the settings that differ from MeebUI's defaults, every window
  position and the UI scale. Left out (each character keeps its own): map zooms per zone, the import flags, Sortie
  index fixes, *pool mine*, low-fi mode and the crew port. New characters on that PC start with it at once; to share
  it, put the file in the other player's `addons/meebui` folder.
- **Scaled to your screen:** MeebUI takes the same share of your screen's height as on the saved screen, and
  windows keep to the side they were on.
- **Use it on a character that has files:** `/meebui starter apply`. Its old files are copied to
  `<Name>_<id>/backup/` first.
- `/meebui starter`: the starter in use, the screen it was saved on and its scale on this screen.

## Imports

Once per character, the first time each file is created:

| Into | Read from (first found) |
|---|---|
| `bar.lua` | `config/addons/targethud/<char>/bar.lua`, else `config/addons/targetbar/<char>/settings.lua` |
| `ring.lua` | `config/addons/targethud/<char>/ring.lua`, else `config/addons/targetring/<char>/settings.lua` |
| `aaev.lua` | `config/addons/targethud/<char>/aaev.lua`, else `addons/aaev/aaev_settings.lua`, `aaev_saved.lua`, `aaev_positions.lua` (also turns AAEV on) |

Only keys that exist in MeebUI with the same type are copied. The old files are not changed.

## Colour presets

Look tab (Look & game UI page): a dropdown of the presets, each with its colours, between < and > to step through them.

| Preset | Feel |
|---|---|
| **Vivid** (default) | saturated green HP, blue MP, purple TP, blue rounds |
| **Ocean** | aqua HP, blue MP, teal rounds |
| **Abyss** | deep: teal HP, indigo MP, magenta TP, blue-to-pink rounds |
| **Moss** | earthy: olive HP, sage MP, tan TP, green rounds |
| **Royal** | gold HP, purple TP, purple-to-gold rounds |
| **Dusk** | soft: sand HP, sky MP, lavender TP, muted rounds |
| **Nord** | arctic pastels: sage HP, frost blue MP, purple TP |
| **Dracula** | green HP, cyan MP, purple / pink TP |
| **Onyx** | black-window pastels: mint HP, pale blue MP, lavender TP |
| **Sunset** | golden HP, purple MP, pink-orange TP, purple-to-gold rounds |
| **Galaxy** | deep space: lilac HP, violet MP, starlight TP |
| **Gems** | emerald HP, sapphire MP, ruby TP, gem rounds |
| **Blood Moon** | silver HP, dusk-blue MP, blood-red TP and rounds (softer reds) |
| **Classic** | the old targetbar / meebUI / AAEV colours |
| **Meeble** | Adoulin's Meebles: sage HP, rose MP, plum TP |
| **Daifuku** | Grape Daifuku: green HP, grape MP and TP, gold rounds |

The same presets as MeebSwap and its app (there, Onyx, Meeble and Daifuku also colour the windows' backgrounds). A preset that was taken out opens as the closest kept one (Ember and Desert as Sunset, Synth and Toxic as Dracula, Aurora as Ocean, Frost as Nord, Sakura and Candy as Dusk, Citrus as Vivid, Matrix and Gameboy as Moss, Duality as Abyss, Vaporwave as Galaxy, Crystal as Gems, Mono, Retro, Mocha and Obsidian as Onyx).

Try them in game without the window: `/meebui look next`, `/meebui look prev`, `/meebui look <preset>`.

Applies to the target, cast and menu bars, the party list and the AAEV chart (AAEV > Layout > *MeebUI colours* off
keeps AAEV's own).

![The Look tab (Look & game UI page) in game: presets with their colours, bar look, panels](look_tab.png)

## Bar look

Look tab (Look & game UI page), *Bar look*: three choices, with any colour preset.

![Texture (rows) x shape (columns), and Soft with a frame](styles.png)

| Choice | Options |
|---|---|
| **Shape** | Soft (default): rounded, light upper band, top highlight, dark bottom edge · Flat: square, plain · Glass: rounded, strong shine on the top half, darker bottom half |
| **Texture** | None · Segmented: 10 blocks · Striped: thin dark ribs · Quarters: marks at 25 / 50 / 75% · Scanline: dark line every 2px · Fade: darkest at the start of the bar, clearing toward the end |
| **Frame** | on: hollow 1px outline in the fill colour, fill inset 2px |

Applies to the target, cast, menu and party bars; the AAEV chart keeps its own bars.

## Panels

Look tab (Look & game UI page), *Panels*: the plates behind the target, cast, JA and menu panels and the AAEV chart.

![Tinted, Dark, Clear, Framed](panels.png)

| Style | Plate |
|---|---|
| **Tinted** (default) | dark plate tinted by target kind |
| **Dark** | one dark plate for every kind |
| **Clear** | faint neutral plate (no kind tint); the kind stripe stays |
| **Framed** | tinted, with a 1px frame in the kind colour |

*Opacity* (0.25 - 2) scales the plate. *Kind stripe* turns the coloured stripe on or off.

### UI scale

*Scale* (0.5 - 3, Look tab (Look & game UI page), or `/meebui scale`) sizes every MeebUI window and its text. Party lists keep their own
scale on top of it. *1x* resets.

## Shorthand

*Settings > Shorthand* edits the settings file of Thorny's Shorthand plugin. Shorthand stays its own plugin
(`/load shorthand`); this page only edits its file.

- **File:** the one Shorthand loads: `config/Shorthand/<Character>.xml` when there is one, else
  `config/Shorthand/default.xml`. MeebUI never makes either.
- **Settings:** Shorthand's switches (packet weaponskills, gear check, Impact, Honor March, Aria of Passion, Dispelga,
  debug).
- **Shortcuts:** search by name, command or id; add, change or remove names and commands; add an item, ability, spell
  or weaponskill that is not in the file yet. A *name* is an extra name (`//heal`); a *command* replaces the whole
  typed command (`/castcure Name`).
- **Warnings:** a name or command used for two actions, ids Shorthand turns down, empty values.
- **Save:** the old file goes to `config/addons/meebui/shorthand_backups/` (newest 20 kept), then the file is saved
  and `/shh reload` is sent. Comments, spacing and tags Shorthand doesn't read stay as they are.
