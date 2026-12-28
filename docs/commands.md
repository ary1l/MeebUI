# Commands

[← Back to the README](../README.md)

`/meebui` and `/mui` are the same command. `/mui help` opens the list in game (`/mui help focus` searches it, `/mui help chat` prints it). In game, each tile on Settings > Home shows its page's main command, and hovering the tile lists the rest.

## General

| Command | Does |
|---|---|
| `/meebui` | settings window |
| `/meebui help [word]` | the Commands page, searched for the word; `/meebui help chat` prints the list in chat |
| `/meebui look` | current colour preset and bar look |
| `/meebui bug` | report a bug (also the bug in Settings' header): say what happened, **Send report to dev**. Sends version, zone and job, what's on, errors since load (**What gets sent** shows it). No GitHub account or email |
| `/meebui look next\|prev\|<preset>` | colour preset |
| `/meebui look shape soft\|flat\|glass` | bar shape |
| `/meebui look texture none\|segmented\|striped\|quarters\|scanline\|fade` | bar texture |
| `/meebui look frame [on\|off]` | bar frame (no word flips it) |
| `/meebui look panel tinted\|dark\|clear\|framed` | panel backgrounds |
| `/meebui look opacity <0.25-2>` | panel opacity |
| `/meebui look set <preset> <shape> <texture> <frame on\|off> <panel> <opacity>` | all at once (what *Apply look to all characters* sends) |
| `/meebui scale <0.5-3>` | UI scale: text and sizes of every MeebUI window (small / high-DPI screens) |
| `/meebui font` | which fonts are picked; `/meebui font reset` puts every window back to the default font (reloads MeebUI), `reset all` meebChat's and the target bar's own too. Pick one: Settings > Look & game UI > Look > Font |
| `/meebui applyall` | this character's settings (all but Hotbars) to every character; boxes logged in reload (MultiSend). Some characters or parts only: Settings > Your characters |
| `/meebui starter` | the starter settings in use (file, the screen it was saved on, the scale on this screen) |
| `/meebui starter save` | save this character's settings as the starter: `config/addons/meebui/starter.lua` ([details](settings.md#starter-settings)) |
| `/meebui starter apply` | put the starter on this character (old files kept in its `backup` folder) |

## Party list

| Command | Does |
|---|---|
| `/meebui setup` | drag boxes + list options; again (or *Done: save positions*, or closing Settings) saves |
| `/meebui move` | Move windows: unlocks every MeebUI window (target bar, timers, party list, hotbars, minimap); a dragged window snaps to the others' edges and the screen's (hold Shift: no snap). Again (or *Done moving windows* on Settings > Home, or closing Settings) ends it. MeebSwap's gear grid (`/meeb grid`) joins in: drag its yellow outline and it snaps and attaches like the others (the grid moves there when you let go); moving the grid in MeebSwap itself detaches it. Other addons' windows can't be snapped to: Ashita's ImGui has no call that reads them |
| `/meebui lowfi` | text-only mode for this character |
| `/meebui crew` | crew link: receive port, boxes seen |
| `/meebui clock` | meeb clock on / off: Vana'diel time, day and weather (also *the Look & game UI page*, where the game's compass and clock can be hidden) |
| `/meebui clock lines` | meeb clock on one line or three |
| `/meebui bt` | (dev / alpha builds only) buff timers: learned lengths, tracked gains per member (`?` = unknown, `*` = caster seen) |
| `/meebui actbar` | (alpha, untested) meeb action bar: your spell, item, weapon skill or ability with its target, a fill and then done / damage / interrupted; hides the game's cast bar while on. `/meebui actbar game|ja|party|target|focus` turns one part on or off (the game's cast bar hidden, abilities shown, small bars on the party list, target bar, focus panel) |
| `/meebui tdebug` | (dev / alpha builds only) target / sub-target values per party row (for a missing `>` / highlight) |
| `/meebui tinfo` | (dev / alpha builds only) what the target bar reads for your current target and sub-target (for a target it does not show) |

## Sortie radar

