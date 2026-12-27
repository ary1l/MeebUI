# Rings and GEO

[← Back to the README](../README.md)

## Target rings

Rings on the ground under your target and sub-target: facing arrow, runes, rear fade (Rings page or
`/meebui ring ...`).

- **Range fill:** the ring fills when the target is within *Base range* (center to center). *Add both hitboxes*
  adds your hitbox and the target's.
- Rings draw over terrain, but under the game's menus, chat log and party list and under every
  MeebUI and MeebSwap window: they go into the game's world picture before its UI is drawn. `/meebui ring under`
  turns that off (back to drawing on top). GEO bubbles and rings follow the same rule. People and mobs hide the
  part of a ring behind them, and rings are not drawn inside any MeebUI window (MeebSwap's own windows can't be
  seen from MeebUI). `/meebui ring` shows `under working, cuts N drawn` when this is in use (N = MeebUI windows kept clear). `/meebui ring cuts` tints those boxes red and lists them, to check where they land.
- The game's own chat log is see-through, so a ring under it still shows faintly. Rings stay out of the game's chat logs (both log windows and the expanded log) at their size each moment, read from the game's window list as XIUI+ reads it; `/meebui ring hide log` turns that off and on, and `/meebui ring cuts` prints what it read. For other game windows, `/meebui ring hide` opens red boxes to drag and resize over them; rings stay out of them. Done saves them; `/meebui ring hide clear` removes them all.
- Hidden when the game interface is hidden, in cutscenes, and while the map or expanded log menus are open.

## Target cursor

A marker over your target's head, drawn over everything (Cursor page or `/meebui cursor ...`). Unload customtarget: this does
its job. To hide the game's own target arrow: Rings page > *Cursor* > *Hide the game's target frame and arrow*.

- **Styles:** *Gem* (light border, dark ring, lit facets; default), *Flat* (smooth centre), *Hollow* (outline only)
  and *Crystal* (a twelve-faced crystal seen a little from above, a glint on top; it turns; *Spin* off holds it still).
- **Colours:** a palette colour, listed by its colour and role (*Sky blue (MP)* under Vivid), so it follows the
  colour preset; White; or *Target kind*, the ring colours (mobs, players, NPCs). Default MP.
- **Sub-target colour:** the target you are picking (`<st>`), and item, `<stnpc>` and `<stpc>` picks. While you
  sub-target, your held target keeps a cursor in *Colour*, 10 px higher. Default TP ready.
- **Float:** drifts up and down 2.5 px.
- **Lift over players:** 12 px higher over players (0-40), clearing the master level stars on their nameplate.
- **Apply to all characters:** sends the cursor settings to your other characters (MultiSend).
- Placed where the game puts the name (as customtarget does). Same hiding rules as the rings.

## GEO bubbles

Only geomancers in your party or alliance (you included) count. Geo-, Indi- and Entrust casts by anyone else are
ignored.

- **Bubble boundary:** a circle for the luopan, the Indi carrier and each Entrust target, coloured by element;
  radius from Widened Compass at cast time.
- **Debuff bubbles:** ring the mobs inside the luopan's bubble; tagged mobs (already on your group's hate list)
  differ from untagged ones.
- **Buff bubbles:** ring the party members inside (*Ring party in buff bubbles*).
- **Cure tagging:** a Cure on an ally tags the mobs that ally has hate with (*Cure on ally tags that ally's mobs*).
- **Disable in towns:** GEO spells can't be cast there, so nothing is tracked or drawn.
- **Indicolure timer:** 180 s, plus gear and job points.
