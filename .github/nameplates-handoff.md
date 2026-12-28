# Nameplates: handoff (12-28, 02:00Z)

Build: the newest on meebui-dev alpha. Off by default (`plates.lua` defaults, `on = false`). Nothing half done, no file claimed: plates.lua, platecrowd.lua, platename.lua, nameicon.lua are free.

The dev plays on every alpha build. Seen working in game: folding and the +N list ("works"). **The fixed two-column party block (`C.block`, slots, KEEP) is gone, and so are columns, lifts, the strip look and `settle`.** Older notes about them don't hold any more.

## The dev's decisions (don't reopen)
- 12-28: a stacked party folds: "can just condense to # of bars", "self and target are always priority", "arrow w +4". The same for enemies, "to save screen-space+memory". Mouseover for the list, "like the bags thing in selfbar".
- 12-27/28: plate backgrounds follow the target bar's colors by kind, NPCs green with no HP bar; party plates in the same box as enemies'; one plate for every enemy ("much better like this"); the cursor belongs to the plate.
- 12-28: no inconsistency: every shown plate has all its parts in the same places, one size a kind, one chip a fight and never a "+1", chips never on a plate, casts always left. Who doesn't fit whole folds. The +N list is small plates beside the arrow (a box over the plates "covers bunch of shit").
- 12-28: not "out of place in town among other pcs": the calm look, and in towns "only draw our style bar for target". No setting for it.
- Icons "Beside it". Party plates keep bar, % and distance. The party list stays. No new options just to cut clutter. Own plate obvious, but not like a target. Names must be easy to read.
- Enemy bars: engaged ones; all is opt in. Stars off, bazaar on, linkshell off. The target bar hiding while the plate shows is an option, off.

