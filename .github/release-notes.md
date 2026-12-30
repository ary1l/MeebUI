## MeebUI 0.99.25

- meebChat: an NPC's line shows once. For some players each one came up three times.

## MeebUI 0.99.24

0.99.22 was held back for one more nameplate fix. Everything in it is here.

The short version:
- **Settings are tidier**: every page looks the same, the common options come first, and your own bars, buffs and recasts have a page called You. Your settings stay as they are.
- **Hotbars are easier**: right-click a slot to move a bar, set it up or turn it off, and a window for your palettes. They can show only while you hold Ctrl, Alt or L2 / R2.
- **Right-click a buff to cancel it**, on your self bar or in your buffs' box.
- **One font for every window**, if you want another.
- **meebChat**: search, alerts with a sound of their own for each word, chat logs as text files, and it starts again by itself if it ever stops.
- **Combat sounds**, if you want them: pick which moments of a fight make a sound (`/mui sounds`).
- Off until you turn them on: Nameplates (a first test version, `/mui plates`: health, debuffs, casts and skillchains right over each enemy), meebChat and meeb menus.

Everything:
- meeb Check no longer turns itself off on players with some linkshell names (the name came without its color).
- If a meeb menu ever turns itself off after an error, the game's own window comes back instead of an empty box.
- **The Bags box** (point at Bags on the self bar or the gear grid's strip) is half as tall: free slots of the four bags on top, wardrobes under them in two columns, in the meeb menus' look.
- Move windows: samples stay behind the settings window.
- Move windows: your buffs, debuffs and recasts boxes have an outline with their name, like every other window.
- **Copy settings brings every window's place along**: a new part, Window positions (ticked), has the place, size, lock and attached edge of every window: meeb menus, bars, party list, minimap, meebChat, hotbars and MeebSwap's gear grid. Unticked, the other character keeps its own places. Characters that are logged in take a copy within 2 seconds, with or without MultiSend, and on a smaller screen every window stays on it. The files from before go to that character's backup folder.
- Save as starter and Put starter here keep the places of the meeb menus and what is attached to what.
- AAEV: a chart you had dragged no longer goes back to its old place after settings are copied to that character.
- meebChat: a gear beside the magnifying glass opens its settings, and closes them again.
- The game's Count box (buying or moving part of a stack) stands clear under the meeb list every time it opens. Before, only the first one was moved and later ones were hidden behind the list. The game's own Yes / No does the same when meeb's isn't on.
- meeb menus stay readable on bright ground: however faint Look & game UI has the panels, a menu's back is dark enough for its text (the item, shop and bazaar lists darker still). The menus' own Panel opacity still sets how see-through they may get.
- meeb Items, Shop and the bags' lists always show whole rows.
- Move windows: the bar that says so stands clear of every sample.
- **meeb Shop shows other players' bazaars too** (with meeb Items on): every item with how many there are and its price in columns of their own, red when you can't pay, the lit item's stats, the price of the whole stack and how many you carry. Augmented or signed gear keeps the game's own box beside it. Buying works as before, with the game's keys and its own questions; a click buys nothing. If MeebUI isn't sure what the game has lit, the game's own list comes back.
- MeebUI asks the game which windows are open once a frame, not about a hundred times. Vanish no longer looks at every place in the zone on every frame, and an empty blacklist costs nothing.

**New**
- **Combat sounds** (all off by default): Settings > Combat sounds, or `/mui sounds`. Tick what you want to hear: weapon skills that land (or only from a damage you set) or miss, magic bursts, critical hits given and taken, hits for 0, drains, KOs, enemies defeated, SP abilities, Corsair busts, cures, misses, ninjutsu, warps. Each has its own sound, a play button and whose it is: you, your party or your alliance. Your own short .wav files work too. In a big fight sounds don't pile up, a KO comes before the rest, and a meebChat alert is never cut off.
- **Your first hotbar is easy to move, set up or turn off**: a new character's empty bar has a box on it with Move and resize, Add actions and Turn it off. Turning it off says how to bring it back, and its keys go back to the game. While a bar is empty the game keeps its keys, so your Ctrl and Alt macros still work until you put the first action on it.
- Any hotbar or crossbar: right-click a slot to move and resize it, open its settings or turn it off. Settings > Hotbars now starts with your bars, each with an on/off tick. Or type `/mui hb off` and `/mui hb on`.
- **Hotbars only while you hold Ctrl or Alt**, like the game's macro bar (off by default): Settings > Hotbars > Hide when idle > Until Ctrl / Alt. On a controller, hold L2 or R2. Every key still works while they are hidden.
- Windows attached to the top of your hotbars, like the minimap and MeebSwap's gear grid, slide down when the bars hide on idle and back up when they show.
- Buffs, debuffs and recasts in a box of their own: icons can be as small as 12, with their times in small text under them. For buffs alone, set Buffs to Own box on Settings > You and leave the self bar off; Buffs > Show as > Row of icons has the size and how many go in a row.
- **A strip on MeebSwap's gear grid** (off by default): your job, the party leader and quartermaster signs and a Bags button, like the clock on the minimap. Settings > You > Job, party signs and Bags on the gear grid. Above or below the grid, with or without the self bar.
- **Right-click a buff to cancel it**: its icon on your self bar or in your buffs' box. Point at it first: the last line says so if it can be cancelled.
- The meeb action bar takes the width of the window it is attached to: with Move windows on, let it go on the top or bottom edge of your self bar.
- Self bar with Fixed size: turn recasts (or just job abilities) off on Settings > You and the empty line under your buffs goes away. A second line comes only when it's needed, and the bar grows upward from the window it sits on.
- A new character's hotbar starts left of your character, not over them. Bars you already have stay where they are.
- Hotbars and crossbar: a bar with two palettes or more says which one is on and how to switch. On a hotbar, hold Ctrl or Alt: a small tag beside it names the palette (click `<` or `>`). The crossbar shows the button while you hold L2 or R2, and after a switch how to go back. Right-click a slot > Palette works on both.
- **Palettes window**: right-click a slot > Palettes, click the name on the tag beside a bar, or `/mui hb pal`. See every palette of your job, use, make, rename, copy and delete them. It also says, with your own actions, what goes away and what stays on a bar when you change subjob.
- Right-click a slot > **Show only on** > BRD/DNC: that action shows on that subjob and goes away on others. **Show on any subjob** puts it back.
- The Bind window's Save to says where an action will show: "BRD, any subjob", "BRD/DNC only", "This palette", "Every job".
- Hotbar and crossbar names that don't fit their slot show the whole word in smaller text (Savage, Fighter, Atonement, Stoneskin), or a short form like Tact, HSamba and HLullaby, instead of being cut off. Two actions on a bar never share one, and the hover still has the full name. A label you typed yourself keeps its words.
- Hotbar Undo still works after a reload or relog (the last 30 steps).
- Deleting a palette names it and asks first, and it can be put back later, even after a relog.
- **meeb menus and meebChat fit together**: a menu, list or prompt that would open over meebChat, another meeb menu, your bars or the game's gil box opens at the nearest clear place instead, and goes back to its own place once that is free. Where you dragged it stays saved. An expanded meebChat window goes back to its size while the game asks for gil or a number under it, and the game's count box is never under a meeb window. Off: Settings > Look & game UI > meeb menus > More options, or `/mui room`.
- **Settings pages no longer send you to each other**: what belongs together is on the page you're on, and it's the same setting wherever you change it. Party list, You, Minimap, Rings, meebChat and Target bar can hide the game's own version of what they replace. Copying settings between characters has its own page, Your characters. When Lock all is on, you can untick it beside any Lock position.
- **Settings are tidier**: every page has the same look, a card for each group of options, buttons in one column, and the options you rarely change under a closed More. Nothing was removed and your settings stay as they are.
- Settings > **You**: your self bar, buffs, debuffs and recasts on one page (it was Timers, and a tab of the Target bar). Its reset covers the self bar too, and the Target bar's reset leaves it alone.
- Settings > Nameplates starts with the few options most people change. The rest are under More.
- Sample bars and the meebChat typing bar no longer cover the settings window.
- You > Buffs asks for whole kinds once: with Only ticked, one tick per kind (All songs ...). A buff that a whole kind already shows or hides is ticked and grey, so every tick says what you will see. Ticking Maneuvers now shows them even with Other off.
- **Fewer short freezes**: with meebChat on, some lines stopped the game for about 30 ms (it looked up the game's chat colors from scratch every 10 seconds). MeebUI also tidies its memory in small steps all the time now, not a lot at once.
- `/mui perf on` records what each part of MeebUI costs a frame, `/mui perf off` writes it to a text file (config\addons\meebui\perf). For when something feels slow. No names are in it.

**One font for every window**
- Settings > Look & game UI > Look > **Font**: any font installed in Windows, for settings, hotbars, timers, meeb menus, treasure pool, minimap and the rest. Pick one, then press Reload MeebUI now. meebChat and the target bar follow it unless you give them their own. The party list and ZoneLines' labels keep their own Font settings.
- A font that crashes the game when it is first shown is left out on the next start, and MeebUI says so.
- `/mui font reset` puts the default font back if you can't read the one you picked.
- meeb menus get wider when the font needs it. Prices and counts in the Items and Shop lists no longer sit under the scroll bar.

**Target and focus**
- **Pick the target bar's font**: Settings > Target bar > Target > Font, above Text size, the same way as meebChat's. It covers the bar and its panels, the focus target, the self bar and the meeb action bar. Names too long for a wide font are shortened, and the times under debuffs get smaller so they still fit.
- Focus target: its cast and ability strip, skillchain window, debuff row and Absorb-TP row stack in the target bar's order and follow its settings (Mob's row, Extra panels stack, Strip below the bar). They no longer cover each other. The mob's debuffs now sit above the focus panel unless you set Mob's row to Below.
- Move windows: the name of the target and focus bars sits above the action strip, not on it.
- Move windows: the sample Choose and Yes/No boxes open clear of each other and of the settings window until you place them.

**Debuffs on enemies** (target bar and Nameplates)
- Sleeps no longer vanish from the row while the enemy is still asleep, and go as soon as it is hit, acts or wakes. Steps (with their level's icon) and Violent Flourish are followed too.

**Nameplates** (off by default, first test version)
- `/mui plates`: each enemy's name, HP, debuffs and buffs with their time left, and what it is casting or readying, as one plate just above the enemy, sized to how big it looks.
- Every plate has the same parts in the same places: name over a thin bar, icons at its end, then HP % and distance, in one box; your target's is a little bigger. One that doesn't fit whole isn't shown. A party member's weapon skill shows by name from the start.
- Skillchains: under your target's plate a strip with the skillchain, the elements to burst as colored tags and the seconds left on a line that runs out, the same as in the target bar's window. Another enemy with one open has small tags and the seconds beside its plate, and never folds. Settings > Nameplates > More, on by default; the target bar's own window stays as set.
- Treasure Hunter: a small TH tag over your target's plate, with the level once a proc has shown it, as on the target bar (on by default).
- Boxes have the target bar's colors: NPCs, chests and doors green (name and distance, no HP bar), players and your party blue, pets teal, enemies dark, with the same stripe. They follow Settings > Look > Panels, but never get so see-through that a name is hard to read. Your party's plates have the same box as an enemy's, with HP % and distance in it.
- The target cursor stands right on your target's nameplate and goes where that goes, over all other plates; the one you are picking (`<st>`) has the second color. Without a plate it is over the head as before.
- On your target and what is fighting your group, or `/mui plates target` / `/mui plates all`. Players, trusts, pets and NPCs get plates too, with debuffs only, each with its own choice. All of it is on its own page: Settings > Nameplates.
- **Party plates**: a plate only for a party or alliance member who is under 75 % HP or whom you target. Everyone else keeps the game's own name. Always, Only your target and Off are choices (Settings > Nameplates > Party plates, or `/mui plates party`). Your own plate is a switch of its own.
- Plates sit right over the head for every race and body size, on mounts and chairs too.
- With Party plates on Always, a member whose plate would lie on the enemy you fight goes into the +N beside your plate. The +N shows the lowest HP in it, under 75 %, and the worst debuff.
- HP bars on your target, on every enemy fighting your group, and on you and your party. Only the target, every plate or none are choices.
- **Out of the way when nothing goes on**: you and your party are plain names then, in the game's size and colors, like everybody else around you: no box, no bar. The plates are back at once in a fight, or for whoever is hurt, casts, has a debuff or is targeted, and go again 10 seconds after. In towns only your target has a plate.
- The distance on your target's plate has the target bar's colors: green in range, orange just past it, red beyond.
- Your target stands out: with an enemy targeted, the other enemies' plates are smaller and fainter, but for one that is casting (Fade the others).
- Debuffs sit right beside the name they belong to. Icons are as big as fits the names, but never too small to tell apart; with no room there are fewer, the worst first, and +N. Debuffs have a red edge and buffs a blue one, debuffs nearest the name. Point at one for a small box with its name, a sharper picture and its time left (~: an estimate); clicks still go to the game. Above or under it are choices; an icon always has the same spot, right at the end of its bar, and icons never swap places. Every enemy with one of your group's debuffs has a plate, also without a red name, and sleep comes first and is never faded. The game doesn't say how long a sleep lasts: after its base time the icon shows ? and stays until the enemy is hit, acts, or the game says it is awake. What landed before you were near can't be known.
- In a crowd only the plates that fit show, each right at its owner. The rest fold into a small **+4** beside your plate, or one at the edge of the fight for enemies, with how many of them sleep; it never lies on a plate, and there is never a +1. Point at it for the list: each one's plate, small, beside the +4 where its arrow points, never over you, your target or your party; clicks still go to the game. You and your target always show; then party members in trouble (few HP, doom, sleep, petrify, charm), who is casting, and your party in list order; for enemies the one that casts, those that are awake, a sleep about to end, then the nearest. If somebody in trouble doesn't fit, the +4 turns red. Plates come back once there is room again, after a moment, so nothing jumps about. Who is past At most (18) gets a small name in place of the game's big one. A dead enemy's name goes away.
- A targeted party member, or you, gets a bright frame in the target cursor's color with a crystal pointing at it and a bigger, brighter name; the one you are picking (`<st>`) gets a second color.
- Name, bar, icons and numbers share one box. An enemy that shows icons always shows its HP bar.
- Your party's plates show what they cast, with a bar, and flash abilities and weapon skills. It stands in the plate's own box, right under the HP bar, and the box's edge lights up in its color meanwhile, for enemies too; one that casts never folds and is drawn over the others.
- Your own plate is easy to find: a white name, a bigger bar with a thin edge and the HP % in it, over your head. It is the same size however far the camera is. Your debuffs are beside it, as big as in the debuff box, with their time left, also with your own debuff box off. In a fight it goes under your feet when it would lie on the enemy in front of you, and comes back over your head when the fight is over. Other plates that lie on your target have a see-through box.
- On GEO your luopan has a plate with its HP. Other players' luopans have none, as in the game, unless one is your target; tick "Other players' luopans too" to see them.
- The target bar can stay away while your target is on the screen, yourself too, and come back when it is off screen or behind you (Settings > Nameplates > Enemies, off by default). A chest, a door or anything else without a name over it gets one with its distance as your target, and with no plate to see the bar shows. It never shows for a dead enemy, and only comes after half a second without the plate, so it doesn't flash at a kill, a new target or a turn of the camera. With the plate back it goes at once. The skillchain window stays. While it stands in for a target off the screen it has the bright frame and crystal your own targeted plate has, in your cursor's color, so it is easy to find.
- The small word Bazaar is on the plate of every player who has one, as soon as you see them, with no need to check them: party, your target, and in the list of a +N (Settings > Nameplates > Bazaar). Where the game writes the name, its own bag shows it.
- meeb's names look close to the game's; the linkshell pearl in its colour is a tick of its own, off by default. Size, letters, outline, colours and font are choices (Settings > Nameplates > Names).
- Names no longer show through meeb's see-through windows: while Nameplates are on, one that is under a window is hidden.
- Or keep the game's own names (Whose names: The game's), with or without the Nameplate plugin: meeb adds its bar, icons and casts at them. In a crowd only bars that don't cross another bar or name show: your target's, yours, then who stands in front. The stars of a mastered job are hidden; tick Stars of a mastered job to have them.
- `/mui plates up 5` or `down 5` moves the plates. The page's last lines say what they cost a frame, and what the slowest frame since loading was at.

**Party list**
- The list is as tall as the members it shows: no empty rows under it. Let go at the bottom of the screen, it stays on it and grows upward as people join. (Fixed size on: room for 6, as before.) In Move windows, empty alliance lists show the room a full one takes.
- Your party's job text stays inside the list: a wide one (THF99) is drawn a little smaller instead of sticking out on the left.
- **Stack alliances** leaves no gaps: each alliance sits right above the list below it, and they close up as people join and leave or when your own row is hidden. Lists you moved by hand stay where they are; press Snap alliances above party to stack them.
- The party cursor check no longer reads the game's memory after the pick has closed. That read could have unloaded MeebUI.
- **The box for a member's gear and recasts, and the one for a buff's time left**, look like the list now: its font, outline and job colors on a rounded panel. They open beside the list, level with that member, so they no longer cover anyone's row.

**meebChat**
- meebChat: "Enter to continue" no longer stays after a talk is over. It was missed when you pressed Enter right away; now it only shows while the game is in a talk that waits for you.
- **Pick your own font**: Settings > meebChat > Window > Font, above Text size. Any font installed in Windows; point at one in the list to see it, then press Reload MeebUI now. It's for every character on this PC, and Back to default undoes it. Japanese text and symbols still show with any font.
- The arrow keys scroll an expanded chat window however you expanded it: left / right a page, up / down a line. Until now only numpad + gave it the keys. They don't turn the camera until the window is back to its size (Escape).
- Escape brings the log back to its newest line after scrolling, with numpad + and the arrows or with the mouse wheel, expanded or not. With a game menu or the chat line open, Escape closes that first. Until now it stayed on the older lines.
- While you're scrolled up, the button at the bottom says how many new lines came in since (`12 new`), and turns pink when one of them is a tell to you. Click it for the newest line. A log left scrolled up through a very long fight no longer goes blank.
- **Chat logs** (off by default): Settings > meebChat > Window > Save my chat to text files. One plain text file a day for each character, with the time and channel of every line; battle lines only if you ask for them. Old files stay unless you pick Zip or Delete and after how long. They stay on your PC, and Copy folder copies where they are.
- The game's list of chat modes (Commands > Chat: Say, Tell, Party...) opens just above meebChat instead of behind it.
- **meebChat can't get stuck**: if it ever fails to draw, the game's own chat log comes back at once and meebChat restarts by itself. One odd line can't blank the window or go missing.
- **Find a line**: point at a chat window and click the magnifier (or right-click > Find in this log, or type `/mchat find moonshade`). Type a name or an item and the tab shows only the lines with it; click another tab to look there. Escape or the x shows every line again.
- **Alerts** (none until you add one): Settings > meebChat > Alerts. Type a word, and a line with it lights up and plays a sound. Each word has its own sound, color and on/off, and where it listens. The game's own messages count (drops, buffs wearing off), and auto-translate phrases. Ready-made ones, a click each: your name, tells, party invites, a party member down, a buff of yours wearing off. Or right-click a line in meebChat > Make an alert from this line, or type `/mchat alert Kraken Club`. Your own lines don't set them off.
- **Your own sounds**: put a short .wav in MeebUI's sounds folder and pick it from an alert's sound list. The page shows the folder, and Copy folder copies it for you to paste in Windows' file window.
- **Battle lines in your own colours**: Settings > meebChat > Colours > Battle lines has a colour each for Defeats, Effect wears off you, party (with alliance, other players, pets and trusts) and enemies, and Out of range / unable to. Names and effects keep theirs, lines already in the chat change too, and Default puts one back. Nothing changes until you pick one.
- **New action glyphs**: all redrawn, one style. Lines that start a cast (hourglass), an enemy's move (!) and drains (drop) have their own now. "X defeats the Y" lines get a skull, in your Defeats colour if you picked one. Text edge (outline or shadow) covers the glyphs too. Your glyph colours and size stay as you set them.
- Action glyphs match the line better: a kill, a dodge or lost shadow, a status move and a dispel no longer show the buff, slash or heal glyph.
- Settings search finds meebChat's own options (font, text size, typing bar, colours), the party list's font and ZoneLines' labels, and lists the closest names first.

**Battle log**
- A round of several hits shows the total, then each hit, as area spells do: `188 hit → Mob (100, 88)` in place of `[x2]`. Added effects and spikes too. Misses and shadows, with no damage to list, still end in `[x2]`, and a round that did 0 in all shows just the 0. meebChat > Battle log > Show each hit turns it off.
- With Crits on the same line, the `!` marks the hit that was the crit (it could mark the ones after it).
- A monster's area attack that hit one of you and also missed or crit in the same round no longer stops with an error.
- Your own item results that give several of something (`Tolba's coffer → You (3 Tolba's shells)`) go to Combat in meebChat with the other item lines, not to System.
- "No effect on that pet" is written in the resist colour.
- In meebChat, "about to wear off" and "out of range, unable to cast" go to Combat with the other wears off and out of range lines, not to System.

**Hivemind**
- Characters in the same linkshell no longer get a line twice (once from their own game and once from the other character), also when it is linkshell 1 on one and linkshell 2 on the other.
- Someone saying the same thing twice shows twice on your other characters, and the same words in two different linkshells both show.
- What you say in a linkshell, or tell another of your characters, no longer comes back to you through that character.
- New: Settings > Hivemind can stop a character passing on its linkshell or its linkshell 2 (`/hm ls1 off`, `/hm ls2 off`). Both start on. The page and `/hm status` name the characters in a linkshell with you.

**meeb menus (experimental, off by default)**
- meeb versions of the Mog House exit door (and its areas), the tutorials (/primer), Trust Ascension, Alter Ego Points with levels and costs, and Search's Name and Level boxes when you narrow a search.
- meeb Map steps aside for the tutorial's pictures.
- The game's help bar no longer comes up empty across the top of the screen when you leave a meeb menu. It still shows with the game's own menus.
- NPC choices: the item an NPC is talking about (Temenos and Apollyon Furnace, Porter Moogle) shows in a meeb box with its stats, in place of the game's.
- meeb Check looks like meeb Equipment: bigger slots, and the piece you point at shows its name, stats and who can wear it. Also the player's master level and linkshell.
- meeb Shop: the list is as tall as its items, prices line up and are red when you can't pay, and the item shows its stats and how many you carry.
- meeb Items: an empty storage bag, and Mog House > Storage, show as a meeb list instead of the game's.
- Mog House > Storage's list of bags is a meeb list too, and one click opens a bag (at a moogle as well).
- "No MeebSwap file for this job": clicking Make one no longer gives an error.
- meeb Items and bag lists: the count reads like the game's (Inventory 80/80); temporary items are counted apart.
- meeb Items and bag lists: a click opens the item you clicked. The game's cursor goes there first, and if the game has another item on that row, nothing is picked and its own list shows.
- meeb Items: two stacks of the same item now sit in the game's order, so the lit row is the stack the game will use.
- meeb Items: the lit row is always the item the game will use. If MeebUI can't be sure (two stacks it can't tell apart, a shop list it can't check), the game's own list shows instead. While trading, and in a shop's Sell list, the game's own list shows.
- meeb Items: when the game's own list stays (a list MeebUI doesn't handle, like Mog House > Storage), no more lines in chat about it, and the game's item count box goes back to its own place.
- Moogle > Change Jobs: Main Job and Support Job show the job you have on now, and the job list tags your main and support jobs in gold.
- meeb menus: darker panel by default for new setups (80%, was 60%; yours stays as you set it). The row you're on is a solid bar in your theme's color with dark text (white on dark colors), and where a menu has an option set now (Change Jobs, Job Points) it shows in gold with a gold dot at the row's end.
- meeb Widescan (off by default, `/mui scan`): beside the game's Widescan list, find a name, nearest first; click tracks, right click targets.
- meeb Blue Magic (`/mui blu`, or beside the game's Set Blue Magic menu): every spell you can set, with its points and job trait. One click sets it or takes it off, and a Find box finds it.
- meeb Automaton (`/mui pup`, or beside the game's equipment menu for it): head, frame and attachments the same way, with the room left per element.
- meeb lists, beside the game's windows: the Delivery Box's contents by name with who sent them, what you have on sale at the Auction House and for how much, both sides of a trade by full name and count, and a guild shop's whole list with prices and how many are left.
- Auction House with meeb lists on: a category's items in meeb's look with how many are up for sale (singles and stacks), a Find box, and what each item does. One click opens an item, also further down the list. Price history shows the last sales newest first: price, when, seller and buyer.
- With the meeb main menu on, the game's small option menus are meeb lists too: sorting, item moves, friends, party languages, macro and equipment set options, gardening, furniture layout, Remodel and Monstrosity. One click picks and right-click goes back, as in the other menus (also Party, Missions, Change Jobs, and Use / Drop on an item); rows that throw something away need a second click.
- meeb Macros (`/mui macros`, or beside the game's Edit Macro): the set you're on by name, what the macro you point at does, and buttons to change set or book. Editing stays in the game's own editor.
- Synthesis with meeb lists on: beside the game's window, the crystal and ingredients you put in, how many of each you have and how many times that is enough. Synthesis > History is a meeb list too; one click puts a recipe's ingredients in.
- meeb menus grey out what the game has switched off, like Layout in a rented Mog House, and say why when you point at it.
- In Monstrosity: the main menu's second row reads Customization, meeb Status takes the place of the monster's status page (species and infamy on it), and the bars say MON instead of ???.
- meeb lists: the Blacklist (`/blacklist`, one click on a name for Delete) and Monstrosity's species with their levels, Faculties with each instinct's cost, and a Find box for the names in Naming. As a monster, Status > Job Levels shows your species' levels first.
- meeb Items and bag lists take the game's own order from its list, so using up or gaining an item no longer brings the game's window back.
- meeb menus: small print is lighter and easier to read over a bright scene, and long names aren't cut at a big text size.
- meeb Equipment Sets (`/mui equipsets`, or beside the game's Edit Equip.Set): your saved sets by name with every piece in them. One click wears a set.
- meeb lists for Gardening (what's in each pot and when to harvest or feed it), Mog House furniture (what's placed) and Monstrosity (your species, levels and instincts).
- Target bar: while the target arrow is up for an item (used from Items, or a hotbar item with <st>), it names the item.
- Action bars: jumps and other job abilities that hit like a weapon skill (Shield Bash, Steal, Mug, Angon, Tomahawk and others) show their own name, not a weapon skill's (High Jump read as Avalanche Axe). A weapon skill's name now comes from your own request or from when it lands; a party member's reads "Weapon skill" until it lands.
- Target bar: the burst window timer no longer stops early after a weapon skill with no skillchain property (Sanguine Blade, Mystic Boon, Spirit Taker, Spirits Within, Myrkr...), a Jump, a Bash or Steal on the mob.
- `/mui listprobe off` (or `stop`) turns the automatic probe off.
- meeb Items (Inventory, bags, storage), meeb Equipment and meeb Bags: a piece of gear shows its slot, level and the jobs that can wear it, as meeb Shop does. A long list of jobs wraps between jobs in both.
- meeb lists (Search Results, Linkshell and the others): the picked row stays marked, dimmer, while a box it opened (Options) is up.
- meeb item box: an NPC's item box that stays up after the talk ends (gear reforging) shows in meeb's look too.
- meeb Equipment: a piece's whole text shows, with its augments beside it, in a box along the bottom instead of a small one that scrolled. Gear totals sit beside Resistances, and the list of gear for a slot is about twice as long.
- meeb Commands: the game's Chat menu (Say, Tell, Party...) no longer shows through a list after you leave Chat.
- meeb trade and Delivery Box summaries sit beside the game's bag list instead of over it.
- meeb Inventory opens beside a storage bag's list instead of over it, and the moogle's panels clear both. Only the list you are in has the solid row. The game's help bar is hidden there; the list itself says where Enter moves the item.
- meeb menus move out of the way while the game's gil or number entry box is up (an Auction House bid was typed under meeb's list).
- meeb menus: when an NPC asks for a number, the game's "Enter number:" bar is hidden while meeb's box shows what you type. Typing, Enter and Escape work as before.
- meeb Linkshell list: which shell is No.1 and No.2 is no longer swapped.
- meeb trade and Delivery Box summaries show your Inventory room, and a trade says when what you're given won't fit.
- meeb Abilities list: the Weapon Skills list is titled Weapon Skills; the game's help bar at the top no longer shows over the list (back while you pick a target); the target bar's menu box no longer says Ready for a weapon skill under 1000 TP.

## MeebUI 0.99.21

The last big step before 1.0. The big changes are a gentler start for new players, windows that sit on each other properly, and a focus target that shows as much as the target bar. The meeb menus are still being worked on: they are off until you turn them on.

**New players**
- Change to a job with no MeebSwap file and one small line offers to make one. Nothing is written without a click, and Never ask turns it off.
- The Welcome window no longer lists old command names to people who never used them.
- `/mui help` opens the Commands page, and `/mui help focus` searches it. A word `/mui` doesn't know gets one line in chat, not the whole list.

**Target, focus and self bar**
- Focus target: shows the skillchain and magic burst window and the Absorb-TP row for its own mob. Right-click its panel to drop it.
- The target bar and detached panels sit on the window you let them go on (a hotbar, meebChat), drop when it hides and come back up with it. One hotbar can carry the target bar and the self bar side by side.
- Self bar with Fixed size and two rows: buffs that don't fit go on at the start of line 2 at full size, with their timers.
- Action bars: a mob's auto-attack with a garbled name shows as "Attack".

**Fixed**
- Reset target bar defaults keeps the choices of other pages: the Blue Magic list's text size, numpad 5 and the meebhide plugin.
- Numpad 5 doesn't switch to first person (off by default): press it twice quickly to switch anyway, so you can always get back out.
- Treasure pool: a lot or pass the server doesn't answer is sent again, 3 tries at most. Hiding the game's pool also hides its lot box.
- Content timer in Odyssey: Izzat shows as a whole number, and chat says why when the game's own bar can't be hidden.
- meebChat: an NPC's number or password box ("Enter 0 to cancel") stays in view: the chat stops above it, and its typing bar shows what you type. Numpad 5 types a 5 there.
- Settings: the points tracker is now EXP/LP+CP+EP tracker, so searching any of those finds it.

**meeb menus (experimental, off by default)**
- Settings are simpler: one switch for all of them, one text size, and the rest under More options.
- One click picks a row in menus and lists. NPC choices keep two clicks, so a stray click can't pick a warp or a sale. Right-click goes back, and the mouse wheel turns a list's pages.
- A Moogle's Change Jobs and the Delivery Box's first menu are drawn as meeb lists.
- Linkshell Members shows the member count and the shell's name.
- Items: the row you pick is the item used (an Old Case +1 row could open a plain Old Case).
- An NPC that asks for a number or a word gets a meeb box showing what you type. The game's own box stays.
- Commands: Right on Chat opens the chat modes at once.
- meeb Map and Conquest follow the menus' opacity.

## MeebUI 0.99.20

**New**
- Content timer: with the game's gauges hidden (the default once the timer is on) and the meebhide plugin loaded, Odyssey's Izzat bar at the top left is hidden too (it is drawn outside every game window, so it stayed before). `/mui timer gauges` shows the game's gauges again.
- meebhide: `/meebhide probe draw` (writes which draw calls paint a spot on screen, read only), `/meebhide drop` and `/meebhide izzat on|off` (hide something the game draws outside its windows; nothing saved). For finding and hiding game art MeebUI can't reach otherwise.

**Fixed**
- meeb Equipment: the piece lit or hovered in the slot's list shows in the info box (with its augments and Rank), not the worn one.
- meeb Items / Bags: gear shows its augments, Path and Rank under the description (read by MeebSwap, as meeb Equipment).
- meeb Equipment: gear your job or level can't wear is listed for its slot too, grey and after the rest (not clickable), as the game's menu, so its rank and augments still show.
- Viewing someone's bazaar: the meeb Bazaar check line is printed once, after the list has stopped filling, not once per step.

## MeebUI 0.99.19

**New**
- meeb Magic and Abilities lists: the lit row's description under the list, as the game's help line shows it.
- Welcome: Bars has None (every MeebUI bar off; none deleted).
- Home > Share settings: the text carries the battle log's settings, filters and colours too ("All of MeebUI", or "Battle log" alone).

**Fixed**
- meeb Commands Items: every temporary item is listed (Limbus data cards too), as the game's Items list.
- meeb Magic and Abilities lists: spells and abilities on recast show grey too (charge abilities once no charge is left), as the game greys them.
- meeb Commands Items and Trust: Left / Right page up / down once in the list, as the game's lists.
- The game's Network box no longer flickers back in the top right while a meeb menu is open, with "hide game Network box" on.
- Content timer: after a MeebUI reload inside Odyssey, Limbus, Reisenjima and the like, the count and bars come back (they were lost until the game sent them again).
- meeb Magic: spells that need a buff that isn't up (BLU's Unbridled spells without Unbridled Learning or Wisdom, Addendum, Tabula Rasa, Elemental Seal) are dimmed, as the game greys them.
- Target bar sitting on a hotbar: drops into the hotbar's place while it's hidden (Hide when idle), and goes back up when it shows.
- Target bar: a picked spell whose buff isn't up says Needs Unbridled (or Needs its buff) in place of Ready.
- meeb Commands > Items: a self-only item (Silent Oil, Prism Powder...) waits for a second pick, with you shown as its target, as the game's own Items and self-only spells do (it was used at once).
- meeb Commands: while a self-only spell or item waits for its second pick, the arrows and numpad move you and the camera, as with the game's own arrow.
- meebChat: Escape puts an expanded chat window back (with no game menu or chat line open), whichever way it was expanded.
- meebChat: an NPC's number box ("Enter 0 to cancel") shows the game's own line again, so you see the amount you type.

## MeebUI 0.99.18

**New**
- meebChat: numpad + then Enter expands the log (Enter again puts it back), as with the game's log; + again steps to the next chat window. The arrow keys scroll (up / down a line, left / right a page); the numpad stays yours for moving. Escape lets go and puts every expanded window back.
- meebChat: scrolled up, the view holds still while new lines come in.
- Copy settings (Look page, and Home's settings text): Hotbar layout is a part too (bars, crossbar, their places and look; each character keeps its own actions and macros).

## MeebUI 0.99.17

**New**
- Hotbars and crossbar: Hide when idle (off by default; 10 s, 30 s or 1 min), back when you use a slot, hold a crossbar trigger, Ctrl or Alt, move the mouse over a bar or engage.
- Game UI > Keys: Numpad 5 doesn't switch to first person (off by default).

**Fixed**
- meeb Map: after Change Map, the game's own map shows (the map you picked) until you close the map.
- meeb Bazaar's Set Prices list: an item in Inventory's last slot is read, so the list matches the game's.

## MeebUI 0.99.16

**Fixed**
- Absorb-TP row: only Absorb-TP cast by you or your party or alliance on a monster shows (not other players', and never a monster's on you).

## MeebUI 0.99.15

**New**
- meeb Merits (`/mui merits`): one merit group at a time from a list on the left; - / + raise and lower merits, Raise (clicked twice) spends job points; `/mui merits up|down <merit> [n]`, `/mui merits jp [job] <job point> [n]`, `/mui merits stop`. Shown beside the game's merit menus, it hides them.
- Self bar: One line (off by default): job, role icons and Bags at the end of the HP / MP / TP line.
- Party list: Member frames (off by default), a plate round each member's row.
- Move windows: meeb Yes/No and meeb Choices show a sample box to place them; `/mui move why` says why a window won't move.

**Fixed**
- Pasted settings (Copy / Paste settings) bring the other character's window layout whole, chat windows and snapped windows included.
- meebChat: Backspace after an auto-translate phrase; the Super Kupower lines all in one colour.
- Target cursor on a Mog House door or furniture (the game's own arrow shows there).
- meeb Items: storage bags at a moogle listed in the game's order.
- Recast list: names and icons for Diffusion, Unbridled Learning and others the game's lookup missed.
- meebhide: an update in the same game session no longer fails to rename the loaded plugin; mode hook off (crashed in Odyssey).
- The item count box at a moogle gets the meeb frame.

## MeebUI 0.99.14

**Fixed**
- MeebUI could unload during a fight (often right after a raise or reraise) with party action bars on: looking up the name of a player outside your party read past the end of the game's entity list. It no longer does.
- meeb Items (experimental): moving gear into a wardrobe no longer makes the list fall back to the game's for a moment; a piece in a wardrobe's last slot (80) is listed; the bag and Items lists stay where they opened instead of moving with the game's log; "not gear" and other marks show in full.
- meeb Yes/No (experimental): the raise question ("Allow yourself to be revived?") is drawn meeb style too.

## MeebUI 0.99.13

**EXPERIMENTAL: meeb menus and meebChat.** Both are off by default. Turning either on now shows a box that has to be clicked through (Turn on / Keep off) before it runs, asked once per character. Some meeb menus may not match the game yet; untick one (Game UI page) or `/mchat off` to get the game's own back at once. Reports with a screenshot help (`/mui bug`).

**New**
- Target bar, action bar, action strip and skillchain panel: Slim (off by default), one line each with the fill behind the text. Your box on the target bar: Fixed size (opt in), so it never grows and shrinks.
- Party list: buffs under each member (opt in, Party list > Buffs > Under each member, 1-2 lines); while a member acts, the action shows on the second line.
- Text edge (Off / Shadow / Outline, off by default) for meebChat and meeb menus' rows; the lit row in meeb menus is clearer.
- Odyssey resistance row: elements with the same value share one number.
- meeb menus (experimental): Search > Area, Search Results, Linkshell Members and the Linkshell Member menu, the Mount list, the KO box, a Chat row in Commands, Gil in meeb Equipment, augments in Equipment's slot lists (with MeebSwap), Temporary Items in Items (orange, first), worn and bazaar items dimmed, steady Items description, meeb Check movable, Status pages open in Status' place, meeb Conquest remembers the last conquest figures per character and hides the Region Info map.
- Settings: Home tiles back; Edit layout button on every page; Move windows bar larger and easier to see.
- Treasure pool: Lot all / Pass all go one at a time and lots now take.

**Fixed**
- meeb Commands no longer jumps while engaged (it followed the game's menu, which rides the log's top edge).
- meeb Commands leaves Up / Down to another game menu that has the keys.
- Absorb-TP row: only a monster's Absorb-TP is shown.
- Action bars: newer weapon skills read as weapon skills (Origin showed as Avalanche Axe).
- meebChat: [xN] is only the battle log's attack-round count (double / triple attack); AAEV docked in the log keeps its spot while the log hides; colour examples use made-up names; the typing bar follows the mode picked in the game's Chat menu and shows letters typed after an auto-translate phrase.
- RoE: completed and repeatable objectives set again; search finds the game's shortened words ('behemoth' finds 'Sovereign Behem.').
- Party list: Panels off means no border on the lists; lists kept on screen no longer slide while moving them.
- Timer panel: a moved content window goes back where the game had it.
- Before MeebUI writes into a game window it checks the layout; if a game update changed it, the game's own menus stay.

## MeebUI 0.99.12

**New**
- meebhide plugin ships with MeebUI (Look & game UI > meeb menus > "Load the meebhide plugin", off by default, or `/mui meebhide on`): MeebUI puts it in Ashita's plugins folder and loads it. Game windows a meeb menu replaces then stop drawing altogether (edge lines and boxes too) and stop taking clicks. It needs a recent Ashita v4; if it won't load, MeebUI says so once. To have it at every game start, add `/load meebhide` to your Ashita boot script (`scripts/default.txt` unless your launcher profile names another), with the other `/load` lines. With it loaded, the content gauges the timer panel replaces (Limbus, Odyssey) are hidden by it too, so no line of them is left at the screen's right edge.
- meeb party invite (Look & game UI > meeb menus, off by default, `/mui invite`): party and alliance invites show as a meeb card with Join and Decline in place of the game's. Invites Autojoin answers itself are left to it.
- meeb Map (off by default, `/mui map window`): while the game's map is open, the whole map of your zone and floor shows in its place, with you and the same dots as meebMinimap. The mouse wheel over it changes its size; Escape closes it with the game's map.
- meeb Merits (`/mui merits`): every merit you have spent, your main job's merit groups and each job's job points (levels, cost of the next level, job points, capacity points) in one window. Read only: raising and lowering stay in the game's menus. `/mui merits auto` shows it beside the game's Merit Points and Job Points menus while they are open. Merits fill in after a zone (the game sends them only then); job points once you open the game's Job Points menu.
- meeb Conquest (`/mui conquest`) now also shows Region Info's Campaign page (Allied Notes, areas held, each nation's reconnaissance, morale and prosperity, each area's owner, fortifications, resources and heroism), Colonization page (Bayld, coalition ranks, each area's colonization rate and bivouacs) and Besieged page (Imperial Standing, Al Zahbi's orders, who holds the Astral Candescence, each beastman army's level, orders, forces, mirrors and prisoners) in place of the game's boxes, once the game has sent that map.
- Action bars (Target bar > Mob info > Action bars, all off by default): a meeb action bar (`/mui actbar`) in place of the game's cast bar shows your spell, item, weapon skill or ability with its target, progress and result (done, damage, missed, interrupted). Party list, Target and Focus can each show what that member or mob is doing beside its name (party) or on its HP bar (target, focus), with no added height. "Share a row with the skillchain window" puts the Absorb-TP info on the skillchain panel's line while both show.
- `/mui winlog`: logs each game window the first time it opens (id, zone, where) to config\addons\meebui\winlog.txt, for planning more meeb menus. `/mui winlog off` stops it.
- MeebSwap start: a character with LuAshitacast on but no job file of its own gets MeebSwap's example for its job loaded once (`/lac load common\gcstart`), so LuAshitacast stops saying Profile not found and later jobs load by themselves. Saving in the set editor then writes the character's own job file.
- RoE: `/roe remall` with no words removes every set objective (kept ones stay). The RoE page has Remove all and Remove all on every character (MultiSend), so a crew no longer clears each character by hand.
- Home > MeebSwap gear grid: a Copy to all characters button puts this character's grid spot, size, opacity, background and lock on your other characters (same as `/meeb grid copy`).
- meeb lists (off by default, `/mui lists`): Linkshell, Level Sync, Missions, Quests, the Mog House menus, Auction House category menus, Help, Tutorial, Friend List, Blacklist, a title NPC's Titles and Search's filter lists (jobs, races, nations), Synthesis History and the Emote list show as meeb lists with the game's own rows (Quests' Records of Eminence rows open MeebUI's RoE page); a list that scrolls has an arrow on its first or last row when there are more. `/mui lists off <group>` leaves one group to the game; `/mui lists dump` writes what was read to listrows.txt.
- Native frames (Look & game UI > meeb menus, off by default) now also outline the Merit sub-pages, Linkshell menus, Besieged, Campaign, Colonization, Friend List windows, Blacklist, Tutorial, Help, Macros, the Mog House menus (Storage, Delivery, Job Selection, Layout, Gardening, Room List), the Auction House, Guild Shop and Automaton windows.

**Changed**
- Settings: the pages are listed down the left in four groups (Screen, Combat, Helpers, Help), with a dot beside each one that is on; Home keeps Move windows, Lock all, the gear grid and Share settings. Rings, Cursor and GEO are one Rings page with three tabs. The Look page and the Game UI page are one page, Look & game UI, with tabs Look, Hide game frames, meeb clock and meeb menus. The settings search finds every option as before.
- meeb menus: the box behind a menu's rows (Magic, Abilities, Commands, Items, Key items, Bags) is see-through, and row names take the colour preset's tint. Look & game UI > meeb menus > Look: List background (how dark, default 25%) and Row text (Theme tint, White or Theme accent).
- Look & game UI > meeb menus: every meeb menu and window has its switch in one place. Other game lists (`/mui lists`) and Map (`/mui map window`) are rows in the menus table; the content timer, hiding the game's content gauges and meeb Merits beside the game's merit menus have switches under meeb windows; the trade and list frames and the target bar's mode frames have a heading of their own.
- The built-in Custom icon set (hotbar 'custom' and meeb menu row icons) has the updated art for all 66 icons; same names, so nothing needs re-picking.

**Fixed**
- meebChat: the game's auto-translate word list (Tab while typing) moves beside meebChat; where the game keeps it in place, it gets a frame and meebChat's lines stop above it, instead of running under it.
- Network bar: let go with its right edge on the screen's right edge, it stays there and grows leftward as its numbers change, so it leaves no gap and never runs off screen. It sits top right that way by default. Anywhere else it stays where you put it, kept on screen.
- The content timer is off by default again (0.99.11 turned it on for everyone, hiding the game's own count and gauges). Turn it on under Look & game UI > meeb windows or with `/mui timer`. The game's Izzat and Limbus gauges hide only while it's on; "Also show the game's content gauges" (`/mui timer gauges`) keeps them.
- Hotbar icons from goomui carry over: when MeebUI has no icons yet, the ones in config\addons\goomui\icons are copied once.
- meebChat typing bar: a channel shows before your first plain line (your last login's, with a ?).
- Lift game menus above meebChat: menus now go above every stacked meebChat window, not only the lowest.
- meeb Magic list: an empty list (Blue Magic with nothing set, for one) says "No spells available." like the game.
- RoE page: picks no longer stay picked after Set now, Set on all or Remove (ones that didn't fit stay picked), so an earlier search's picks can't count toward the next. The picked count shows the free slots beside it and how many picks aren't in the list, red when more are picked than fit; setting too many says how many to drop, in place of "6 more needed".
- Settings > Target bar > Reset now resets only the target bar page. It no longer turns off meeb menus and windows, Look & game UI settings or other MeebUI parts you had on.
- meeb Commands: Magic, Abilities, Weapon Skills and Items lists follow the game's own order. A to Z is a choice: Settings > meeb menus > Commands lists A to Z, or `/mui cmd az`.
- meeb Commands: Magic and Abilities now open the game's own spell and ability lists, drawn in meeb's look, so the game's own target arrow offers only the targets that spell or ability can take, as when you cast from the game's menu. Before, some spells (Haste, Protect, Phalanx II...) could pick any NPC, or no party member. Abilities' list of kinds (Job Abil., Weapon Skl., Ranged Atk., Mount, Pet Command) is meeb's too; the Mount list is still the game's. The game's top help bar stays hidden while those lists are open.
- meebMinimap: a map texture smaller than expected no longer crashes the game (seen in Rabao after an update); the map is skipped and the crash line says which size it read.
- Controller: meeb Commands and meeb Equipment take the pad with the crossbar off too (dpad moves, the Library confirm / cancel buttons pick and back out: A / B on XInput, Circle / Cross on DirectInput). Before, the pad only reached them with the crossbar on and otherwise moved the game's hidden menu, so gear couldn't be picked.
- meeb Equipment: over the game's Equipment menu, it now sits on the game's dark box with its gear grid filling it, so the box no longer shows. A spot you moved it to is kept for the Equipment window opened from meeb Commands.


## MeebUI 0.99.11

**New**
- The meeb timer panel also shows the content's own bars (Odyssey's Izzat, Limbus' level and data, Skirmish scores) as meeb gauges, timer or not.
- meebChat: the game's auto-translate list now moves beside the chat windows instead of meebChat cutting itself short around it.
- meebChat: tabs and the expand button now show only while your mouse is over a window, drawn over the top lines, so the log gets the whole height (Tabs only on mouse-over, on by default). A new tell still shows its tab.
- The game's content gauges at the top left (Odyssey's Izzat, Limbus' Temenos level and data) stay hidden. `/mui timer gauges` shows them again.
- meebChat: the mascot (when on) shows in every chat window, not just the first.
- The content timer (Odyssey and the like) now has its own small panel you can drag anywhere, in place of the line in the meeb Commands title. `/mui timer` turns it on or off. It and the meeb Network bar now have the meeb menus' look (plate, mascot, title). The game's own count hides while the panel shows.
- meeb Commands: with the game's keys on the chat log (numpad +), Enter and the other keys are the log's again, so Enter opens the full log as in the game.
- Party list hover tips (buffs, crew recasts) use the meeb menus' see-through plate and border; the Look page's menu opacity sets how see-through.
- Odyssey resistances on the target bar fit on one line: weapon types, each element as a coloured dot and its value, and the CJ pill (text a little smaller when the bar is narrow).
- meebChat: Same width for every window (on by default): drag the side of one window and the others take its width.
- Self bar: the Meeble sits at its left whenever it's on (click: set editor), the job and role icons are centred, and the Gear button is gone.
- Party list shows a star for leaders and a chest for the quartermaster, in place of coloured names and the box.
- With your own row hidden, the target bar shows you as the pick when a party menu's cursor lands on you.
- Party's lists and its Distribution list can be drawn by meeb (test only, /mui main nest).
- Items' sort Options (numpad +) are drawn by meeb. Region Info's Campaign and Colonization boxes move beside meeb's menus, with their points boxes under them.
- meeb Conquest (/mui conquest): Region Info shows meeb's panel in place of the game's conquest map and boxes.
- Hide game frames > Clock: a reload no longer prints the time twice; the game's clock stays hidden after MeebUI unloads (switch the option off, or /clock on).
- meeb Items: right click on an Inventory item has Move to and Drop (asked first) right there, no trip to meeb Bags; the item text wraps to the box.
- meeb Bags no longer grows wider each frame or stops with an ImGui message (the close x).
- meeb Items: Enter on an item shows meeb's own Use / Drop list and Drop's Yes / No (the game's keys still work). Unity's points box no longer sits over the party list.
- meeb menus: the lit row is a soft rounded bar in your theme's colour, without the '> ' mark.
- Self bar: while Hide me in party list is on and you're in a party, the self bar shows a small icon when you're the leader (yellow star), alliance leader (gold star) or quartermaster (chest; hover for the name).

## MeebUI 0.99.10

Your bag space on the Bags button, an opt-in points tracker and network bar, and a lot of work on the experimental meeb menus.

**New**
- Self bar: HP, MP and TP bars are thinner, with their own height in Settings (Self bar height; 0 keeps the old size).
- Self bar: the Bags button's frame fills as your inventory fills (amber at 90%, red when full), and hovering it shows each bag you carry with a fill bar and used / max, plus how many slots are free in all. Your name is gone from the bar; "Your job" shows or hides your jobs and levels.
- Points tracker (opt-in, `/mui points`): EXP, capacity, limit and exemplar points per hour and in total, plus job points and merits earned. `/mui points reset` starts over.
- Conquest panel (opt-in, `/mui conquest`): who holds each region, days to the tally, your conquest points and the nations' standing, from the game's last conquest update.
- Target bar mode frames (opt-in, `/mui modeframes`): the sub-target panel's frame shows which pick is up (Switch Target from meeb Commands, or a spell, ability or item pick), and the focus target panel gets its own colour.
- Network bar (opt-in, `/mui netbar`): your connection and data in / out per second. At zero, Meeble covers its head.
- Hide the game's Network box (opt-in, `/mui nethide`).
- Records of Eminence: 56 more objective names, and the list fills after a zone or any objective change, even with RoE off.
- **Experimental meeb menus:**
  - A see-through look with the theme's mascot and an icon on every main menu row.
  - Status: Profile and Currencies pages drawn meeb, an EXP bar (limit and capacity points at 99), Item level shows 119, Mastery rank.
  - Magic list and Commands show MP cost; hovering a row says what a click does.
  - Items: right-click a row for Use (self), Use (target), its description or meeb Bags.
  - NPC choices and Yes / No in the meeb look, with who's asking.
  - A meeb frame round the game's trade window and the lists meeb leaves to the game (Trust Ascension, Merit Points, Job Points, Unity). Off by default: turn each on in Settings > Game UI.
  - Commands and the Magic list move off meebChat instead of under it.

**Fixed**
- Timers: songs, rolls, SP abilities and job abilities show in the buff timers out of the box (they had to be searched for one by one); saves with Only ticked get those four groups added once, and nothing ticked is taken out.
- meeb Inventory: rows follow the game's Items order (by resource id, the key Ashita notes for sorting), with item id and bag slot as fallbacks; when none matches the game's selected item, the game's own window stays.
- Sortie radar: hides itself in a boss arena (it had nothing to track there) and comes back when you leave.
- Treasure pool: more than 4 items show one line each (icon, name, top lot, time; Mine / Lot / Pass on the line under the mouse; who lotted on hover), so all 10 fit; with 4 or fewer, the full rows scroll instead of growing past 4 rows' height. The title gets its own line when it and the Mine all / Lot all / Pass all buttons don't fit on one.
- Settings > Commands: group headers are a soft tint of the theme's accent instead of solid bars.
- Settings > Timers: with buffs or recasts on the target bar, Kinds shown / Kinds tracked and the buff and ability lists still show (they were hidden, and the target bar page pointed back here).
- The points tracker and MeebSwap's gear grid no longer bounce every couple of seconds when one is placed beside or above the other or the target bar.
- meeb Menu: the row whose list is open (Items while meeb Inventory is up) shows lit in the theme's accent instead of a faint grey.
- meeb Inventory: when its lit row isn't the game's selected item, the game's own window stays (and both are named once in chat), so Enter never acts on an item meeb doesn't show. The game's item description box is hidden while meeb Inventory shows its own. At a Moogle's storage, the Inventory beside the bag's list no longer falls back to the game's window while the bag's list has the cursor.
- Menu > Items: the game's sort Options box (Auto, Manual, Recycle Bin) moves beside meeb's menus instead of covering them.
- Settings > Game UI: the trade window frame's tip no longer shows under the game's-lists row (both tips stacked there).
- Settings > Commands: commands show without the repeated /meebui, their options in grey above the description, no stray asterisks; one command column width for every section, descriptions use the rest of the width, and long ones show about two lines with the rest on hover.
- Bazaar > Set Prices: meeb draws the list of your items with any price already set (view only; you still set prices in the game's own box). If the item count doesn't match, the game's list stays.
- `/mui cmd` with a word it doesn't know (like `trace`) now prints how to use it instead of switching meeb Commands on or off; `/mui cmd trace` lists the game's windows after 5 s like `probe`.
- meeb Shop: the shop's Buy / Sell box is drawn meeb style; meeb Shop's title shows your gil; the game's item box, gil box and help bar no longer show under it.
- Target bar: the target's name always shows in full; when the action in brackets and the name don't both fit, the action is shortened instead.
- Target bar: with nothing targeted, the spell or ability line from a hovered menu row sits right on the self bar, with no empty gap.
- Menu > Bazaar > Set Prices: no more "meeb Items ... found 0" chat line; the game's list works as before.
- meeb Commands' monster pick: the target bar shows just the action's name, without "Tab".
- Menu > Macros > Edit Macro: the game's macro book list opens beside meeb's menus instead of on top of meeb's Menu.
- meeb Commands' monster pick closes the game's menu as it opens, as the game does for its own target arrow, so the arrow keys turn the camera again while picking. Tab / Shift+Tab, Enter and Escape still work for the pick.
- meeb Commands' monster pick: Tab steps to the next monster and Shift+Tab back, as the game's Switch Target keys; the arrow keys stay with the game while it's up. It steps in a steady order (nearest first when it opens) instead of reshuffling each step.
- Monster pick: the target bar says how to move on ("arrows: next" from meeb Commands, "click again: cast" from the Magic list).
- meeb Commands: no Ready now box. Spells short of MP or on recast show grey, and the row under the cursor shows its name, MP and recast on the target bar, as the game's own magic list.
- Main menu page 2: Missions, View House, Bazaar, Macros, Config and Communication lists drawn in the meeb look beside meeb's Menu (rows from dev's screenshots; their own nested lists stay the game's).
- meeb Commands: the kinds of magic and abilities each have their own icon instead of the same book.
- Main menu page 2: Missions, View House, Bazaar, Macros, Config and Communication, and Synthesis History's Options box, open beside meeb's Menu instead of on top of it.
- meeb Items: an empty item list (Synthesis with no crystals) stays the game's, not an empty "Wardrobe 8".
- meeb Commands: Magic opens one list of every spell you can cast now, as the game's menu; Left on its first page shows the kinds of magic.
- meeb Commands: a magic kind's list, Job Abilities and Weapon Skills show alone, without the Commands column or a Find box (Trust and Items keep them), and Left / Right page through the list, as the game's menu.
- meeb Commands / Magic list: spells, abilities and weapon skills that only go on an enemy pick a monster themselves: the nearest (or your target), arrows move to the next one, Enter casts. NPCs, objects and players can't be picked.
- Self-only spells from meeb Commands: after the first Enter the target bar shows you with the spell name every time, with or without a target.
- meeb Commands lists: the list shows whole rows only, at the top and bottom edges.
- Target bar: picking the monster you already have targeted (Switch Target, an offensive spell) shows the second sub-target panel, as the game does.
- meeb Commands Magic list: long spell names are cut with ".." before the MP cost, and the highlight runs behind the MP instead of over it.
- meeb Commands Magic list: a spell that only goes on an enemy is not cast when the picked target is an NPC or object; chat says so.
- meeb Commands: the Treasure row has an icon, and the game's treasure pool list stays visible when you open it from there.
- meeb Commands: after Switch Target, the numpad and arrow keys go to the game again while its target arrow is up, so you can move and pick as with the game's own menu.
- meeb main menu: the Region Info and Synthesis lists are meeb's again: Besieged, Campaign and Colonization can be picked, and the game's own lists no longer show beside meeb's.
- meeb Status: opening Currencies or Currencies 2 no longer crashes MeebUI.
- Trust Ascension, Alter Ego Points and Edit Comment's lists stay on screen instead of running off the right edge.
- Self bar: your buffs, debuffs and recasts box keeps to Box rows when they don't fit on one line (it took a line for each), so Move windows shows it as it will look.
- meeb Conquest: the game's Conquest Status and Conquest Points boxes hide while it shows (the map stays), its help shows on the title line only, and it can take the Look's colour and border (Look > Apply to).
- meeb Status: an Exemplar points bar to the next master level, on jobs with Master Levels unlocked.
- meeb menus have a border by default, in the Look page's border colour and width. Turn it off with Game UI > meeb menus > Look > Border; it's separate from Look > Border, which covers every window.
- meeb menus: a list opened from a menu shows on the side you pick (Game UI > meeb menus > Look > Nested lists open: left or right), and the game's own nested lists (Trust Ascension, Alter Ego Points, Edit Comment, Unity, Merit Points, Map) move beside meeb's menus instead of over them.
- meeb menus: the Close buttons (Equipment, Status, Commands, Bags, Key Items) are now a small x at the top right in the theme's colour.
- meeb Commands / Magic: self-only spells cast on you again (they asked for a party pick the game refused).
- meeb menus: numpad 8 / 2 / 4 / 6 go to the game for moving; the arrow keys move in meeb's menus.
- Main menu, Status and Abilities light the row the game has selected.
- An Enter that picks in a meeb menu no longer also acts on the game's menu.

## MeebUI 0.99.9

A self bar, a focus target, meeb menus and a Commands page. meebChat and the meeb menus are experimental: both are off until you turn them on.

**New**
- Self bar: your HP / MP / TP, job and buffs in a bar of your own. Click Meeble to open the set editor. Gear and Bags buttons (opt-in). "Hide me in party list" beside it.
- Focus target (opt-in, `/mui focus`): a second target on its own panel with its HP, buffs and debuffs. Party members' HP reads zone-wide. Dropped when you zone.
- Target bar settings in 4 tabs: Layout, Target, Debuffs, You & focus. Your buffs, debuffs and recasts can each be off, in their own box, or on the target bar.
- Party list: the TP bar flashes red right after a weapon skill. Hide your own row (off by default).
- Odyssey: the mob's resistances sit right under its bar.
- Settings: Game UI is its own page. A Commands button at the top lists every command, with a Find box.
- Reset all window spots (`/meebui resetspots`): every MeebUI window back where a new install puts it. Defaults fit 1440p, 4K and ultrawide.
- Home: Gear editor and App buttons. Welcome window: pick hotbar, crossbar or both, and a list of the new commands.
- Hotbars: a custom icon folder with 66 command pictures (icons by @hulnivar).
- **Experimental:** meeb menus (Settings > Game UI > meeb menus): Commands, Equipment, Status, Bags, Items, Key items and more drawn in place of the game's own. Some may not match the game yet; untick one to get the game's back.
- **Experimental:** meebChat (`/mchat on`): Ctrl+V pastes, and "Enter to continue" shows while NPC text waits.

**Fixed**
- Hiding your own party row keeps the others in place.
- Target bar spots can no longer be saved off the screen.

## MeebUI 0.99.8

goomui is MeebUI now, with its own chat window, a clock on the minimap and a new treasure pool. Your goomui settings come over by themselves.

**New**
- New name: the addon is `meebui` (`/addon load meebui`), commands `/meebui` or `/mui`. goomui's settings carry over on first load (`/meebui carryover` repeats it), and a startup script that still loads goomui is switched to MeebUI.
- meebChat (`/mchat`): MeebUI's own chat window in place of the game's log. Up to 4 windows with tabs, a typing bar, battle log icons, auto-translate and Japanese text, colours, shrink or fade when idle. Right-click a line to copy it, reply to a tell, copy a link, expand the window or save the tab's log to a file.
- Clock on the minimap (`/meebui clock`): Vana'diel time, day and weather in a strip under or over the map. Game UI page can hide the game's compass and clock. The minimap shows N E S W.
- Treasure pool: item icons, time left as a bar, Lot / Pass / Mine on each item and Lot all / Pass all / Mine all.
- AAEV strip: over or under the target bar (default under), or on its own.
- Share settings: copy all of MeebUI's settings, or one module's, as text to paste on another character.
- Settings Home: each tile shows its main command and lists the rest on hover; Game UI switches sit under the tiles; a Gear grid tile opens MeebSwap's grid settings.
- Hotbars: a smaller hover card.

**Fixed**
- Hiding the game's party list, compass and clock works again.
- Party list text no longer stays blank after a reload.
- RoE settings no longer crash when an objective is removed while open.
- Battle log: one line for a spell that hits many targets for different amounts.
