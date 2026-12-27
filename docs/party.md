# Party list

[← Back to the README](../README.md)

Party + two alliance lists (based on XivParty).

## Setup

Options live on the settings window's *Party list* page (`/meebui`): hide solo / alliance / in cutscenes, distance,
click to target, TP flash, titles, fixed size, buffs, filters, buffs shown first, crew hover, update rate, bar width,
text and buff size, cast range, per-list scale, font (a dropdown of your installed fonts, with a filter box). Each
change saves right away. Hover an option to see what it does. On / off options are checkboxes, lined up in rows.

`/meebui setup` (or *Move lists* on that page) shows a drag box per list and opens the page. `/meebui setup` again,
*Done: save positions*, or closing the settings window saves the positions.

- **Move lists together** (default): dragging one moves all three. *Snap alliances above party* re-places them
  (stacked, or side by side with *Stack alliances* off).
- **Stack alliances** (default): alliance 1 sits right above your party's top row and alliance 2 above that. They close
  up by themselves as people join and leave, and with your own row hidden. *Fixed size (6 rows)* keeps room for 6. A
  list you drag on its own (*Move together* off) stays where you drop it until you press *Snap alliances above party*.
- Lists are kept fully on screen.

**Hide game frames** (Look & game UI page, per character; the party ones are on the Party list page too):

- Hide the game's party list, alliance lists and target frame (atom0s' *hideparty* method: unload hideparty if you use
  these). Hiding the target frame also hides the game's target arrow.
- *Hide the game's spell cost box*: the MP cost box the game draws by its party list. MeebUI's *Menu recast info*
  shows the same.
- *Hide the game's status icons*: your own buffs the game draws (statustimers' method: use this or statustimers, not
  both).

## A row

![In game: job colours, leader star, buffs and debuffs, distance (names pixelated)](party.png)

```
MNK99  Arin
WAR55  [HP 5114 ==============]
  1.3  [MP 415 ====] [TP 3000 ==]
```

| Part | Shows |
|---|---|
| Bars | HP (gradient by %), MP, TP (colour at 1000 / 3000, ticks at 1000 / 2000); theme style |
| Numbers | inside the bars on a dark plate: HP by %, MP light blue, TP white / lavender 1000+ / gold 3000 |
| Name | gold = party leader, orange = alliance leader; green box = quartermaster, teal = alliance QM |
| Jobs | main / sub job in MeebSwap's job colours (same palette as its bar); *Job colours* turns it off |
| Star | drawn star after the leader's name (party gold, alliance orange); *Leader star* |
| Distance | green within cast range (21.8'), yellow to target range (50'), grey beyond; out-of-range rows dim |
| Buffs | game icons in game order, two lines; debuffs framed red, on their own line (*Debuffs on their own line (tinted red)*); *Yours* off: your own row shows only its debuffs (meebTimers lists your buffs) |

![Alliance leader (orange name, star) who is also alliance quartermaster (teal box) (names pixelated)](party_leader_qm.png)

Cast and target range are settings; the defaults are FFXIclopedia's ("Distance").

**Show** section:

- *Click to target* (on): left-click a member in your zone to target them (`/target` with their server id, as XIUI's
  party list does). The click does not reach the game. Off while moving windows.
- *TP flash* (on): the TP bar pulses for 3, 4 or 5 s as TP reaches 1000, 2000 or 3000, brighter each step. The TP
  number has a colour per 1000 (lavender, peach, gold). Full mode only.
- *Titles* (off): Party A / B / C, a small label at the top of each list.
- *Fixed size (6 rows)* (off): the list panel (Look tab > Panels) stays 6 rows tall.

**Buffs** section: *Show first* puts the buffs and debuffs you pick (by name) ahead of the rest on every row, in your
order (*Up* / *Down* / *Remove*). The rest stay in game order.

## Low-fi

`/meebui lowfi`: text only, no bars, 250 ms updates, for alts. Its rows are as tall as the full list's, so a list keeps its size and place
in either mode.

![Low-fi rows in game (names pixelated)](lowfi.png)

`>` before a name = your target (gold), or your sub-target (blue).

Hover is opt-in (Performance > Low-fi *Allow hover*); crew recasts are still sent.

*Set low-fi on my other characters* (Performance, click twice) turns low-fi on for every other character on this PC
and off on this one; logged-in boxes switch at once through Multisend (`/mss`). Copy settings (Your characters page) leaves each
character's low-fi as it is, so copying the party list from your main keeps your boxes low-fi.

## Crew recast hover

Load MeebUI on every box. Each box sends its ability and spell recasts to 127.0.0.1 ports 37810-37817; hover a
member's row to see what is on cooldown.

![Hovering the PLD's row in game: abilities on cooldown (names pixelated)](crew_hover.png)

- Abilities in white, spells in grey; yellow at 10 s or less. Nothing cooling down: *All ready*.
- **MeebSwap** on that box: a line with its weapon mode and each mode or toggle changed since the job loaded.
- Boxes need this MeebUI version. Silent for 60 s: dropped. `/meebui crew` shows what is seen.
- Each box also sends its free inventory slots and the Rare items it holds, for the treasure pool's *can't receive*.

## Buff timers on hover

Hover a buff icon (any row): `Name (#id)`, then time left. *Timers on hover* (Buffs section) turns it off; low-fi
needs Low-fi *Allow hover*.

The game sends timers for your own buffs only, so other members' times are estimates:

| Shown | Means |
|---|---|
| `2:41 left` | you, or a crew box (exact) |
| `~2:41 left` *same cast as Name* | the same buff landed on a crew box within 2 s (songs, rolls, -ra) |
| `~2:41 left` *lasts 3:00* | the last full length seen for that buff |
| *gained 0:40 ago, length unknown* | no length learned yet |
| *time unknown* | already on when first seen |

Lengths vary with the caster's gear, merits and job points. A refresh out of range is missed. `/meebui bt` (dev and alpha
builds only) lists what was learned.
