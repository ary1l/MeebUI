# Nameplates: handoff for 0.99.24 (12-28, 04:55Z)

State: finished and on alpha in one commit ("Nameplates: party plates only when hurt or targeted"). Nothing half done. plates.lua, platecrowd.lua, ring.lua (M.person) are free: the second chat has them now. How the rest works: `.github/nameplates-handoff.md`.

## What this commit does
1. **Party plates** (`cfg.party`): `always` / `hurt` (default) / `target` / `off`, near the top of Settings > Nameplates, also `/mui plates party ...`. For party, alliance, their trusts and pets. Hurt: under 75 % HP, until 85 % again (`sweep.low`). Who has no plate keeps the game's own name, also right beside your target's plate. Your own luopan always has its plate unless `off`. `players` / `pals` are now everyone else (`off` / `target` / `all`); a saved `players` off or target moves to `party` once, a saved all makes it `always` (`rev` 4). Your own plate is a switch of its own (More > On yourself too).
2. **Over the head for every race** (`ring.lua M.person`): the model's own scale (actor + 0x6A0) and point 12 of its skeleton, the height of the model. The game's name is at point 2 times that scale; the plates left the scale out. Rider and chair offsets as in the client. Sources are in the comment there (XIClient, kuluu-ffxi).
3. **Always only: nobody's plate on your target's body** (`tidy.aside`, `member`; `platecrowd.lua` `C.B`, `q.tuck`, `q.mode`): it goes into the +N at your plate. The +N shows the lowest HP in it under 75 % and the worst debuff. The only one, a targeted one or one in trouble stands under its owner's feet, or beside the enemy's body when the feet are behind it too.

4. **Bazaar**: the word only where the name is ours (plates, small names, the +N's list). At the game's own names the game shows its bag.

## The dev's decisions tonight (don't reopen)
- Party plates start at Hurt or targeted ("plain native nameplates a lot cleaner"). 75 % is our number, not the dev's.
- Your own plate under your feet in a fight is fine. Plates never on an enemy's body or a face. No bazaar icon, only the word.
- Nothing jumps around: a plate changes place rarely, and fades instead of sliding.

## Tests
`bash .github/plates-bench/all.sh <repo>` (luajit; about 5 minutes), or one: `mkdir out; luajit sim.lua <repo> party.lua out/x`. New: party (289 checks), races (1512), melee (283), person.lua (204, own runner: `luajit person.lua <repo>`). All pass.
- Known: listspot fails 2 of 670: at the screen's edge the +N counts 2 while its list shows 4. parts: once in a while "strip room" in 1.4 million.
- The bench replaces ring.lua, so also run `luajit -bl modules/ring.lua` after a change there: it is at Lua's limit of 200 locals.
- render.py draws a picture from `shot('tag')`; it wants a status icon DAT (line 51).

## Left
- 0.99.24 is c639c76 (Dev 2165). Release tests done, the push blocks went to the dev; the rest is on the board.
- In game: look at Elvaan and Galka, somebody on a mount, and Party plates on each choice.
- After the release: branch plates-reads (fewer game reads), not pushed; the dev's new `/mui perf` recording decides.