| Command | Does |
|---|---|
| `/meebui sortie` | Sortie radar on / off (also *Odyssey, Sortie, Pool* page) |
| `/meebui sortie on\|off` | the same, explicit |
| `/meebui sortie <A-H\|boss>` | set the sector by hand (the warps set it on their own) |
| `/meebui sortie index <A-H> <nm\|bitzer> <n>` | this character's index for that NM / Bitzer (Bitzer: E-H) |
| `/meebui sortie index <A-H> <nm\|bitzer> reset` | back to the built-in index |
| `/meebui sortie where` | your position, the sector and the nearest warp spot (to report a wrong sector) |

## Minimap

| Command | Does |
|---|---|
| `/meebui map` | minimap on / off (also Settings > Minimap) |
| `/meebui map on\|off` | the same, explicit |
| `/meebui map zoom <1-8>` | zoom for this zone (the mouse wheel over the map does the same) |
| `/meebui map size <120-600>` | view size, px |
| `/meebui map edges map\|off` | grid edge: the map's own border / none |
| `/meebui map floors on\|off` | ask the game which floor you are on (zones with several maps) |
| `/meebui map drawn on\|off` | draw the floor from the zone's mesh where the client has no map |
| `/meebui map art on\|off` | Remapster's full colour art for the older 8-bit maps |
| `/meebui map sheol on\|off` | Odyssey's Sheol A / B / C: sheolhelper's floor pictures |
| `/meebui map lock` | lock / unlock dragging |
| `/meebui map reload` | load the map images again (after changing a pack or your own images) |
| `/meebui map info` | what was found for this zone: maps, floor, files |

## Treasure pool

| Command | Does |
|---|---|
| `/meebui pool` | treasure pool on / off (also *Odyssey, Sortie, Pool* page) |
| `/meebui pool open` | show / hide the window (same as clicking the summary) |
| `/meebui pool dock` | summary by the party list on / off (off: the window alone) |
| `/meebui pool demo` | sample items, to place it (drag the window; buttons send nothing in the demo) |
| `/meebui pool mine` | lot every item this character has not passed; your other characters pass them once the lot lands (MultiSend) |
| `/meebui pool mine <item>` | the same, for items whose name contains `<item>` |
| `/meebui pool mine on\|off` | every lot on this character (game menu or pool window) does that (also *Odyssey, Sortie, Pool* page) |
| `/meebui pool trace` | chat lines for every lot / pass sent (the game's own menu and meeb's: pool slot, inventory slot byte) and the server's answer (0x0D3, message packets); again: off |
| `/meebui pool passfor ...` | internal: what the lotting character's `/mso` runs on the others |

## Rings and GEO

| Command | Does |
|---|---|
| `/meebui ring` | ring status |
| `/meebui ring on\|off\|arrow\|runes\|fade\|flip\|under` | toggles (`under`: rings under the game UI and windows) |
| `/meebui ring cuts` | test: tints the MeebUI window boxes rings stay out of red, and lists them |
| `/meebui ring hide [clear]` | boxes over game windows (chat log) that rings stay out of: drag them, then Done; `clear` removes them |
| `/meebui ring hide log` | rings stay out of the game's chat logs at their live size: on / off (on by default) |
| `/meebui ring scale <n>` \| `slices <n>` | size / smoothness |
| `/meebui ring range on\|off\|geo\|hitbox` | range fill toggles |
| `/meebui ring range base <n>` \| `fill <n>` | range in yalms / fill strength |
| `/meebui geo [on\|off\|buffs\|cure\|bubble\|clear]` | GEO bubble rings |
| `/meebui geo radius\|cap\|scan\|slices <n>` | bubble radius, max rings, scan radius, slices |

## Nameplates

