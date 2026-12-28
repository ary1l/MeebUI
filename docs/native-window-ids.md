# Native FFXI window ids (8 characters, space-padded)

From the client's own menu table, as listed by Team-XIUI/XIUIplus (GPL-3.0, same as MeebUI) in `src/shared/native_menu_windows.hpp` at aeab31e (2026-12-15). Labels and groups are XIUI+'s. Cross-check: ids dev's probes saw on 12-15/16 (meritcat, meritinf, bluehelp, fp_cat, fp_info, quest00, fep, joblevel, masterle, btlskill, mgcskill, trdskill, level, evitem, loot, comyn, query, playermo) are all here; fe_main (Trust Ascension list) is not.

Use: probe / plan ids for meeb menus (U.game_window_*). An id here means the window exists; it says nothing about its row layout. Quote the id with its spaces, e.g. `'prty1   '`.

| id | XIUI+ label | group | variant |
|---|---|---|---|
| `playermo` | Command Menu | commands |  |
| `magic···` | Spell List | actions |  |
| `iteminfo` | Item Details | details |  |
| `shopmain` | Merchant Menu | merchant |  |
| `auc1····` | Auction Menu | auction |  |
| `comment·` | Bazaar Comment | bazaar |  |
| `equip···` | Equipment | equipment |  |
| `mcr1pall` | Ctrl Macro Palette | macros |  |
| `query···` | Confirmation Dialog | other |  |
| `menuwind` | Main Menu | main_menu |  |
| `statcom·` | Status Menu | status |  |
| `inventor` | Inventory | inventory |  |
| `tskill1·` | Synthesis Menu | synthesis |  |
| `prty1···` | Party Menu | party_menu |  |
| `trade···` | Trade | trade |  |
| `searchma` | Search Menu | search |  |
| `link5···` | Linkshell Menu | linkshell |  |
| `cnqframe` | Region Info Menu | region |  |
| `mapframe` | Map | map |  |
| `quest00·` | Quest Menu | quests |  |
| `missionm` | Mission Menu | missions |  |
| `evitem··` | Key Item Menu | key_items |  |
| `friend··` | Friend List | friends |  |
| `configwi` | Game Configuration Menu | native_config |  |
| `myroom··` | Mog House Menu | mog_house |  |
| `guide00·` | Tutorial Menu | guide |  |
| `emote···` | Emote Menu | emotes |  |
| `socialme` | Social Menu | other |  |
| `mogcont·` | Mog House Options | mog_house |  |
| `pupequip` | Automaton Equipment | equipment |  |
| `region··` | Region Selection | region |  |
| `keypad··` | Software Keyboard | native_config |  |
| `keypadus` | Software Keyboard Layout | native_config |  |
| `keypad2·` | Software Keyboard Options | native_config |  |
| `keyselec` | Software Keyboard Selection | native_config |  |
| `keypad3·` | Software Keyboard Entry | native_config |  |
| `fep·····` | Text Conversion | native_config |  |
| `macro···` | Macro Menu | macros |  |
| `mcr2pall` | Alt Macro Palette | macros |  |
| `mcr1edit` | Ctrl Macro Editor | macros |  |
| `mcr2edit` | Alt Macro Editor | macros |  |
| `mcrbedit` | Macro Book Editor | macros |  |
| `mcrledit` | Macro Name Editor | macros |  |
| `mcrmenu·` | Macro Options | macros |  |
| `mcrselec` | Macro Selection | macros |  |
| `mcrselop` | Macro Selection Options | macros |  |
| `mcres20·` | Macro Set List | macros |  |
| `mcresmn·` | Macro Set Menu | macros |  |
| `feppalle` | Text Input Palette | native_config |  |
| `charlnk·` | Chat Links | other |  |
| `rem4line` | Dialogue | other |  |
| `rem4li2·` | Additional Dialogue | other |  |
| `spoolmsg` | System Message | other |  |
| `splmsg2·` | Additional System Message | other |  |
| `gmtell··` | GM Message | other |  |
| `inspect·` | Inspection | equipment |  |
| `money···` | Gil | details |  |
| `moneyctr` | Gil Entry | trade | 0 |
| `mcresed·` | Macro Set Editor | macros |  |
| `eventtim` | Event Timer | other |  |
| `cnttime·` | Countdown | other |  |
| `dead····` | Defeat Timer | other |  |
| `holdtime` | Waiting Timer | other |  |
| `bank····` | Storage | mog_house |  |
| `delivery` | Delivery Items | mog_house |  |
| `handover` | Item Handover | trade |  |
| `gift····` | Gift Items | trade |  |
| `post1···` | Delivery Menu | mog_house |  |
| `post2···` | Delivery Details | mog_house |  |
| `stringdl` | Text Entry Dialog | other |  |
| `titlehan` | Title Selection | other |  |
| `subwindo` | Subtarget Window | other |  |
| `chatctrl` | Chat Controls | other |  |
| `magselec` | Spell Selection | actions |  |
| `mgcmenu·` | Magic Menu | actions |  |
| `abiselec` | Ability Selection | actions |  |
| `abimenu·` | Ability Menu | actions |  |
| `loot····` | Treasure Pool | other |  |
| `lnowin··` | Treasure Results | other |  |
| `lootope·` | Treasure Actions | other |  |
| `itemxinf` | Additional Item Details | details |  |
| `itemyinf` | Item Comparison | details |  |
| `iuse····` | Item Actions | inventory |  |
| `itmsortw` | Item Sorting | inventory |  |
| `itmsort2` | Item Sorting Options | inventory |  |
| `itmstora` | Storage Selection | inventory |  |
| `itemctrl` | Item Menu | inventory |  |
| `persona·` | Character Status | status |  |
| `joblevel` | Job Levels | status |  |
| `profile·` | Profile | status |  |
| `btlskill` | Combat Skills | status |  |
| `mgcskill` | Magic Skills | status |  |
| `trdskill` | Craft Skills | status |  |
| `masterle` | Master Levels | status |  |
| `prty5···` | Party Member List | party_menu |  |
| `alarm···` | Alarm | party_menu |  |
| `levelsyn` | Level Sync | party_menu |  |
| `prty2···` | Party Member Selection | party_menu |  |
| `prty3···` | Party Invitations | party_menu |  |
| `prty7···` | Alliance Options | party_menu |  |
| `prty4···` | Party Options | party_menu |  |
| `prty8···` | Party Search Options | party_menu |  |
| `prtyjoin` | Party Invitation | party_menu |  |
| `rmpost··` | Delivery Box | mog_house |  |
| `mogdoor·` | Mog House Exit | mog_house |  |
| `mogext··` | Mog House Exit Selection | mog_house |  |
| `mogpost·` | Mog House Delivery | mog_house |  |
| `roomlist` | Mog House Room List | mog_house |  |
| `bankmenu` | Storage Menu | mog_house |  |
| `storage·` | Storage Items | mog_house |  |
| `storage2` | Additional Storage | mog_house |  |
| `jobchang` | Job Change Menu | mog_house |  |
| `jobcsel·` | Job Selection | mog_house |  |
| `tskill2·` | Synthesis Ingredients | synthesis |  |
| `trddummy` | Synthesis Results | synthesis |  |
| `lscswin·` | Linkshell Comments | linkshell |  |
| `link12··` | Linkshell Member List | linkshell |  |
| `link11··` | Linkshell Details | linkshell |  |
| `link6···` | Linkshell Options | linkshell |  |
| `link1···` | Linkshell Selection | linkshell |  |
| `link2···` | Linkshell Members | linkshell |  |
| `link3···` | Linkshell Member Actions | linkshell |  |
| `link4···` | Linkshell Message | linkshell |  |
| `link13··` | Linkshell Rank | linkshell |  |
| `link7···` | Linkshell Administration | linkshell |  |
| `link8···` | Linkshell Invitations | linkshell |  |
| `link9···` | Linkshell Invitation Actions | linkshell |  |
| `link10··` | Linkshell Confirmation | linkshell |  |
| `scresult` | Search Results | search |  |
| `scoption` | Search Result Options | search |  |
| `acoption` | Search Actions | search |  |
| `scsibori` | Search Filters | search |  |
| `arealist` | Search Areas | search |  |
| `searchjo` | Search Jobs | search |  |
| `scchar··` | Search Character | search |  |
| `searchle` | Search Levels | search |  |
| `searchna` | Search Nations | search |  |
| `searchra` | Search Races | search |  |
| `scname··` | Search Name | search |  |
| `comgenre` | Search Comment Categories | search |  |
| `sccompar` | Party Search Comment | search |  |
| `sccomite` | Item Search Comment | search |  |
| `sccomls·` | Linkshell Search Comment | search |  |
| `scmlev··` | Search Master Levels | search |  |
| `bluinven` | Blue Magic List | actions |  |
| `bluehelp` | Blue Magic Details | actions |  |
| `bluequip` | Blue Magic Set | actions |  |
| `bluepoin` | Blue Magic Points | actions |  |
| `bluesibo` | Blue Magic Filters | actions |  |
| `automato` | Automaton | equipment |  |
| `statpup·` | Automaton Status | equipment |  |
| `pupsibor` | Attachment Filters | equipment |  |
| `prvdungp` | Event Selection | other |  |
| `prvdunsi` | Event Options | other |  |
| `chocobor` | Chocobo Menu | other |  |
| `shop····` | Merchant Items | merchant |  |
| `shopbuy·` | Buy Items | merchant |  |
| `shopsell` | Sell Items | merchant |  |
| `guildsho` | Guild Shop | merchant |  |
| `bazaar··` | Bazaar Items | bazaar |  |
| `flistmai` | Friend Menu | friends |  |
| `flmes···` | Friend Message | friends |  |
| `olstat··` | Online Status | friends |  |
| `oplev···` | Friend Options | friends |  |
| `commenu·` | Communication Menu | friends |  |
| `msgline·` | Message Entry | friends |  |
| `msglist·` | Message List | friends |  |
| `mes1rcv·` | Received Message | friends |  |
| `mes2frnd` | Message Recipient | friends |  |
| `blklist·` | Blacklist | friends |  |
| `blkmain·` | Blacklist Menu | friends |  |
| `meritcat` | Merit Point Categories | status |  |
| `merit1··` | Merit Point List | status |  |
| `merit2··` | Merit Point Details | status |  |
| `merit3··` | Merit Point Adjustment | status |  |
| `levmerit` | Limit Points | status |  |
| `meritinf` | Merit Point Information | status |  |
| `merityn·` | Merit Point Confirmation | status |  |
| `merit2ca` | Job Merit Categories | status |  |
| `levmeri2` | Merit Point Totals | status |  |
| `jbpcat··` | Job Points | status |  |
| `ut_menu·` | Unity Menu | status |  |
| `ut_point` | Unity Rankings | status |  |
| `fp_cat··` | Alter Ego Points | status |  |
| `fp_cat2·` | Alter Ego Point Categories | status |  |
| `fp_info·` | Alter Ego Point Details | status |  |
| `scanlist` | Widescan List | map |  |
| `mapscan·` | Widescan Options | map |  |
| `maplist·` | Map Selection | map |  |
| `conquer1` | Conquest Map | region |  |
| `conq6sta` | Conquest Status | region |  |
| `conq3pts` | Conquest Points | region |  |
| `beseige1` | Besieged Map | region |  |
| `beseige2` | Besieged Status | region |  |
| `imperial` | Imperial Standing | region |  |
| `campresu` | Campaign Results | region |  |
| `campsan·` | Campaign Status | region |  |
| `camparea` | Campaign Areas | region |  |
| `allied··` | Allied Notes | region |  |
| `coloresu` | Colonization Results | region |  |
| `colorank` | Coalition Rank | region |  |
| `colopoin` | Bayld | region |  |
| `auc2····` | Auction Categories | auction |  |
| `aucweapo` | Auction Weapons | auction |  |
| `aucammo·` | Auction Ammunition | auction |  |
| `aucarmor` | Auction Armor | auction |  |
| `aucmagic` | Auction Magic | auction |  |
| `aucmater` | Auction Materials | auction |  |
| `aucfood·` | Auction Food | auction |  |
| `aucmeals` | Auction Meals | auction |  |
| `aucitem·` | Auction Items | auction |  |
| `auclist·` | Auction Listings | auction |  |
| `auchisto` | Auction Price History | auction |  |
| `auc3····` | Auction Sale Options | auction |  |
| `auc4····` | Auction Confirmation | auction |  |
| `wepsort·` | Weapon Categories | auction |  |
| `armsort·` | Armor Categories | auction |  |
| `comyn···` | Confirmation | other |  |
| `resyn···` | Synthesis Confirmation | synthesis |  |
| `passinpu` | Password Entry | other | Also the "Enter number:" bar over the chat log when an NPC asks for a number (dev's dump 12-28, has the focus); hidden by modules/askwin.lua while the meeb box shows the typed text |
| `ranking·` | Rankings | other |  |
| `faqsub··` | Help Details | guide |  |
| `faqmain·` | Help Menu | guide |  |
| `quest01·` | Quest Details | quests |  |
| `miss00··` | Mission Details | missions |  |
| `evitem01` | Key Item Details | key_items |  |
| `mgcsortw` | Spell Sorting | actions |  |
| `blusortw` | Blue Magic Sorting | actions |  |
| `sortyn··` | Sort Confirmation | inventory |  |
| `abisortw` | Ability Sorting | actions |  |
| `ability·` | Ability List | actions |  |
| `mount···` | Mount List | actions |  |
| `guide01·` | Tutorial Details | guide |  |
| `conf1win` | Gameplay Configuration | native_config |  |
| `conf2win` | Keyboard Configuration | native_config |  |
| `k1assign` | Keyboard Bindings | native_config |  |
| `k2assign` | Alternate Keyboard Bindings | native_config |  |
| `keylayou` | Keyboard Layout | native_config |  |
| `cfilter·` | Chat Filters | native_config |  |
| `conftxtc` | Text Color Menu | native_config |  |
| `textcol1` | Text Colors 1 | native_config |  |
| `textcol2` | Text Colors 2 | native_config |  |
| `textcol3` | Text Colors 3 | native_config |  |
| `confyn··` | Configuration Confirmation | native_config |  |
| `conf11m·` | Chat Configuration Menu | native_config |  |
| `conf11l·` | Chat Window 1 Configuration | native_config |  |
| `conf11s·` | Chat Window 2 Configuration | native_config |  |
| `conf3win` | Controller Configuration | native_config |  |
| `conf7···` | Window Configuration | native_config |  |
| `fxfilter` | Effect Filters | native_config |  |
| `conf4···` | Miscellaneous Configuration | native_config |  |
| `conf5m··` | Chat Font Menu | native_config |  |
| `conf5win` | Chat Font Configuration | native_config |  |
| `conf5w1·` | Chat Font Window 1 | native_config |  |
| `conf5w2·` | Chat Font Window 2 | native_config |  |
| `conf6win` | Audio Configuration | native_config |  |
| `conf12wi` | Graphics Configuration | native_config |  |
| `conf13wi` | Interface Configuration | native_config |  |
| `rmlo1···` | Mog House Layout | mog_house |  |
| `rmlo2···` | Furniture Selection | mog_house |  |
| `rmlo4···` | Furniture Placement | mog_house |  |
| `plnt1···` | Gardening Menu | mog_house |  |
| `plnt2···` | Flowerpot Selection | mog_house |  |
| `plnt3···` | Gardening Actions | mog_house |  |
| `plnt4···` | Gardening Details | mog_house |  |
| `plnt5···` | Gardening Results | mog_house |  |
| `plnt6···` | Gardening Confirmation | mog_house |  |
| `evitem··` | Currencies | status | 1 |
| `evitem··` | Currencies 2 | status | 2 |
| `cmbmenu·` | Synthesis Options | synthesis |  |
| `cmbhlst·` | Synthesis History | synthesis |  |
| `cmbhwin·` | Synthesis History Options | synthesis |  |
| `mnstorag` | Equipment Storage Selection | equipment |  |
| `mcrmogc·` | Equipment Set Storage Selection | macros |  |
| `racecard` | Chocobo Racing Card | other |  |
| `mp_pmode` | Monstrosity Menu | other |  |
| `mp_stat·` | Monstrosity Status | other |  |
| `mp_dead·` | Monstrosity Defeat Menu | other |  |
| `mp_abisc` | Monstrosity Ability Selection | other |  |
| `mp_mnabi` | Monstrosity Abilities | other |  |
| `mp_mncst` | Monstrosity Options | other |  |
| `mp_invnt` | Monstrosity Instincts | other |  |
| `mp_mnnm·` | Monstrosity Species | other |  |
| `mp_cstm·` | Monstrosity Customization | other |  |
| `mp_mntp2` | Monstrosity Variants | other |  |
| `mp_kncst` | Monstrosity Instinct Selection | other |  |

`·` = a space. `evitem` variants 1/2 = Currencies / Currencies 2 (told apart by page, not id).

## Aliases (other DATs / parts that map to one entry)

- `aucmain·` -> `auc1····`
- `statcom2` -> `statcom·`
- `level···` -> `persona·`
- `mcr1long` -> `mcr1pall`
- `mcr2long` -> `mcr2pall`
- `mcr1edlo` -> `mcr1edit`
- `mcr2edlo` -> `mcr2edit`
- `prty5us·` -> `prty5···`
- `prty5fr·` -> `prty5···`
- `prty5de·` -> `prty5···`
- `resynus·` -> `resyn···`
- `resynfr·` -> `resyn···`
- `resynde·` -> `resyn···`
- `map0····` -> `mapframe`
- `mapv3···` -> `mapframe`
- `mapv2···` -> `mapframe`
- `jobcselu` -> `jobcsel·`

## Cursor value = element number, not screen row (menu DAT)

From the meeb menus agents' read of ROM/119/51.DAT (stock copy in KenshiDRK/XiView Backup/119/51.DAT; parser and full dump in
their handoff, menu-dat-layout-all.txt). A window's cursor holds the element number; rows are drawn by each element's y.
Top to bottom (element numbers; the last element of most menus is the frame, not a row):

