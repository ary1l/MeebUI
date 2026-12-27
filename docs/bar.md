# Target bar

[← Back to the README](../README.md)

The target panel, with extra panels stacked above it: the mob's debuffs, Absorb-TP, Odyssey resistances, pet,
sub-target (with its own debuffs), cast, job ability and menu recast. The AAEV chart can dock under it (AAEV > Layout).

Target bar page, in tabs:

- **Panels:** each extra panel's *Show* and *Detach* (its own X, Y and width, out of the stack). *Extra panels stack*:
  *Auto* (up, or down when they don't fit above), *Down* or *Up*. *Single bar*: the target panel and its rows only.
- **Debuffs:** the mob's row *Above* or *Below* the target panel, one icon size for both rows, and *Show your debuffs
  on the target bar*.
- **Position:** untick *Lock position*, drag the handle, tick it again (or type X / Y); *Reset position*. Width / Height.
- **Shows:** distance (coloured by range; *Range colours account for hitbox size*), height (optional), HP %, the name
  coloured by claim.
- **Menu recast:** hover a spell, ability or mount in the game's menus for its cost and recast, with charges for
  Stratagems, Quick Draw and Ready. An ability's bar fills from when MeebUI saw its recast start.

## Target kinds

Each panel has a coloured stripe on its left edge.

| Kind | Stripe |
|---|---|
| Monster | red |
| NPC | green (no HP %) |
| Player | blue |
| Your pet | teal |
| Choosing a sub-target, or a menu hint | steel |

![Monster](target.png) ![NPC](target_npc.png) ![Player (name pixelated)](target_player.png)
![Your pet](target_pet.png) ![Dead target](target_dead.png) ![Cast bar (names pixelated)](cast.png)

## Mob debuffs

A row above a monster's panel: each debuff on it, with seconds left, in the order they landed. Hover an icon for its
name and time left. While sub-targeting, the sub-target gets its own row. Target bar page: *Mob debuffs* > *Show debuffs on
the targeted mob*, *Icon size*. *Next to the mob's name* (on by default) puts the icons on the name line, after the
name, timers over the icons, so the bar is shorter; when they don't fit there they get their own row.

![Debuff row](target_debuffs.png) ![Hovered](target_debuff_tip.png) ![An inferred debuff](target_debuff_inferred.png)

- The game never sends a mob's debuffs, so MeebUI tracks what it sees land and wear off (XIUI's tracker). Your
  enfeebling merits and job points count toward your own.
- Times are estimates. **`?`** means it was inferred from a hit (an added effect, Weapon Bash, a stun WS).
- Only what happens near you is seen; reloading MeebUI forgets what was on.

**Your debuffs** can sit on the target bar too (*You & focus* tab, or Timers > Debuffs > Show as: *On target bar*; the same options show in both places): their own
row, above or below the target panel (*Your row*: *Below*, the default; *Auto*: the other side from the mob's row; on the
same side, past the mob's; above with the panels stacking down and no room above: under it, after the mob's). It stays when nothing is targeted. Both rows are one
line at the bar's width, icons only: past what fits, the icons get smaller; hover one for its name and time. *Timers under icons* (on by default) puts each one's time in small text under it. Each row has its
own colour (*Colour*): the mob's row matches its target panel by default (*Panel*), or takes the
theme's (the mob's: HP 0, yours: its grey) or one you pick. Your row has a frame in the debuff colour (*Frame in the
debuff colour*, on by default). Each of your icons has a frame in the debuff colour, like
the party list's. *Test mode* on
the *Mob debuffs* and *You & focus* tabs, or Move windows, shows a sample mob and sample debuffs on both rows.

## Mob info

Target bar page > *Target* tab > *Mob info*. No MeebSwap needed.

- **Treasure Hunter:** `TH 9` is the level from the last TH proc seen on that mob, anyone's. An outlined `TH` means
  you tagged it and no proc is seen yet (shown while MeebSwap's `/th` is on, or you're THF).
- **Skillchain:** a panel above the target with the property, its level, the step, the burst elements and
  `MB 7.4s` counting down (orange in the last 3 s). Main target only. The MB time always keeps its place: on a narrow bar the step
  goes first, then the element chips shorten to two letters, then to colour only (hover for names). When the next weapon skill can continue the
  chain isn't shown: sources disagree on that timing.

## Absorb-TP

Thorny's AbsorbMonitor as a row (Target bar page > *Mob info* > *Absorb-TP row*): `Absorb-TP  812 TP  WS 2` is the
TP the last Absorb-TP on your target drained (anyone's), and the weapon skills on it since. Shown while your target
has one on it.

## Odyssey resistances

sheolhelper's resistance table (Marian Arlt / Deridjian) as a row (*Odyssey, Sortie, Pool* page > *Odyssey
resistances*):

```
Bird  Slash 100  Pierce 100  Blunt 50               [CJ]
Fi 100  Ic 125  Wi 125  Ea 88  Th 100  Wa 100  Li 100  Da 100
```

- **Shown for** `Nostos <family>` and `Agon <family>` mobs, and bare family names in Walk of Echoes [P1] / [P2].
  Not for `Halo` mobs, or families sheolhelper has no data for.
- **Values** are damage taken in %, with the type's Odyssey bonus applied as sheolhelper does. Weapon types: green above 100
  (weak), red below (resists). Elements: only the best one(s) above 100 are green, others above 100 white, below 100
  red. Dim: 100.
- **CJ:** green = Cruel Joke can land, red = it can't.
- The data is sheolhelper's, unchanged: players' observations, not game data.

## Sortie radar

In Outer Ra'Kaznar [U1] / [U2] / [U3], a small window shows the sector's NM and, in E-H, its Bitzer: distance,
direction (north up) and position, or *searching...* / *out of range* / *despawned*. The sector follows you through the warps and
when you walk between A-D; a new run starts at A. To set it by hand: `/meebui sortie <A-H>`. Drag to move.
*Odyssey, Sortie, Pool* page: *Sortie radar*. In a boss arena it shows *boss arena* and sends nothing; hidden outside Sortie.

The NM and Bitzer numbers come from sortieradar (Psyn). If one is wrong, `/meebui sortie index` fixes it.

## Treasure pool

Shown while the pool has items (*Odyssey, Sortie, Pool* page: *Treasure pool window*; `/meebui pool demo` for sample items).

- **Summary:** one line by the party list, `Pool  8 items  3 to lot  4:31 left  [+]`. Click it to show or hide the
  window. `/meebui pool dock` turns the summary off (the window alone).
- **Window:** per item, the time left, each member's lot high to low (the leader gold, yours green), who passed, and
  how many in your zone haven't acted yet. Drag it anywhere; the spot is saved.
- **Can't receive:** with MeebUI on your boxes, it shows a box that is full or already holds a Rare item.
- **Buttons:** Lot, Pass, Lot all, Pass all (Pass all: click twice within 3 s). The server still decides.
- **Lot here, others pass** (multibox): `/meebui pool mine [item]` once, or *Lotting here makes my other characters
  pass* for every lot on this character. When the lot lands, your other characters pass that item. Needs MultiSend
  and MeebUI on every character.
- Time left counts 5 minutes from the drop. Items already in the pool when MeebUI loaded or you zoned in have no
  timer.

## Cast and item bar

A bar starts when the server confirms your spell or item, follows the game's own cast bar, and holds `done` (green)
or `interrupted` (red) for *Hold finished cast / JA* seconds (default 2.5). Job abilities show when they go off, for
the same time.