| Command | What it does |
|---|---|
| `/meebui plates` | (alpha, untested) nameplates over enemies on / off: name, HP, debuffs, buffs and the action over each enemy, sized to it (*Nameplates* page) |
| `/meebui plates target\|engaged\|all` | on your target only, on your target and enemies fighting your group, or on every enemy in range |
| `/meebui plates up 5` / `down 5` | move them, in pixels; `beside` / `above` / `under`: where the icons go |
| `/meebui plates name` | whose names: meeb's, with the game's hidden for those that have a plate, or the game's own (or the Nameplate plugin's), with meeb's bar, icons and casts at them |
| `/meebui plates bysize` | plates as big as each enemy looks, or all the same |
| `/meebui plates percent\|debuffs\|buffs\|times\|action\|distance\|border` | one part on / off |
| `/meebui plates cost` | how many show and what they take per frame; `demo`: sample icons on every plate; `probe`: what was read for your target, to report a plate that sits wrong |
| `/meebui plates party always\|hurt\|target\|off` | plates on your party and alliance: all, only hurt (under 75 % HP) or targeted, only your target, none |
| `/meebui plates players off\|target\|all` | plates on other players; `trusts` (trusts and pets) the same; `npcs off\|target\|all` |
| `/meebui plates hp engaged\|target\|all\|off` | the HP bar on enemies: your target and those fighting your group, only your target, all, none |
| `/meebui plates fade` | with an enemy targeted, the other enemies' plates smaller and fainter |
| `/meebui plates partyhp always\|hurt\|target\|off` | on you, your party and its trusts; `pethp` on pets; `othershp`: everyone else with a plate, not only your target |
| `/meebui plates me` | a plate for yourself too |
| `/meebui plates bazaar` / `linkshell` | the word Bazaar on the plate of a player who has one (on; the game's own names keep the game's bag), or the game's linkshell pearl before players' names (off, meeb's names) |
| `/meebui plates stars` | the three stars over a player whose job is mastered (off: hidden on the game's names too) |
| `/meebui plates names big\|small` | meeb's names close to the game's, or small and plain in meeb's colours; one by one: `100` (size in %), `wide` / `close` letters, `thin` / `thick` outline, `game` / `meeb` colours |
| `/meebui plates crowds` | plates that touch get slim and move a little off each other (on), or lie on each other at full size (off) |
| `/meebui plates partyaction` | what your party and alliance cast or use, on their plates |
| `/meebui plates luopans` | a plate on other players' luopans too (your own always has one) |

## Combat sounds

| Command | What it does |
|---|---|
| `/meebui sounds` | opens the *Combat sounds* page: a sound for weapon skills, critical hits, magic bursts, KOs and more, each with its own on/off, sound and whose (all off at first) |

## Target cursor

| Command | Does |
|---|---|
| `/meebui cursor [on\|off]` | target cursor (no word: toggle) |
| `/meebui cursor style gem\|flat\|hollow\|crystal` | the cursor's shape |
| `/meebui cursor color\|sub <colour>` | cursor / sub-target colour (`white`, `kind`, `mp`, `tp`, ...; a wrong name lists them) |
| `/meebui cursor size <n>` | how big the cursor is, 0.5 to 3 |
| `/meebui cursor lift <px>` | how much higher over players, 0-40 (clears their master level stars) |
| `/meebui cursor float\|spin [on\|off]` | drift up and down / turn the crystal (no word: toggle) |
| `/meebui cursor set <on\|off> <style> <colour> <sub> <size> <float> <spin> [lift]` | all at once (what *Apply cursor to all characters* sends) |

## AAEV

| Command | Does |
|---|---|
| `/meebui aaev on\|off` | enable / disable (off = no packet parsing) |
| `/meebui aaev` | show / hide the chart |
| `/meebui aaev show\|hide` | force shown / hidden |
| `/meebui aaev demo` | sample data |
| `/meebui aaev lock\|unlock` | drag charts (Free position; under chat / under bar follow their spot) |
| `/meebui aaev simple\|full` | uniform squares / damage-scaled bars |
| `/meebui aaev bars <n>` | bars kept |
| `/meebui aaev delay <n>` \| `autohide` \| `always` | hiding after disengage |
| `/meebui aaev zone` \| `zonereset` | zone accuracy / reset it |
| `/meebui aaev config` \| `reload` \| `help` | settings page / reload settings / help |

## Hotbars

How they work: [Hotbars](hotbars.md).

| Command | Does |
|---|---|
| `/meebui hb lib` | bind window: click a slot, then an action (or drag an action onto any slot) |
| `/meebui hb keys` | a bar's keybinds: red = two MeebUI slots on one key, amber = bound in Ashita by something else |
| `/meebui hb off [bar id\|name]` | turn every bar off, or one (slots kept, keys back to the game) |
| `/meebui hb on [bar id\|name]` | turn on what was turned off last, or one bar |
| `/meebui hb setup [bar id\|name]` | the box on a bar: move and resize, add actions, turn it off |
| `/meebui hb stop` | stop running macros |
| `/meebui hb undo` | undo the last change to slots and macros (30 steps) |
| `/meebui hb pal` | the Palettes window: use, make, rename, copy, delete, put back |
| `/meebui hb pal <bar id\|name> next\|prev\|last\|<palette>` | change palette |
| `/meebui hb share copy` / `paste [drop]` | copy this job's layout as text / put a copied one in (`drop`: leave out what this character can't use; one undo step) |
| `/meebui hb import thotbar\|tcrossbar` | this character's tHotBar / tCrossBar bindings onto MeebUI's slots (replaces them; one undo step) |
| `/meebui hb <bar id> <slot>` | press a slot |

## Einherjar

In Hazhalm Testing Grounds, near the Entry Gate (5 yalms, or target it). Every box with MeebUI takes a Glowing Lamp
trade from an alliance member by itself.

| Command | |
|---|---|
| `/ejenter <chamber>` | reserve it with the Smoldering Lamp (`ort`, or 1-9), hand a Glowing Lamp to every alliance member within 6 yalms, then you enter and your boxes follow (MultiSend) |
| `/ejenter` | enter the chamber on your Glowing Lamp |
| `/ejlamps` | hand lamps again, only to those this reservation has not given one; then you and your boxes enter |
| `/ejexit` | drop the Glowing Lamp, which takes you out |

## Battle log

On when Settings > meebChat > Battle log > Use the battle log is ticked (unload the simplelog addon).

| Command | |
|---|---|
| `/bmod` | opens Settings > Battle log |

## RoE

On when Settings > RoE > Use RoE profiles is ticked (unload the roe addon). Progress is the game's points, read when
the game sends the list (open Records of Eminence once after login).

| Command | |
|---|---|
| `/roe` | open the RoE page |
| `/roe add <id or name>` / `/roe rem <id or name>` | set / remove one |
| `/roe addall <words>` / `/roe remall <words>` | every objective with all those words (10 at most) |
| `/roe save <profile>` / `/roe set <profile>` | save what is set / set a profile (making room as its options say) |
| `/roe setids <id> [id ...]` | set these objectives (sent to your other characters by Set on all, through MultiSend) |
| `/roe remall` | remove every set objective (kept ones stay); `/mss /roe remall` does it on every character |
| `/roe unset [profile]` | remove a profile's objectives, or those with no progress |
| `/roe list` / `/roe status` | profile names / what is set |
| `/roe settings <clear\|clearprogress\|clearall> [on\|off]` | the options for setting a profile |
| `/roe blacklist <add\|remove> <id>` | keep list: never removed by clearing |

## meeb Merits

Merits and job points in one window. Changes send what the game's own menus send; job points spent stay spent.

| Command | |
|---|---|
| `/meebui merits` | open or close the window (- / + on a merit, Raise on a job point category, clicked twice) |
| `/meebui merits up <merit> [n]` / `/meebui merits down <merit> [n]` | raise / lower a merit n times (1 at most 50) |
| `/meebui merits jp [job] <job point> [n]` | spend job points on a category n times (job: your main when left out) |
| `/meebui merits stop` | stop a run after the change already sent |
| `/meebui merits auto` | open beside the game's Merit Points and Job Points menus |

Names: any part of the name that fits only one. Anywhere (no Mog House check), while idle, engaged or resting; merits
from main job level 75. A run stops when the game doesn't take a change.

## Vanish

On when Settings > Vanish > Use Vanish is ticked. Hides other players' models on your screen only; nothing is sent. While
the vanish addon is loaded it does nothing (`/addon unload vanish`); the first time, that addon's lists are brought over.

| Command | |
|---|---|
| `/vanish` (or `/van`) | open the Vanish page |
| `/vanish vanish` / `/vanish vanishga` / `/vanish cycle` | hide the blacklist / show only the whitelist (and your party and alliance) / swap |
| `/vanish add <name>` / `/vanish remove <name>` | the active mode's list |
| `/vanish blacklist <add\|remove> <name>` / `/vanish whitelist <add\|remove> <name>` | either list from either mode |
| `/vanish list` / `/vanish clear` | both lists / empty the active mode's list |
| `/vanish off` / `/vanish on` | pause (shows everyone it hid) / resume; picking a mode resumes too |
| `/bind <key> /vanish cycle` | a key that swaps the modes (Ashita's /bind) |

## Autojoin

On when Settings > Autojoin > Use Autojoin is ticked. While the autojoin addon is loaded it does nothing
(`/addon unload autojoin`); the first time, that addon's lists are brought over.

| Command | |
|---|---|
| `/autojoin` (or `/ajoin`) | open or close the Autojoin page |
| `/autojoin mode <join\|decline\|ask>` | invites from anyone not on a list |
| `/autojoin join <name>` / `decline <name>` / `ask <name>` | always do that for them (moves them off the other lists) |
| `/autojoin remove <name>` / `/autojoin list` | take them off / show the lists |

## Tourist

On when Settings > Tourist > Use Tourist is ticked. While the tourist addon is loaded it does nothing
(`/addon unload tourist`). Pictures: `addons/meebui/assets/tourist`, else the tourist addon's own `data` folder.

| Command | |
|---|---|
| `/tourist` | open the Tourist page |
| `/tourist small` / `fadein` / `sd` / `static` | switch that option |
| `/tourist test <zone id>` / `/tourist test` | show that zone's picture / hide it |

## Hivemind

On when Settings > Hivemind > Use Hivemind is ticked, on each character. While the hivemind addon is loaded it does
nothing (`/addon unload hivemind`); characters on the addon and on MeebUI still hear each other.

It passes on tells and both linkshells, not party, say, shout or yell. A line two of your characters both hear shows
once in each window: your own game's when it has it, else the first character's that passed it on. Set it per character.

| Command | |
|---|---|
| `/hivemind` or `/hm` | open the Hivemind page |
| `/hm tells` / `linkshell` / `own` / `plain` `[on\|off]` | switch that option |
| `/hm ls1` / `ls2` `[on\|off]` | whether this character passes on its linkshell / its linkshell 2 (it still shows the others' lines) |
| `/hm status` | who is online, and who wears a linkshell you wear |
| `/hm diag` / `/hm diag on\|off` | counters / a trace of every chat line in and out |

## Game windows (alpha builds only)

The meeb versions of the game's own windows, set on the Look & game UI page. The game keeps its keys.

| Command | Does |
|---|---|
| `/meebui cmd` | meeb Commands menu in place of the game's command menu; `open` without it, `reset` back where it opens |
| `/meebui equip` | meeb equipment window in place of the game's Equipment menu; `reset` back where it opens |
| `/meebui list` | meeb Magic / Abilities list in place of the game's |
| `/meebui ki` | meeb Key items; `open` without the game's window, `reset`, `desc <side>` |
| `/meebui main` | meeb main menu and its submenus |
| `/meebui bag` | meeb Bags: every bag, read only |
| `/meebui status` | meeb Status page |
| `/meebui items` | meeb Items and shop list; `reset` |
| `/meebui yesno` | meeb Yes/No in place of the game's yes/no questions; `reset` |
| `/meebui choice` | meeb Choices in place of an NPC's choice list, a box for a number or word an NPC asks for, and the item an NPC is talking about in a meeb box; `reset` |
| `/meebui blu` / `/meebui pup` | meeb Blue Magic / Automaton: everything you can set, one click sets it or takes it off; again closes it; `reset` puts it back where it opens |
| `/meebui macros` | meeb Macros: the set you're on by name and what each macro does; again closes it; `reset` |
| `/meebui lists` | meeb lists for Linkshell, Level Sync, Missions, Quests, Mog House, Auction categories, Help, Friends, a title NPC's Titles, Search's filters, Synthesis History, the Emote list, the Delivery Box's contents, your auction sales, trades and guild shops (alpha); `reset`, `dump [secs]`, `off <group>` / `on <group>` |
| `/meebui room [on\|off]` | meeb menus make room for meebChat and each other (on by default); `list`: where each open menu is |
| `/meebui lift` | the game's menus above meebChat |
| `/meebui poolhide` | hide the game's treasure pool window while MeebUI's shows |

## meebChat

On when Settings > meebChat > Use meebChat is ticked, on each character. Its window shows the chat lines in tabs;
with "Send chat to meebChat only" on, the game's own log gets no new lines (NPC talk still goes there for its dialog
box), and "Hide the game's chat log" hides the game's log windows themselves.
Hivemind's relayed lines go into it straight. Mouse wheel scrolls, right-click copies a line.
Unload other chat-log addons (FancyChat and the like) while it is on. A line's own time from another addon
(timestamp) is dropped; meebChat's Time setting decides.
Max lines sets the height in lines; Place and size types X, Y, width and height for each window. When idle (no new line, mouse off it) it can stay, shrink to Min lines with
its bottom edge kept, or fade out. Action glyphs (on by default, with "Send chat to meebChat only") start
each battle log line with a small picture of the action in place of the C mark: sword (hit), crescent (critical), two strokes (miss), bow, crossed swords (weapon skill), fireball (offensive magic), star (other magic), plus (healing), chevrons (ability), arrow up / down (buff / debuff), shield (resisted, no effect), links (skillchain), burst (magic burst), skull (defeat, also on "defeats the ..." lines), hourglass (starts casting), ! (readies a move), drop (drain). Text edge covers the glyphs too. AAEV set to "Under chat log" sits flush under meebChat's main window.
Font (Window tab, above Text size): the same as every other window by default (Settings > Look & game UI > Look > Font), or any font installed in Windows, for every character on this PC. Point at one in the list to see it; MeebUI has to reload to use it, and the page has a button for that. Characters the font lacks (Japanese, some symbols) show in the default one.
Channel marks: click each mark to show or hide it (combat is off by default). The settings page has tabs Window, Tabs, Battle log, Filters and Colours; the battle log's settings live here now (/bmod opens them). A round of several hits is one line: the total, then each hit at the end, `188 hit → Mob (100, 88)`; several misses or shadows in one round end in [x2] (Battle log > Show each hit).
Battle log > Hide start lines (on by default) drops the "starts casting" and "readies" lines of players; monsters' readies still show. Typing, or numpad + / -, wakes an idle meebChat. With "Hide the game's chat log" on, numpad + puts the keys on the log (a gold frame; + again steps to the next chat window), then Enter expands it or puts it back, as with the game's log; the arrow keys scroll (up / down a line, left / right a page; the numpad stays the game's), also in a window expanded with its button or `/mchat expand`, so they don't turn the camera until it's back; Escape lets go, puts every expanded window back and brings the log to its newest line, also after scrolling with the mouse wheel (a game menu or the chat line open: Escape is theirs first). Scrolled up, the view holds still while new lines come in.

| Command | |
|---|---|
| `/mchat` (or `/meebchat`) | open the meebChat page |
| `/mchat show` / `hide` | show or hide the window (meebChat stays on) |
| `/mchat on` / `off` | meebChat itself (off: the game's log gets every line again) |
| `/mchat game` | hide or show the game's chat log |
| `/mchat expand [window]` | grow the window to its Expanded lines, again to go back (bindable). Right-click a line for Copy, Reply, Copy link, Save this tab's log |
| `/mchat find [words]` | only the lines with those words, in the lowest chat window; no words: a box to type them in. Again, or Escape: every line (also the magnifier by the expand button, or right-click > Find in this log) |
| `/mchat alert <words>` | a sound and a light when those words show up in the chat, in what people say or the game's own messages |
| `/mchat alerts` | the list of your alerts: word, sound, light and where each listens (Settings > meebChat > Alerts) |
| `/mchat test` / `clear` | sample lines / empty the window |
| `/mchat probe` | for 30 s, list each game window once as it opens, with where it sits (to find the names of the game's input line, full log and menus) |
| `/mchat hidewin <name>` | hide that game window while it is open, again to show it (a test, not saved) |
| `/mchat indebug` | print the game's input buffers as bytes while you type (to report a typing bar problem); again to stop |

## ZoneLines

On when Settings > ZoneLines > Use ZoneLines is ticked, on each character. While the zonelines addon is loaded it does
nothing (`/addon unload zonelines`). The first time, the addon's settings for this character are brought over.

| Command | |
|---|---|
| `/zl` (or `/zonelines`) | open the ZoneLines page |
| `/zl show` / `hide` | all markers on / off |
| `/zl list` | this zone's lines in chat |
| `/zl help` | every command |

## Job Change

Always available, at a moogle: your Mog House, or the nomad moogles in Selbina, Mhaura, Tavnazian Safehold, Nashmau,
Rabao, Kazham, Norg and the Walk of Echoes. While an Ashita jobchange addon is loaded it does nothing.

| Command | |
|---|---|
| `/jc` | open the Job Change page |
| `/jc <job>` or `/jc main <job>` | main job |
| `/jc sub <job>` | sub job |
| `/jc <main>/<sub>` | both (either may be left out: `/jc /nin`) |
| `/jc reset` | sub job off and back on |