- `menuwind` (main menu page 1): 1, 2, 3, 4, 10 (Synthesis), 5, 6, 7, 8, 9, 11, 12 (13/14 page arrows, 15 frame)
- `socialme` (page 2): 1-8, 10 (Current Time), 9 (Communication), 11, 12
- `statcom2` (Status, 13 rows): 1 Profile, 2 Job Levels, 12 Master Levels, 3 Combat, 4 Magic, 5 Craft, 6 Currencies,
  10 Currencies 2, 11 Unity, 9 Play Time, 7 Merit, 8 Job Points, 13 Trust Ascension. `statcom` (6 rows): 1-6.
- `abimenu`: 1, 2, 3, 4, 6 (Mount), 5 (Pet Command)
- In order: `mgcmenu` (8), `myroom` (7), `mogext` (3), `fe_main` (7), `playermo` (10)
- `prty1` (7 rows): 1, 2, 5, 6, 3, 4, 7. `prty2` (7): 1, 6, 7, 4, 5, 2, 3. `prty3` (12): 1, 2, 11, 12, 3, 4, 9, 10, 5, 6, 7, 8.
  `prty4`: 2 rows. Row labels are sprites, so each Party variant still needs a screenshot for its text.
- `trade` / `handover`: 8 item slots (1-4 top row, 5-8 bottom, 32 px), two 34 px cells (9, 10), gil number box (11).

`mogdoor`, `guide00`, `guide01`, `fe_main`, `fp_cat`, `fp_cat2`, `scname`, `scchar`, `scmlev` under Refine: how each is read is at the top of modules/lastmenus.lua (lenonk/vana-client's notes, XiPackets, the client's menu file).
