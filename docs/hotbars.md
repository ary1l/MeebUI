# Hotbars

[← Back to the README](../README.md) · [Commands](commands.md#hotbars)

Keyboard bars and controller crossbars, set up on Settings > Hotbars. A new character has one 4 x 10 keyboard bar.

## Move it, set it up, turn it off

- **New character:** a box on the empty bar has *Move and resize*, *Add actions* and *Turn it off*. It goes away with your
  first action, or with *Hide this*. `/meebui hb setup` shows it again.
- **Any time:** right-click a slot > *Move and resize this bar*, *This bar's settings...* or *Turn this bar off*.
- **On and off:** the ticks under *Bars* at the top of Settings > Hotbars, or `/meebui hb off` and `/meebui hb on`. A bar
  that is off keeps its slots, and its keys go back to the game.
- **Keys:** a bar with nothing on it, on any job, leaves its keys to the game, so your Ctrl and Alt macros still work.
  The first action you put on it gives the bar its keys.
- Empty slots show while nothing is on your bars, while Settings or the Bind window is open, and while a bar is being
  moved. *Show empty slots* keeps them on always.

## Binding

- **Bind window** (`/meebui hb lib`): click a slot, then an action, or drag an action onto any slot.
- **Slot menu** (right-click): bind, set key, clear, *Show only on* a subjob, test, undo, palettes.
- **Move:** Shift-drag a slot onto another (a plain drag while Settings is open). Hold Ctrl at the drop to copy, or
  drop it off every bar to clear it.
- **Where it shows** (*Save to*): `BRD, any subjob`, `BRD/DNC only`, *This palette*, *Every job*, or the pet that is out.
  Two on one slot: the pet's shows first, then the palette's, the subjob's, the job's, every job's.
- **Undo:** `/meebui hb undo`, 30 steps. They are kept in `hotbar_undo.lua` beside `hotbar.lua`, so they work after a
  reload or relog. If the slots were changed outside the game since (the app, a text editor), the kept steps are dropped.
- **Names:** one that doesn't fit its slot is shown in smaller text (down to 57 %), then as one word: *Savage*, *Fighter*,
  *Tact*; a song, dance or art as its first letter and its kind: *HSamba*, *HLullaby*, *LResort*. Never the same for two actions on a bar. The hover has the full
  name. A label you type keeps its words.
- **MeebSuite app:** **Hotbars** on its top strip edits the same bars. MeebUI loads the changed file within 2 s.
  An edit made in game at the same time is merged; a slot changed on both sides keeps the game's.
- **From tHotBar / tCrossBar:** `/meebui hb import thotbar|tcrossbar`, or the buttons on the Hotbars page.

## Crossbar (as tCrossBar)

1. Settings > Hotbars > **Add crossbar**.
2. **Controller:** *Xbox (XInput)*, *DualSense / DirectInput*, *Switch Pro* or *Stadia*. Only the first crossbar
   that is on takes the controller.
3. **Buttons:** remap any control; *Defaults* puts them back.
4. Hold L2 or R2 (or both, or double tap) and press a dpad or face button. L2 + L1 / R2 + R1: previous / next
   palette.
5. **Bind mode:** hold L2 + R2 + L1 + R1 for 1 s, then a combo + button opens the bind window for that slot.
6. *Replace the game's macros* hides the game's Ctrl / Alt and controller macro bars. Use this or XIUI's macro bar
   hiding, not both.

## What a slot shows

- **Greyed** while it can't be used now: not learned or not for this job and level, a needed buff is down, a
  status blocks it (silence, amnesia, sleep, ...), or its cost isn't met (MP, tools, finishing moves, runes, TP).
- **Charges** for Stratagems, Quick Draw and Ready.
- **Skillchain hints:** weapon skills show the skillchain they would close. Spells show them too while Immanence,
  Chain Affinity or Azure Lore is up.
- **Burst hints** (on by default): after a skillchain on your target, spells that burst it get a pulsing border
  in the element's colour, with the 10 s window draining along the bottom.
- **Badges:** the tier bottom right (II, IV, G = Geo-, I = Indi-); bottom left a stat or status and the element's
  dot, to tell same-picture actions apart.
- **MeebSwap modes:** the bind window's *MeebSwap* list puts a mode command on a slot (`/mset`, `/wm`, `/def` ...).
  The slot shows the mode's value now.
- *Hide when idle* (Off, 10 s, 30 s, 1 min): the bars hide after that long unused and come back when you use a slot (key, click or controller), hold a crossbar trigger, Ctrl or Alt, move the mouse over a bar's place, or engage.
- Bars hide in cutscenes and while the game's interface is hidden (*Hide in cutscenes*). A keyboard bar can show,
  dim or hide out of combat; its keys work either way.

## Switching palettes

A bar with two palettes or more says which one is on (*Palette name and switch* on the Hotbars page; on by default).

- **Hotbar:** hold Ctrl or Alt (or a crossbar trigger) and a small tag shows beside the bar, `< Nuke 2/3 >`: click `>` for
  the next palette, `<` for the one before, the name for the *Palettes* window. It goes 1.5 s after you let go, and stays while the mouse is on it.
  With no free room round the bar it sits over the edge of the meebChat window next to it.
- **Crossbar:** hold L2 and tap L1 (previous) or hold R2 and tap R1 (next). The button shows while L2 or R2 is held,
  and after a switch a line over the bar says how to go back.
- **Both:** right-click a slot > *Palette*, the *Palettes* window (below), or `/meebui hb pal <bar> next|prev|last|<name>`.

## Palettes window

Right-click a slot > *Palettes: make, rename, delete...*, or `/meebui hb pal`, or the *Palettes* button on the Hotbars page.
It lists this job's palettes on a bar: click one to use it, *Rename*, *Copy*, *Delete*, *+ New palette*.

*Delete* names the palette and asks first. The last 30 deleted palettes are kept in `hotbar_deleted.lua` beside
`hotbar.lua`, so *Deleted palettes > Put back* works after a relog too. The MeebSuite app's Hotbars page reads the same file.

**Subjobs.** The window says what happens on that bar when you change subjob, with your own actions. For example, on BRD/DNC:

- *Quickstep* set to **BRD/DNC only** goes away when you change to BRD/WHM and comes back with DNC.
- *Nightingale* set to **BRD, any subjob** stays.
- Palettes stay too. *Base (DNC)* doesn't follow DNC: that is only its name.

To have an action on one subjob only, right-click it > *Show only on* > `BRD/DNC`. *Show on any subjob* puts it back.

## Palette follows weapon

A bar's setting (*Switch palette by itself with my main weapon*, in the Palettes window). When your main weapon changes type, the bar takes the palette ticked for that type (the *comes on for:* row),
else one named after it (Sword, Dagger, GK, GS, GA, Polearm, Scythe, Katana, Axe, Club, Staff, H2H).

## Icons

The MeebSuite app installs MeebUI's own icon set. To use a tHotBar-style pack instead, refine it first:

```
python scripts/refine_icons.py <pack resources folder> <out folder>
```

(Python with Pillow and numpy.) Put the out folder's `abilities`, `spells`, `weaponskills`, `misc` and
`skillchains` in `Ashita/config/addons/meebui/icons/`. Any icon the pack lacks comes from MeebUI's own set.
