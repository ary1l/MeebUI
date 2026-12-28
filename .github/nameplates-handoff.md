# Nameplates: handoff (12-28, 00:50Z)

Build: the one after Dev 2123 on meebui-dev alpha. Off by default (`plates.lua` defaults, `on = false`). Nothing half done, no file claimed: plates.lua, platecrowd.lua, platename.lua, nameicon.lua are free.

The dev plays on every alpha build. Seen working in game: folding and the +N list ("works"). **The fixed two-column party block (`C.block`, slots, KEEP) is gone, and so are columns, lifts, the strip look and `settle`.** Older notes about them don't hold any more.

## The dev's decisions (don't reopen)
- 12-28: a stacked party folds: "can just condense to # of bars", "self and target are always priority", "arrow w +4". The same for enemies, "to save screen-space+memory". Mouseover for the list, "like the bags thing in selfbar".
- 12-27/28: plate backgrounds follow the target bar's colors by kind, NPCs green with no HP bar; party plates in the same box as enemies'; one plate for every enemy ("much better like this"); the cursor belongs to the plate.
- Icons "Beside it". Party plates keep bar, % and distance. The party list stays. No new options just to cut clutter. Own plate obvious, but not like a target. Names must be easy to read.
- Enemy bars: engaged ones; all is opt in. Stars off, bazaar on, linkshell off. The target bar hiding while the plate shows is an option, off.

## How it works
- `platecrowd.lua` `C.place`, geometry only. Everybody in one order: you, your target, who you are picking, then `q.cls` (plates.lua `fold.class`): 1 party in trouble (25 % HP or less, doom, petrify, sleep, charm, terror), 2 casting, 3 party in list order, 4 enemy casting, 5 awake and fighting you or a sleep with under 10 s left, 6 other enemies, 7 asleep, 8 players, 9 NPCs. In a class, who shows goes before who is folded.
- Each takes its place at its head, or up to `REACH` higher / `DOWN` lower, if that is free; else it folds. Shown ones never slide more than `NUDGE`, they fold: covered for `OUT` 0.6 s. Back after `IN` 1.2 s of room and `REST` 2.5 s folded; at once in trouble or casting enemies, 0.5 s for a casting party member. A new target or an urgent one clears its place at once (`r.came`).
- A party plate first goes without its numbers (`r.short`) before it folds. An enemy's numbers never count as room (`tidy.numbers_fit`).
- `r.fold` true and `r.veil` 1: folded, nothing drawn. `tidy.fold.skip` then does next to nothing in a frame, and about 7 times a second looks where it is and hands it to `C.place` in `L`. Its game name stays hidden.
- Chips: `fold.chips` / `fold.chip`, at the left of a plate: party at your own, others at the target's or the nearest one that has a chip already (`fold.host`). The room of a chip counts from +2 on, so a single one isn't kept out by its own +1. `fold.show`: the list.
- Boxes: `theme.KIND` is the one place for tint and stripe by kind; bar.lua takes its panels from it, `theme.kind_plate` gives them as the Look page has them. `tidy.colour` makes them 1.7 times lighter and 1.3 times more solid. `tidy.block` measures the box, `tidy.ground` draws it.
- The cursor: `ring.cursor_ui` draws the same shapes on ImGui's list on top of the target's plate, `q.cap` is its room; `ring.cursor_hide` keeps the 3D one away for those frames. No plate: the 3D one as before. A targeted party member has the frame and crystal (`tidy.marked`).
- Still true: names the game's (`name` off) can't move, so there only the old thinning (`tidy.fewer`). `r.target` is an enemy, NPC, stranger, alliance member or pet; `r.lit` your party and you.
- plates.lua is at Lua's limits of 200 locals and 60 upvalues: put helpers on the `tidy` or `tidy.fold` table.

## Numbers (bench, against Dev 2122)
- Draw and game calls a frame: 18 enemies 982 (was 1359), longest 1167 (1562); 24 enemies, at most 24 plates: 1120 (1618), longest 1377 (1894).
- Three minutes of a moving pile: enemy plates in motion 3 frames (was 6378), party 118 (416), icon side changes and swaps 0.
- Folds in a minute: stacked party 0, half stacked and walking about 18, party and 8 enemies stacked 13, everybody running about 67.

## Tests
Bench: `handoff/tools/plates-bench` in the shared folder. `mkdir out`, then `luajit sim.lua <repo> <test>.lua out/x`:
- `cover` (150 random crowds: you and the target always show, no two plates on each other, everybody in view has a plate or is counted; then folds a minute), `foldlist`, `folds` and `look` (pictures), `err` (random settings and frames, `SEED=n`), `check`, `own`, `small`, `hover`, `doom`, `jitter`, `walk`, `pull_run`; `luajit sleep.lua <repo>`; `luajit acts_ws.lua <repo>`. `old/` holds the tests of the block that is gone.
- Picture: `python3 render.py x1,y1,x2,y2 out/x.<scene>.txt out.png` (`BG=<screenshot>` puts it on the dev's ground).

## What to look at
1. If folding feels restless in real fights, raise `OUT` and `REST`; if too few show, raise `REACH`.
2. A chip can lie on a neighbour's plate for a moment while people walk.
3. The 9 ms frame the dev saw once was never pinned down. The last line of Settings > Nameplates names the slowest frame's step.