## How it works
- `platecrowd.lua` `C.place`, geometry only. Everybody in one order: you, your target, who you are picking, then `q.cls` (plates.lua `fold.class`): 1 party in trouble (25 % HP or less, doom, petrify, sleep, charm, terror), 2 casting, 3 party in list order, 4 enemy casting, 5 awake and fighting you or a sleep with under 10 s left, 6 other enemies, 7 asleep, 8 players, 9 NPCs. In a class, who shows goes before who is folded.
- Each takes its place at its head, or up to `REACH` higher / `DOWN` lower, if that is free; else it folds. Shown ones never slide more than `NUDGE`, they fold: covered for `OUT` 0.6 s. Back after `IN` 1.2 s of room and `REST` 2.5 s folded; at once in trouble or casting enemies, 0.5 s for a casting party member. A new target or an urgent one clears its place at once (`r.came`).
- Never a "+1": the only one of its fight without a place gets the next free one, up to `FAR` (`r.far`); a second one makes both fold. `q.g` is the fight: `fold.mine` for your party, `fold.piles` for the rest (`fold.pile`, by where they stand, `fold.REACH`).
- An enemy that casts never folds (`tidy.acting`, `q.must`), nor one with a skillchain open. `q.act`: its room under it, minded only by itself and by others that cast. Awake enemies go up to twice as far for a place, so slept ones make room; `fold.held` keeps a class 2.5 s when it gets worse.
- `r.fold` true and `r.veil` 1: folded, nothing drawn. `tidy.fold.skip` then does next to nothing in a frame, and about 7 times a second looks where it is and hands it to `C.place` in `L`. Its game name stays hidden.
- Chips: `fold.chips` / `fold.place_chip`, placed after the plates, only on free ground: party at your own plate, a fight's at its edge (left of the leftmost plate with room there). It keeps its place while that is free; nobody comes back onto one (`crowd.K`). `fold.show`: the list, real plates (`draw_plate`), placed by `spot()`.
- Casts: `tidy.cast_look` / `tidy.cast`: in the plate's box under the HP bar, edge in the action's color, drawn with its plate over the others. Over your own plate and under your target's that room is always kept (`q.head`, `q.r4`).
- Skillchain: `tidy.chain` (mobmarks.sc, the target bar window's data), `tidy.chains` draws the strip (your target) or the tags. TH: `tidy.th`, text from bar.lua's `M.th_pill`.
- Calm look: `tidy.calm` (the rule), `tidy.look_up` (reasons, each frame; `turns.fight` for all, `r.woke` for one), `tidy.dress` (the change: out at once, back with a fade). `r.plain`: a name as the game writes it, no box, bar, icons, cast or numbers. A fight: a party member with its weapon out, an enemy claimed by the group, an action between the two. `tidy.CALM` 10 s. Towns: `modules/towns.lua` (the list the GEO rings and AAEV use, from LandSandBoat's zone types); only the target there, but a fight (Besieged) still counts.
- The distance's color: `tidy.range` asks bar.lua's `M.range_color`, the target bar's rule.
- Boxes: `theme.KIND` is the one place for tint and stripe by kind; bar.lua takes its panels from it, `theme.kind_plate` gives them as the Look page has them. `tidy.colour` makes them 1.7 times lighter and 1.3 times more solid. `tidy.block` measures the box, `tidy.ground` draws it.
- The cursor: `ring.cursor_ui` draws the same shapes on ImGui's list on top of the target's plate, `q.cap` is its room; `ring.cursor_hide` keeps the 3D one away for those frames. No plate: the 3D one as before. A targeted party member has the frame and crystal (`tidy.marked`).
- Target bar only when the plate is out of view: `M.shows` (asked by the bar each frame: `view.OUT` 0.5 s without the plate since this target came, counted in frames) and bar.lua `C.plate_shows` (never for a dead enemy; dead players keep it).
- Still true: names the game's (`name` off) can't move, so there only the old thinning (`tidy.fewer`). `r.target` is an enemy, NPC, stranger, alliance member or pet; `r.lit` your party and you.
- plates.lua is at Lua's limits of 200 locals and 60 upvalues: put helpers on the `tidy` or `tidy.fold` table.

## Numbers (bench, against Dev 2122)
- Draw and game calls a frame: 18 enemies about 970 (was 1359); 24 enemies, at most 24 plates: about 1100 (1618).
- The slow frame with "memory being freed": LuaJIT kept compiling this code, filled its store about every ten frames, threw it all away and began again. `jit.off(true, true)` at the top of plates.lua, platecrowd.lua and platename.lua. Lua time outside the game (`spike`), 18 enemies: 2.6 ms a frame and 6.2 the longest before, 0.35 and 0.62 after; made a frame 2.15 KB before, 1.45 after (`mem`, about 1 of it the bench's own). `same` writes all that is drawn to a log: identical before and after.
- Three minutes of a moving pile: enemy plates in motion 3 frames (was 6378), party 118 (416), icon side changes and swaps 0.
- Folds in a minute: stacked party 0, half stacked and walking about 18, party and 8 enemies stacked 14, everybody running about 58.

- In the dev's game (12-28, Dev 2134): 3 plates 0.77 ms a frame, slowest 5.73 (11 plates), 4.53 of it in the start step with memory freed. With few plates over half the calls were the look for who is near: `step_sweep` now goes through who is drawn 4 times a second and the whole table in 0.8 s for who is new (145 looks a frame before, about 55 now; `fewcalls.lua`).
- `modules/perf.lua`, `/mui perf on` / `off`: wraps `ashita.events.register` at load, so every handler of every module is timed, with KB made and freed, compiler events, the nameplates' steps, the ten slowest frames, prices of game calls, one whole collection in small steps and the biggest tables. Aim (the dev, 12-28): no nameplate frame over 2 ms and under 0.6 on average with 18 plates, before 0.99.22.

## Tests
Bench: `handoff/tools/plates-bench` in the shared folder. `mkdir out`, then `luajit sim.lua <repo> <test>.lua out/x`:
- `cover` (150 random crowds: you and the target always show, no two plates on each other, everybody in view has a plate or is counted; then folds a minute), `parts` (every shown plate has all its parts, no chip on a plate, no "+1", one chip a fight, one size a kind, casts left: read from what is drawn, moving too; `RN=n` rounds), `listspot` (where the list opens), `foldlist`, `folds`, `offbar` (the real bar.lua beside the plates: kill, target switch, camera, zone), `calm` (the calm look: pull, gap between pulls, town, who is hurt or casts), `pic`, `look` and `calmpic` (pictures), `err` (random settings and frames, `SEED=n`), `check`, `own`, `small`, `hover`, `doom`, `jitter`, `walk`, `pull_run`; `luajit sleep.lua <repo>`; `luajit acts_ws.lua <repo>`. `old/` holds the tests of the block that is gone.
- Picture: `python3 render.py x1,y1,x2,y2 out/x.<scene>.txt out.png` (`BG=<screenshot>` puts it on the dev's ground).

## What to look at
1. If folding feels restless in real fights, raise `OUT` and `REST`; if too few show, raise `REACH`.
2. A cast's box can lie on a neighbour's plate for a moment, until that one folds; never on yours or your target's.
3. If a frame over 3 ms still shows up in game, the last line of Settings > Nameplates names the slowest frame's step.
