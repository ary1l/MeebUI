# Handoff to the second chat, 12-27 (from the 1.0 prep thread)

## Paste this into that chat

```
Read .github/handoff-12-27.md and the end of .github/board.md in meebui-dev on alpha (pull first).
Goal tonight: a public build, 0.99.22 for both addons, then testing and fixing until 1.0.0 on Dec 31.
First job: a fresh-eyes review. Look for bugs in today's nameplates and settings changes before you add anything.
Today's commits: git log --oneline 9a73b43~1..HEAD (the list of what to check is in the handoff).
Write what you find on the board, say which files you take, then fix. Alpha only. Never push dev, main or the
public repos, never change a version, never sign: I run the release steps myself.
No real names or character names in commits, docs or notes.
```

## Where things stand

- MeebUI alpha: Dev 2117 (code: 105f98a, Dev 2116). MeebSwap alpha: Dev 1357 (8c60e05). Public: 0.99.21 for both.
- Dev is the same commit as public main in both repos, and alpha is ahead of it, so the release is a fast-forward.

## Changed today (12-27)

MeebUI
- Nameplates (off by default, and tonight's build ships them off): plates.lua, platecrowd.lua, platename.lua, nameicon.lua, ring.lua.
  All of it, with what is open and how to test: .github/nameplates-handoff.md.
- Settings pages (28e6420): widgets.lua (W.section is a card, W.col, W.more), gui.lua (page 'timers' is now You, 4 tabs;
  Target bar's 4th tab is Focus; you_key: which reset owns the self bar), guifind.lua, plates.lua page() and page_more(),
  snap.lua S.behind, small column edits in party, goomchat, hbpage, chatpage, aaev, vanish, autojoin, tourist, hivemind.
- meebChat (9a73b43): starts again by itself after a draw error, the game's log is back meanwhile; .txt chat logs (chatfile.lua, off).
- Menus keep off the number box, the party hover box (baa77eb). Tells and word alerts: sounds, off.

MeebSwap
- /meeb gear and /meeb pack end by moving job gear to a Wardrobe with room (8c60e05: gcmove.lua, gcmoogle.lua, gcinclude.lua).
- Low ammo warning (off), Barrage gear in True Shot range, /rset.

## Review here first (most likely places for a bug)

1. gui.lua: page_timers, tab_you, you_where, tab_tb_focus, G.render (W.cards, the few frames of SetNextWindowFocus after a page
   change or a click: G.front, G.had_focus). Not drawn outside the game: ZoneLines, Job Change, Shorthand, meebChat > Colours.
2. widgets.lua: card heights are last frame's, W.fold depth, the style colour pushed in W.cards and popped in W.cards_end.
3. snap.lua S.behind / S.behind_end: a clip rect pushed must always be popped, also when drawing in between fails.
4. plates.lua / platecrowd.lua, newest (105f98a, never seen in game): the fixed places of party plates (C.block, JOIN / LEAVE), the
   frame and crystal on a targeted member (tidy.marked), the dark block or strip behind icons (tidy.grounds). Also: a slow frame over 9 ms was seen in game, the cause isn't confirmed. /mui plates cost shows the slowest.
5. meebui.lua 0x00D and 0x037 handling for the mastered stars, with nameplates on.
6. gcmoogle.lua: the 'tidy' step after Pack, and a run cut short by zoning.

## Seen working in game / not tried yet

- Seen: nameplates in Apollyon (AoE sleep on every mob with timers, HP % and distance in piles, two columns, red and blue edges),
  the set editor fixes of 12-23, the solid selected row in meeb menus, meeb's own cursor, chat search (H doesn't heal).
- Not tried: fixed places for party plates, the target frame and the bigger party names, the settings pages, chat logs, meebChat starting again, windows keeping off each other, /meeb gear's Wardrobe move,
  low ammo, sounds, and most meeb menus.

## Decided by the dev

- meeb menus stay fully opt in, no prompt. Config pages stay the game's. One click for lists and menus, two for NPC choices.
- Easy for players who don't read. No new options just to cut clutter. Options belong on the page you're on. Settings: refine, no rework.
- Nameplates: bazaar matters more than linkshell, icons beside the name, party plates keep HP bar, % and distance, own plate obvious.
- The party list stays as it is. The next full release is 1.0.0 (never 1.0), Dec 31, on the dev's yes.

## Tonight's release

0.99.22 for both, from alpha. The dev has the steps. Before it goes out: fixes only, nothing new. Loading, zoning, old saved settings and
every settings page were run outside the game next to 0.99.21: no new error (shared folder: handoff/tools/look/boot3.sh). Not seen in game:
- Ship: settings pages, party hover box, the hotbar start box and tags, Get gear and Pack's bag moves, faster swaps.
- Ship, off until turned on: nameplates, chat logs, sounds, low ammo, meeb menus, meebChat, fonts, burst gear mid-cast, bar as a tab.
- If a check fails in game: hold back that addon. A fix after release goes out as 0.99.23.

## Must-pass tests for 1.0.0

The 12 at the top of .github/test-list-1.0.md. Add new tests there with the next free number (38).

## Files

Free: everything, the settings files and all nameplates files. Claim on the board before you edit, pull before each push.
