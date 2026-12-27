# Nameplates: handoff (12-27, 23:25Z)

Build: Dev 2122 on meebui-dev alpha. Off by default (`plates.lua` defaults, `on = false`). Nothing half done, no file claimed: plates.lua, platecrowd.lua, platename.lua, nameicon.lua are free.

## Seen working in game by the dev (Dev 2104 to 2114)
- Sleep on every mob after an AoE sleep, with timers; HP % and distance in a pile; two columns; red edge on debuffs, blue on buffs; the bazaar bag; the hover box (then made smaller in 2114).
- On 2116: the fixed party places, and the frame with the crystal on a targeted party member.
- The dev on the HP %: too small to see. Dev 2118 makes it as big as the distance, white, then the bar's color from 75 % down; not seen in game yet.
- The dev on icons on enemies: "huge". Dev 2119 (`icon_px`): your target's a third smaller, other enemies' at the smallest size that reads; your own stay big, as the dev asked before.
- The dev in a real fight: "icons be tweakin/fighting for space". Dev 2120: each icon has one spot at its bar's end, one order, no side switching (`jitter.lua` on the bench counts it: 132 side changes and 591 swaps in 3 minutes before, 0 now).
- The dev on 2120: "3 diff mob style", "bars are way too eager to dance around", Black Halo shown as "Weapon skill". Dev 2122: one plate for every enemy (`q.thin`, `plate_size`), places kept until really covered (`settle`), the head's height no longer follows the model's swings (`measure`), weapon skills named at their start (`acts.lua`).
- Unexplained in the dev's shot of 23:44: one party member 1.2 yalms away had no plate.

## In the build, NOT seen in game
- New in Dev 2116: the second frame color for `<st>`; your own plate with a thin edge; bigger party names with a thick outline; icons and plate in one dark block, or on a strip in a crowd; any mob with icons has its HP bar.
- From 2111 to 2114: small names past 18 plates, chest name and distance, small hover box, no other player's luopan, the slow-frame fixes.

## The dev's decisions (don't reopen)
- Overlap is better than a tall stack. Icons stay "Beside it". Party plates keep bar, % and distance. The party list stays. No new options just to cut clutter.
- Icons tied to plates: A (one dark block) liked best, B (strip) when it's busy. Target and own plate always A.
- Changing target must not move party plates. Own plate obvious, but it must not look targeted. Names must be easy to read.
- Mob bars: engaged mobs; all mobs is opt in. Stars off. Bazaar on, linkshell off. The target bar hiding while the plate shows is an option, off.

## Open asks
- All of the dev's asks are built. Waiting on the dev: one crowded fight with Dev 2116, and if a frame spikes, the last line of Settings > Nameplates (it names the slowest frame's step).

## How it works
- `platecrowd.lua`, geometry only. `C.place` per frame: `C.block` first, then slim plates, piles (`solve`), columns for what isn't in the block, who is left out.
- `C.block`: your plate is at your own head. A party member near it on screen gets a slot over it: party list order, two in a row, from the top left. Join after 0.5 s, leave after 2.5 s (`JOIN`, `LEAVE`), leaving needs 1.9 times the distance, and the place stays empty for 10 s (`KEEP`). A targeted enemy's plate that would lie on the block goes over it, or under it when it is well in front. No own plate (the "You" option off): no slots, the older pile rules for everyone.
- Sizes in a slot are the same for all (`r.slot` in `plates.lua` `frame`), and the room for a targeted name (`tidy.LIT`, 1.14) is always counted (`q.hb`, `q.pitch`), so marking moves nothing.
- `plates.lua`: `r.target` is an enemy, stranger, alliance member or pet. For your party and you it is `r.lit` instead (1 target, 2 pick). `tidy.marked` draws frame and crystal; `ring.cursor_hide` keeps the usual cursor away there.
- `tidy.grounds`: draws the block or the strip under everything. Strip from 6 plates whose blocks overlap, block again under 4, 0.3 s and 1.5 s holds, a short fade.
- Draw order: grounds, mobs, party (over them), you, your target, then frame and crystal. plates.lua is near Lua's limits of 200 locals and 60 upvalues: put helpers on the `tidy` table.

## The 9 ms spike
- Fixed in 2112: the bag's picture is read at load; new plates, letters and icons are spread over frames; the pile search no longer starts over each frame; the layout code is run once at load so it is compiled before a fight.
- Not proven: which one the dev hit. The bench never showed 9 ms in one step. Dev 2116 makes about as many draw calls as 2114 (1406 average, 1615 at most, with 18 mobs and 18 plates; 2114: 1397 and 1597).

## Tests
Bench: `handoff/tools/plates-bench` in the shared folder. `mkdir out`, then `luajit sim.lua <repo> <test>.lua out/x`:
- `slots` (nobody moves when the target changes: 257 pass), `cols2` (522), `check` (every setting at random, 860), `own`, `small`, `hover`, `doom`; `luajit sleep.lua <repo>` (30).
- `pull_run` (draw calls per frame), `walk`, `jump` (how much plates move), `tie` and `slots` also write pictures' data.
- Picture: `python3 render.py x1,y1,x2,y2 out/x.<scene>.txt out.png` (`BG=<screenshot>` puts it on the dev's ground).
The bench has made-up entities and no real D3D, so it can't show the usual cursor, real letter shapes or real frame times.

## What worries me
1. The fixed places are new and big. With the camera very close or very low the block may reach high on the screen; it stops at the top edge.
2. A targeted mob in the party's pile has its plate over the block, so up to about 100 px from its head.
3. People half near you: they glide in and out of a slot. If that is restless in real fights, raise `LEAVE` or the 1.6.
4. Crystal and frame use the cursor's palette color, or gold where that is pale. A theme with a blue cursor color is close to the cyan names.
5. The block or strip numbers (6 and 4) are guesses from made-up pulls.

## Public build tonight
Fit as an opt-in test feature, OFF by default (as it is now). Not fit to be on by default: Dev 2116's layout has never run in game.
