--[[
* MeebUI: bar module.
* From targetbar 1.1 (aryl). Settings, GUI and events live in meebui.lua / modules/gui.lua.
--]]

require('common')
local bit      = require('bit')
local ffi      = require('ffi')
local imgui    = require('imgui')
local settings = require('settings')
local theme    = require('modules/theme')
local hilite = require('modules/hilite') -- settings hover preview
local snap = require('modules/snap') -- windows snap together while dragged; Move windows unlocks them all
local DL = theme.DL
local dupes    = require('modules/dupes') -- resent 0x028 (modules/dupes.lua)
local crumb    = require('modules/crumb') -- crash marker steps (modules/crumb.lua)
local mobdebuff = require('modules/mobdebuff')
local mobmarks = require('modules/mobmarks') -- TH tag / level, skillchain burst window
local absorb   = require('modules/absorb')   -- Absorb-TP row: the last Absorb-TP that landed
local goomswap = require('modules/goomswap') -- MeebSwap's /th, when it runs here (optional)
local hidegame = require('modules/hidegame') -- /meebui menudbg: the game's spell cost box
local ui       = require('modules/ui')       -- mouse position (the panels take no mouse input)

local M = {}

local mm = AshitaCore:GetMemoryManager()
local rm = AshitaCore:GetResourceManager()

local pMenuHelp = ashita.memory.find(0, 0, '5350E8????????5F885D??5E5D5BC3A1????????85C0????538BCDE8', 16, 0)

------------------------------------------------------------
-- WINDOW FLAGS
------------------------------------------------------------
local FLAGS_LOCKED = bit.bor(
    ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav,
    ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoMove,
    ImGuiWindowFlags_NoMouseInputs)

local FLAGS_MOVABLE = bit.bor(
    ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav,
    ImGuiWindowFlags_NoBackground)

------------------------------------------------------------
-- CONFIG & CONSTANTS
------------------------------------------------------------
local default_cfg = T{
    pos_x = 1010, pos_y = 820, bar_width = 400, bar_height = 14,
    show_distance = true,
    show_height   = false,
    dynamic_range = true,
    show_menuinfo = true,
    show_pet      = true,
    show_jabar    = true,
    show_debuffs  = true,    -- debuffs on the targeted mob, under its HP bar (modules/mobdebuff.lua)
    debuff_icon   = 18,      -- their icon size, px
    debuff_mob_col  = 'panel', -- the mob's debuff row colour: 'panel' = its target panel's, false = the theme's (HP 0),
                               -- else { r, g, b } 0-1
    debuff_join     = true,  -- with Colour Panel: the mob's debuff row and the target panel drawn as one box
    debuff_panel_mig = false, -- (set once: older saves moved from Theme to Panel colour)
    debuff_times  = true,    -- debuff rows: each icon's time in small text under it
    debuff_inline = true,    -- the mob's debuffs on its name line, after the name (own row only when they don't fit)
    debuff_self_frame = true, -- your debuff row on the target bar: a frame round it in the debuff colour (its box's Colour)
    debuff_self_col = false, -- your debuff row colour: false = the theme's grey (zero), else { r, g, b } 0-1
    -- Target > Text: text size (% of MeebUI's; Ashita 4.3+), Text / Warning colours (theme.opt_rgb: <key>_on own,
    -- <key>_sw a preset swatch; unset: the built-in), M.text_look
    bar_fs = 100, bar_tcol_on = false, bar_tcol_sw = false, bar_wcol_on = false, bar_wcol_sw = false,
    -- meebTimers (modules/timers.lua): own buffs by kind, own debuffs on their own strip
    timers_on     = true,
    chatlog_on    = false,   -- MeebUI's battle log (SimpleLog inside MeebUI: modules/chatlog.lua)
    roe_on        = false,   -- RoE profiles (the roe addon inside MeebUI: modules/roe.lua)
    vanish_on     = false,   -- Vanish (Broguypal's addon inside MeebUI: modules/vanish.lua)
    autojoin_on   = false,   -- Autojoin: answers party invites (modules/autojoin.lua)
    tourist_on    = false,   -- Tourist: the next zone's picture while it loads (modules/tourist.lua)
    zonelines_on  = false,   -- loads the ZoneLines addon with MeebUI (modules/zonelines.lua)
    goomchat_on   = false,   -- meebChat: MeebUI's own chat window in place of the game's log (modules/meebchat.lua)
    hivemind_on   = false,   -- Hivemind: tells and linkshell lines shared between your characters (modules/hivemind.lua)
    timers_locked = true,
    timers_x = 1500, timers_y = 400, timers_w = 200, timers_rows = 0,     -- buff list (rows per column; 0: one column)
    timers_up = false,                                                      -- buff list grows upward (bottom edge: timers_by)
    timers_bmode = 'list', timers_bsize = 32, timers_bleft = false,        -- buffs: 'list' / 'bar' (row of icons), its icon size, grow leftward (timers_brx)
    timers_dmode = 'bar', timers_dw = 110, timers_rsize = 32, timers_bcol_on = false, timers_dcol_on = false, timers_rccol_on = false, timers_lsize = 0, timers_bfix = false, timers_dfix = false, timers_rcfix = false, timers_bfixn = 2, timers_dfixn = 2, timers_rcfixn = 2,                                  -- debuffs: 'bar' (row of icons) / 'list', its width
    timers_rcmode = 'list', timers_rc_bleft = false,                        -- recasts: 'list' / 'bar', grow leftward in a row (timers_rc_brx)
    timers_dx = 900, timers_dy = 260, timers_dsize = 32,
    timers_drow = 0, timers_dup = false, timers_dleft = false,          -- debuffs: icons per row (0: one row); grow upward (timers_dby) / leftward (timers_drx)
    timers_warn   = 10,      -- time text turns amber at this many seconds left
    timers_bg_b = 100, timers_bg_d = 100, timers_bg_r = 100, -- each timers box's background card opacity, % (0: no card)
    lock_all = false, -- Settings > Home: every window stays put (snap.held), whatever its own lock
    timers_fs_b = 100, timers_fs_d = 100, timers_fs_r = 100, -- each timers box's text size, % of MeebUI's (Ashita 4.3+)
    timers_bbarpos = 'icon', timers_dbarpos = 'icon', -- buff / debuff list: time bar under the icon ('icon') or the name ('text')
    timers_song = true, timers_roll = true, timers_sp = true, timers_ja = true, timers_magic = true,
    timers_other = false, timers_debuff = true,
    timers_buff_mode = 'only', timers_buff_hide = '|', timers_buff_only = '|g.song|g.roll|g.sp|g.ja|g.magic|', -- per-buff picks ('|id|' lists); new: Only ticked, songs, rolls, SP, job abilities and magic
    timers_rc = true,  timers_rx = 1500, timers_ry = 250, timers_rw = 180,   -- recasts window
    timers_rc_spells = false, timers_rc_ready = 5,                          -- spells too; READY shown for n s
    timers_rc_up = false,                                                   -- recasts grow upward (bottom edge: timers_rby)
    timers_rc_rows = 0, timers_rc_left = true,                              -- rows per column (0: one column); soonest column on the right
    timers_rc_sp = true, timers_rc_ja = true, timers_rc_pet = true,         -- recast kinds
    timers_rc_mode = 'all',                                                 -- 'all': all but hidden; 'only': picked only
    timers_rc_hide = '|', timers_rc_only = '|',                             -- '|Name|Name|' lists
    timers_rc_spell_list = '|',                                             -- spells tracked (only these)
    show_pool     = true,    -- treasure pool window (modules/pool.lua); shown while the pool has items
    pool_x = 1010, pool_y = 520,
    pool_fs = 100,           -- pool window and summary: text size, % of MeebUI's (Content > Treasure pool > Text)
    pool_dock     = true,    -- a one-line summary by the party list; click it for the full window (false: window only)
    pool_open     = false,   -- the full window shown (docked: toggled by clicking the summary)
    pool_mine     = false,   -- a lot on this character makes the other characters pass it (MultiSend /mso)
    show_sortie   = true,    -- Sortie radar window in Outer Ra'Kaznar [U1-3] (modules/sortie.lua)
    sortie_x = 25, sortie_y = 200,
    sortie_idx    = T{},     -- NM / Bitzer target index overrides, '<sector>_<nm|bitzer>' = n (/meebui sortie index)
    debuffs_below = false,   -- debuff row under its target panel instead of above (other panels still stack up)
    self_join     = true,     -- your rows on the target bar in one box: buffs and recasts share a line when they fit
    self_attach   = false,    -- that box drawn on the target panel's own plate (false: a box of its own, apart)
    selfbar_meeble = true,    -- the self bar: the theme's mascot (Meeble) at its left; a click opens the set editor
    self_rows     = 2,
    self_lock     = false,    -- your box keeps one size: buffs line, then debuffs + recasts line, room held when empty (dev 12-18)
    selfbar_job   = true,     -- the self bar: your main / sub job and levels on its top line (dev 12-16: name gone, job a toggle)
    selfbar_btn_gear = false, -- the self bar: a Gear button (meeb Equipment); opt in (dev 12-16)
    selfbar_btn_bags = false, -- the self bar: a Bags button (meeb Bags); opt in
    selfbar_oneline = false,  -- the self bar: job, role icons and Bags at the right end of the bars' line (dev 12-20)
    selfbar_bag_fill = true,  -- that button's frame fills as your inventory fills (dev 12-16)
    selfbar_grid  = false,    -- a strip on MeebSwap's gear grid: your job, party signs and Bags (dev 12-28), with or without the self bar
    selfbar_grid_side = 'above', -- over the grid's top edge or 'below' its bottom one, as the clock on the minimap
    selfbar_compact = true,   -- the self bar: HP/MP/TP numbers inside their bars (one row), not over them
    selfbar_height = 10,      -- the self bar's HP/MP/TP bar height (px at 100%); 0: as the target bar (dev 12-17: "less thicc")
    focus_buffs   = true,     -- the focus panel: a party member's buffs / debuffs under it (from the party list)
    self_tag      = 'self',   -- labels in your box so it never reads as the target's: 'self' (one 'Self' at the start),
                              -- 'kinds' ('Buffs' / 'Debuffs' / 'Recasts' before each group), 'off'
    self_side     = 'below',  -- your debuff row on the target bar: 'auto' (the other side from the mob's), 'above', 'below'
    show_th       = true,    -- TH pill on a mob's name line (modules/mobmarks.lua)
    show_sc       = true,    -- skillchain + burst window panel right above the target panel (modules/mobmarks.lua)
    show_absorb   = true,    -- Absorb-TP row above your target mob's debuff row (modules/absorb.lua)
    sheol_join    = true,    -- the Odyssey row right under the target panel, on its plate (dev 12-16); off: its own panel in the stack
    show_sheol    = true,    -- Odyssey resistance row (Nostos / Agon mobs) after the Absorb-TP row (modules/sheol.lua)
    stack         = 'auto',  -- extra panels (pet, sub-target, cast, JA, menu): 'up' above the target panel, 'down'
                             -- under it, 'auto' up unless they would not all fit above the bar
    bar_offplate  = false,   -- target panel only while your target's nameplate (modules/plates.lua) isn't in view
    single_bar    = false,   -- only the target panel: no pet / sub-target / cast / JA / menu panels
    -- Detached extra panels: each at its own place (<k>_x / <k>_y, set when first detached; dragged with its own
    -- handle while unlocked), out of the stack. <k>_w: own width, 0 = the target bar's width.
    split_pet  = false, pet_w  = 0,
    split_sub  = false, sub_w  = 0,
    split_cast = false, cast_w = 0,
    split_ja   = false, ja_w   = 0,
    split_menu = false, menu_w = 0,
    hide_game_party    = false, -- the game's own party list hidden (modules/hidegame.lua, Game UI page)
    hide_game_alliance = false, -- the game's alliance lists hidden
    hide_game_target   = false, -- the game's target frame hidden, and with it the game's target arrow
    hide_game_castinfo = false, -- the game's spell cost box (MP cost / Next) by its party list hidden
    hide_game_status   = false, -- the game's status icons (your own buffs and debuffs) hidden
    hide_game_compass  = false, -- the game's compass hidden (one byte of its code, hudbegone's method; modules/hidegame.lua)
    hide_game_clock    = false, -- the game's clock hidden (the game's own /clock off)
    show_vclock        = false, -- meeb clock: Vana'diel time, day, weather (modules/vclock.lua, Game UI page)
    vclock_x = 20, vclock_y = 300,
    vclock_fs = 100,            -- meeb clock text size, % of MeebUI's
    vclock_one_line = true,     -- time, day and weather on one line (false: three lines)
    vclock_on_map = true,       -- under meebMinimap while the map shows (its own spot otherwise)
    vclock_map_top = false,     -- that strip above the map instead of under it
    vclock_bg = false,          -- the strip's background { r, g, b, a } 0-1 (false: the map's own colours)
    vclock_frame = false,       -- the strip's frame { r, g, b, a } 0-1 (false: the map's own rim)
    vclock_bg_op = 100,         -- strip background opacity % (times the colour's own alpha)
    vclock_frame_op = 100,      -- strip frame opacity %
    vclock_icons = true,        -- strip: day dot, time and weather icons, day / weather in words on hover
    cmd_replace        = false, -- meeb Commands menu in place of the game's command menu (modules/cmdmenu.lua)
    cmd_az             = false, -- meeb Commands lists A to Z (false: the game's order)
    cmd_fs = 100,               -- its text size, % of MeebUI's
    equip_replace      = false, -- meeb equipment window in place of the game's Equipment menu (modules/equipwin.lua)
    equip_fs = 100,             -- its text size, % of MeebUI's
    stat_replace       = false, -- meeb Status in place of the game's status page (modules/statwin.lua)
    stat_fs = 100,              -- its text size, % of MeebUI's
    items_replace      = false, -- meeb Items / shop list in place of the game's (modules/itemwin.lua)
    items_fs = 100,             -- its text size, % of MeebUI's
    yesno_replace      = false, -- meeb Yes/No in place of the game's yes/no questions (modules/yesnowin.lua)
    yesno_fs = 100,             -- its text size, % of MeebUI's
    choice_replace     = false, -- meeb Choices in place of the game's NPC choice list (modules/choicewin.lua)
    choice_fs = 100,            -- its text size, % of MeebUI's
    invite_replace     = false, -- meeb party invite in place of the game's invite (modules/invitewin.lua)
    invite_fs = 100,            -- its text size, % of MeebUI's
    list_replace       = false, -- meeb Magic / Abilities list in place of the game's (modules/listwin.lua)
    list_fs = 100,              -- its text size, % of MeebUI's
    ki_replace         = false, -- meeb Key items in place of the game's key item window (modules/kiwin.lua)
    ki_fs = 100,                -- its text size, % of MeebUI's
    main_replace       = false, -- meeb main menu in place of the game's main menu (modules/mainwin.lua)
    main_fs = 100,              -- its text size, % of MeebUI's
    pool_hide_native   = false, -- the game's treasure pool window hidden (modules/poolhide.lua, alpha)
    native_frame       = false, -- the same frame round the game lists meeb leaves to the game (Trust Ascension...)
    trade_frame        = false, -- meeb frame and title round the game's trade window (modules/tradewin.lua, alpha)
    net_bar            = false, -- meeb Network bar (modules/netbar.lua, alpha)
    net_x = -1, net_y = -1,     -- its spot (-1: top right)
    net_rgap = nil,             -- its gap to the screen's right edge when let go there (it then grows leftward)
    meebhide_load = false,      -- copy MeebUI's meebhide plugin to Ashita's plugins and /load it (modules/hideplug.lua)
    points_on          = false, -- meeb Points tracker (modules/points.lua), opt in
    points_x = -1, points_y = -1, -- its spot (-1: top right)
    conq_on            = false, -- meeb Conquest (modules/conqwin.lua), opt in
    conq_x = -1, conq_y = -1,   -- its spot (-1: right side)
    mapw_on            = false, -- meeb Map (modules/mapwin.lua), opt in
    lists_replace      = false, -- meeb lists (modules/mirrorwin.lua), opt in
    lists_fs           = 100,   -- meeb lists: text size %
    jobset_replace     = false, -- meeb Blue Magic / Automaton (modules/jobsetwin.lua), opt in
    jobset_fs          = 100,   -- its text size %
    mapw_x = -1, mapw_y = -1, mapw_size = 512,   -- its spot (-1: the middle) and the map's size (px)
    merit_auto         = false, -- meeb Merits (modules/meritwin.lua) beside the game's merit / job point menus
    merit_all          = false, -- meeb Merits: also list merits not raised yet
    merit_x = -1, merit_y = -1, -- its spot (-1: right of the middle)
    ctimer_on          = false, -- content time left (Odyssey ...) in its own panel while it runs (modules/ctimer.lua), opt in
    ctimer_gauges_show = false, -- true: keep the game's content gauges (Izzat, Limbus) on screen while the timer is on
    ctimer_x = -1, ctimer_y = -1, -- its spot (-1: top middle)
    actbar_on          = false, -- meeb action bar in place of the game's cast bar (modules/actbar.lua, alpha)
    actbar_hide        = true,  -- meeb action bar: the game's cast bar ('casttime') hidden while it's on
    actbar_ja          = true,  -- meeb action bar: abilities shown too
    actbar_party       = false, -- party list: a member's action (modules/acts.lua)
    actbar_party_below = true,  -- party list: as a small pop-up under the name (false: beside the name)
    actbar_target      = false, -- target bar: the target's action as a pop-up strip on the panel's edge
    actbar_focus       = false, -- focus panel: the focus target's action, the same way
    actbar_strip       = false, -- target / focus: the old strip over the panel instead of the name line (dev 12-18)
    actbar_pop_below   = false, -- target / focus pop-up under the panel (false: above it)
    actbar_x = -1, actbar_y = -1, actbar_w = 260, -- its spot (-1: below the middle) and width (px, scaled)
    bar_slim           = false, -- thinner action strip and skillchain panel (dev 12-18), opt in
    fold_events        = false, -- target bar: the Absorb-TP row waits while a skillchain window shows (one row)
    mode_frames        = false, -- target bar: a frame colour per mode (MF below), opt in
    net_hide_native    = false, -- the game's Network box (top right) hidden (modules/poolhide.lua, alpha)
    block_num5         = false, -- numpad 5 kept from the game, no first-person switch (modules/num5.lua, alpha)
    lift_menus         = false, -- the game's menus that meebChat covers move up above it (modules/menulift.lua, alpha)
    menu_room = true,           -- meeb menus: drawn clear of meebChat and each other (modules/room.lua, /meebui room)
    bag_fs = 100,               -- meeb Bags text size, % of MeebUI's (modules/bagwin.lua)
    menu_op = 80,               -- meeb menus: panel opacity % (modules/menulook.lua; 60 until 12-24, dev: darker by default)
    menu_prehide = false,       -- meeb menus: the game's menus hidden before they draw (needs meebhide; dev 12-19), opt in
    menu_list_op = 25,          -- meeb menus: the rows' own box over the panel, % (menulook child_push)
    menu_text = 'theme',        -- meeb menus: row text 'theme' (tinted), 'white' or 'accent' (menulook text)
    menu_icons = true,          -- meeb menus: an icon before each row (main menu, Commands, Items)
    menu_mascot = true,         -- meeb menus: the theme's mascot (Meeble, Daifuku) before each title
    menu_border = true,         -- meeb menus: a border round each menu (Look's border colour / width), opt-out
    main_sub_side = 'left',     -- meeb menus: the side of a menu its nested lists open on ('left' / 'right')
    locked        = true,
    theme         = 'vivid', -- colour preset for every MeebUI bar (modules/theme.lua)
    bar_style     = 'soft',  -- bar shape: soft / flat / glass
    bar_texture   = 'none',  -- none / segmented / striped
    bar_frame     = false,   -- a light frame in the fill colour
    bar_round     = -1,      -- bar corner rounding, px 0 - 12; -1 = the shape's own
    cast_linger   = 2.5,     -- seconds a finished / interrupted cast and a JA stay on screen
    panel_style   = 'tinted',-- panel backgrounds: tinted / dark / clear / framed
    panel_alpha   = 1.0,     -- panel opacity multiplier (0.25 - 2)
    panel_bg_on   = false,   -- own panel plate colour (panel_bg_col, { r, g, b } 0 - 1) instead of the style's
    panel_bg_col  = T{ 0.16, 0.16, 0.17 },
    panel_border  = false,   -- border round every panel: colour, width 1 - 4 px
    panel_border_col = T{ 0.30, 0.75, 0.80 },
    panel_border_w = 1,
    panel_round   = 4,       -- panel corner rounding, px (0 - 12)
    panel_stripe  = true,    -- the kind colour stripe on a panel's left edge
    -- which windows take the own colour / border / rounding above (off: the plain plate / no plate)
    panel_fx_bar = true, panel_fx_hotbar = true, panel_fx_timers = true, panel_fx_party = false, panel_fx_aaev = true, panel_fx_pool = true, panel_fx_sortie = true,
    panel_fx_minimap = false, panel_fx_gui = false, panel_fx_goomchat = true,
    ui_scale      = 1.0,     -- meebui-wide UI scale, text + sizes (0.5 - 3): small / high-DPI screens
    migrated      = false,   -- old targetbar settings imported
}
M.defaults = default_cfg
local cfg = default_cfg

local CAST_BAR_HEIGHT = 8
local UPDATE_INTERVAL = 0.15
local SCAN_INTERVAL   = 1.0
local FINISH_DELAY    = 1.5
local JA_BAR_LINGER   = 2.0

local PANEL_PADDING   = 4
local TOP_PADDING     = 2
local SP              = 8      -- ItemSpacing.x allowance for a SameLine() gap
local DEBUFF_PAD      = { 4, 2 }
local DEBUFF_GAP      = 4

local CAST_IDLE_EPS     = 0.02
local CAST_RESTART_DROP = 0.05
local CAST_RISE_GRACE   = 0.5
local CAST_TIME_DIVISOR = 4.0

local function resource_cast_seconds(r)
    local ct = r and r.CastTime
    if not ct or ct <= 0 then return nil end
    return ct / CAST_TIME_DIVISOR
end

local FALLBACK_GRACE     = 0.30
local FALLBACK_CAST_TIME = 3.00
local PENDING_TTL        = 2.00   -- unconfirmed attempts die silently after this
local RECAST_SENTINEL = 0xFFFF0000

-- Action packet (0x028) category/param constants.
-- Category 8 = magic start/interrupt, 9 = item start/interrupt (self only).
-- Param 24931 ('begins') = server committed the action; 28787 = failed/interrupted.
local ACT_BEGIN     = 24931
local ACT_INTERRUPT = 28787

------------------------------------------------------------
-- COLORS & TABLES
------------------------------------------------------------
local C = {
    -- MeebUI theme: dark plate tinted by target kind + 5px accent stripe on the left.
    PANEL_BG     = theme.PANEL_DARK,
    PANEL_BLUE   = theme.KIND.blue[1],
    PANEL_NPC    = theme.KIND.npc[1],
    PANEL_PET    = theme.KIND.pet[1],
    PANEL_MOB    = theme.KIND.mob[1],
    PANEL_PC     = theme.KIND.pc[1],
    ACC_BLUE     = theme.KIND.blue[2],
    ACC_NPC      = theme.KIND.npc[2],
    ACC_PET      = theme.KIND.pet[2],
    ACC_MOB      = theme.KIND.mob[2],
    ACC_PC       = theme.KIND.pc[2],
    PANEL_CAST   = theme.u32(10, 16, 20, 130),
    PANEL_ITEM   = theme.u32(20, 14, 28, 130),
    PANEL_JA     = theme.u32(10, 20, 14, 130),
    BAR_DEAD     = theme.U.DEAD,
    SPELL_BAR    = theme.U.SPELL,
    ITEM_BAR     = theme.U.ITEM,
    SPELL_TXT    = {0.35, 0.62, 1.00, 1.0},
    ITEM_TXT     = {0.72, 0.46, 1.00, 1.0},
    JA_TXT       = {0.45, 0.90, 0.45, 1.0},
    MENU_TXT     = {0.55, 0.80, 1.00, 1.0},
    HP_TXT       = {0.80, 0.80, 0.80, 1.0},
    DEAD_TXT     = {0.60, 0.20, 0.20, 1.0},
    DIST_RED     = {1.00, 0.20, 0.20, 1.0},
    DIST_MID     = {1.00, 0.475, 0.00, 1.0},
    DIST_NEAR    = {0.20, 1.00, 0.20, 1.0},
    HEIGHT_OK    = {0.70, 0.70, 0.75, 1.0},
    HEIGHT_WARN  = {1.00, 0.35, 0.35, 1.0},
    NPC          = {0.55, 0.89, 0.52, 1.0},
    PC_SELF      = {0.26, 0.53, 0.96, 1.0},
    PC_PARTY     = {0.27, 0.78, 1.00, 1.0},
    PC_ALLY      = {0.62, 0.89, 1.00, 1.0},
    PC_OTHER     = {0.80, 0.90, 1.00, 1.0},
    ENEMY        = {0.97, 0.93, 0.55, 1.0},
    CLAIM        = {1.00, 0.30, 0.30, 1.0},
    STEALTH      = {0.83, 0.42, 0.83, 1.0},
    ARROW        = {1.00, 1.00, 1.00, 1.0},
    PANEL_MENU   = theme.u32( 8, 12, 14, 125),
    MENU_NAME    = {0.35, 0.62, 1.00, 1.0},
    MENU_READY   = {0.32, 0.86, 0.36, 1.0},
    MENU_NOTRDY  = {0.96, 0.32, 0.32, 1.0},
    MENU_BAR_SP  = theme.U.MENU_SP,
    MENU_BAR_JA  = theme.U.MENU_JA,
    HANDLE_BG    = theme.u32(12, 18, 40, 200),
    HANDLE_TXT   = {0.80, 0.86, 1.00, 1.0},
}

-- TH pill and skillchain row (draw_bar): cached strings and colours.
local mark = {
    th_txt = {}, mb_txt = {}, step_txt = {}, elem = {}, none = {},
    el_tip = {}, -- skillchain panel: short chip names when the full ones would reach the MB countdown
    el_short = { Fire = 'Fir', Ice = 'Ice', Wind = 'Wnd', Earth = 'Ear', Thunder = 'Thu', Water = 'Wat', Light = 'Lgt', Dark = 'Drk' },
    gold = theme.f4(theme.P.tp_max[1], theme.P.tp_max[2], theme.P.tp_max[3]), -- follows the preset (M.retheme)
    tp = theme.f4(theme.P.tp_rdy[1], theme.P.tp_rdy[2], theme.P.tp_rdy[3]),   -- Absorb-TP label (M.retheme)
    dark = {0.08, 0.07, 0.04, 1.0},    -- text on a filled pill / element chip
    white = {1.0, 1.0, 1.0, 1.0},
    dim = {0.66, 0.69, 0.73, 1.0},
    urgent = {0.94, 0.54, 0.24, 1.0},
    urgent_u32 = theme.u32(240, 138, 60),
    bar_u32 = theme.u32(223, 230, 238),
    dim_u32 = theme.u32(168, 176, 186),
    elem_f4 = {}, sc_panel = {},     -- skillchain panel: property text, panel tint (by first burst element)
    tip_pos = {0, 0}, tip_pivot = {0, 1},
}
for name, c in pairs(theme.ELEMENT_RGB) do
    mark.elem[name] = theme.u32(c[1], c[2], c[3])
    mark.elem_f4[name] = theme.f4(c[1], c[2], c[3])
    mark.sc_panel[name] = theme.u32(math.floor(c[1] * 0.16), math.floor(c[2] * 0.16), math.floor(c[3] * 0.16), 165)
end

-- Target > Text colours (bar_tcol / bar_wcol): written into these colour tables in place, so cached references
-- (cache.dist_color ...) follow; each table's built-in colour (entry [3]) back when unset. Text: HP %, the arrows of
-- the cast / JA lines, Mob info's white text. Warning: distance past range, height offset past range. Names keep
-- their kind colours.
C.TL = { { 'bar_tcol', { C.HP_TXT, C.ARROW, mark.white } }, { 'bar_wcol', { C.DIST_RED, C.HEIGHT_WARN } } }
for _, g in ipairs(C.TL) do
    g[3] = {}
    for i, t in ipairs(g[2]) do g[3][i] = { t[1], t[2], t[3] } end
end
function M.text_look()
    for _, g in ipairs(C.TL) do
        local r, gr, b = theme.opt_rgb(cfg, g[1])
        for i, t in ipairs(g[2]) do
            if r then t[1], t[2], t[3] = r / 255, gr / 255, b / 255
            else local d = g[3][i]; t[1], t[2], t[3] = d[1], d[2], d[3] end
        end
    end
end

-- before each frame's draw (meebui.lua): the Text colours, and the Font and Text size pushed (M.text_end after it)
C.fp = require('modules/fontpick')
function M.text_begin()
    M.text_look()
    local pushed = C.fp.push('bar', (tonumber(cfg.bar_fs) or 100) / 100)
    -- a picked font's digits may differ in width: text_w measures with the widest, so a countdown at a panel's right
    -- end doesn't shift as it runs
    if C.digit == nil and C.fp.face('bar') ~= nil then
        local w = -1
        for d = 0, 9 do
            local dw = imgui.CalcTextSize(tostring(d)) or 0
            if dw > w then w, C.digit = dw, tostring(d) end
        end
    end
    return pushed
end
function M.text_end(pushed) C.fp.pop(pushed) end

local HP_COLOR_LUT         = {}
local PERCENT_STR_LUT      = {}
local CAST_PERCENT_STR_LUT = {}
for i = 0, 100 do
    PERCENT_STR_LUT[i]      = tostring(i) .. '%'
    CAST_PERCENT_STR_LUT[i] = ' ' .. tostring(i) .. '%'
end

local EXCLUDED_KEYWORDS = {
    'commands', 'magic list', 'abilities', 'items', 'trade', 'conquest',
    'chat', 'status', 'equipment', 'synthesis', 'party', 'search',
    'linkshell', 'region info', 'map', 'log', 'window', 'besieged',
    'campaign', 'colonization', 'wide scan', 'communication',
    'log out', 'shut down', 'friend list', 'emote list', 'current time',
    'help desk', 'config', 'markers', 'macropalette', 'set bazaar',
    'view house', 'key items', 'quests', 'missions',
}

local function is_excluded_text(lower)
    for i = 1, #EXCLUDED_KEYWORDS do
        if string.find(lower, EXCLUDED_KEYWORDS[i], 1, true) then return true end
    end
    return false
end

------------------------------------------------------------
-- STATE
------------------------------------------------------------
local cast_state = {
    name='', target_color={1,1,1,1},
    target_idx=0, is_item=false,
    display_target='Self', bar_color_txt=C.SPELL_TXT,
    start_time=0, started=false,
    time_driven=false, duration=0,
    render_frac=0, cr_last_start=-1, last_present=0,  -- render-side cast-fill smoothing
    action_id=nil,                     -- spell / item id (matched against 0x028 cat 4/5)
    done_at=0, done_ok=true, done_frac=1  -- finished (ok) or interrupted: held cfg.cast_linger s
}

local pending_cast_state = {
    name='', target_color={1,1,1,1},
    target_idx=0, is_item=false,
    display_target='Self', bar_color_txt=C.SPELL_TXT,
    duration=0,
    action_id=nil,    -- spell id / item id sent (nil = unknown, any matching begin confirms)
    confirmed=false   -- set true only when the server echoes 'begins' (0x028 cat 8/9)
}

local ja_state = {
    name = '',
    display_target = 'Self',
    target_color = C.PC_SELF,
    expires = 0,
}

local ja_pending = {
    name = '',
    display_target = 'Self',
    target_color = C.PC_SELF,
    deadline = 0,
}

local cast_finished_time     = 0
local last_cast_frac         = 0
local last_disp_frac         = 0
local last_frac_change_time  = 0
local pending_time           = 0
local cb_alive               = false
local cast_rise_pending      = false
local cast_rise_time         = 0
local sub_target_persistence = 0
local sub_target_expires     = 0

local last_menu_update = 0

-- Mount recast: 1 minute from the summon (bg-wiki Category:Mounts), timed client-side from the Mount status
-- (buff 252) 0->1 edge. id starts at -1 ('not yet sampled') so a reload while mounted records the baseline
-- instead of a phantom 1:00.
local mount = { id = -1, cd_until = 0, chk = 0, recast = 60.0, interval = 0.20 }

local main_target_cache   = {}
local sub_target_cache    = {}
local packet_target_cache = {}
local party_id_cache      = {}
local party_masked_cache  = {}

local last_logic_update  = 0
local last_main_idx      = 0
local last_sub_idx       = 0
local last_scan_time     = 0
local self_id_cache      = 0
local self_id_masked     = 0
local last_menu_text     = ''
local last_raw_menu_text = ''

local main_data     = nil
local sub_data      = nil
local pet           = { data = nil, cache = {}, bar_h = 24, idx = 0 }

local force_handle  = false

local v_pos  = {0, 0}
local v_size = {0, 0}
local v_p1   = {0, 0}
local v_p2   = {0, 0}
local p_open = {true}

-- Cached manager interfaces, refreshed on load and zone-in.
local mgr = {
    player = nil, party = nil, recast = nil, inv = nil,
    cb = nil, targ = nil, entity = nil,
}

local function refresh_managers()
    mgr.player = mm:GetPlayer()
    mgr.party  = mm:GetParty()
    mgr.recast = mm:GetRecast()
    mgr.inv    = mm:GetInventory()
    mgr.cb     = mm:GetCastBar()
    mgr.targ   = mm:GetTarget()
    mgr.entity = mm:GetEntity()
end

local rcache = { bw = 400, bh = 14, win_w = 0, h_main = 32, h_sub = 24, h_cast = 28, h_ja = 22, h_menu = 28, h_debuff = 30, h_debuff_sub = 30, h_sc = 34, h_sc_focus = 34, h_debuff_focus = 30, h_absorb = 22, h_absorb_focus = 22, h_sheol = 40, h_self = 26, h_selfb = 26, h_selfr = 26, h_selfj = 26, bar_dx = 12, dock_h = 0, strip_h = 0, strip_side = 'down' }

-- The GUI writes bar_width/bar_height live while a value is being typed; draw
-- with clamped copies so a half-typed '1' or '-' never reaches Dummy/AddRect.
local tw_cache, tw_n = {}, 0   -- text widths (text_w); cleared when the UI scale changes the font size
local fit_cache, fit_n = {}, 0   -- fit_text results (string x width budget); cleared with tw_cache
local tw_scale = 1.0
local function update_rcache()
    local sk = theme.ui_scale * (tonumber(cfg.bar_fs) or 100)   -- text widths change with the UI scale and Text size
    if tw_scale ~= sk then table.clear(tw_cache); tw_n = 0; table.clear(fit_cache); fit_n = 0; tw_scale = sk end
    -- Pixel sizes follow the global UI scale (theme.ui_scale); the settings stay in scale-1 pixels.
    rcache.bw     = theme.px(math.max(100, math.min(800, tonumber(cfg.bar_width)  or 400)))
    rcache.bh     = theme.px(math.max(6,   math.min(48,  tonumber(cfg.bar_height) or 14)))
    CAST_BAR_HEIGHT = theme.px(8)
    PANEL_PADDING   = theme.px(4)
    TOP_PADDING     = theme.px(2)
    SP              = theme.px(8)
    DEBUFF_PAD[1], DEBUFF_PAD[2] = theme.px(4), theme.px(2)
    DEBUFF_GAP      = theme.px(4)
    rcache.icon     = theme.px(tonumber(cfg.debuff_icon) or 18)
    rcache.win_w  = rcache.bw + theme.px(16)
end

------------------------------------------------------------
-- RANGE & POSITION HELPERS
------------------------------------------------------------
-- Ashita's entity Distance is center-to-center, so the real reach of anything
-- you cast or swing is (base range + your hitbox + theirs). A big NM can be
-- inside casting range while the raw number reads well past 22.
--
-- With two average PCs (~1.0 hitbox each) the edges land on 22 / 30, the fixed
-- cuts used when dynamic_range is off.
local RANGE = {
    base    = 20.0,   -- standard magic range
    mid_pad =  8.0,   -- width of the amber 'close, but out of range' band
    up      =  8.5,   -- target this far above you: height is the problem, not distance
    down    = -7.5,   -- ...or this far below (thresholds taken from DistancePlus)
}

local pos = { self_idx = 0, self_hb = 0.0 }

-- ModelSize is usually -1; ModelHitboxSize is the size the server sends.
local function hitbox_of(entity, idx)
    if not entity or not idx or idx == 0 then return 0.0 end
    local h = entity:GetModelHitboxSize(idx)
    if type(h) ~= 'number' or h <= 0.0 or h > 20.0 then return 0.0 end
    return h
end

------------------------------------------------------------
-- UTILITY FUNCTIONS
------------------------------------------------------------
local function is_game_active()
    local pl = mgr.player
    if not pl then                                  -- addon loaded at title screen
        pl = mm:GetPlayer()
        mgr.player = pl
    end
    return pl ~= nil and pl:GetLoginStatus() == 2   -- 2 = logged in / in the game world
end

local function reset_cast()
    cast_state.name        = ''
    cast_state.target_idx  = 0
    cast_state.is_item     = false
    cast_state.started     = false
    cast_state.time_driven = false
    cast_finished_time     = 0
    last_cast_frac         = 0
    last_disp_frac         = 0
    last_frac_change_time  = 0
    cast_state.render_frac  = 0
    cast_state.done_at      = 0
    pending_cast_state.name      = ''
    pending_cast_state.confirmed = false
end

local function promote_pending()
    cast_state.name          = pending_cast_state.name
    cast_state.target_color  = pending_cast_state.target_color
    cast_state.target_idx    = pending_cast_state.target_idx
    cast_state.is_item       = pending_cast_state.is_item
    cast_state.display_target= pending_cast_state.display_target
    cast_state.bar_color_txt = pending_cast_state.bar_color_txt
    cast_state.action_id     = pending_cast_state.action_id
    cast_state.started       = true
    cast_state.done_at       = 0
end

-- Server said the cast / item finished (ok) or was interrupted: freeze the bar
-- (full when ok) and keep it cfg.cast_linger seconds, so a fast cast is seen.
local function mark_done(ok)
    cast_state.done_at   = os.clock()
    cast_state.done_ok   = ok
    cast_state.done_frac = ok and 1.0 or math.max(0.05, cast_state.render_frac)
end

local function GetMenuHelpText()
    if pMenuHelp == 0 then return '' end
    local offset = ashita.memory.read_uint32(pMenuHelp)
    if offset == 0 then return '' end
    offset = ashita.memory.read_uint32(offset)
    if offset == 0 then return '' end
    offset = ashita.memory.read_uint32(offset + 0xEC)
    if offset ~= 0 then
        local str = ashita.memory.read_string(offset, 256)
        if str then
            local null_pos = string.find(str, '\x00', 1, true)
            if null_pos then return string.sub(str, 1, null_pos - 1) end
            return str
        end
    end
    return ''
end

------------------------------------------------------------
-- MENU HOVER INFO
------------------------------------------------------------
-- (only rebuild_menu_info reads msig, at <=10Hz when a menu is open).
local msig = {}
do
    msig.magic   = ashita.memory.find('FFXiMain.dll', 0, '81EC80000000568B35????????578BCE8B7E3057', 0x09, 0)
    msig.ability = ashita.memory.find('FFXiMain.dll', 0, '81EC80000000568B35????????8BCE8B463050E8', 0x09, 0)
    msig.mount   = ashita.memory.find('FFXiMain.dll', 0, '8B4424048B0D????????50E8????????8B0D????????C7411402000000C3', 0x06, 0)

    local sig_getitem_ability = ashita.memory.find('FFXiMain.dll', 0, '8B44240485C07C??3B41447D??8B49208D04C185C075??83C8FFC204008B108B', 0, 0)
    local sig_getitem_spell   = ashita.memory.find('FFXiMain.dll', 0, '8B44240485C07C??3B41447D??8B49208D04C185C075??83C8FFC204008B108B', 0, 1)
    local sig_getitem_mount   = ashita.memory.find('FFXiMain.dll', 0, '8B44240485C07C??3B41447D??8B49208D04C185C075??83C8FFC204008B00C20400', 0, 0)
    local sig_spell_getitem   = (sig_getitem_spell ~= 0) and sig_getitem_spell or sig_getitem_ability

    pcall(function()
        ffi.cdef[[ typedef int32_t (__thiscall* KaListBox_GetItem_f)(uint32_t, int32_t); ]]
    end)

    local function make_getitem(ptr)
        if not ptr or ptr == 0 then return nil end
        local ok, fn = pcall(ffi.cast, 'KaListBox_GetItem_f', ptr)
        return (ok and fn) or nil
    end

    msig.fn_ability = make_getitem(sig_getitem_ability)
    msig.fn_spell   = make_getitem(sig_spell_getitem)
    msig.fn_mount   = make_getitem(sig_getitem_mount)
end

local MENU_UPDATE = 0.10

-- Pet commands and Blood Pacts by name -> recast timer id (Windower resources ability_recasts.lua).
local ABILITY_TIMER = {
    ['Blood Pact: Rage'] = 173, ['Blood Pact: Ward'] = 174, ['Apogee'] = 108, ['Mana Cede'] = 71,
    ['Ready'] = 102, ['Sic'] = 102, ['Reward'] = 103, ['Call Beast'] = 104, ['Call Wyvern'] = 163,
    ['Spirit Link'] = 162, ['Deep Breathing'] = 164, ['Steady Wing'] = 70, ['Activate'] = 205,
    ['Repair'] = 206, ['Deploy'] = 207, ['Deactivate'] = 208, ['Retrieve'] = 209, ['Deus Ex Automata'] = 115,
}

-- An ability recast's full length is not in client data (IAbility has no recast delay; 0x119 sends time left), so
-- it is the highest value seen since the timer last read 0. Sampled for all 32 slots by the render loop.
local recast_peak = {}  -- timer id -> 1/60 s
local function sample_recast_peaks(rc)
    for slot = 0, 31 do
        local tid = rc:GetAbilityTimerId(slot)
        if tid ~= 0 or slot == 0 then
            local t = rc:GetAbilityTimer(slot)
            if t and t > 0 and t < RECAST_SENTINEL then
                if t > (recast_peak[tid] or 0) then recast_peak[tid] = t end
            else
                recast_peak[tid] = nil
            end
        end
    end
end

local SCH_JOB_ID = 20

local function get_job_level(job_id)
    local pl = mgr.player
    if not pl then return 0 end
    if pl:GetMainJob() == job_id then return pl:GetMainJobLevel() or 0 end
    if pl:GetSubJob()  == job_id then return pl:GetSubJobLevel()  or 0 end
    return 0
end

local function stratagem_max_charges()
    local lvl = get_job_level(SCH_JOB_ID)
    if lvl < 10 then return 0 end
    local c = math.floor((lvl - 10) / 20) + 1
    if c < 1 then c = 1 elseif c > 5 then c = 5 end
    return c
end

local CHARGE_POOLS = {
    [231] = { base = 240 },
    [195] = { max = 2, base = 120 },
    [102] = { max = 3, base = 90 },
}

local function charge_params(timerId, calc1, calc2)
    local pool = timerId and CHARGE_POOLS[timerId]
    if not pool then return nil end
    local mc = pool.max or stratagem_max_charges()
    if mc <= 0 then return nil end
    local full = pool.base + (calc2 or 0)
    full = full - bit.band(calc1 or 0, 0x3F) * full / 60
    if full < mc then full = mc end
    return mc, full / mc
end

local function compute_charges(recast_sec, max_charges, charge_time)
    if max_charges <= 0 or charge_time <= 0 then return max_charges, 0 end
    local used = math.ceil(recast_sec / charge_time - 1e-6)
    if used < 0 then used = 0 elseif used > max_charges then used = max_charges end
    local avail = max_charges - used
    local next_t = 0
    if recast_sec > 0 and used > 0 then
        next_t = recast_sec - (used - 1) * charge_time
        if next_t < 0 then next_t = recast_sec % charge_time end
    end
    return avail, next_t
end

local function menu_obj(sel_sig)
    if sel_sig == 0 then return 0 end
    local p = ashita.memory.read_uint32(sel_sig)
    if p == 0 then return 0 end
    p = ashita.memory.read_uint32(p)
    return p or 0
end

local function menu_selected_raw(sel_sig, getitem_fn)
    if sel_sig == 0 or not getitem_fn then return -1 end
    local obj = menu_obj(sel_sig)
    if obj == 0 then return -1 end
    if ashita.memory.read_int32(obj + 0x40) <= 0 then return -1 end
    local idx = ashita.memory.read_int32(obj + 0x30)
    return getitem_fn(obj, idx)
end

-- The game's own list function (__thiscall) is called interpreted, as before MeebUI turned the compiler on.
if (jit ~= nil and jit.off ~= nil) then jit.off(menu_selected_raw); end

local function menu_selected_id(sel_sig, getitem_fn)
    crumb.sub('target bar: menu item (game call)')
    local id = menu_selected_raw(sel_sig, getitem_fn)
    crumb.back()
    return id
end

-- The game's magic ('ma') or ability ('ja') list as the client holds it, in its own order, for modules/listwin.lua.
-- With out: ids into out[1..n] through the game's own item function (as menu_selected_raw, for each row); without:
-- no game call. Returns n (0: no list) and the selected row (1-based). The list object: rows at +0x40, +0x44 the bound
-- its item function checks (cmp eax,[ecx+0x44] in the signature's bytes), selected row +0x30 (menu_selected_raw).
-- Only while the list's window is open: a closed list keeps its object with old rows.
function M.menu_list(kind, out)   -- kind 'mt': the Mount list (same list class; its item function gives mount ids)
    local sig = (kind == 'ja') and msig.ability or ((kind == 'mt') and msig.mount or msig.magic)
    local fn = (kind == 'ja') and msig.fn_ability or ((kind == 'mt') and msig.fn_mount or msig.fn_spell)
    if sig == nil or sig == 0 or fn == nil then return 0, 0 end
    local obj = menu_obj(sig)
    if obj == 0 or ashita.memory.read_int32(obj + 0x40) <= 0 then return 0, 0 end
    -- rows: +0x40 (dev's Geomancy dump 12-17: +0x40 58 = the list's 58 spells, +0x44 317 = the item function's bound;
    -- rows past +0x40 read id 1, Cure)
    local n = ashita.memory.read_int32(obj + 0x40)
    local cap = ashita.memory.read_int32(obj + 0x44)
    if cap > 0 and n > cap then n = cap end
    if n <= 0 or n > 1024 then return 0, 0 end
    if out ~= nil then
        crumb.sub('meeb list: the game\'s list rows (game call)')
        for i = 0, n - 1 do out[i + 1] = fn(obj, i) end
        crumb.back()
        for i = #out, n + 1, -1 do out[i] = nil end
    end
    return n, ashita.memory.read_int32(obj + 0x30) + 1
end
if (jit ~= nil and jit.off ~= nil) then jit.off(M.menu_list); end

-- /meebui list dump: the list object's words +0x00-0x7C (signed) and every row's id through the game's own item
-- function, for finding why rows past the real ones read as one repeated id (dev 12-16: Cure after Geomancy).
function M.menu_list_dump(kind)
    local sig = (kind == 'ja') and msig.ability or msig.magic
    local fn = (kind == 'ja') and msig.fn_ability or msig.fn_spell
    if sig == nil or sig == 0 or fn == nil then return nil end
    local obj = menu_obj(sig)
    if obj == 0 then return nil end
    local words = {}
    for off = 0, 0x7C, 4 do words[#words + 1] = string.format('+%02X %d', off, ashita.memory.read_int32(obj + off)) end
    local n = ashita.memory.read_int32(obj + 0x44)
    local ids = {}
    if n > 0 and n <= 1024 then
        crumb.sub('meeb list dump (game call)')
        for i = 0, n - 1 do ids[i + 1] = fn(obj, i) end
        crumb.back()
    end
    return words, ids
end
if (jit ~= nil and jit.off ~= nil) then jit.off(M.menu_list_dump); end

local function fmt_recast(s)
    if s < 0 then s = 0 end
    local n = math.floor(s + 0.5)
    return string.format('%d:%02d', math.floor(n / 60), n % 60)
end

local function ability_recast_raw_by_timer(timerId)
    if not timerId then return 0, 0, 0 end
    local rc = mgr.recast
    if not rc then return 0, 0, 0 end
    for slot = 0, 31 do
        if rc:GetAbilityTimerId(slot) == timerId then
            local t = rc:GetAbilityTimer(slot)
            local raw = (t and t > 0 and t < RECAST_SENTINEL) and t or 0
            return raw, rc:GetAbilityCalc1(slot) or 0, rc:GetAbilityCalc2(slot) or 0
        end
    end
    return 0, 0, 0
end

-- raw (1/60 s), full length (s), timer id, calc1, calc2
local function get_ability_recast_raw(ab)
    local tid = ABILITY_TIMER[ab.Name[1]] or ab.RecastTimerId
    local raw, c1, c2 = ability_recast_raw_by_timer(tid)
    return raw, (recast_peak[tid] or 0) / 60, tid, c1, c2
end

local menu_cache = {
    active=false, name='', name_color=C.MENU_NAME,
    cost='', cost_color=C.MENU_READY,
    recast='', recast_color=C.MENU_READY,
    on_cd=false, cd_frac=0,
    is_charge=false, charge_color=C.MENU_READY, charge_str='', next_str='',
    bar_color=C.MENU_BAR_SP,
    last_recast_str_sec=-1, last_sid=-2, last_aid=-2, last_mid=-2,
}

local function set_menu_recast(raw, max_sec)
    if raw and raw > 0 then
        local rem = raw / 60
        local rem_int = math.floor(rem + 0.5)
        menu_cache.on_cd = true

        if rem_int ~= menu_cache.last_recast_str_sec then
            menu_cache.recast = fmt_recast(rem)
            menu_cache.last_recast_str_sec = rem_int
        end

        menu_cache.recast_color = C.MENU_NOTRDY
        menu_cache.cd_frac      = (max_sec and max_sec > 0)
            and math.max(0.0, math.min(1.0, 1 - rem / max_sec)) or 0
    else
        menu_cache.on_cd = false
        if menu_cache.last_recast_str_sec ~= 0 then
            menu_cache.recast = 'Ready'
            menu_cache.last_recast_str_sec = 0
        end
        menu_cache.recast_color = C.MENU_READY
        menu_cache.cd_frac      = 1
    end
end

-- A hotbar macro waiting on a <st> pick: { kind = 'ma' | 'ja' | 'ws', id, name, t, seen }. The game shows no menu
-- for a macro's <st>, so the menu panel and the sub-target's '(name)' show this instead (modules/hotbar.lua sets it).
-- flags: GetSubTargetFlags while that pick is up (hotbar.lua ST); the game leaves the last value there after a pick
-- closes, so only that value means 'up'.
local st_pending = nil
-- A self-only action armed by modules/confirm.lua (meeb's own confirm step; the game shows no arrow for it): the bar
-- shows you as the pick, with '(action)', until it's cast or dropped (dev 12-17: with nothing targeted the name
-- had no panel to show on, and after a few casts the game's sub-target flags no longer matched).
-- An enemy-only action meeb is picking a monster for (modules/mobpick.lua): '(action)' on the target's panel.
function M.set_pick_name(name)
    rcache.pick_name = name
end

-- meeb Commands' row under the cursor (dev 12-17: "putting selector on them should give targetbar with recast info like
-- it did w native menu"): kind 'ma' / 'ja' / 'ws' and its resource; the menu panel shows it as the game's list would.
-- cmdmenu calls this every frame its list shows a spell or ability row; older than 0.3 s counts as gone.
function M.set_menu_hover(kind, res)
    if res == nil or (kind ~= 'ma' and kind ~= 'ja' and kind ~= 'ws') then rcache.menu_hover = nil; return end
    local h = rcache.menu_hover
    if h == nil or h.res ~= res then last_menu_update = 0 end
    rcache.menu_hover = { kind = kind, res = res, t = os.clock() }
end

function M.set_self_pick(name)
    rcache.self_pick = (name ~= nil) and { name = name, t = os.clock() } or nil
    last_logic_update = 0
end

function M.set_st_pending(kind, id, name, flags)
    if (kind ~= 'ma' and kind ~= 'ja' and kind ~= 'ws' and kind ~= 'item') or id == nil then st_pending = nil; return end   -- (item: a hotbar /item <st>, dev 12-25)
    st_pending = { kind = kind, id = id, name = name or '?', t = os.clock(), seen = false, flags = flags }
end

-- /meebui menudbg: a chat line each time what the menu panel reads changes (to find why it shows or not)
local menu_dbg = { on = false, last = nil }
function M.menu_debug() menu_dbg.on = not menu_dbg.on; menu_dbg.last = nil; return menu_dbg.on end
local function menu_debug_line(sid, lo, focus, raw)
    local t = mgr.targ
    local line = ('menu=%q cost=%s open=%s pick=%s sub=%s flags=%s sid=%d list=%d'):format(ui.menu(),
        tostring((function() local ok, v = pcall(hidegame.cast_debug or function() return '?' end); return ok and v or 'err' end)()),
        tostring(lo), st_pending and (st_pending.name .. (st_pending.seen and '+' or '')) or '-',
        tostring(t and t:GetIsSubTargetActive() or '?'), tostring(t and t:GetSubTargetFlags() or '?'), sid, raw)
    if line ~= menu_dbg.last then menu_dbg.last = line; print('[MeebUI menudbg] ' .. line) end
end

-- The game's magic / ability list menus by their name (ui.menu: 'menu    magic   ' read in game; the others by
-- /meebui menudbg).
local LIST_MENU = { 'menu    magic' }
local function is_list_menu(name)
    for _, n in ipairs(LIST_MENU) do if name:sub(1, #n) == n then return true end end
    return false
end

local function rebuild_menu_info()
    menu_cache.active    = false
    menu_cache.is_charge = false

    -- Magic menu --------------------------------------------------------------
    -- the game's lists only while one has focus (LIST_MENU, as read in game with /meebui menudbg): a closed list's
    -- object stays in memory with its last entry (Barpetrify long after the menu closed). Not during a target pick,
    -- the menu's or a hotbar macro's: the target line shows '(action) name' then. Mounts: any menu has focus.
    local name = ui.menu()
    local focus = (st_pending == nil) and (name ~= '')
    local lo = (st_pending == nil) and is_list_menu(name)
    local open = lo
    local sid = open and menu_selected_id(msig.magic, msig.fn_spell) or -1
    if menu_dbg.on then menu_debug_line(sid, lo, focus, menu_selected_id(msig.magic, msig.fn_spell)) end
    -- meeb Commands' row under the cursor, while no pick is up (a pick's '(action) name' wins)
    local hv = rcache.menu_hover
    if hv ~= nil and (os.clock() - hv.t > 0.3 or st_pending ~= nil or rcache.pick_name ~= nil
            or rcache.self_pick ~= nil) then hv = nil end
    if sid < 0 and hv ~= nil and hv.kind == 'ma' then sid = hv.res.Index or -1 end
    if sid >= 0 then
        local sp = rm:GetSpellById(sid)
        if sp then
            menu_cache.active     = true
            if sid ~= menu_cache.last_sid then
                menu_cache.name       = sp.Name[1] or 'Spell'
                menu_cache.last_sid = sid
            end
            -- name is shared: back in the ability/mount menu on the same entry
            -- must rebuild it, not keep this spell's name.
            menu_cache.last_aid = -2
            menu_cache.last_mid = -2
            menu_cache.name_color = C.MENU_NAME
            menu_cache.bar_color  = C.MENU_BAR_SP
            local mp = sp.ManaCost or 0
            if mp > 0 then
                menu_cache.cost = 'MP ' .. mp
                local pmp = 0
                local pt = mgr.party; if pt then pmp = pt:GetMemberMP(0) or 0 end
                menu_cache.cost_color = (pmp >= mp) and C.MENU_READY or C.MENU_NOTRDY
            else
                menu_cache.cost = ''
            end
            local raw = 0
            local rc = mgr.recast
            if rc then local t = rc:GetSpellTimer(sid); raw = (t and t > 0) and t or 0 end
            set_menu_recast(raw, (sp.RecastDelay or 0) / 4)
            -- off cooldown but its buff isn't up (dev 12-21: Tearing Gust read Ready with no Unbridled Learning)
            if not menu_cache.on_cd then
                local hb = package.loaded['modules/hotbar']
                if type(hb) == 'table' and hb.spell_buffs_ok ~= nil then
                    local okb, bok = pcall(hb.spell_buffs_ok, sp)
                    if okb and bok == false then
                        local idx = sp.Index or sid
                        menu_cache.recast = (idx >= 736 and idx <= 753) and 'Needs Unbridled' or 'Needs its buff'
                        menu_cache.recast_color = C.MENU_NOTRDY
                        menu_cache.last_recast_str_sec = -1   -- (Ready is written again once it is up)
                    end
                end
            end
            return
        end
    end
    menu_cache.last_sid = -2

    -- Abilities menu ----------------------------------------------------------
    -- (its menu's name not read yet: any menu with focus but the main Commands one, 'menu    playermo' in game)
    local aid = (focus and (name:sub(1, 16) ~= 'menu    playermo')) and menu_selected_id(msig.ability, msig.fn_ability) or -1
    local hab = (aid < 0 and hv ~= nil and hv.kind ~= 'ma') and hv.res or nil
    if hab ~= nil then aid = hab.Id or -1 end
    if aid >= 0 then
        local ab = hab or rm:GetAbilityById(aid)
        if ab then
            menu_cache.active     = true
            if aid ~= menu_cache.last_aid then
                menu_cache.name       = ab.Name[1] or 'Ability'
                menu_cache.last_aid = aid
            end
            menu_cache.last_mid = -2
            menu_cache.name_color = C.MENU_NAME
            menu_cache.bar_color  = C.MENU_BAR_JA

            local raw, maxs, tid, c1, c2 = get_ability_recast_raw(ab)
            local recast_sec = (raw and raw > 0) and (raw / 60) or 0

            local mc, ctime = charge_params(tid, c1, c2)
            if mc then
                local avail, next_t = compute_charges(recast_sec, mc, ctime)
                menu_cache.is_charge    = true
                menu_cache.cost         = ''
                menu_cache.charge_str   = avail .. '/' .. mc
                menu_cache.charge_color = (avail > 0) and C.MENU_READY or C.MENU_NOTRDY
                menu_cache.next_str     = (recast_sec > 0) and ('Next ' .. fmt_recast(next_t)) or ''
                menu_cache.on_cd        = (recast_sec > 0)
                menu_cache.cd_frac      = (recast_sec > 0 and ctime > 0)
                    and math.max(0.0, math.min(1.0, 1 - next_t / ctime)) or 0
                return
            end

            menu_cache.is_charge = false
            local isWS = (aid >= 1 and aid <= 255)
            local ptp  = 0

            if isWS then
                local pt = mgr.party; if pt then ptp = pt:GetMemberTP(0) or 0 end
                menu_cache.cost       = 'TP ' .. ptp
                menu_cache.cost_color = (ptp >= 1000) and C.MENU_READY or C.MENU_NOTRDY

                set_menu_recast(raw, maxs)
                -- Force the menu action bar off for Weaponskills
                menu_cache.on_cd = false
                menu_cache.cd_frac = 0

                menu_cache.recast_color = (ptp >= 1000) and C.MENU_READY or C.MENU_NOTRDY
                -- under 1000 TP a weapon skill isn't ready (dev 12-27 shot: "TP 0  Ready"): no word, the red TP says it;
                -- -1 so 'Ready' is written again once the TP is there
                if ptp < 1000 then menu_cache.recast = ''; menu_cache.last_recast_str_sec = -1 end
            else
                menu_cache.cost = ''
                set_menu_recast(raw, maxs)
            end
            return
        end
    end
    menu_cache.last_aid = -2

    -- Mount menu --------------------------------------------------------------
    local mid = focus and menu_selected_id(msig.mount, msig.fn_mount) or -1
    if mid >= 0 then
        menu_cache.active = true
        -- The recast is read every rebuild; only the name waits for a new mount id.
        if mid ~= menu_cache.last_mid then
            local nm = rm:GetString('mounts.names', mid)
            menu_cache.name = (nm and nm ~= '') and nm or 'Mount'
            menu_cache.last_mid = mid
        end
        menu_cache.name_color = C.MENU_NAME
        menu_cache.bar_color  = C.MENU_BAR_JA
        menu_cache.cost       = ''
        -- Remaining mount cooldown, timed by the render loop (see the mount table).
        local raw  = 0
        local rnow = os.clock()
        if mount.cd_until > rnow then
            raw = (mount.cd_until - rnow) * 60   -- seconds left -> 1/60s for set_menu_recast
        end
        set_menu_recast(raw, 60)
        return
    end
    menu_cache.last_mid = -2
end

------------------------------------------------------------
-- TEXT FITTING
------------------------------------------------------------
-- Panels are a fixed bar_width + 16 wide and ImGui clips text at the window edge, so every variable-length
-- string is measured and shortened to the space left on its line. CalcTextSize runs on a cache miss only:
-- results are keyed by string + a 4px-quantized budget; table.clear at 256 keys bounds the cache.
local ELLIPSIS  = '...'

local function measure(s)
    return (imgui.CalcTextSize(s))
end

-- Width memo (split_fit, menu reserve).
local function text_w(s)
    if s == nil or s == '' then return 0 end
    local w = tw_cache[s]
    if w then return w end
    w = measure(C.digit and s:gsub('%d', C.digit) or s)
    tw_n = tw_n + 1
    if tw_n > 256 then table.clear(tw_cache); tw_n = 1 end
    tw_cache[s] = w
    return w
end

local function fit_text(s, max_w)
    if s == nil or s == '' then return '' end
    local bucket = math.floor(max_w * 0.25)          -- quantize to 4px
    if bucket <= 0 then return '' end
    max_w = bucket * 4

    -- Two-level lookup: no per-frame key concat.
    local row = fit_cache[s]
    local hit = row and row[bucket]
    if hit ~= nil then return hit end

    local out = s
    if text_w(s) > max_w then
        local budget = max_w - text_w(ELLIPSIS)
        if budget <= 0 then
            out = ''
        else
            local lo, hi = 0, #s                      -- longest prefix that fits
            while lo < hi do
                local mid = math.floor((lo + hi + 1) * 0.5)
                if measure(string.sub(s, 1, mid)) <= budget then lo = mid else hi = mid - 1 end
            end
            out = (lo > 0) and (string.sub(s, 1, lo) .. ELLIPSIS) or ''
        end
    end

    fit_n = fit_n + 1
    if fit_n > 256 then table.clear(fit_cache); fit_n = 1; row = nil end
    if not row then row = {}; fit_cache[s] = row end
    row[bucket] = out
    return out
end

-- Two strings sharing one budget (spell -> target, JA -> target). Whichever is
-- short keeps its full width; only the greedy one gets cut. If both overflow
-- they split the space evenly instead of one eating the other.
local function split_fit(a, b, avail)
    if avail <= 0 then return '', '' end
    local wa, wb = text_w(a), text_w(b)
    if wa + wb <= avail then return a, b end
    local half = avail * 0.5
    if wa <= half then return a, fit_text(b, avail - wa) end
    if wb <= half then return fit_text(a, avail - wb), b end
    return fit_text(a, half), fit_text(b, half)
end

-- Screen size for clip rects (imgui.GetIO().DisplaySize, as XIUI reads it); nil when unknown.
local function io_display_size() local d = imgui.GetIO().DisplaySize; return d.x, d.y end
local function display_size()
    local ok, w, h = pcall(io_display_size)
    if ok and (tonumber(w) or 0) > 0 and (tonumber(h) or 0) > 0 then return w, h end
    return nil
end

-- Each panel's rect is a snap target (snap.lua): the target bar's stacked panels as one group (moved together, not
-- snapped to each other), a detached panel with its own (the sub-target's debuff row goes with it).
local SPLIT_OF = { ['##thud_pet'] = 'pet', ['##thud_sub'] = 'sub', ['##thud_debuff_sub'] = 'sub', ['##thud_cast'] = 'cast',
    ['##thud_ja'] = 'ja', ['##thud_menu'] = 'menu', ['##thud_selfbar'] = 'selfbar', ['##thud_selfj'] = 'selfbar',
    ['##thud_focus'] = 'focus', ['##thud_focus_db'] = 'focus', ['##thud_focus_b'] = 'focus', ['##thud_absorb_focus'] = 'focus', ['##thud_sc_focus'] = 'focus' }
local SNAP_ID = setmetatable({}, { __index = function (t, k) local v = 'bar' .. k; rawset(t, k, v); return v end })
local function snap_group(k)
    if k ~= nil and cfg['split_' .. k] == true and (k == 'selfbar' or k == 'focus' or not cfg.single_bar) then return 'bar_' .. k end
    return 'bar'
end

-- Mode frames (cfg.mode_frames, off by default; dev 12-16): the sub-target and focus panels get a frame in a colour
-- per mode, so a Switch Target pick, any other pick (spell, ability, item, <st>) and the focus target can be told
-- apart without a label. Colours are the active theme's roles (theme.P); change them in MF.FRAME.
local MF = { FRAME = { switch = 'hp_25', pick = 'mp', focus = 'tp_max' }, W = 2, stpick = require('modules/stpick') }
function MF.mode(win_id)
    if win_id == '##thud_focus' then return 'focus' end
    if win_id == '##thud_sub' then return MF.stpick.active() and 'switch' or 'pick' end
    return nil
end

local function begin_panel(win_id, px, py, panel_col, accent)
    v_pos[1], v_pos[2] = px, py
    imgui.SetNextWindowPos(v_pos, ImGuiCond_Always)

    v_size[1], v_size[2] = rcache.win_w, 0
    imgui.SetNextWindowSize(v_size, ImGuiCond_Always)

    p_open[1] = true
    -- (not drawn: no height, so the callers' `or rcache.h_*` keep last frame's; 0 is true in Lua)
    if not imgui.Begin(win_id, p_open, FLAGS_LOCKED) then return false, nil, nil end
    if (hilite.want('bar')) then hilite.add_window(); end

    local wx, wy = imgui.GetWindowPos()
    local ww, wh = imgui.GetWindowSize()
    snap.note(SNAP_ID[win_id], snap_group(SPLIT_OF[win_id]), wx, wy, ww, wh)
    local dl = imgui.GetWindowDrawList()
    -- One box (Debuffs > One box with the panel): the main panel's plate, stripe and frame also cover the mob's
    -- debuff row right above (rcache.join_up) or under it (join_dn); that row draws no plate (panel_col false).
    local wy0 = wy
    -- (the self bar's plate covers your box under it the same way: C.draw_selfbar)
    -- (the focus panel's with its own mob's row: C.draw_focus)
    local joins = (win_id == '##thud_main' or win_id == '##thud_selfbar' or win_id == '##thud_focus')
    if joins then wy, wh = wy - (rcache.join_up or 0), wh + (rcache.join_up or 0) + (rcache.join_dn or 0) end
    if dl and panel_col ~= false then
        -- The stripe and frame sit on the window edges, outside imgui's own clip rect (half the padding /
        -- the border): clip to the whole window rect instead, kept on the screen. PushClipRect(.., false)
        -- takes the rect as given, and an off-screen rect drew stretched over the game view (dgVoodoo + ReShade).
        local cx1, cy1, cx2, cy2 = wx, wy, wx + ww, wy + wh
        local dw, dh = display_size()
        if dw then
            if cx1 < 0 then cx1 = 0 end
            if cy1 < 0 then cy1 = 0 end
            if cx2 > dw then cx2 = dw end
            if cy2 > dh then cy2 = dh end
        end
        local clipped = false
        if cx2 > cx1 and cy2 > cy1 then
            v_p1[1], v_p1[2] = cx1, cy1
            v_p2[1], v_p2[2] = cx2, cy2
            clipped = pcall(dl.PushClipRect, dl, v_p1, v_p2, false)
        end
        v_p1[1], v_p1[2] = wx, wy
        v_p2[1], v_p2[2] = wx + ww, wy + wh

        -- Look page > Panels: tinted (by kind) / dark / clear / framed, times opacity.
        -- Clear keeps a faint neutral plate so the text stays readable.
        local ps = theme.panel_style
        if ps == 'dark' then panel_col = C.PANEL_BG
        elseif ps == 'clear' then panel_col = theme.scale_alpha(C.PANEL_BG, 0.45) end
        theme.plate(dl, wx, wy, wx + ww, wy + wh, panel_col, 'bar') -- own colour / border / rounding (Look page)
        if ps == 'framed' and accent then
            local fc = theme.scale_alpha(accent, 0.85)
            theme.frect(dl, wx, wy, wx + ww, wy + 1, fc)
            theme.frect(dl, wx, wy + wh - 1, wx + ww, wy + wh, fc)
            theme.frect(dl, wx + ww - 1, wy, wx + ww, wy + wh, fc)
        end
        if accent and theme.panel_stripe then
            v_p1[1], v_p1[2] = wx, wy + 2
            v_p2[1], v_p2[2] = wx + theme.px(5), wy + wh - 2
            DL.AddRectFilled(dl, v_p1, v_p2, accent)
        end
        if cfg.mode_frames == true then
            local mode = MF.mode(win_id)
            local role = mode and theme.P[MF.FRAME[mode]]
            if role then
                local h = MF.W / 2
                v_p1[1], v_p1[2] = wx + h, wy + h
                v_p2[1], v_p2[2] = wx + ww - h, wy + wh - h
                DL.AddRect(dl, v_p1, v_p2, theme.u32(role[1], role[2], role[3], 235), theme.panel_round or 4.0, 0, MF.W)
            end
        end
        if clipped then pcall(dl.PopClipRect, dl) end
        if win_id == '##thud_main' and C.away then
            -- (the frame's outer line and the crystal are outside the window)
            local m = theme.px(9) + 12
            v_p1[1], v_p1[2] = math.max(0, wx - m), math.max(0, wy - 2)
            v_p2[1], v_p2[2] = wx + ww + m, wy + wh + 2
            if dw then v_p2[1], v_p2[2] = math.min(dw, v_p2[1]), math.min(dh, v_p2[2]) end
            if v_p2[1] > v_p1[1] and v_p2[2] > v_p1[2] and pcall(dl.PushClipRect, dl, v_p1, v_p2, false) then
                pcall(C.plates.mark_box, dl, wx, wy, wx + ww, wy + wh)
                pcall(dl.PopClipRect, dl)
            end
        end
    end
    return true, dl, wh - (wy0 - wy) - (joins and (rcache.join_dn or 0) or 0)
end

local function draw_menu_panel(px, py)
    local opened, dl, win_h = begin_panel('##thud_menu', px, py, C.PANEL_MENU)
    if opened then
        local base = imgui.GetCursorPosX()
        imgui.SetCursorPosX(base + PANEL_PADDING)
        imgui.SetCursorPosY(imgui.GetCursorPosY() + TOP_PADDING)

        -- Reserve the right-hand cost/recast/charge text, then fit the name to
        -- whatever is left: the numbers matter more than the full spell name.
        local reserve
        if menu_cache.is_charge then
            reserve = SP + text_w(menu_cache.charge_str)
            if menu_cache.next_str ~= '' then reserve = reserve + SP + text_w(menu_cache.next_str) end
        else
            reserve = SP + text_w(menu_cache.recast)
            if menu_cache.cost ~= '' then reserve = reserve + SP + text_w(menu_cache.cost) end
        end

        imgui.TextColored(menu_cache.name_color,
            fit_text(menu_cache.name, base + rcache.bw - imgui.GetCursorPosX() - reserve))

        if menu_cache.is_charge then
            imgui.SameLine()
            imgui.TextColored(menu_cache.charge_color, menu_cache.charge_str)
            if menu_cache.next_str ~= '' then
                imgui.SameLine()
                imgui.TextColored(C.MENU_NOTRDY, menu_cache.next_str)
            end
        else
            if menu_cache.cost ~= '' then
                imgui.SameLine()
                imgui.TextColored(menu_cache.cost_color, menu_cache.cost)
            end
            imgui.SameLine()
            imgui.TextColored(menu_cache.recast_color, menu_cache.recast)
        end

        if menu_cache.on_cd then
            imgui.SetCursorPosX(imgui.GetCursorPosX() + PANEL_PADDING)
            local cx, cy = imgui.GetCursorScreenPos()
            v_size[1], v_size[2] = rcache.bw, CAST_BAR_HEIGHT
            imgui.Dummy(v_size)
            if dl then
                theme.bar(dl, cx, cy, rcache.bw, CAST_BAR_HEIGHT, menu_cache.cd_frac, menu_cache.bar_color)
            end
        end
    end
    imgui.End()
    return win_h
end

------------------------------------------------------------
-- DRAG HANDLE + SETTINGS PANEL
------------------------------------------------------------
local function save_cfg() pcall(settings.save, 'bar') end

-- Detachable extra panels (cfg.split_<k>), their names on the drag handle and their last drawn heights.
-- selfbar: the self bar (C.draw_selfbar), a window of its own; it shows with Single bar too
local SPLIT = { 'pet', 'sub', 'cast', 'ja', 'menu', 'selfbar', 'focus' }
local SPLIT_NAME = { pet = 'pet', sub = 'sub-target', cast = 'cast', ja = 'JA', menu = 'menu', selfbar = 'self bar', focus = 'focus target' }
local function split_h(k)
    if k == 'pet' then return pet.bar_h end
    return rcache['h_' .. k] or 24
end
local function split_on(k) return cfg['split_' .. k] == true and (k == 'selfbar' or k == 'focus' or not cfg.single_bar) end
local function split_pos(k)
    return tonumber(cfg[k .. '_x']) or cfg.pos_x, tonumber(cfg[k .. '_y']) or cfg.pos_y
end

-- A detached panel's own width: rcache.bw / win_w swapped in while it draws (every panel draws from them).
local saved_bw, saved_ww
local function push_w(k)
    saved_bw, saved_ww = rcache.bw, rcache.win_w
    local w = tonumber(cfg[k .. '_w']) or 0
    if w > 0 then
        rcache.bw = theme.px(math.max(100, math.min(800, w)))
        rcache.win_w = rcache.bw + theme.px(16)
    end
end
local function pop_w()
    if saved_bw then rcache.bw, rcache.win_w = saved_bw, saved_ww end
    saved_bw, saved_ww = nil, nil
end

-- One drag handle per position: the target bar's (pos_x / pos_y) and each detached panel's (<k>_x / <k>_y).
-- It sits under its panel; force_handle puts every handle back under its panel.
local handles = {}
-- Move windows on: the handle lies over its panel itself (a faint plate with an outline and the panel's name), so
-- the bar is dragged by grabbing it and nothing hangs below it over other windows
local FLAGS_OVER = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav,
    ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoSavedSettings)
local function draw_drag_handle(key, kx, ky, h, label)
    local hs = handles[key]
    if not hs then hs = { force = true, moved = false, off = 0, offx = 0 }; handles[key] = hs end
    local over = snap.all
    local pw = (key ~= 'main') and tonumber(cfg[key .. '_w']) or 0
    pw = (pw > 0) and (theme.px(math.max(100, math.min(800, pw))) + theme.px(16)) or rcache.win_w
    local ph = (key == 'main') and rcache.h_main or math.max(h, 18)
    local cx, cy = tonumber(cfg[kx]) or cfg.pos_x, tonumber(cfg[ky]) or cfg.pos_y
    local sid = SNAP_ID['##thud_' .. key]
    local grp = snap_group(key ~= 'main' and key or nil)
    -- Move windows: the handle lies over the whole stack its panel is in (target panel, its rows and panels above /
    -- below), as drawn this frame; off / offx: that box's corner from the saved place
    local box = over and snap.box(grp) or nil
    if hs.over ~= over then hs.over = over; hs.force = true end
    if box then
        hs.offx, hs.off = box.x - cx, box.y - cy
        if not snap.dragging(sid) then
            v_pos[1], v_pos[2] = box.x, box.y
            imgui.SetNextWindowPos(v_pos, ImGuiCond_Always)
        end
        hs.force = false
    elseif force_handle or hs.force then
        hs.offx, hs.off = 0, over and 0 or (math.max(h, 18) + 10)
        v_pos[1], v_pos[2] = cx, cy + hs.off
        imgui.SetNextWindowPos(v_pos, ImGuiCond_Always)
        hs.force = false
    end
    -- snap: the panel's rect is what snaps (the handle goes along); as drawn, else from the saved place
    local part = over and snap.rect(sid) or nil
    snap.pre(sid)
    if over then
        v_size[1], v_size[2] = box and box.w or pw, math.max(box and box.h or ph or 0, 18)
        imgui.SetNextWindowSize(v_size, ImGuiCond_Always)
    end
    p_open[1] = true
    if imgui.Begin('##thud_handle' .. ((key == 'main') and '' or ('_' .. key)), p_open, over and FLAGS_OVER or FLAGS_MOVABLE) then
        if over and part then
            snap.post(sid, true, grp, part.x, part.y, part.w, part.h)
        else
            snap.post(sid, true, grp, cx, cy, pw, ph)
        end
        local wx, wy = imgui.GetWindowPos()
        local ww, wh = imgui.GetWindowSize()
        local dl = imgui.GetWindowDrawList()
        if dl then
            v_p1[1], v_p1[2] = wx, wy
            v_p2[1], v_p2[2] = wx + ww, wy + wh
            if over then
                DL.AddRectFilled(dl, v_p1, v_p2, theme.scale_alpha(C.HANDLE_BG, 0.35), 4.0)
                -- outline on top of everything, the name just above it (the bar's own rows would cover them)
                snap.label(wx, wy, (key == 'main') and 'target bar' or SPLIT_NAME[key], ww, wh)
            else
                DL.AddRectFilled(dl, v_p1, v_p2, C.HANDLE_BG, 4.0)
            end
        end
        if not over then
            imgui.SetCursorPosX(imgui.GetCursorPosX() + PANEL_PADDING)
            imgui.SetCursorPosY(imgui.GetCursorPosY() + TOP_PADDING)
            imgui.TextColored(C.HANDLE_TXT, label)
        end

        local nx, ny = math.floor(wx - hs.offx + 0.5), math.floor(wy - hs.off + 0.5)
        -- never off the screen (a bad offset once flung a panel to x 22887): its box stays at least partly on it
        local dw, dh = display_size()
        if dw then
            nx = math.max(-math.floor(ww) + 40, math.min(math.floor(dw) - 40, nx))
            ny = math.max(-math.floor(wh) + 20, math.min(math.floor(dh) - 20, ny))
        end
        -- (over the stack: only a drag moves it; the box follows the bar, not the other way round)
        if (not box or snap.dragging(sid)) and (nx ~= cfg[kx] or ny ~= cfg[ky]) then
            cfg[kx], cfg[ky] = nx, ny
            hs.moved = true
        end
        -- Save on release, only if the handle moved.
        if hs.moved and imgui.IsMouseReleased(0) then
            hs.moved = false
            save_cfg()
        end
    end
    imgui.End()
end

local function draw_drag_handles()
    if (cfg.locked or snap.held()) and not snap.all then return end -- (Move windows unlocks them too; Lock all locks)
    draw_drag_handle('main', 'pos_x', 'pos_y', rcache.bh, 'MeebUI - drag to move  -  re-check Lock when done')
    for _, k in ipairs(SPLIT) do
        if split_on(k) and C.shown(k) then
            draw_drag_handle(k, k .. '_x', k .. '_y', split_h(k), 'MeebUI ' .. SPLIT_NAME[k] .. ' - drag to move')
        end
    end
    force_handle = false
end

------------------------------------------------------------
-- MODULE API (lifecycle / settings)
------------------------------------------------------------
function M.init()
    -- HP fill colours come from the shared theme (same gradient as the party list).
    for pct = 0, 100 do HP_COLOR_LUT[pct] = theme.HP_U32[pct] end
    refresh_managers()
end

-- Settings lib hands a NEW table on every character switch; keep that exact
-- table (the lib saves it by reference).
function M.set_cfg(t)
    cfg = t
    -- (alpha 8f4fc92 / f04054e had split_selfbar / split_focus as the on switch: now selfbar_on / focus_on, and split_
    -- detaches them from the stack like the other extra panels)
    for _, k in ipairs({ 'selfbar', 'focus' }) do
        if t[k .. '_on'] == nil and t['split_' .. k] == true then
            t[k .. '_on'], t['split_' .. k], t[k .. '_x'], t[k .. '_y'] = true, false, nil, nil
        end
    end
    update_rcache()
    force_handle = true
end

function M.update_rcache() update_rcache() end

-- Colour preset changed (theme.apply): re-copy colours and recolour HP fills.
function M.retheme()
    C.BAR_DEAD, C.SPELL_BAR, C.ITEM_BAR = theme.U.DEAD, theme.U.SPELL, theme.U.ITEM
    mark.gold = theme.f4(theme.P.tp_max[1], theme.P.tp_max[2], theme.P.tp_max[3])
    mark.tp = theme.f4(theme.P.tp_rdy[1], theme.P.tp_rdy[2], theme.P.tp_rdy[3])
    C.MENU_BAR_SP, C.MENU_BAR_JA = theme.U.MENU_SP, theme.U.MENU_JA
    for pct = 0, 100 do HP_COLOR_LUT[pct] = theme.HP_U32[pct] end
    main_target_cache.hp_pct, sub_target_cache.hp_pct = nil, nil
    packet_target_cache.hp_pct, pet.cache.hp_pct = nil, nil
end

-- Where a chart docked under the target bar goes: left x, top y (just below the
-- main target panel; its last drawn height is kept when no target), panel width,
-- HP bar left offset inside the panel, HP bar width.
-- With debuffs_below, under the mob's debuff row when it shows.
function M.anchor()
    return cfg.pos_x, cfg.pos_y - (rcache.lift or 0) + rcache.h_main + (rcache.h_below or 0), rcache.win_w, rcache.bar_dx, rcache.bw
end
function M.force_handle() force_handle = true end

-- Hotbar buttons (modules/hotbar.lua): recast left and full length, in seconds, for an ability / spell resource.
-- Full length: abilities from the highest timer seen (sample_recast_peaks), spells from RecastDelay (1/4 s).
function M.ability_recast(ab)
    if not ab then return 0, 0 end
    local raw, full = get_ability_recast_raw(ab)
    return (raw or 0) / 60, full or 0
end
-- meebTimers recast list: charges for an ability timer (Stratagems 231, Quick Draw 195, Ready 102), from its
-- recast left (s) and the slot's calc1 / calc2. Returns avail, max, s to the next charge, s per charge; nil otherwise.
function M.charges(tid, recast_sec, c1, c2)
    local mc, ctime = charge_params(tid, c1, c2)
    if not mc then return nil end
    local avail, next_t = compute_charges(recast_sec, mc, ctime)
    return avail, mc, next_t, ctime
end
-- Hotbar buttons: charges of a charge ability (Stratagems, Quick Draw, Ready) from its resource. Returns avail, max,
-- s to the next charge, s per charge; nil for other abilities.
function M.ability_charges(ab)
    if not ab then return nil end
    local raw, _, tid, c1, c2 = get_ability_recast_raw(ab)
    local mc, ctime = charge_params(tid, c1, c2)
    if not mc then return nil end
    local avail, next_t = compute_charges((raw or 0) / 60, mc, ctime)
    return avail, mc, next_t, ctime
end
function M.spell_recast(sp)
    local rc = mgr.recast
    if not (sp and rc) then return 0, 0 end
    local t = rc:GetSpellTimer(sp.Index)
    return (t and t > 0) and (t / 60) or 0, (sp.RecastDelay or 0) / 4
end

-- /meebui tinfo: what the target bar reads for the current target(s), for a target it does not show.
function M.target_info()
    local mm2 = AshitaCore:GetMemoryManager()
    local t, ent = mm2:GetTarget(), mm2:GetEntity()
    local out = {}
    out[#out + 1] = ('sub active %s | slot0 idx %d (active %s) | slot1 idx %d (active %s)'):format(
        tostring(t:GetIsSubTargetActive()), t:GetTargetIndex(0), tostring(t:GetIsActive(0)),
        t:GetTargetIndex(1), tostring(t:GetIsActive(1)))
    for slot = 0, 1 do
        local i = t:GetTargetIndex(slot)
        if i ~= 0 then
            local ok, line = pcall(function ()
                return ('slot%d idx %d: name %q, server id 0x%08X, spawn 0x%X, type %s, render0 0x%X, hp %s%%, dist %.1f, actor 0x%X'):format(
                    slot, i, tostring(ent:GetName(i)), ent:GetServerId(i) or 0, ent:GetSpawnFlags(i) or 0,
                    tostring(ent:GetType(i)), ent:GetRenderFlags0(i) or 0, tostring(ent:GetHPPercent(i)),
                    math.sqrt(math.max(0, ent:GetDistance(i) or 0)), ent:GetActorPointer(i) or 0)
            end)
            out[#out + 1] = ok and line or ('slot%d idx %d: read failed: %s'):format(slot, i, tostring(line))
        end
    end
    local okw, wline = pcall(function ()
        return ('game target window: name %q, loaded %s, server id 0x%08X, hp %s%%, my room callback %s'):format(
            tostring(t:GetWindowName()), tostring(t:GetWindowIsWindowLoaded()), t:GetWindowServerId() or 0,
            tostring(t:GetWindowHPPercent()), (t:GetMyroomCallback() or 0) ~= 0 and 'set' or 'none')
    end)
    out[#out + 1] = okw and wline or ('game target window: read failed: ' .. tostring(wline))
    out[#out + 1] = ('bar shows: main %s, sub %s'):format(main_data and ('"' .. tostring(main_data.raw_name) .. '"') or 'nothing',
        sub_data and ('"' .. tostring(sub_data.raw_name) .. '"') or 'nothing')
    return out
end
-- The docked AAEV chart's height (aaev, each frame; 0 when not docked or hidden): the down stack starts under it.
function M.set_dock_h(h) rcache.dock_h, rcache.dock_at = math.max(0, tonumber(h) or 0), os.clock() end
-- AAEV's one-line strip on the target bar (aaev, each frame while it shows): its height and side, 'down' (under the
-- target panel and its rows; the down stack starts under it) or 'up' (over the panel and its rows; the up stack
-- starts over it). Gone when not reported in the last 0.25 s.
function M.set_strip(h, side)
    rcache.strip_h, rcache.strip_side, rcache.strip_at = math.max(0, tonumber(h) or 0), (side == 'up') and 'up' or 'down', os.clock()
end
-- Where the strip goes this frame: x, top y, width (the target panel's). Up with no room over the bar: under it.
function M.strip_spot(side)
    local y = (side == 'up') and rcache.strip_up or nil
    if y == nil then y = cfg.pos_y - (rcache.lift or 0) + rcache.h_main + (rcache.h_below or 0) + 1 end
    return cfg.pos_x, y, rcache.win_w
end

function M.unload()
    main_data = nil
    sub_data  = nil
    reset_cast()
end

------------------------------------------------------------
-- PARTY CACHE
------------------------------------------------------------
local function refresh_party_cache(now)
    if now - last_scan_time < SCAN_INTERVAL then return end
    last_scan_time = now
    local party = mgr.party
    if not party then return end

    table.clear(party_id_cache)
    table.clear(party_masked_cache)

    local sid = party:GetMemberServerId(0)
    self_id_cache  = sid or 0
    self_id_masked = bit.band(self_id_cache, 0xFFFF)
    pos.self_idx   = party:GetMemberTargetIndex(0) or 0
    pos.self_hb    = hitbox_of(mgr.entity, pos.self_idx)
    for i = 0, 17 do
        if party:GetMemberIsActive(i) ~= 0 then
            local sId = party:GetMemberServerId(i)
            if sId and sId ~= 0 then
                party_id_cache[sId] = (i < 6) and 1 or 2
                party_masked_cache[bit.band(sId, 0xFFFF)] = true
            end
        end
    end
end

------------------------------------------------------------
-- PARSE TARGET DATA
------------------------------------------------------------
-- NEAR inside range, MID within mid_pad past it, RED beyond.
local function dist_color_for(dist, near_edge, mid_edge)
    return (dist < near_edge) and C.DIST_NEAR
        or (dist < mid_edge)  and C.DIST_MID
        or C.DIST_RED
end

-- Where the colour changes for this target; fixed 22 / 30 cuts when dynamic_range is off.
local function range_edges(entity, idx)
    if not cfg.dynamic_range then return 22.0, 30.0 end
    local near = RANGE.base + pos.self_hb + hitbox_of(entity, idx)
    return near, near + RANGE.mid_pad
end

-- the same colour for your target's nameplate (plates.lua), whether this bar shows or not
function M.range_color(entity, self_idx, idx, dist)
    local near, mid = 22.0, 30.0
    if cfg.dynamic_range then near = RANGE.base + hitbox_of(entity, self_idx) + hitbox_of(entity, idx); mid = near + RANGE.mid_pad end
    return dist_color_for(dist, near, mid)
end

-- The string is rebuilt only when the displayed value (tenths of a yalm) changes.
local function update_dist(cache, dist_sq, near_edge, mid_edge)
    local dist = math.sqrt(dist_sq)
    local q    = math.floor(dist * 10.0 + 0.5)   -- quantize to tenths, matches '%.1f'
    if cache.last_dq ~= q then
        cache.last_dq  = q
        cache.dist_str = string.format('%.1f', q * 0.1)   -- format q, not dist, so string and gate never disagree
    end
    cache.dist_color = dist_color_for(dist, near_edge, mid_edge)
end

-- Height is Ashita's Z (SDK position_t order X, Z, Y; XiPackets 0x00E x, z, y). Sign as targetbar had it:
-- self - target, + = target above (the height axis taken to point down). Worth showing because GetDistance is
-- 3D: a mob on a ledge reads far away while standing almost on top of you in ground terms.
local function update_height(cache, entity, idx)
    if idx == 0 or pos.self_idx == 0 then
        cache.hgt_str = nil
        return
    end
    local ty = entity:GetLocalPositionZ(idx)
    local sy = entity:GetLocalPositionZ(pos.self_idx)
    if type(ty) ~= 'number' or type(sy) ~= 'number' then
        cache.hgt_str = nil
        return
    end
    local h = sy - ty
    local q = math.floor(h * 10.0 + 0.5)   -- round half toward +inf, same as the distance gate
    if cache.last_hq ~= q then
        cache.last_hq = q
        cache.hgt_str = string.format('%+.1f', q * 0.1)
    end
    cache.hgt_color = (h > RANGE.up or h < RANGE.down) and C.HEIGHT_WARN or C.HEIGHT_OK
end

local function apply_hp(cache, hp_pct)
    cache.hp_pct    = hp_pct
    cache.hp_str    = PERCENT_STR_LUT[hp_pct] or (tostring(hp_pct) .. '%')
    cache.dead      = (hp_pct == 0)
    cache.hp_frac   = math.max(0.0, math.min(1.0, hp_pct / 100.0))
    cache.bar_color = cache.dead and C.BAR_DEAD
                    or HP_COLOR_LUT[math.max(0, math.min(100, hp_pct))]
end

-- A target with no entity behind it (target slot active, index 0): the Mog House exit ('Select area to exit to.')
-- and the like. The game's own target window still names it (ITarget GetWindowName): a name-only panel, as for NPCs.
-- is_self only keeps draw_bar from reading a distance / height there is none of.
local window_cache = { is_self = true, is_real_npc = true, raw_name = '', display_name = '' }
local function window_target(targ)
    local ok, name = pcall(function () return targ:GetWindowName() end)
    if not ok or type(name) ~= 'string' or name == '' then return nil end
    if window_cache.raw_name ~= name then
        window_cache.raw_name, window_cache.display_name = name, name
    end
    window_cache.name_color = C.NPC
    return window_cache
end

local function parse_target_data(tIdx, out_cache, _, entity, targ)
    if not tIdx or tIdx == 0 then return nil end

    local cur_name = entity:GetName(tIdx) or 'Unknown'
    local sId      = entity:GetServerId(tIdx) or 0
    if sId == 0 and cur_name == 'Unknown' then return nil end

    local hp_pct  = entity:GetHPPercent(tIdx) or 0
    local spawn   = entity:GetSpawnFlags(tIdx) or 0
    local dist_sq = entity:GetDistance(tIdx)  or 0

    if out_cache.spawn ~= spawn then
        out_cache.spawn  = spawn
        out_cache.is_pc  = bit.band(spawn, 0x01) ~= 0
        out_cache.is_npc = bit.band(spawn, 0x02) ~= 0
        out_cache.is_mob = bit.band(spawn, 0x10) ~= 0
    end
    local is_pc  = out_cache.is_pc
    local is_npc = out_cache.is_npc
    local is_mob = out_cache.is_mob

    local name_color
    local is_real_npc = false
    if is_pc then
        if sId == self_id_cache then
            name_color = C.PC_SELF
        elseif party_id_cache[sId] == 1 then
            name_color = C.PC_PARTY
        elseif party_id_cache[sId] == 2 then
            name_color = C.PC_ALLY
        else
            name_color = C.PC_OTHER
        end
    elseif is_npc and not is_mob then
        name_color  = C.NPC
        is_real_npc = true
    else
        local cs     = entity:GetClaimStatus(tIdx)
        local claim_status = bit.band(cs or 0, 0xFFFF)
        if claim_status == 0 then
            name_color = C.ENEMY
        elseif claim_status == self_id_masked then
            name_color = C.CLAIM
        else
            local by_group = party_masked_cache[claim_status] or false
            name_color = by_group and C.CLAIM or C.STEALTH
        end
    end

    -- Lock-on brackets only for the locked (held <t>) target, not for a cast target picked while locked on.
    -- Ashita libs/ffxi/targets.lua: while sub-targeting, slot 0 is the pick (<st>) and slot 1 the held <t>.
    local is_locked = false
    if targ then
        local lf   = targ:GetLockedOnFlags()
        local held = (targ:GetIsSubTargetActive() ~= 0) and targ:GetTargetIndex(1) or targ:GetTargetIndex(0)
        is_locked  = (lf ~= nil) and (bit.band(lf, 0x01) ~= 0) and held == tIdx
    end

    if out_cache.raw_name ~= cur_name or out_cache.is_locked ~= is_locked then
        out_cache.raw_name     = cur_name
        out_cache.is_locked    = is_locked
        out_cache.display_name = is_locked and ('[' .. cur_name .. ']') or cur_name
    end

    if out_cache.hp_pct ~= hp_pct then apply_hp(out_cache, hp_pct) end

    local near_edge, mid_edge = range_edges(entity, tIdx)
    update_dist(out_cache, dist_sq, near_edge, mid_edge)
    if cfg.show_height then update_height(out_cache, entity, tIdx) else out_cache.hgt_str = nil end

    out_cache.name_color  = name_color
    out_cache.is_real_npc = is_real_npc
    out_cache.is_self     = (sId == self_id_cache)
    out_cache.sid         = sId
    return out_cache
end

local function parse_pet_data(petIdx, c, entity)
    if not petIdx or petIdx == 0 then return nil end
    local sId = entity:GetServerId(petIdx) or 0
    if sId == 0 then return nil end
    local nm = entity:GetName(petIdx) or 'Pet'

    local hp_pct  = entity:GetHPPercent(petIdx) or 0
    local dist_sq = entity:GetDistance(petIdx)  or 0

    if c.raw_name ~= nm then
        c.raw_name     = nm
        c.display_name = nm
    end
    if c.hp_pct ~= hp_pct then apply_hp(c, hp_pct) end
    local near_edge, mid_edge = range_edges(entity, petIdx)
    update_dist(c, dist_sq, near_edge, mid_edge)
    if cfg.show_height then update_height(c, entity, petIdx) else c.hgt_str = nil end
    c.name_color  = C.PC_PARTY
    c.is_real_npc = false
    c.is_mob      = false
    c.is_pet      = true
    c.is_self     = false
    return c
end
pet.parse = parse_pet_data

-- Distance and height are two float reads and a sqrt. Run them every frame
-- rather than on the UPDATE_INTERVAL logic tick: at 0.15s the readout only
-- moves in ~0.7 yalm jumps at walking speed, which defeats the point of
-- showing tenths at all.
local function refresh_pos(cache, idx, entity)
    if not cache or idx == 0 then return end
    local near_edge, mid_edge = range_edges(entity, idx)
    update_dist(cache, entity:GetDistance(idx) or 0, near_edge, mid_edge)
    if cfg.show_height then update_height(cache, entity, idx) else cache.hgt_str = nil end
end

------------------------------------------------------------
-- DRAW: HP BAR
------------------------------------------------------------
-- Debuff row colours (Target bar > Debuffs > Colour): the mob's row and yours each in one colour, the theme's
-- (mob: HP 0, you: its grey, 'zero'; each icon of yours has a red frame, the row too: debuff_self_frame) or the player's own; a dark plate tint, the stripe, and a wash over the whole row that
-- shows whatever the Look page's panel style (dark / clear drop the tint). U32s rebuilt only when the colour changes.
-- (On C: no new main-chunk local.)
C.ROWS = { mob = {}, self = {} }
function C.row_colors(which)
    local c = cfg[(which == 'mob') and 'debuff_mob_col' or 'debuff_self_col']
    local r, g, b
    if type(c) == 'table' and tonumber(c[1]) then
        r = math.floor(c[1] * 255 + 0.5); g = math.floor((tonumber(c[2]) or 0) * 255 + 0.5)
        b = math.floor((tonumber(c[3]) or 0) * 255 + 0.5)
    else
        local p = (which == 'mob') and theme.P.hp_0 or theme.P.zero
        r, g, b = p[1], p[2], p[3]
    end
    local e = C.ROWS[which]
    if e.r ~= r or e.g ~= g or e.b ~= b then
        e.r, e.g, e.b = r, g, b
        local f = math.floor
        e.panel = theme.u32(f(r * 0.15), f(g * 0.15), f(b * 0.15), 160)
        e.acc   = theme.u32(r, g, b)
        e.wash  = theme.u32(f(r * 0.6), f(g * 0.6), f(b * 0.6), 90)
    end
    return e
end

-- Panel tint and stripe by target kind (a debuff row takes its target panel's, so they read as one block).
local function panel_colors(data, force_blue)
    if force_blue then             return C.PANEL_BLUE, C.ACC_BLUE
    elseif data.is_pet then        return C.PANEL_PET,  C.ACC_PET
    elseif data.is_real_npc then   return C.PANEL_NPC,  C.ACC_NPC
    elseif data.is_mob then        return C.PANEL_MOB,  C.ACC_MOB
    elseif data.is_pc then         return C.PANEL_PC,   C.ACC_PC
    end
    return C.PANEL_BG, nil
end

------------------------------------------------------------
-- MOB MARKS (modules/mobmarks.lua)
------------------------------------------------------------
-- The bare TH tag shows only while Treasure Hunter matters to you: MeebSwap's /th on (its HUD file), or THF main.
-- A level from a proc always shows.
local function th_wanted()
    if mgr.player and mgr.player:GetMainJob() == 6 then return true end -- THF
    local v = mgr.party and goomswap.read(mgr.party:GetMemberName(0)) or nil
    return v ~= nil and v.tog.TH == 'true'
end

-- Pill text and whether it is filled (a level is known), or nil.
local function th_pill(sid)
    local tagged, level = mobmarks.th(sid)
    if level ~= nil then
        local t = mark.th_txt[level]
        if t == nil then t = 'TH ' .. level; mark.th_txt[level] = t end
        return t, true
    end
    if tagged and th_wanted() then return 'TH', false end
    return nil
end
M.th_pill = th_pill   -- (your target's nameplate shows the same: plates.lua)

local function th_tip(sid)
    local tagged, level, ago = mobmarks.th(sid)
    mark.tip_pos[1], mark.tip_pos[2] = ui.mouse_x, ui.mouse_y - 4
    imgui.SetNextWindowPos(mark.tip_pos, ImGuiCond_Always, mark.tip_pivot) -- above the cursor
    imgui.BeginTooltip()
    imgui.Text(level and ('Treasure Hunter %d'):format(level) or 'Treasure Hunter')
    local how = tagged and 'tagged by you' or 'not tagged by you'
    if ago then how = how .. (', proc %d:%02d ago'):format(math.floor(ago / 60), math.floor(ago % 60)) end
    imgui.TextColored(mark.dim, how)
    imgui.EndTooltip()
end

-- Skillchain level by property (BG-Wiki Skillchain: Lv.1 the 8 basic, Lv.2 Fusion / Fragmentation / Distortion /
-- Gravitation, Lv.3 Light / Darkness, Lv.4 Radiance / Umbra).
local SC_LEVEL = { Fusion = 2, Fragmentation = 2, Distortion = 2, Gravitation = 2, Light = 3, Darkness = 3,
                   Radiance = 4, Umbra = 4 }
local SC_LV_TXT = { 'Lv1', 'Lv2', 'Lv3', 'Lv4' }

-- Its own panel just above the target panel, tinted by the first burst element:
-- property (element colour), level pill, step, burst element chips, time left at the right edge,
-- then a countdown bar in the current bar look. Returns the window height.
-- Target bar > Mob info > Skillchain and Absorb-TP on one row (cfg.fold_events, off by default; dev 12-18): with
-- both showing, the Absorb-TP line (C.ab_short) sits at the right end of the skillchain panel and the skillchain's
-- part (chips, MB countdown, its bar) takes the rest of the width; one panel instead of two, nothing hidden.
function C.ab_short(amount, ago, ws)
    local a = (ago < 60) and ('%.1fs'):format(math.floor(ago * 10) / 10)
        or ('%d:%02d'):format(math.floor(ago / 60), math.floor(ago % 60))
    return ('%d TP%s %s'):format(amount, (ws > 0) and (' WS' .. ws) or '', a)
end
local function draw_sc_panel(win_id, px, py, bar_width, prop, step, left, ab_s, ab_ws)
    local full_w = bar_width
    if ab_s then bar_width = math.max(theme.px(80), full_w - text_w('ATP ' .. ab_s) - 3 * SP) end
    local els = mobmarks.ELEMENTS[prop] or mark.none
    local e1 = els[1] or 'Light'
    local slim = (cfg.bar_slim == true)
    if slim then imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, DEBUFF_PAD) end   -- 2 px above / below (dev 12-18)
    local opened, dl, win_h = begin_panel(win_id, px, py, mark.sc_panel[e1] or C.PANEL_BG, mark.elem[e1])
    if slim then imgui.PopStyleVar(1) end
    if opened then
        local base = imgui.GetCursorPosX()
        local pad, fs = theme.px(4), imgui.GetFontSize()
        local lx0, ly0 = imgui.GetCursorScreenPos()   -- the first line (base), for the Absorb-TP part
        imgui.SetCursorPosX(base + PANEL_PADDING)
        imgui.TextColored(mark.elem_f4[e1] or mark.white, prop)
        -- level pill: outlined, gold from Lv3 up
        local lv = SC_LV_TXT[SC_LEVEL[prop] or 1]
        imgui.SameLine()
        local x, y = imgui.GetCursorScreenPos()
        local hi = (SC_LEVEL[prop] or 1) >= 3
        if dl then
            v_p1[1], v_p1[2], v_p2[1], v_p2[2] = x, y, x + text_w(lv) + 2 * pad, y + fs
            DL.AddRect(dl, v_p1, v_p2, hi and theme.U.TP_MAX or mark.dim_u32, 3, 0, 1.0)
        end
        imgui.SetCursorPosX(imgui.GetCursorPosX() + pad)
        imgui.TextColored(hi and mark.gold or mark.dim, lv)
        -- the MB countdown keeps its room at the right end: when the chips would run into it (Lv3+ with four
        -- elements, a narrow bar), 'step N' goes, then the chips take short names, then plain colour squares
        -- (hover them for the names), and any that still don't fit are left off
        local tenths = math.floor(left * 10)
        local lbl = mark.mb_txt[tenths]
        if lbl == nil then lbl = ('MB %.1fs'):format(tenths / 10); mark.mb_txt[tenths] = lbl end
        local lim = base + PANEL_PADDING + bar_width - text_w(lbl) - SP
        imgui.SameLine(0, pad + SP)
        local st = mark.step_txt[step]
        if st == nil then st = 'step ' .. step; mark.step_txt[step] = st end
        local x0 = imgui.GetCursorPosX()
        local wf, ws = 0, 0
        for _, el in ipairs(els) do
            wf = wf + text_w(el) + 2 * pad + SP
            ws = ws + text_w(mark.el_short[el] or el) + 2 * pad + SP
        end
        local st_w = text_w(st) + SP
        local names = mark.el_short
        if x0 + st_w + wf <= lim then names = nil end
        local show_st = x0 + st_w + ((names == nil) and wf or ws) <= lim
        local dots = not show_st and x0 + ws > lim
        if show_st then imgui.TextColored(mark.dim, st) end
        if dots then
            local d, dx1 = math.floor(fs * 0.75), nil
            for _, el in ipairs(els) do
                imgui.SameLine(0, (dx1 == nil) and SP or 3)
                if imgui.GetCursorPosX() + d > lim then break end
                x, y = imgui.GetCursorScreenPos()
                dx1 = dx1 or x
                if dl then theme.frect(dl, x, y + (fs - d) / 2, x + d, y + (fs + d) / 2, mark.elem[el] or theme.U.TRACK, 2) end
                v_size[1], v_size[2] = d, fs
                imgui.Dummy(v_size)
                if ui.mouse_x >= dx1 and ui.mouse_x < x + d and ui.mouse_y >= y and ui.mouse_y < y + fs then
                    local tip = mark.el_tip[prop]
                    if tip == nil then tip = table.concat(els, ', '); mark.el_tip[prop] = tip end
                    imgui.SetTooltip(tip)
                end
            end
        else
            for _, el in ipairs(els) do
                imgui.SameLine()
                local t = names and names[el] or el
                if imgui.GetCursorPosX() + text_w(t) + 2 * pad > lim then break end
                x, y = imgui.GetCursorScreenPos()
                if dl then theme.frect(dl, x, y, x + text_w(t) + 2 * pad, y + fs, mark.elem[el] or theme.U.TRACK, 3) end
                imgui.SetCursorPosX(imgui.GetCursorPosX() + pad)
                imgui.TextColored(mark.dark, t)
            end
        end
        local urgent = left < 3
        imgui.SameLine(base + PANEL_PADDING + bar_width - text_w(lbl))
        imgui.TextColored(urgent and mark.urgent or mark.white, lbl)
        imgui.SetCursorPosX(base + PANEL_PADDING)
        local bx, by = imgui.GetCursorScreenPos()
        local h = math.max(4, theme.px(5))
        v_size[1], v_size[2] = bar_width, h
        imgui.Dummy(v_size)
        if dl then
            theme.bar(dl, bx, by, bar_width, h, left / mobmarks.WINDOW, urgent and mark.urgent_u32 or (mark.elem[e1] or mark.bar_u32))
        end
        if ab_s then   -- the Absorb-TP line at the right end of the first line
            local ax = base + PANEL_PADDING + full_w - text_w('ATP ' .. ab_s)
            imgui.SetCursorScreenPos({ lx0 + (ax - base), ly0 })
            imgui.TextColored(mark.tp, 'ATP')
            imgui.SameLine(0, text_w(' '))
            imgui.TextColored((ab_ws or 0) > 0 and mark.gold or mark.white, ab_s)
            if imgui.IsItemHovered() then imgui.SetTooltip('Absorb-TP on this mob: TP drained, weapon skills on it since, time since.') end
        end
    end
    imgui.End()
    return win_h
end

-- Action bars (modules/acts.lua + modules/actbar.lua; Target bar > Mob info > Action bars, off by default; dev 12-18):
-- while the target or focus target casts, uses an item or readies a skill, the action's name (and then done / the
-- damage / interrupted) shows at the right end of its HP bar, outlined, in the action's colour, with a thin fill along
-- the bar's bottom edge. The name line stays as it is (dev: the name never goes away) and nothing gets taller. Each
-- call guarded: a missing module leaves the panel as it was.
C.ACT_WHERE = { ['##thud_main'] = 'target', ['##thud_focus'] = 'focus' }
function C.act(data, win_id)
    local where = C.ACT_WHERE[win_id]
    if where == nil or data == nil or data.is_self or not data.sid then return nil end
    local A, acts = package.loaded['modules/actbar'], package.loaded['modules/acts']
    if A == nil or acts == nil then return nil end
    local ok, on = pcall(A.mini, where)
    if not ok or not on then return nil end
    local ok2, e = pcall(acts.state, data.sid)
    if ok2 and e then return e, acts end
    -- settings open on the Target bar page (C.prev): a sample action on the sample panels, to see the look
    if C.prev and (data.sid == C.PREVIEW_SID or data.sid == C.FOCUS_SID) then
        local d = C.DEMO[where]
        local now = os.clock()
        d.t0 = now - (now % 3)
        return d, acts
    end
    return nil
end
C.FOCUS_SID = -2
C.DEMO = { target = { kind = 'ws', name = 'Sample Skill', state = 'go', t0 = 0, len = 2.5 },
    focus = { kind = 'ma', name = 'Cure IV', state = 'go', t0 = 0, len = 2.5 } }
-- dev 12-18 in game: text on the HP bar was too cramped to read. Now a pop-up strip at full text size, only while
-- the target / focus acts: just above the panel (cfg.actbar_pop_below: under it), panel-wide, on the foreground
-- draw list so nothing moves: action name (> its target) in the action's colour, the state at the right, a fill
-- along its bottom. It covers what sits there for those few seconds.
-- The action on the target / focus panel's name line, after the name (C.act / draw_bar): "Action > target" in the
-- action's colour (target grey), the state at the right end, a thin fill in the gap under the line; fades out with
-- acts.tail as the strip does.
function C.act_inline(dl, e, acts, sid, x, y, w)
    if w < theme.px(30) then return end
    local okl, name, st = pcall(acts.label, e)
    if not okl or name == nil then return end
    local c = (e.state == 'stop' and acts.COL.stop) or acts.COL[e.kind] or acts.COL.ws
    local fl, ta = 0, 1
    if acts.tail then
        local okt, f1, a1 = pcall(acts.tail, e, os.clock())
        if okt then fl, ta = f1, a1 or 1 end
    end
    if ta <= 0.01 then return end
    if fl == 1 then c = { 255, 255, 255 } end
    local a8 = math.floor(255 * ta)
    local col = theme.u32(c[1], c[2], c[3], a8)
    local fs = imgui.GetFontSize()
    local right = st or ''
    local rw = (right ~= '') and text_w(right) or 0
    local room = w - ((rw > 0) and (rw + theme.px(6)) or 0)
    if room < theme.px(24) then right, rw, room = '', 0, w end
    local left = fit_text(name, room)
    theme.text_outlined(dl, x, y, col, left)
    local tn
    if e.tgt ~= nil and e.tgt ~= sid and left == name then
        local A = package.loaded['modules/actbar']
        if A and A.name_of then
            local okn, n = pcall(A.name_of, e.tgt)
            if okn then tn = n end
        end
    end
    local used = text_w(left)
    if tn and tn ~= '' then
        local arrow = ' > '
        local rest = room - used - text_w(arrow)
        local tt = (rest > theme.px(16)) and fit_text(tn, rest) or ''
        if tt ~= '' then
            theme.text_outlined(dl, x + used, y, theme.u32(185, 185, 185, a8), arrow)
            theme.text_outlined(dl, x + used + text_w(arrow), y, theme.u32(225, 225, 225, a8), tt)
            used = used + text_w(arrow) + text_w(tt)
        end
    end
    if rw > 0 then
        local sc = (e.state == 'stop' or e.miss) and theme.u32(255, 110, 110, a8) or theme.u32(235, 235, 235, a8)
        theme.text_outlined(dl, x + w - rw, y, sc, right)
    end
    local fh = math.max(2, theme.px(2))
    theme.bar(dl, x, y + fs, w, fh, acts.frac(e, os.clock()), col)
end
function C.act_pop_h()   -- its height as C.act_pop draws it
    if cfg.bar_slim == true then return imgui.GetFontSize() + 2 * theme.px(2) end
    return imgui.GetFontSize() + 2 * theme.px(4) + theme.px(3) + math.max(3, theme.px(3))
end
function C.act_pop(e, acts, sid, wx, wy, ww, wh, y_at)
    local okl, name, st = pcall(acts.label, e)
    if not okl or name == nil then return end
    local fdl = imgui.GetForegroundDrawList()
    if not fdl then return end
    local c = (e.state == 'stop' and acts.COL.stop) or acts.COL[e.kind] or acts.COL.ws
    -- dev 12-18: after it ends, two white blinks, then it fades out over the 3 s it stays (acts.tail)
    local fl, ta = 0, 1
    if acts.tail then
        local okt, f1, a1 = pcall(acts.tail, e, os.clock())
        if okt then fl, ta = f1, a1 or 1 end
    end
    if ta <= 0.01 then return end
    if fl == 1 then c = { 255, 255, 255 } end
    local col = theme.u32(c[1], c[2], c[3], math.floor(255 * ta))
    local fs = imgui.GetFontSize()
    -- dev 12-18 ("looks kinda dogshit"): the strip now uses the panels' own plate (colour, border, rounding,
    -- opacity from the Look page), the name in the action's colour, "> target" in grey, the state at the right,
    -- and a thin fill bar inset under the text; no side stub.
    local pad, vp, fh, gap = theme.px(8), theme.px(4), math.max(3, theme.px(3)), theme.px(3)
    local tg = theme.px(3)   -- text to fill
    local slim = (cfg.bar_slim == true)   -- (dev 12-18: "everything on 1 line": the fill behind the text)
    if slim then vp, tg, fh = theme.px(2), 0, 0 end
    local h = vp + fs + tg + fh + vp
    local y = y_at or ((cfg.actbar_pop_below == true) and (wy + wh + gap) or (wy - gap - h))
    if not snap.behind(fdl, wx - 2, y - 2, wx + ww + 2, y + h + 2) then return end   -- (not over the settings)
    theme.plate(fdl, wx, y, wx + ww, y + h, C.PANEL_BG, 'bar', ta)
    if slim then
        theme.bar(fdl, wx + pad, y + vp, ww - 2 * pad, fs, acts.frac(e, os.clock()),
            theme.u32(c[1], c[2], c[3], math.floor(110 * ta)))
    else
        theme.bar(fdl, wx + pad, y + vp + fs + tg, ww - 2 * pad, fh, acts.frac(e, os.clock()), col)
    end
    local tn, an
    local A = package.loaded['modules/actbar']
    if A and A.name_of then
        if e.tgt ~= nil and e.tgt ~= sid then
            local okn, n = pcall(A.name_of, e.tgt)
            if okn then tn = n end
        end
        -- dev 12-18: who is acting too ("Temenos Cryptonberry: Words of Bane > Shaymin"), since more than one mob
        -- can be at it; cut before the action's name is
        local oka, n = pcall(A.name_of, sid)
        if oka then an = n end
    end
    local right = st or ''
    local rw = (right ~= '') and text_w(right) or 0
    local room = ww - 2 * pad - rw - ((rw > 0) and theme.px(12) or 0)
    local x0 = wx + pad
    if an and an ~= '' then
        local ap = fit_text(an, math.floor(math.min(room - text_w(name) - text_w(': '), room * 0.5)))
        if ap ~= '' then
            ap = ap .. ': '
            theme.text_outlined(fdl, x0, y + vp, theme.u32(235, 235, 235, math.floor(255 * ta)), ap)
            x0, room = x0 + text_w(ap), room - text_w(ap)
        end
    end
    local left = fit_text(name, room)
    theme.text_outlined(fdl, x0, y + vp, col, left)
    if tn and tn ~= '' and left == name then
        local arrow = '  >  '
        local rest = room - text_w(left) - text_w(arrow)
        local tt = (rest > 0) and fit_text(tn, rest) or ''
        if tt ~= '' then
            local dim = theme.u32(185, 185, 185, math.floor(255 * ta))
            local ax = x0 + text_w(left)
            theme.text_outlined(fdl, ax, y + vp, dim, arrow)
            theme.text_outlined(fdl, ax + text_w(arrow), y + vp, theme.u32(225, 225, 225, math.floor(255 * ta)), tt)
        end
    end
    if rw > 0 then
        local sc = (e.state == 'stop' or e.miss) and theme.u32(255, 110, 110, math.floor(255 * ta)) or theme.u32(235, 235, 235, math.floor(255 * ta))
        theme.text_outlined(fdl, wx + ww - pad - rw, y + vp, sc, right)
    end
    snap.behind_end(fdl)
end

-- the meeb action bar is on: the cast and ability panels stand aside (it shows the same)
function C.actbar_on()
    local A = package.loaded['modules/actbar']
    if A == nil then return false end
    local ok, on = pcall(A.on)
    return ok and on == true
end
-- Target bar > Fold Absorb-TP (cfg.fold_events): a skillchain window is open on this mob (its panel shows)
function C.sc_open(data)
    if data == nil or not data.is_mob or cfg.show_sc == false then return false end
    return mobmarks.sc(data.sid) ~= nil
end

local function draw_bar(data, win_id, pos_x, pos_y, bar_h, is_sub, force_blue, menu_text, bar_width, show_distance, show_height)
    local panel_col, accent = panel_colors(data, force_blue)
    -- Slim (dev 12-18: the target bar vertically thinner too): 2 px above / below, no top gap
    local slim = (cfg.bar_slim == true)
    if slim then imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, DEBUFF_PAD) end
    local opened, dl, win_h = begin_panel(win_id, pos_x, pos_y, panel_col, accent)
    if slim then imgui.PopStyleVar(1) end
    local npc_pad = 0
    if opened then
        local base = imgui.GetCursorPosX()
        imgui.SetCursorPosX(base + PANEL_PADDING)
        if not slim then imgui.SetCursorPosY(imgui.GetCursorPosY() + TOP_PADDING) end
        -- Slim (dev 12-18: "HP bar and text all in same line"): the HP fill drawn behind the name line, faded so the
        -- text reads over it, and no bar row under it
        if slim and not data.is_real_npc then
            local sx, sy = imgui.GetCursorScreenPos()
            if not is_sub then rcache.bar_dx = sx - pos_x end
            local bc = data.bar_color or 0
            if dl then theme.bar(dl, sx, sy, bar_width, imgui.GetFontSize(), data.hp_frac or 0, (bc % 0x1000000) + 120 * 0x1000000) end
        end

        if show_distance and not data.is_self then
            imgui.TextColored(data.dist_color, data.dist_str)
            imgui.SameLine()
        end

        if show_height and data.hgt_str and not data.is_self then
            imgui.TextColored(data.hgt_color, data.hgt_str)
            imgui.SameLine()
        end

        if not data.is_real_npc then
            if data.dead then
                imgui.TextColored(C.DEAD_TXT, 'DEAD')
            else
                imgui.TextColored(C.HP_TXT, data.hp_str)
            end
            imgui.SameLine()
        end

        if force_blue and menu_text and menu_text ~= '' then
            -- the target's name comes first for room (dev 12-17: "i wanna see the damn monster im targetting"): the
            -- action text is cut, not the name, when both don't fit
            local room = base + bar_width - imgui.GetCursorPosX() - SP
            if data.is_mob and cfg.show_th ~= false and th_pill(data.sid) then room = room - text_w(th_pill(data.sid)) - theme.px(8) - SP end
            local mt = menu_text
            if text_w(mt) + SP + text_w(data.display_name or '') > room then
                mt = fit_text(mt, math.max(0, room - SP - text_w(data.display_name or '')))
            end
            if mt ~= '' then
                imgui.TextColored(C.MENU_TXT, mt)
                imgui.SameLine()
            end
        end

        -- Name is last on the line, so the cursor already accounts for the
        -- distance / height / HP / menu-hint prefixes: fit to what is left (less the TH pill at the right end).
        local pill, filled = nil, false
        if data.is_mob and cfg.show_th ~= false then pill, filled = th_pill(data.sid) end
        local pad = theme.px(4)
        local pill_w = pill and (text_w(pill) + 2 * pad) or 0
        local line_y = imgui.GetCursorPosY()
        local name_w = base + bar_width - imgui.GetCursorPosX() - (pill and (pill_w + SP) or 0)
        -- dev 12-18: the target's action goes in its own panel, on the name line after the name, pushing its inline
        -- debuffs off while it acts (no strip, no added height); Action bars > "Strip over the target bar" for the old one
        local act_e, act_m
        if cfg.actbar_strip ~= true and not data.is_real_npc then act_e, act_m = C.act(data, win_id) end
        local name_s = fit_text(data.display_name, act_e and math.floor(name_w * 0.5) or name_w)
        local nx, ny = imgui.GetCursorScreenPos()
        imgui.TextColored(data.name_color, name_s)
        if act_e then
            data.db_in = C.db_would_inline(data)   -- (pushed off: no row of their own meanwhile either)
            if dl then pcall(C.act_inline, dl, act_e, act_m, data.sid, nx + text_w(name_s) + SP, ny, name_w - text_w(name_s) - SP) end
        else
            -- the mob's debuffs in the space after its name (C.db_inline; else their own row)
            data.db_in = C.db_inline(data, dl, nx + text_w(name_s) + SP, ny, name_w - text_w(name_s) - SP)
        end
        if pill then
            imgui.SameLine(base + PANEL_PADDING + bar_width - pill_w + pad)
            local tx, ty = imgui.GetCursorScreenPos()
            local x1, x2, y2 = tx - pad, tx - pad + pill_w, ty + imgui.GetFontSize()
            if dl then
                if filled then
                    theme.frect(dl, x1, ty, x2, y2, theme.U.TP_MAX, 3)
                else
                    v_p1[1], v_p1[2], v_p2[1], v_p2[2] = x1, ty, x2, y2
                    DL.AddRect(dl, v_p1, v_p2, theme.U.TP_MAX, 3, 0, 1.5)
                end
            end
            imgui.TextColored(filled and mark.dark or mark.gold, pill)
            if ui.mouse_x >= x1 and ui.mouse_x < x2 and ui.mouse_y >= ty and ui.mouse_y < y2 then th_tip(data.sid) end
        end

        -- Bar left edge, computed without moving the cursor: a SetCursorPos with no item after it trips
        -- ImGui's "SetCursorPos to extend window boundaries" check (the NPC panel below submits nothing).
        local cx, cy = imgui.GetCursorScreenPos()
        cx = cx + PANEL_PADDING
        if not is_sub and not slim then rcache.bar_dx = cx - pos_x end

        -- Non-mob NPCs have no HP to show: name line only, no empty bar. npc_pad = the height the bar row
        -- would have taken (bar + item spacing), so the docked chart under main does not jump.
        if slim then
            -- (the fill is behind the name line: no row)
        elseif data.is_real_npc then
            npc_pad = bar_h + math.max(0, imgui.GetCursorPosY() - line_y - imgui.GetFontSize())
        else
            imgui.SetCursorPosX(imgui.GetCursorPosX() + PANEL_PADDING)
            v_size[1], v_size[2] = bar_width, bar_h
            imgui.Dummy(v_size)
            if dl then theme.bar(dl, cx, cy, bar_width, bar_h, data.hp_frac, data.bar_color) end
        end
    end
    local act_e, act_m
    if opened and cfg.actbar_strip == true and not data.is_real_npc then act_e, act_m = C.act(data, win_id) end
    local awx, awy, aww, awh
    if act_e then
        awx, awy = imgui.GetWindowPos()
        aww, awh = imgui.GetWindowSize()
    end
    imgui.End()
    if act_e and awx then
        -- the target's strip waits for the end of the frame: it goes on top of the panels stacked over the target
        -- panel (skillchain, debuffs, your rows...), not over them (dev 12-18 shot: it covered the skillchain panel)
        -- (the focus target's the same, on top of its own panels: C.draw_focus)
        local q = { act_e, act_m, data.sid, awx, awy, aww, awh }
        if win_id == '##thud_main' then C.act_pend = q else C.F.act_pend = q end
    end
    return win_h, npc_pad
end

-- Debuffs on a mob target: their own row on its target panel, in that panel's colours (force_blue as the panel
-- had it). Above the panel by default, under it with cfg.debuffs_below. Main target and sub-target each get their
-- own (win_id, rcache height key). A DEBUFF_GAP splits the row from the next panel up.
local function debuff_shown(data)
    return data and data.is_mob and cfg.show_debuffs and mobdebuff.has(data.sid)
end
-- Target bar > Debuffs > Next to the name (cfg.debuff_inline): the icons on the name line, in the space between the
-- name and the TH pill (or the bar's right end), as tall as the line, smaller to fit down to 8 px (scaled); less
-- room than that: their own row as before. data.db_in = drawn there this frame (render skips the row then).
function C.db_inline(data, dl, x, y, w)
    if cfg.debuff_inline == false or not debuff_shown(data) then return false end
    local fs = imgui.GetFontSize()
    return mobdebuff.draw_inline(dl, data.sid, x, y, w, math.min(rcache.icon or 18, fs + 2), math.max(6, theme.px(8)),
        fs, data.raw_name, cfg.debuff_times ~= false)
end
-- the debuffs would be on the name line (C.db_inline's test, without drawing them)
function C.db_would_inline(data) return cfg.debuff_inline ~= false and debuff_shown(data) and true or false end
-- the mob's own debuff row is wanted (debuffs not on its name line)
function C.db_row(data) return debuff_shown(data) and not data.db_in end
-- joined: one box with its target panel, whose plate covers it (C.rows_join)
local function draw_debuff_row(data, px, top, bar_width, win_id, hkey, force_blue, joined)
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, DEBUFF_PAD) -- slim: 2px above / below the icons
    -- its own colour (C.row_colors) or its target panel's (Colour: Panel), blue with its panel while a target menu is up
    local rc = C.row_colors('mob')
    local panel_col, accent = rc.panel, rc.acc
    local as_panel = force_blue or cfg.debuff_mob_col == 'panel'
    if as_panel then panel_col, accent = panel_colors(data, force_blue) end
    if joined then panel_col, accent = false, nil end   -- the panel's plate covers it
    local opened, dl, win_h = begin_panel(win_id, px, top, panel_col, accent)
    if opened then
        crumb.sub('target bar: debuff icons')
        if dl and not as_panel then
            local wx, wy = imgui.GetWindowPos()
            local ww, wh = imgui.GetWindowSize()
            v_p1[1], v_p1[2], v_p2[1], v_p2[2] = wx, wy, wx + ww, wy + wh
            DL.AddRectFilled(dl, v_p1, v_p2, rc.wash, 3.0)
        end
        mobdebuff.draw(dl, data.sid, rcache.bar_dx - DEBUFF_PAD[1], bar_width, rcache.icon or 18, data.raw_name,
            cfg.debuff_times ~= false)
        crumb.back()
    end
    imgui.End()
    imgui.PopStyleVar(1)
    if win_h and win_h > 0 then rcache[hkey] = win_h end
end

-- Your own debuffs (Timers > Debuffs > Show as: On target bar; modules/timers.lua gives the list and draws the icons):
-- a row on the other side of the target panel from the mob's debuffs, in its own colour (C.row_colors), so the two
-- never mix.
-- It stays with nothing targeted, in the same slot, so it does not jump when you target something.
-- Nothing targeted since load: the target panel's height is not known yet (rcache.h_main starts at a guess), so the
-- row would sit off its slot. Worked out from the panel's layout (draw_bar: a text line, then the HP bar) until a
-- target panel is drawn.
function C.h_main_est()
    local st = imgui.GetStyle()
    if cfg ~= nil and cfg.bar_slim == true then
        return math.floor(2 * DEBUFF_PAD[2] + imgui.GetFontSize() + 0.5)
    end
    return math.floor(2 * st.WindowPadding.y + TOP_PADDING + imgui.GetFontSize() + st.ItemSpacing.y + rcache.bh + 0.5)
end
local timers_mod
-- Your rows on the target bar (Timers > each box > Show as: On target bar), in order out from the panel: buffs, then
-- debuffs, then recasts. SELF_L: this frame's lists (nil: that row is off or empty).
local SELF_ROWS = {
    { k = 'b', id = '##thud_selfb', h = 'h_selfb', what = 'target bar: your buffs' },
    { k = 'd', id = '##thud_self', h = 'h_self', what = 'target bar: your debuffs' },
    { k = 'r', id = '##thud_selfr', h = 'h_selfr', what = 'target bar: your recasts' },
}
local SELF_L = {}
-- fills SELF_L; returns the rows' total height, each with a gap after it (0: none)
local function self_list(preview, test)
    timers_mod = timers_mod or require('modules/timers')
    if not rcache.h_main_ok then rcache.h_main = C.h_main_est() end
    SELF_L.b = timers_mod.self_buffs(preview, test)
    SELF_L.d = timers_mod.self_debuffs(preview, test)
    SELF_L.r = timers_mod.self_recasts(preview, test)
    -- Fixed size (cfg.self_lock): the box stays up with nothing in it, so the bar never grows or shrinks
    if C.self_locked() and not (SELF_L.b or SELF_L.d or SELF_L.r) then SELF_L.b = C.NO_B end
    local h = 0
    if cfg.self_join ~= false then
        return (SELF_L.b or SELF_L.d or SELF_L.r) and (rcache.h_selfj + DEBUFF_GAP) or 0
    end
    for i = 1, #SELF_ROWS do
        local e = SELF_ROWS[i]
        if SELF_L[e.k] then h = h + rcache[e.h] + DEBUFF_GAP end
    end
    return h
end
-- One box for them all (cfg.self_join): buffs on the left of a line and recasts on its right when both fit, your
-- debuffs on a line of their own under the buffs; a frame in the debuff colour while a debuff is on you.
local SELF_LN = { {}, {}, {} } -- lines this frame: a, b (left, after a divider), r (recasts on the right), lw, h
local DIVIDER = 0x55FFFFFF
-- (kept on SELF_LN: the main chunk is at LuaJIT's 200-local limit)
SELF_LN.tag_col = theme.u32(170, 178, 186)
SELF_LN.kind_txt = { b = 'Buffs', d = 'Debuffs', r = 'Recasts' }
SELF_LN.order = { 'b', 'd', 'r' }
-- one group of your box: its name first when 'kinds' (in its accent colour), then the icons
-- draw_self_box's layout helpers (made once: no closures each frame), reading this frame's sizes from st
SELF_LN.st = { lh = {} }
SELF_LN.kw_of = function(k) local st = SELF_LN.st; return st.kinds and (text_w(SELF_LN.kind_txt[k]) + theme.px(5)) or 0 end
SELF_LN.tile_w = function(k, cnt, t)
    local st = SELF_LN.st
    return timers_mod.self_w(cnt, st.size, t) + SELF_LN.kw_of(k) + st.strip + st.pp * 2
end
SELF_LN.row_h = function(t) return timers_mod.self_row_h(0, 0, SELF_LN.st.size, t) end
SELF_LN.add = function(k, ln, x, cw, t, rows, per)
    local st = SELF_LN.st
    st.n = st.n + 1
    local sgm = SELF_LN[st.n] or {}; SELF_LN[st.n] = sgm
    rows = rows or 1
    sgm.k, sgm.line, sgm.x, sgm.w, sgm.t, sgm.rows, sgm.per = k, ln, x, cw, t, rows, per
    sgm.from, sgm.cnt, sgm.cont = nil, nil, nil   -- (a part of the list: SELF_LN.locked's buffs over two lines)
    local h = rows * SELF_LN.row_h(t) + (rows - 1) * st.rgap + st.pp * 2
    if h > (st.lh[ln] or 0) then st.lh[ln] = h end
end
SELF_LN.group = function(dl, k, x, y, w, size, times_on, kinds, list)
    if kinds then
        local t = SELF_LN.kind_txt[k]
        v_p1[1], v_p1[2] = x, y + math.floor((size - imgui.GetFontSize()) / 2)
        DL.AddText(dl, v_p1, timers_mod.accent(k) or SELF_LN.tag_col, t)
        local kw = text_w(t) + theme.px(5)
        x, w = x + kw, w - kw
    end
    timers_mod.draw_self_row(dl, list or SELF_L[k], x, y, w, size, times_on, k)
end
-- Fixed size (dev 12-18: "the bar continually grows and shrinks", wanted at its size in Move windows): two lines
-- always, buffs on the first, your debuffs and recasts sharing the second, each line held at its full height empty
C.NO_B = {}
function C.self_locked()
    return cfg.self_lock == true and cfg.self_join ~= false and cfg.timers_on ~= false
end
SELF_LN.locked = function(w, tdb, sg)
    local st, LH, tile_w = SELF_LN.st, SELF_LN.st.lh, SELF_LN.tile_w
    local B, D, R = SELF_L.b, SELF_L.d, SELF_L.r
    -- Box rows 1 with Fixed size (dev 12-20: the self bar shorter, same icons): one line, buffs from the left, then
    -- your debuffs, recasts at the right end; each part shrinks to its share of the width when they don't all fit
    if (tonumber(cfg.self_rows) or 2) <= 1 then
        LH[1] = math.max(SELF_LN.row_h(tdb), SELF_LN.row_h(true)) + st.pp * 2
        local wb = (B and #B > 0) and tile_w('b', #B, tdb) or 0
        local wd = (D and #D > 0) and tile_w('d', #D, tdb) or 0
        local wr = (R and #R > 0) and tile_w('r', #R, true) or 0
        local n = (wb > 0 and 1 or 0) + (wd > 0 and 1 or 0) + (wr > 0 and 1 or 0)
        local room = w - math.max(0, n - 1) * sg
        local f = (wb + wd + wr > room and wb + wd + wr > 0) and (room / (wb + wd + wr)) or 1
        local x = 0
        if wb > 0 then local cw = math.floor(wb * f); SELF_LN.add('b', 1, 0, cw, tdb); x = cw + sg end
        if wd > 0 then local cw = math.floor(wd * f); SELF_LN.add('d', 1, x, cw, tdb) end
        if wr > 0 then local cw = math.floor(wr * f); SELF_LN.add('r', 1, w - cw, cw, true) end
        return 1
    end
    -- No recast line to keep (recasts, or their job abilities, turned off: dev 12-27): one line while it all fits, no
    -- empty one under it. Back to one only after it has fit for 4 s, so it doesn't jump as buffs come and go. The box
    -- gets its new size next frame, and the bar moves up or down by it then (C.SB.dy, M.render): bottom edge still.
    if timers_mod.self_rc_kept() then
        st.two = nil
    else
        local wb = (B and #B > 0) and tile_w('b', #B, tdb) or 0
        local wd = (D and #D > 0) and tile_w('d', #D, tdb) or 0
        local wr = (R and #R > 0) and tile_w('r', #R, true) or 0
        local n = (wb > 0 and 1 or 0) + (wd > 0 and 1 or 0) + (wr > 0 and 1 or 0)
        local room, tot, now = w - math.max(0, n - 1) * sg, wb + wd + wr, os.clock()
        if tot > room then st.two_at = now end
        local want = st.two_at ~= nil and now - st.two_at <= 4
        if st.two == nil then st.two = want end
        if want ~= st.two then
            st.two = want
            C.SB.dy = (math.max(SELF_LN.row_h(tdb), SELF_LN.row_h(true)) + st.pp * 2 + theme.px(3)) * (want and 1 or -1)
        end
        if not st.two then
            local f = (tot > room and tot > 0) and (room / tot) or 1
            wb, wd, wr = math.floor(wb * f), math.floor(wd * f), math.floor(wr * f)
            LH[1] = SELF_LN.row_h(tdb) + st.pp * 2
            if wb > 0 then SELF_LN.add('b', 1, 0, wb, tdb) end
            if wd > 0 then SELF_LN.add('d', 1, (wb > 0) and (wb + sg) or 0, wd, tdb) end
            if wr > 0 then SELF_LN.add('r', 1, w - wr, wr, true) end
            return 1
        end
    end
    LH[1] = SELF_LN.row_h(tdb) + st.pp * 2
    LH[2] = math.max(SELF_LN.row_h(tdb), SELF_LN.row_h(true)) + st.pp * 2
    -- buffs first, at full size: the ones past line 1's width go on at the start of line 2 instead of the whole row
    -- getting smaller (dev 12-22: "move to 2nd row rather than get smaller on first so i can see timers")
    local nb, rest = (B and #B) or 0, 0
    if nb > 0 then
        local n1 = nb
        if tile_w('b', nb, tdb) > w then
            n1 = 0
            while n1 < nb and tile_w('b', n1 + 1, tdb) <= w do n1 = n1 + 1 end
            n1 = math.max(1, n1)
        end
        SELF_LN.add('b', 1, 0, math.min(w, tile_w('b', n1, tdb)), tdb)
        if n1 < nb then SELF_LN[st.n].from, SELF_LN[st.n].cnt = 1, n1 end
        rest = nb - n1
    end
    -- line 2: the rest of the buffs (no label), your debuffs, recasts at the right end; shrunk together only when even
    -- that is wider than the line
    local wb2 = (rest > 0) and (timers_mod.self_w(rest, st.size, tdb) + st.strip + st.pp * 2) or 0
    local wd = (D and #D > 0) and tile_w('d', #D, tdb) or 0
    local wr = (R and #R > 0) and tile_w('r', #R, true) or 0
    local n2 = ((wb2 > 0) and 1 or 0) + ((wd > 0) and 1 or 0) + ((wr > 0) and 1 or 0)
    local room = w - math.max(0, n2 - 1) * sg
    local tot = wb2 + wd + wr
    local f = (tot > room and tot > 0) and (room / tot) or 1
    -- too wide: the buffs' second part gives up its room first, so recasts and debuffs keep their size and times
    local cwb = math.floor(wb2 * f)
    local fixed = wd + wr
    if wb2 > 0 and tot > room and room - fixed >= st.size * 2 + st.strip + st.pp * 2 then
        cwb, f = room - fixed, 1
    end
    local x = 0
    if wb2 > 0 then
        local cw = cwb
        SELF_LN.add('b', 2, 0, cw, tdb)
        local e = SELF_LN[st.n]
        e.from, e.cnt, e.cont = nb - rest + 1, rest, true
        x = cw + sg
    end
    if wd > 0 then local cw = math.floor(wd * f); SELF_LN.add('d', 2, x, cw, tdb) end
    if wr > 0 then local cw = math.floor(wr * f); SELF_LN.add('r', 2, w - cw, cw, true) end
    return 2
end
-- joined: drawn on the target panel's own plate (rcache.join_dn / join_up), so no plate of its own
-- own: under the self bar (the bar carries the mascot): no label
local function draw_self_box(px, top, joined, own)
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, DEBUFF_PAD)
    local opened, dl, win_h = begin_panel('##thud_selfj', px, top, (not joined) and C.PANEL_BG or false, nil)
    if opened then
        crumb.sub('target bar: your timers')
        local size = rcache.icon or 18
        imgui.SetCursorPosX(imgui.GetCursorPosX() + rcache.bar_dx - DEBUFF_PAD[1])
        local x0, y0 = imgui.GetCursorScreenPos()
        local w = rcache.bw
        -- labels so the box never reads as the target's (cfg.self_tag): 'Self' once at the start (the segments start
        -- after it), or each group's own name inside its segment ('kinds')
        local tag = cfg.self_tag
        if tag == true or tag == nil then tag = 'self' elseif tag == false then tag = 'off' end
        local tag_w = 0
        local mid, mw, mh = nil, 0, 0
        if own and tag == 'self' then tag = 'off' end   -- the mascot is on the self bar itself now (C.draw_selfbar)
        if tag == 'self' then tag_w = text_w('Self') + theme.px(8) end
        local tx, ty = x0, y0
        x0, w = x0 + tag_w, w - tag_w
        local kinds = (tag == 'kinds')
        local tdb = cfg.debuff_times ~= false -- (a recast's time is the point of it: always on)
        -- Segments: each group (buffs, your debuffs, recasts) on a tinted tile of its own colour with a strip of it
        -- down its left edge, side by side on one line, every tile as tall as the line. Too wide: the buffs tile
        -- wraps its icons onto rows of its own (the others stay beside it), so the box stays one block. Only when even
        -- that leaves the buffs under 4 icons a row do whole tiles start a new line. Recasts at the right end.
        local pp, strip, sg = theme.px(4), theme.px(3), theme.px(6)
        local gap_i = timers_mod.self_gap(tdb)
        local rgap = theme.px(2)
        local st = SELF_LN.st; st.kinds, st.size, st.strip, st.pp, st.rgap = kinds, size, strip, pp, rgap
        local kw_of, tile_w, row_h, add = SELF_LN.kw_of, SELF_LN.tile_w, SELF_LN.row_h, SELF_LN.add
        st.n = 0
        local line = 0
        local LH = st.lh
        local B, D, R = SELF_L.b, SELF_L.d, SELF_L.r
        local wd = D and math.min(w, tile_w('d', #D, tdb)) or 0
        local wr = R and math.min(w, tile_w('r', #R, true)) or 0
        local others = wd + wr + ((D and R) and sg or 0)
        local wb = B and tile_w('b', #B, tdb) or 0
        local one = (not B) or (wb + ((others > 0) and (sg + others) or 0) <= w)
        local per = nil
        if B and not one then
            local avail = w - others - ((others > 0) and sg or 0)
            per = math.floor((avail - kw_of('b') - strip - pp * 2 + gap_i) / (size + gap_i))
            if per >= 4 then one = true; wb = tile_w('b', per, tdb) else per = nil end
        end
        if C.self_locked() then
            line = SELF_LN.locked(w, tdb, sg)
        elseif one then
            line = 1; LH[1] = 0
            local x = 0
            if B then
                local rows = per and math.ceil(#B / per) or 1
                -- at most cfg.self_rows rows (2): more icons a row instead, smaller, their times shown by their frames
                local maxr = math.max(1, tonumber(cfg.self_rows) or 2)
                if rows > maxr then per = math.ceil(#B / maxr); rows = maxr end
                add('b', 1, 0, wb, tdb, rows, per); x = wb + sg
            end
            if D then add('d', 1, x, wd, tdb); x = x + wd + sg end
            if R then add('r', 1, w - wr, wr, true) end
        else
            -- (narrow box: a line per tile, the buffs shrinking their icons to the line as before) but never more
            -- lines than Box rows (cfg.self_rows, dev 12-17: three lines in Move windows with Box rows at 2): the
            -- tiles past the last line share it, each shrunk to its share of the width (smaller icons)
            local maxr = math.max(1, tonumber(cfg.self_rows) or 2)
            local nt = (B and 1 or 0) + (D and 1 or 0) + (R and 1 or 0)
            local own = (nt > maxr) and (maxr - 1) or nt   -- tiles with a line each; the rest share one
            local shared, sw = 0, 0
            for _, k in ipairs(SELF_LN.order) do
                local list = SELF_L[k]
                if list then
                    local t = (k == 'r') or tdb
                    if line < own then
                        line = line + 1; LH[line] = 0
                        add(k, line, 0, math.min(w, tile_w(k, #list, t)), t)
                    else
                        shared = shared + 1; sw = sw + tile_w(k, #list, t)
                    end
                end
            end
            if shared > 0 then
                line = line + 1; LH[line] = 0
                local room = w - (shared - 1) * sg
                local f = (sw > room and sw > 0) and (room / sw) or 1
                local x, i = 0, 0
                for _, k in ipairs(SELF_LN.order) do
                    local list = SELF_L[k]
                    if list then
                        i = i + 1
                        if i > own then
                            local t = (k == 'r') or tdb
                            local cw = math.floor(tile_w(k, #list, t) * f)
                            add(k, line, (k == 'r') and (w - cw) or x, cw, t)
                            x = x + cw + sg
                        end
                    end
                end
            end
        end
        local n = st.n
        local lgap, th = theme.px(3), 0
        for i = 1, line do th = th + LH[i] + ((i < line) and lgap or 0) end
        v_size[1], v_size[2] = rcache.bw, math.max(size, th)
        imgui.Dummy(v_size)
        if dl then
            if mid then
                local my = ty + math.floor((th - mh) / 2)
                local m = C.SB.m
                m.on, m.x, m.y, m.w, m.h = true, tx, my, mw, mh
                v_p1[1], v_p1[2], v_p2[1], v_p2[2] = tx, my, tx + mw, my + mh
                DL.AddImage(dl, mid, v_p1, v_p2, C.UV0, C.UV1, 0xFFFFFFFF)
            elseif tag_w > 0 then
                v_p1[1], v_p1[2] = tx, ty + math.floor((th - imgui.GetFontSize()) / 2)
                DL.AddText(dl, v_p1, SELF_LN.tag_col, 'Self')
            end
            local ly = SELF_LN.ly or {}; SELF_LN.ly = ly
            local yy = y0
            for i = 1, line do ly[i] = yy; yy = yy + LH[i] + lgap end
            local CH = SELF_LN.chunk or {}; SELF_LN.chunk = CH
            for i = 1, n do
                local e = SELF_LN[i]
                local acc = timers_mod.accent(e.k) or SELF_LN.tag_col
                local sx, sy, sh = x0 + e.x, ly[e.line], LH[e.line]
                v_p1[1], v_p1[2], v_p2[1], v_p2[2] = sx, sy, sx + e.w, sy + sh
                DL.AddRectFilled(dl, v_p1, v_p2, theme.scale_alpha(acc, 0.14), 4.0)
                v_p2[1] = sx + strip
                DL.AddRectFilled(dl, v_p1, v_p2, theme.scale_alpha(acc, 0.85), 4.0, ImDrawFlags_RoundCornersLeft or 0) -- (rounded on the left only)
                local rh = row_h(e.t)
                local ch = e.rows * rh + (e.rows - 1) * rgap
                local cy = sy + math.floor((sh - ch) / 2)
                local cx, cw = sx + strip + pp, e.w - strip - pp * 2
                if e.per then
                    local list = SELF_L[e.k]
                    for r = 0, e.rows - 1 do
                        for j = #CH, 1, -1 do CH[j] = nil end
                        for j = 1, e.per do CH[j] = list[r * e.per + j] end
                        -- (the label only on the first row; later rows start under the first icon)
                        if r == 0 then SELF_LN.group(dl, e.k, cx, cy, cw, size, e.t, kinds, CH)
                        else SELF_LN.group(dl, e.k, cx + kw_of(e.k), cy + r * (rh + rgap), cw - kw_of(e.k), size, e.t, false, CH) end
                    end
                elseif e.from then   -- part of the list (buffs over two lines): the second part has no label
                    local list = SELF_L[e.k]
                    for j = #CH, 1, -1 do CH[j] = nil end
                    for j = 1, e.cnt do CH[j] = list[e.from + j - 1] end
                    SELF_LN.group(dl, e.k, cx, cy, cw, size, e.t, kinds and not e.cont, CH)
                else
                    SELF_LN.group(dl, e.k, cx, cy, cw, size, e.t, kinds)
                end
            end
        end
        crumb.back()
    end
    imgui.End()
    imgui.PopStyleVar(1)
    if win_h and win_h > 0 then rcache.h_selfj = win_h end
end
local function draw_self_row(e, list, px, top)
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, DEBUFF_PAD)
    local rc = C.row_colors('self')
    local opened, dl, win_h = begin_panel(e.id, px, top, rc.panel, rc.acc)
    local times = (e.k == 'r') or (cfg.debuff_times ~= false)   -- (a recast's time is the point of it)
    if opened then
        crumb.sub(e.what)
        local size = rcache.icon or 18
        imgui.SetCursorPosX(imgui.GetCursorPosX() + rcache.bar_dx - DEBUFF_PAD[1])
        local x0, y0 = imgui.GetCursorScreenPos()
        local w = rcache.bw
        local h = math.max(size, timers_mod.self_row_h(#list, w, size, times))
        v_size[1], v_size[2] = rcache.bw, h
        imgui.Dummy(v_size)
        if dl then
            -- a wash over the whole row whatever the Look page's panel style (dark / clear drop the tint)
            local wx, wy = imgui.GetWindowPos()
            local ww, wh = imgui.GetWindowSize()
            v_p1[1], v_p1[2], v_p2[1], v_p2[2] = wx, wy, wx + ww, wy + wh
            DL.AddRectFilled(dl, v_p1, v_p2, rc.wash, 3.0)
            local fc = (cfg.debuff_self_frame ~= false) and timers_mod.accent(e.k) or nil
            if fc then
                v_p1[1], v_p1[2], v_p2[1], v_p2[2] = wx + 0.5, wy + 0.5, wx + ww - 0.5, wy + wh - 0.5
                DL.AddRect(dl, v_p1, v_p2, fc, 3.0, 0, 1.5)
            end
            timers_mod.draw_self_row(dl, list, x0, y0, w, size, times, e.k)
        end
        crumb.back()
    end
    imgui.End()
    imgui.PopStyleVar(1)
    if win_h and win_h > 0 then rcache[e.h] = win_h end
end

-- Absorb-TP row (modules/absorb.lua): the last Absorb-TP your party or alliance landed on your target: TP drained, weapon
-- skills on it since, time since at the right edge. In the target panel's colours (one block with it and its debuff
-- row). First of the extra panels: right above the main debuff row (up), under it (down). Strings rebuilt only when
-- their value changes.
local ab = { amount = -1, amount_s = '', tenths = -1, ago_s = '', ws = -1, ws_s = '' }
local function draw_absorb_row(px, py, amount, ago, ws, data, force_blue, win_id)
    local panel_col, accent = panel_colors(data, force_blue)
    local opened, _, win_h = begin_panel(win_id or '##thud_absorb', px, py, panel_col, accent)
    if opened then
        if amount ~= ab.amount then ab.amount, ab.amount_s = amount, ('%d TP'):format(amount) end
        local tenths = math.floor(ago * 10)
        if tenths ~= ab.tenths then
            ab.tenths = tenths
            ab.ago_s = (ago < 60) and ('%.1fs'):format(tenths / 10)
                or ('%d:%02d'):format(math.floor(ago / 60), math.floor(ago % 60))
        end
        if ws ~= ab.ws then ab.ws, ab.ws_s = ws, ('WS %d'):format(ws) end
        local base = imgui.GetCursorPosX()
        imgui.SetCursorPosX(base + PANEL_PADDING)
        imgui.SetCursorPosY(imgui.GetCursorPosY() + TOP_PADDING)
        imgui.TextColored(mark.tp, 'Absorb-TP')
        imgui.SameLine()
        imgui.TextColored(mark.white, ab.amount_s)
        imgui.SameLine()
        imgui.TextColored(ws > 0 and mark.gold or mark.white, ab.ws_s)
        imgui.SameLine(base + PANEL_PADDING + rcache.bw - text_w(ab.ago_s))
        imgui.TextColored(mark.white, ab.ago_s)
    end
    imgui.End()
    return win_h
end
-- render reaches both through ab: one upvalue (LuaJIT allows a function 60, render is near that).
ab.get, ab.draw = absorb.get, draw_absorb_row

-- Odyssey resistance row (modules/sheol.lua, sheolhelper's table): for a Nostos / Agon mob. One line (dev 12-17: "fit
-- in 1 rather than making it thicc/tall"): its type, the three weapon types (Sl / Pi / Bl), the eight elements as a dot
-- in the element's colour and the value, a CJ pill at the right end (filled green: Cruel Joke lands; red outline: it
-- cannot). Text a little smaller (down to 70 %) when the line is wider than the bar. Target panel's colours.
ab.sheol = require('modules/sheol').get
ab.sheol_short = { 'Sl', 'Pi', 'Bl' }
function ab.sheol_draw(px, py, s, data, force_blue, joined)   -- joined: on the target panel's plate, none of its own
    local panel_col, accent = panel_colors(data, force_blue)
    local opened, dl, win_h = begin_panel('##thud_sheol', px, py, (not joined) and panel_col or false, accent)
    if opened then
        local bw = rcache.bw
        local base = imgui.GetCursorPosX() + PANEL_PADDING
        local gap, sep, pad = theme.px(3), theme.px(8), theme.px(4)
        local fs = imgui.GetFontSize()
        local dot = math.floor(fs * 0.5 + 0.5)
        -- the whole line's width at the bar's text size, then the size it is drawn at
        local need = text_w(s.type) + text_w('CJ') + 2 * pad + sep
        for i = 1, 3 do need = need + sep + text_w(ab.sheol_short[i]) + gap + text_w(s.w[i][2]) end
        -- dev 12-19: elements with the same value share one number, their dots side by side ("combine like#")
        local eg = ab.sheol_groups(s)
        local dg = math.max(1, theme.px(2))
        for _, g in ipairs(eg) do need = need + sep + #g * dot + (#g - 1) * dg + gap + text_w(g.v) end
        -- dev 12-18: the CJ pill was cut off on a narrow bar (gaps kept full size, floor 70 %). Gaps shrink with
        -- the text now, down to 55 %, and the pill never sits on the last value (placed after it if needed).
        local m = (need > bw) and math.max(0.55, bw / need) or 1
        local fp = theme.font_push(m)
        if fp then
            fs, dot = imgui.GetFontSize(), math.floor(dot * m + 0.5)
            gap, sep, pad = math.max(1, math.floor(gap * m + 0.5)), math.max(3, math.floor(sep * m + 0.5)), math.max(2, math.floor(pad * m + 0.5))
            dg = math.max(1, math.floor(dg * m + 0.5))
        end
        imgui.SetCursorPosX(base)
        imgui.SetCursorPosY(imgui.GetCursorPosY() + TOP_PADDING)
        imgui.TextColored(mark.gold, s.type)
        for i = 1, 3 do
            local w = s.w[i]
            imgui.SameLine(0, sep)
            imgui.TextColored(mark.dim, ab.sheol_short[i])
            imgui.SameLine(0, gap)
            imgui.TextColored(w[3], w[2])
        end
        for _, g in ipairs(eg) do
            for k, e in ipairs(g) do
                imgui.SameLine(0, (k == 1) and sep or dg)
                local dx, dy = imgui.GetCursorScreenPos()
                if dl then
                    local y1 = dy + math.floor((fs - dot) / 2)
                    theme.frect(dl, dx, y1, dx + dot, y1 + dot, imgui.GetColorU32(mark.elem_f4[e[4]] or mark.white), dot / 2)
                end
                imgui.Dummy({ dot, fs })
                if imgui.IsItemHovered() then imgui.SetTooltip(tostring(e[4] or e[1]) .. ' ' .. tostring(e[2])) end
            end
            imgui.SameLine(0, gap)
            imgui.TextColored(g.c, g.v)
        end
        local pill_w = imgui.CalcTextSize('CJ') + 2 * pad
        imgui.SameLine(0, sep + pad)
        local want = base + bw - pill_w + pad
        if want > imgui.GetCursorPosX() then imgui.SetCursorPosX(want) end
        local tx, ty = imgui.GetCursorScreenPos()
        if dl then
            local x1, x2, y2 = tx - pad, tx - pad + pill_w, ty + fs
            if s.joke then
                theme.frect(dl, x1, ty, x2, y2, ab.cj_on, 3)
            else
                v_p1[1], v_p1[2], v_p2[1], v_p2[2] = x1, ty, x2, y2
                DL.AddRect(dl, v_p1, v_p2, ab.cj_off, 3, 0, 1.5)
            end
        end
        imgui.TextColored(s.joke and mark.dark or ab.cj_off_f4, 'CJ')
        theme.font_pop(fp)
    end
    imgui.End()
    return win_h
end
-- the eight elements grouped by value, in the order each value first shows; kept on the row's table (one per mob)
function ab.sheol_groups(s)
    if s.eg then return s.eg end
    local out, at = {}, {}
    for i = 1, 8 do
        local e = s.e[i]
        local g = at[e[2]]
        if g == nil then g = { v = e[2], c = e[3] }; at[e[2]] = g; out[#out + 1] = g end
        g[#g + 1] = e
    end
    s.eg = out
    return out
end
ab.cj_on, ab.cj_off, ab.cj_off_f4 = theme.u32(90, 210, 100), theme.u32(235, 90, 90), {0.92, 0.35, 0.35, 1.0}

------------------------------------------------------------
-- DRAW: CAST BAR
------------------------------------------------------------
local function draw_cast_bar(cast_frac, pos_x, pos_y, bar_width)
    local opened, dl, win_h = begin_panel('##thud_cast', pos_x, pos_y,
        cast_state.is_item and C.PANEL_ITEM or C.PANEL_CAST)
    if opened then
        local base = imgui.GetCursorPosX()
        imgui.SetCursorPosX(base + PANEL_PADDING)
        imgui.SetCursorPosY(imgui.GetCursorPosY() + TOP_PADDING)

        local done = cast_state.done_at > 0
        local pct = (cast_frac > 0) and CAST_PERCENT_STR_LUT[math.floor(cast_frac * 100)] or nil
        if done then pct = cast_state.done_ok and ' done' or ' interrupted' end

        -- The percent is the whole point of the bar, so it gets its width first
        -- (measured against ' 100%' so the layout does not shift at 100).
        local avail = base + bar_width - imgui.GetCursorPosX() - text_w(' -> ') - SP * 2
        if pct then avail = avail - math.max(text_w(' 100%'), text_w(pct)) - SP end

        local nm, tgt = split_fit(
            cast_state.name ~= '' and cast_state.name or (cast_state.is_item and 'Item' or 'Action'),
            cast_state.display_target, avail)

        imgui.TextColored(cast_state.bar_color_txt, nm)
        imgui.SameLine()
        imgui.TextColored(C.ARROW, ' -> ')
        imgui.SameLine()
        imgui.TextColored(cast_state.target_color, tgt)

        if pct then
            imgui.SameLine()
            imgui.TextColored(done and (cast_state.done_ok and C.MENU_READY or C.MENU_NOTRDY) or C.HP_TXT, pct)
        end

        imgui.SetCursorPosX(imgui.GetCursorPosX() + PANEL_PADDING)
        local cx, cy = imgui.GetCursorScreenPos()

        v_size[1], v_size[2] = bar_width, CAST_BAR_HEIGHT
        imgui.Dummy(v_size)

        if dl then
            theme.bar(dl, cx, cy, bar_width, CAST_BAR_HEIGHT, cast_frac,
                (done and not cast_state.done_ok) and C.BAR_DEAD
                or (cast_state.is_item and C.ITEM_BAR or C.SPELL_BAR))
        end
    end
    imgui.End()
    return win_h
end

------------------------------------------------------------
-- DRAW: JA FLASH BAR
------------------------------------------------------------
local function draw_ja_bar(pos_x, pos_y)
    local opened, _, win_h = begin_panel('##thud_ja', pos_x, pos_y, C.PANEL_JA)
    if opened then
        local base = imgui.GetCursorPosX()
        imgui.SetCursorPosX(base + PANEL_PADDING)
        imgui.SetCursorPosY(imgui.GetCursorPosY() + TOP_PADDING)

        local nm, tgt = split_fit(ja_state.name, ja_state.display_target,
            base + rcache.bw - imgui.GetCursorPosX() - text_w(' -> ') - SP * 2)

        imgui.TextColored(C.JA_TXT, nm)
        imgui.SameLine()
        imgui.TextColored(C.ARROW, ' -> ')
        imgui.SameLine()
        imgui.TextColored(ja_state.target_color, tgt)
    end
    imgui.End()
    return win_h
end

------------------------------------------------------------
-- ITEM NAME LOOKUP
------------------------------------------------------------
local function resolve_item_name(data)
    local slot      = struct.unpack('B', data, 15)
    local container = struct.unpack('B', data, 17)
    local inv       = mgr.inv

    if not inv then return 'Item', nil end
    local item = inv:GetContainerItem(container, slot)

    if not item then return 'Item', nil end
    local r = rm:GetItemById(item.Id)

    return (r and r.Name[1]) or 'Item', r
end

------------------------------------------------------------
-- PACKETS
------------------------------------------------------------
function M.packet_in(e)
    if e.id == 0x028 then
        if e.size < 0x1D then return end   -- header + one target + first result (value ends at bit 230)
        if dupes.repeated(e) then return end -- a resend: the cast already started / finished once

        -- Actor id (bits 40-71) first: most 0x028 traffic is other actors.
        local me = self_id_cache
        if me == 0 then
            local pt = mgr.party
            me = pt and pt:GetMemberServerId(0) or 0
        end
        local dm = e.data_modified   -- each read copies the packet: once
        if me == 0 or struct.unpack('I', dm, 0x06) ~= me then return end

        local b10 = struct.unpack('B', dm, 0x0B)
        local cat = math.floor(b10 / 4) % 16          -- category: bits 82-85

        if cat == 8 or cat == 9 then
            -- Magic (8) / item (9) start-or-interrupt. Param: bits 86-101.
            local param = math.floor(b10 / 64)
                        + struct.unpack('B', dm, 0x0C) * 4
                        + (struct.unpack('B', dm, 0x0D) % 64) * 1024
            -- XiPackets 0x0028: cmd_no 8 result value = spell id, cmd_no 9 = item id
            -- (0 when interrupted). First result's value: bits 213-229.
            -- Only an echo of the same kind (and id, when known) may confirm or cancel a pending
            -- attempt, so a spell 'begin' never confirms an item the server refused.
            local is_item_pkt = (cat == 9)
            if param == ACT_INTERRUPT then
                if pending_cast_state.name ~= '' and pending_cast_state.is_item == is_item_pkt then
                    pending_cast_state.name      = ''
                    pending_cast_state.confirmed = false
                end
                if cast_state.name ~= '' and cast_state.is_item == is_item_pkt and cast_state.done_at == 0 then
                    mark_done(false)
                end
            elseif param == ACT_BEGIN and pending_cast_state.name ~= ''
            and pending_cast_state.is_item == is_item_pkt then
                local id  = pending_cast_state.action_id
                local val = ashita.bits.unpack_be(e.data_raw, 0, 213, 17)
                if id == nil or val == id then
                    pending_cast_state.confirmed = true
                end
            end
        elseif cat == 4 or cat == 5 then
            -- Magic (4) / item (5) finished. XiPackets 0x0028: cmd_arg = spell id /
            -- item id (low 16 bits read here). The matching bar is held as done;
            -- a cast so fast it never got a bar (still pending) is shown as done.
            -- A pending action of another id is left alone (chain casting: the
            -- finish for A can arrive after B was sent).
            local id = math.floor(b10 / 64)
                     + struct.unpack('B', dm, 0x0C) * 4
                     + (struct.unpack('B', dm, 0x0D) % 64) * 1024
            local is_item_pkt = (cat == 5)
            if cast_state.name ~= '' and cast_state.done_at == 0 and cast_state.is_item == is_item_pkt
            and (cast_state.action_id == nil or cast_state.action_id == id) then
                mark_done(true)
            elseif pending_cast_state.name ~= '' and pending_cast_state.is_item == is_item_pkt
            and (pending_cast_state.action_id == nil or pending_cast_state.action_id == id) then
                promote_pending()
                cast_state.time_driven = false
                cast_state.start_time  = os.clock()
                pending_cast_state.name, pending_cast_state.confirmed = '', false
                mark_done(true)
            end
        elseif (cat == 6 or cat == 14 or cat == 15) and ja_pending.deadline > 0 then
            local jnow = os.clock()
            if jnow >= ja_pending.deadline then
                ja_pending.deadline = 0
            else
                ja_state.name           = ja_pending.name
                ja_state.display_target = ja_pending.display_target
                ja_state.target_color   = ja_pending.target_color
                ja_state.expires        = jnow + (tonumber(cfg.cast_linger) or JA_BAR_LINGER)
                ja_pending.deadline     = 0
            end
        end
    elseif e.id == 0x00A then
        reset_cast()
        cb_alive               = false
        sub_target_persistence = 0
        sub_target_expires     = 0
        last_main_idx          = -1
        last_sub_idx           = -1
        last_logic_update      = 0
        last_scan_time         = 0
        self_id_cache          = 0
        self_id_masked         = 0
        last_menu_text         = ''
        last_raw_menu_text     = ''
        ja_state.expires       = 0
        ja_pending.deadline    = 0
        main_data              = nil
        sub_data               = nil
        refresh_managers()
    end
end

function M.packet_out(e)
    if e.id ~= 0x1A and e.id ~= 0x37 then return end
    if e.size < 0x0E then return end

    -- ActIndex: 0x1A at 0x08, 0x37 at 0x0C (XiPackets GP_CLI_ACTION / GP_CLI_ITEM_USE). Items are used
    -- through 0x37 only (0x1A ActionID 5 is /help).
    local target_idx = struct.unpack('H', e.data_modified, (e.id == 0x1A) and 0x09 or 0x0D)
    local category   = (e.id == 0x1A) and struct.unpack('H', e.data_modified, 0x0B) or 0
    local action_id  = (e.id == 0x1A) and struct.unpack('H', e.data_modified, 0x0D) or 0

    local entity_mgr = mgr.entity

    if e.id == 0x1A and category == 9 then
        local r  = rm:GetAbilityById(action_id + 512)
        local nm = r and r.Name[1]
        if nm and nm ~= '' then
            local t_name, t_color = 'Self', C.PC_SELF
            if target_idx ~= 0 and entity_mgr then
                local tdata = parse_target_data(target_idx, packet_target_cache, false, entity_mgr, mgr.targ)
                if tdata then
                    t_name  = tdata.display_name
                    t_color = tdata.name_color
                end
            end
            ja_pending.name           = nm
            ja_pending.display_target = t_name
            ja_pending.target_color   = t_color
            ja_pending.deadline       = os.clock() + 3.0
        end
        return
    end

    local action_name, is_item, cast_secs, sent_id = '', false, nil, nil
    if e.id == 0x1A and category == 3 then
        local r = rm:GetSpellById(action_id)
        if r then
            action_name = r.Name[1] or ''
            cast_secs   = resource_cast_seconds(r)
            sent_id     = action_id
        end
    elseif e.id == 0x37 then
        local r
        action_name, r = resolve_item_name(e.data_modified)
        sent_id   = r and r.Id or nil
        is_item   = true
        cast_secs = resource_cast_seconds(r)
    end

    if is_excluded_text(string.lower(action_name)) then return end

    if action_name == '' or action_name == 'Gil' then return end

    local target_name  = 'Self'
    local target_color = C.PC_SELF
    if target_idx ~= 0 and entity_mgr then
        local tdata = parse_target_data(target_idx, packet_target_cache, false, entity_mgr, mgr.targ)
        if tdata then
            target_name  = tdata.display_name
            target_color = tdata.name_color
        end
    end

    pending_cast_state.name          = action_name
    pending_cast_state.target_color  = target_color
    pending_cast_state.target_idx    = target_idx
    pending_cast_state.is_item       = is_item
    pending_cast_state.display_target= target_name
    pending_cast_state.bar_color_txt = is_item and C.ITEM_TXT or C.SPELL_TXT
    pending_cast_state.duration      = cast_secs or 0
    pending_cast_state.action_id     = sent_id
    pending_cast_state.confirmed     = false   -- attempt only; server has not committed yet
    pending_time                     = os.clock()
end

------------------------------------------------------------
-- RENDER
------------------------------------------------------------
-- Cast bar state for this frame (castbar percent, pending / confirmed casts, smoothing, linger, timeouts).
-- Out of M.render: LuaJIT allows a function 60 upvalues, and render alone was at the limit.
local function update_cast(now, dt)
    local cb        = mgr.cb
    local cast_frac = (cb and cb:GetPercent()) or 0

    local cast_rising = (last_cast_frac < CAST_IDLE_EPS and cast_frac >= CAST_IDLE_EPS)
    if cast_rising then
        cast_rise_pending = true
        cast_rise_time    = now
    end

    -- Castbar-driven promotion also needs the server's matching 'begins' echo:
    -- the castbar can be moving for another action (chain cast, item refused
    -- mid-cast), and an unconfirmed attempt must never take its name.
    if pending_cast_state.name ~= '' and pending_cast_state.confirmed and cast_frac > 0
    and (cast_rising
         or last_cast_frac - cast_frac > CAST_RESTART_DROP
         or (cast_rise_pending and now - cast_rise_time <= CAST_RISE_GRACE)) then
        promote_pending()
        cast_state.time_driven       = false
        cast_state.start_time        = now
        pending_cast_state.name      = ''
        pending_cast_state.confirmed = false
        cb_alive                     = true
        cast_rise_pending            = false
    end

    if cast_rising and pending_cast_state.name == '' and cast_finished_time > 0 then
        reset_cast()
    end

    -- Fallback (time-driven) promotion needs the server's 'begins' echo (0x028 cat 8/9, param 24931): an
    -- attempt the server rejects never confirms, so it never paints a bar.
    if pending_cast_state.name ~= ''
    and pending_cast_state.confirmed
    and (now - pending_time) >= FALLBACK_GRACE
    and (pending_cast_state.is_item or not cb_alive) then
        promote_pending()
        cast_state.time_driven   = true
        cast_state.start_time    = pending_time
        cast_state.duration      = (pending_cast_state.duration > 0)
                                   and pending_cast_state.duration or FALLBACK_CAST_TIME
        pending_cast_state.name      = ''
        pending_cast_state.confirmed = false
    elseif pending_cast_state.name ~= ''
    and not pending_cast_state.confirmed
    and (now - pending_time) > PENDING_TTL then
        -- Attempt never committed (no confirm, no castbar rise): forget it so
        -- it cannot be promoted later by an unrelated confirmation.
        pending_cast_state.name = ''
    end

    if cast_frac > 0 then
        cast_state.started = true
    end
    local disp_frac = cast_frac
    if cast_state.time_driven then
        if cast_frac > 0 then
            cast_state.time_driven = false
            cb_alive               = true
        else
            local d = cast_state.duration
            disp_frac = (d > 0) and math.min(1.0, (now - cast_state.start_time) / d) or 0
        end
    end

    if cast_state.name ~= '' and cast_state.done_at == 0 and disp_frac > 0 and disp_frac < 1.0 then
        if math.abs(disp_frac - last_disp_frac) > 0.001 then
            last_frac_change_time = now
        elseif (now - last_frac_change_time > 0.25) then
            reset_cast()
        end
    end
    last_cast_frac = cast_frac
    last_disp_frac = disp_frac

    -- Frame-rate-independent smoothing of the cast fill (cb:GetPercent() steps coarsely): ease a render-only
    -- fraction toward disp_frac; snap on a new cast (start_time edge) and when idle / complete.
    if cast_state.name == '' then
        cast_state.render_frac   = 0.0
        cast_state.cr_last_start = cast_state.start_time
    elseif disp_frac <= 0.0 or disp_frac >= 1.0 then
        cast_state.render_frac   = disp_frac
        cast_state.cr_last_start = cast_state.start_time
    elseif cast_state.start_time ~= cast_state.cr_last_start then
        cast_state.cr_last_start = cast_state.start_time
        cast_state.render_frac   = disp_frac
    else
        local a  = dt / (dt + 0.06)   -- 1-pole low-pass, tau=0.06s
        local rf = cast_state.render_frac + (disp_frac - cast_state.render_frac) * a
        if rf < 0.0 then rf = 0.0 elseif rf > 1.0 then rf = 1.0 end
        cast_state.render_frac = rf
    end

    if cast_state.done_at > 0 then
        -- Held after the server's finish / interrupt; a new cast replaces it
        -- (promote_pending clears done_at).
        if now - cast_state.done_at >= (tonumber(cfg.cast_linger) or 2.5) then reset_cast() end
    elseif cast_state.name ~= '' then
        if (now - cast_state.start_time > 10.0) then
            reset_cast()
        elseif not cast_state.started and (now - cast_state.start_time > 0.5) then
            reset_cast()
        elseif disp_frac >= 1.0 then
            -- Full but no finish echo matched yet: give it FINISH_DELAY, then drop.
            if cast_finished_time == 0 then cast_finished_time = now
            elseif now - cast_finished_time >= FINISH_DELAY then reset_cast() end
        elseif disp_frac > 0 and disp_frac < 1.0 then
            cast_finished_time = 0
        elseif cast_finished_time > 0 and (now - cast_finished_time >= FINISH_DELAY) then
            reset_cast()
        end
    end

    return disp_frac
end

-- The Target bar page's sample: a claimed mob at 64%, 12.3 away, with five debuffs (status ids from
-- timerdata.lua's debuff list: paralysis, slow, blindness, silence, dia) kept ticking in mobdebuff.
local PREVIEW_SID = 0x7FFFFFF0
C.PREVIEW_SID = PREVIEW_SID
local PREVIEW_DEBUFFS = { { 4, 95 }, { 13, 170 }, { 5, 60 }, { 6, 25 }, { 134, 9 } }
local preview_cache = nil
-- Test mode (M.test: the Target bar > Debuffs tab's tick, off as soon as the Target bar page is left; also on while
-- Move windows is): the sample mob in place of whatever is targeted, with eight debuffs, their count going up and
-- down every 1.5 s like the You page's test, so the row's wrap and the panels around it show.
M.test = false
local PREVIEW_TEST = { { 4, 95 }, { 13, 170 }, { 5, 60 }, { 6, 25 }, { 134, 9 }, { 3, 40 }, { 15, 30 }, { 12, 120 } }
function M.testing(preview)
    if M.test and not preview then M.test = false end
    return M.test or snap.all == true
end
local function preview_mob(odyssey, test)
    -- (the Odyssey, Sortie, Pool page: a Nostos mob, so its resistance row shows)
    local name = odyssey and 'Nostos Ahriman' or 'Sample Mob'
    if preview_cache ~= nil and preview_cache.raw_name ~= name then preview_cache = nil end
    if preview_cache == nil then
        preview_cache = { raw_name = name, display_name = name, is_mob = true, is_pc = false,
            is_npc = false, is_real_npc = false, is_self = false, sid = PREVIEW_SID, name_color = C.CLAIM,
            dist_str = '12.3', dist_color = C.DIST_NEAR }
        apply_hp(preview_cache, 64)
    end
    if cfg.show_height then preview_cache.hgt_str, preview_cache.hgt_color = '+0.4', C.HEIGHT_OK
    else preview_cache.hgt_str = nil end
    local now = os.time()
    local list, n = PREVIEW_DEBUFFS, #PREVIEW_DEBUFFS
    if test then
        list = PREVIEW_TEST
        local k = math.floor(os.clock() / 1.5) % (2 * #list)
        n = math.max(1, (k <= #list) and k or (2 * #list - k))
    end
    local t = mobdebuff.enemies[PREVIEW_SID]
    if t == nil then t = {}; mobdebuff.enemies[PREVIEW_SID] = t end
    for i, d in ipairs(list) do -- each one back to full when it runs out; past n: gone (test mode)
        if i > n then t[d[1]] = nil
        elseif (t[d[1]] == nil or t[d[1]].expiry <= now) then t[d[1]] = { expiry = now + d[2], seq = -100 + i } end
    end
    if not test then for i = n + 1, #PREVIEW_TEST do t[PREVIEW_TEST[i][1]] = nil end end
    return preview_cache
end

-- The target bar's extra panels (absorb, Odyssey, pet, sub, cast, JA, menu) stack up from y, or down from dy.
local SL = { down = false, y = 0, dy = 0 }
-- (s: another stack, the focus target's own: C.FS)
function SL.slot(h, s)
    s = s or SL
    if s.down then return s.dy end
    s.y = s.y - h
    return s.y
end
function SL.advance(h, s)
    s = s or SL
    if s.down then s.dy = s.dy + h end
end

-- What sits right on a target panel, the same for the target bar and the focus target (dev 12-24: the focus target's
-- windows stack as the target bar's): the skillchain window next to the panel, then the mob's debuff row, then (C.
-- draw_focus / render) Absorb-TP and the action strip outermost. One table per panel, refilled each frame:
-- x, w: left and bar width; top, h: the panel's; y: top of what is over it so far; low: height of what is under it;
-- down: its stack goes down; inside: it sits inside the target bar's stack (nothing may go past its slot)
C.TS = { sc = '##thud_sc', h_sc = 'h_sc', db = '##thud_debuff', h_db = 'h_debuff' }
C.FS = { sc = '##thud_sc_focus', h_sc = 'h_sc_focus', db = '##thud_focus_db', h_db = 'h_debuff_focus' }
-- the skillchain window: over the panel, under it with no room above the screen's top
function C.sc_up(s)
    if s.inside then return not s.down end
    return s.y - rcache[s.h_sc] - DEBUFF_GAP >= 0
end
-- One box (Debuffs > One box with the panel, with the Panel colour): how far the panel's plate goes up / down over the
-- mob's debuff row. Not while the skillchain window sits between them.
function C.rows_join(s, data, below, prop)
    s.joined = cfg.debuff_join ~= false and cfg.debuff_mob_col == 'panel' and C.db_row(data)
        and not (prop and C.sc_up(s) == not below) or false
    if not s.joined then return 0, 0 end
    if below then return 0, rcache[s.h_db] end
    return rcache[s.h_db], 0
end
function C.rows(s, data, blue, below, prop, step, left, ab_s, ab_ws)
    if prop then
        if C.sc_up(s) then
            s.y = s.y - rcache[s.h_sc] - DEBUFF_GAP
            rcache[s.h_sc] = draw_sc_panel(s.sc, s.x, s.y, s.w, prop, step, left, ab_s, ab_ws) or rcache[s.h_sc]
            s.y = s.y - DEBUFF_GAP
        else
            rcache[s.h_sc] = draw_sc_panel(s.sc, s.x, s.top + s.h + s.low + DEBUFF_GAP, s.w, prop, step, left, ab_s, ab_ws)
                or rcache[s.h_sc]
            s.low = s.low + rcache[s.h_sc] + 2 * DEBUFF_GAP
        end
    end
    if C.db_row(data) then
        if below then
            draw_debuff_row(data, s.x, s.top + s.h + s.low, s.w, s.db, s.h_db, blue, s.joined)
            s.low = s.low + rcache[s.h_db]
        else
            s.y = s.y - rcache[s.h_db]
            draw_debuff_row(data, s.x, s.y, s.w, s.db, s.h_db, blue, s.joined)
            s.y = s.y - DEBUFF_GAP
        end
    end
end
-- the action strip (C.act_pop), a slot of its own over the whole stack, or under everything below the panel (under:
-- that place's top; Strip below the bar, or no room above). Returns its top. Move windows: its place counts as part
-- of the stack, so the frame goes round it and the name sits over it, not on it (dev 12-24 shot).
-- bar_offplate: true while the target panel stays away. A dead enemy never has it (its plate goes at 0 % and the game keeps
-- it as your target a while: the dev's shot, 12-28), nor its name once only the game's target window holds it; a dead player
-- does, for Raise. Else as its nameplate says (plates.shows): not while that is in view, nor in the first moment without.
function C.plate_shows(data)
    if C.plates == nil then C.plates = require('modules/plates') end
    if data == nil or not C.plates.on() then return false end
    if data.sid ~= nil and data.is_mob then
        if data.dead then C.dead_name = data.raw_name return true end
        C.dead_name = nil
    elseif data.sid == nil and data.raw_name == C.dead_name then return true
    end
    return C.plates.shows(data.sid or data.raw_name)
end
function C.act_place(q, s, under, group)
    local h = C.act_pop_h() + DEBUFF_GAP
    local ay = under
    if s.down or cfg.actbar_pop_below ~= true then
        ay = SL.slot(h, s)
        SL.advance(h, s)
        if not s.down then ay = ay + DEBUFF_GAP end
        if ay < 0 then ay = s.inside and 0 or under end
    end
    pcall(C.act_pop, q[1], q[2], q[3], q[4], q[5], q[6], q[7], ay)
    if snap.all and ay < q[5] then snap.note('bar##act_' .. group, snap_group(group), q[4], ay, q[6], h - DEBUFF_GAP) end
    return ay
end

-- Self bar (Target bar > Panels > Self bar: cfg.selfbar_on; in the stack, or Detach: split_selfbar): you, like a party list row
-- (name and job, then HP / MP / TP bars with their numbers), your buffs / debuffs / recasts (Timers > Show as: On
-- target bar) in one box on its own plate under it, never on the target bar. Pairs with the party list's Hide your
-- own row. Spot: selfbar_x / selfbar_y, width selfbar_w (0: the target bar's).
C.SB = { jobs = {}, num = {}, m = { on = false, x = 0, y = 0, w = 0, h = 0 }, g = { on = false, x = 0, y = 0, w = 0, h = 0 },
    b = { on = false, x = 0, y = 0, w = 0, h = 0 } }
-- the self bar's Gear button: the meeb Equipment window, open / closed (as the meeb Commands menu's Equipment)
function C.sb_gear()
    local ok, ew = pcall(require, 'modules/equipwin')
    if ok and type(ew) == 'table' then ew.free = not ew.free end
end
-- its Bags button (dev 12-16): meeb Bags, open / closed (as /meebui bag)
function C.sb_bags()
    local ok, bw = pcall(require, 'modules/bagwin')
    if ok and type(bw) == 'table' and bw.command then pcall(bw.command, nil) end
end
-- one of the self bar's small buttons (Gear, Bags) at z.x / z.y, z.w by z.h
function C.sb_btn(dl, z, label)
    local hov = ui.mouse_x ~= nil and ui.mouse_x >= z.x and ui.mouse_x < z.x + z.w and ui.mouse_y >= z.y
        and ui.mouse_y < z.y + z.h
    v_p1[1], v_p1[2], v_p2[1], v_p2[2] = z.x, z.y, z.x + z.w, z.y + z.h
    DL.AddRectFilled(dl, v_p1, v_p2, hov and 0x55FFFFFF or 0x26FFFFFF, theme.px(3))
    v_p1[1], v_p1[2] = z.x + theme.px(5), z.y + theme.px(1)
    DL.AddText(dl, v_p1, hov and 0xFFFFFFFF or SELF_LN.tag_col, label)
end
-- Inventory fill on the Bags button (dev 12-16: "frame around button that gets complete as bag gets fuller"): used /
-- max of the inventory (container 0), Ashita IInventory GetContainerCount / GetContainerCountMax as XIUI's inventory
-- tracker reads them (tirem/XIUI modules/inventory/base.lua, GPL-3.0). Read twice a second.
C.SB_INV = { t = -1, used = 0, max = 0 }
function C.sb_inv()
    local v = C.SB_INV
    local now = os.clock()
    if now - v.t >= 0.5 then
        v.t = now
        local inv = AshitaCore:GetMemoryManager():GetInventory()
        local okU, u = pcall(function () return inv:GetContainerCount(0) end)
        local okM, m = pcall(function () return inv:GetContainerCountMax(0) end)
        v.used, v.max = okU and u or 0, okM and m or 0
        -- the tooltip: used / max of each bag you carry (Windower Resources bags.lua, access "Everywhere"), those you have
        local rows = {}
        for _, b in ipairs(C.SB_BAGS) do
            local okb, bu = pcall(function () return inv:GetContainerCount(b[1]) end)
            local okc, bm = pcall(function () return inv:GetContainerCountMax(b[1]) end)
            bu = okb and bu or 0
            if okb and okc and (bm or 0) > 0 then
                rows[#rows + 1] = { b[2], bu or 0, bm, (bu >= bm) and 'Full' or ('%d free'):format(bm - bu), b[1] < 8 }
            end
        end
        v.rows = rows
    end
    return v.used, v.max
end
-- The Bags hover (dev 12-27: "maybe make this menu look better too"): the meeb menus' panel, the four bags anything
-- goes in on top, the wardrobes under a line, two columns, each with a fill bar and its free slots. A wardrobe is meant
-- to be full, so that is only dimmed; the four turn amber at 90% and a soft red when full. Its own draw list, room kept
-- with a Dummy; nothing runs while it isn't open.
C.SBT = { pad = { 0, 0 }, sp = { 0, 0 }, p1 = { 0, 0 }, p2 = { 0, 0 }, sz = { 0, 0 }, none = { 0, 0, 0, 0 },
    text = 0xFFF0F0F0, dim = 0xFFA0A0A4, warn = 0xFF6CC4F0, full = 0xFF8080E8 }   -- (ABGR)
function C.sb_bag_cell(dl, r, x, y, name_w, bar_w, cnt_w, gap, fs, main, acc)
    local T = C.SBT
    local frac = (r[3] > 0) and math.min(1, r[2] / r[3]) or 0
    local full = frac >= 1
    local col = main and ((full and T.full) or ((frac >= 0.9) and T.warn)) or nil   -- only the four bags warn
    T.p1[1], T.p1[2] = x, y
    DL.AddText(dl, T.p1, (full and not main) and T.dim or T.text, r[1])
    local bx, bh = x + name_w + gap, math.max(3, math.floor(fs * 0.3))
    local by = y + math.floor((fs - bh) / 2) + 1
    T.p1[1], T.p1[2], T.p2[1], T.p2[2] = bx, by, bx + bar_w, by + bh
    DL.AddRectFilled(dl, T.p1, T.p2, 0x26FFFFFF, bh / 2)
    if frac > 0 then
        T.p2[1] = bx + math.max(bh, bar_w * frac)
        DL.AddRectFilled(dl, T.p1, T.p2, col or theme.scale_alpha(acc, (full and not main) and 0.40 or 0.85), bh / 2)
    end
    T.p1[1], T.p1[2] = bx + bar_w + gap + cnt_w - text_w(r[4]), y
    DL.AddText(dl, T.p1, col or ((full or r[2] == 0) and T.dim) or T.text, r[4])
end
function C.sb_bags_tip()
    C.sb_inv()
    local rows = C.SB_INV.rows or {}
    if #rows == 0 then return end
    local T = C.SBT
    local ML = require('modules/menulook')
    local fs = imgui.GetFontSize()
    local px, py = theme.px(12), theme.px(9)
    local name_w, cnt_w, nm, nw = 0, 0, 0, 0
    for _, r in ipairs(rows) do
        name_w, cnt_w = math.max(name_w, text_w(r[1])), math.max(cnt_w, text_w(r[4]))
        if r[5] then nm = nm + 1 else nw = nw + 1 end
    end
    local gap, bar_w, between, row_h = theme.px(8), math.floor(fs * 4), theme.px(20), fs + theme.px(5)
    local cell = name_w + gap + bar_w + gap + cnt_w
    local two = (nm > 1 or nw > 1)
    local rm, rw = math.ceil(nm / 2), math.ceil(nw / 2)
    local rule = (nm > 0 and nw > 0) and theme.px(9) or 0
    local head = math.floor(fs * 1.35 + 0.5) + theme.px(5)
    local w, h = two and (cell * 2 + between) or cell, head + (rm + rw) * row_h - theme.px(5) + rule
    T.pad[1], T.pad[2], T.sp[1], T.sp[2] = px, py, 0, 0
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, T.pad)
    imgui.PushStyleVar(ImGuiStyleVar_ItemSpacing, T.sp)
    imgui.PushStyleColor(ImGuiCol_PopupBg, T.none)
    imgui.PushStyleColor(ImGuiCol_Border, T.none)
    imgui.BeginTooltip()
    local dl = imgui.GetWindowDrawList()
    local wx, wy = imgui.GetWindowPos()
    theme.plate(dl, wx, wy, wx + w + px * 2, wy + h + py * 2, ML.bg(), 'cmd')
    local x, y = imgui.GetCursorScreenPos()
    ML.title('Bags')
    local a = ML.accent()
    local acc = theme.u32(math.floor(a[1] * 255), math.floor(a[2] * 255), math.floor(a[3] * 255), 255)
    local ry, im, iw = y + head, 0, 0
    for _, r in ipairs(rows) do   -- (down the left column, then the right)
        local i, n, top
        if r[5] then i, n, top = im, rm, ry; im = im + 1 else i, n, top = iw, rw, ry + rm * row_h + rule; iw = iw + 1 end
        C.sb_bag_cell(dl, r, x + ((i >= n) and (cell + between) or 0), top + (i % n) * row_h, name_w, bar_w, cnt_w, gap, fs, r[5], acc)
    end
    if rule > 0 then
        local ly = ry + rm * row_h - theme.px(5) + math.floor((rule + theme.px(5)) / 2)
        T.p1[1], T.p1[2], T.p2[1], T.p2[2] = x, ly, x + w, ly
        DL.AddLine(dl, T.p1, T.p2, 0x30FFFFFF, 1)
    end
    T.p1[1], T.p1[2] = x, y
    imgui.SetCursorScreenPos(T.p1)
    T.sz[1], T.sz[2] = w, h
    imgui.Dummy(T.sz)
    imgui.EndTooltip()
    imgui.PopStyleColor(2)
    imgui.PopStyleVar(2)
end
C.SB_BAGS = { { 0, 'Inventory' }, { 5, 'Satchel' }, { 6, 'Sack' }, { 7, 'Case' }, { 8, 'Wardrobe 1' },
    { 10, 'Wardrobe 2' }, { 11, 'Wardrobe 3' }, { 12, 'Wardrobe 4' }, { 13, 'Wardrobe 5' }, { 14, 'Wardrobe 6' },
    { 15, 'Wardrobe 7' }, { 16, 'Wardrobe 8' } }
-- the frame drawn clockwise from the top left corner, frac of the way round; full: red, 90%+: amber
C.SB_FILL = { 0xFFB4DCB4, 0xFF40B4F0, 0xFF5A5AF0 }   -- ABGR: normal, 90%+, full (in C: main has no locals to spare)
function C.sb_fill(dl, z, frac)
    if frac <= 0 then return end
    if frac > 1 then frac = 1 end
    local col = (frac >= 1) and C.SB_FILL[3] or ((frac >= 0.9) and C.SB_FILL[2] or C.SB_FILL[1])
    local th = math.max(1, theme.px(1.5))
    local x0, y0, x1, y1 = z.x + 0.5, z.y + 0.5, z.x + z.w - 0.5, z.y + z.h - 0.5
    local w, h = x1 - x0, y1 - y0
    local left = 2 * (w + h) * frac
    local segs = { { x0, y0, 1, 0, w }, { x1, y0, 0, 1, h }, { x1, y1, -1, 0, w }, { x0, y1, 0, -1, h } }
    for _, g in ipairs(segs) do
        if left <= 0 then break end
        local n = math.min(left, g[5])
        v_p1[1], v_p1[2] = g[1], g[2]
        v_p2[1], v_p2[2] = g[1] + g[3] * n, g[2] + g[4] * n
        DL.AddLine(dl, v_p1, v_p2, col, th)
        left = left - n
    end
end
C.UV0, C.UV1 = { 0, 0 }, { 1, 1 }
function C.sb_job(id)
    local s = C.SB.jobs[id]
    if s == nil then
        s = (id == 23) and 'MON' or AshitaCore:GetResourceManager():GetString('jobs.names_abbr', id) or '' -- (23: Monstrosity, '???' there)
        C.SB.jobs[id] = s
    end
    return s
end
function C.sb_tp_col(tp)
    if tp >= 3000 then return theme.U.TP_MAX elseif tp >= 1000 then return theme.U.TP_RDY end
    return theme.U.TP
end
-- your party roles on the self bar's top line, only while the party list leaves your row out (party.lua hideSelf),
-- so you can still see them (dev 12-17). Flags: GetMemberFlagMask(0), GP_GROUP_ATTR bits per atom0s XiPackets 0x00DD
-- (leader 0x04, alliance leader 0x08, QM 0x10, alliance QM 0x20), the same bits and colours as the party list.
-- Solo (party count 1 or less): nothing. Returns nil or a list of { name, colour, icon }. Drawn as small icons
-- (dev 12-17: the words were too much): a gold star for alliance leader, a yellow star for party leader, a chest for
-- quartermaster (green) and alliance quartermaster (gold); the name shows on hover.
-- The game's party cursor (menus that pick a member: Quartermaster, Chg. Leader, a spell's <stpt>) on your own row
-- while the party list hides it (dev 12-17: the pick looked like it skipped you). Same read as the party list's
-- (XIUI libs/target.lua GetStPartyIndex): 'party' pointer, +0x54 non-zero while the cursor is up, +0x50 the member.
-- An item used from Items (the game's list or meeb's, which picks in the game's): the target arrow names it (dev 12-25:
-- the arrow came up on a S. Salis. Steak with nothing saying what it was for). The game's Item box ('iuse': Use / Drop,
-- mainwin.lua) is open on the item just before Use brings the arrow up; its item is the game's selected one (Ashita
-- IInventory GetSelectedItemName). Named only for an arrow that opened within 1.5 s of that box, kept while that arrow
-- stays up, gone when it closes; anything else shows no item.
function C.item_pick_step(targ, sub_raw, now)
    -- (the window with the keys: the box has them for Use to be pressed, and it's one read a frame, not a walk of them all)
    local okw, w = pcall(ui.focus_id)
    if okw and w == 'iuse    ' then
        local okn, nm = pcall(function () return AshitaCore:GetMemoryManager():GetInventory():GetSelectedItemName() end)
        C.iuse_at, C.iuse_name = now, (okn and nm ~= nil and nm ~= '') and nm or nil
    end
    local okf, f = pcall(targ.GetSubTargetFlags, targ)
    local up = (sub_raw ~= 0) or (okf and (f or 0) ~= 0) or C.st_self()
    if not up then C.item_pick, C.item_up = nil, false; return end
    if not C.item_up then   -- the arrow just came up: from the Item box, or not
        C.item_up = true
        C.item_pick = (C.iuse_at ~= nil and now - C.iuse_at < 1.5) and C.iuse_name or nil
        if C.item_pick ~= nil then last_menu_update = 0 end
    end
end
function C.st_self()
    local P = package.loaded['modules/party']
    if P == nil or P.hide_self == nil or not P.hide_self() then return false end
    return ui.party_pick() == 0
end
C.SB_ROLE = { al = { 1, 0.70, 0.10, 1 }, l = { 1, 0.93, 0.30, 1 }, aq = { 1, 0.70, 0.10, 1 }, q = { 0.30, 0.85, 0.35, 1 } }
function C.sb_roles(party, always)   -- always: also while the party list has your row (the strip on the gear grid)
    local P = package.loaded['modules/party']
    if not always and (P == nil or P.hide_self == nil or not P.hide_self()) then return nil end
    if (party:GetAlliancePartyMemberCount1() or 0) <= 1 then return nil end
    local fl = party:GetMemberFlagMask(0) or 0
    local sid = party:GetMemberServerId(0) or 0
    local t, R = {}, C.SB_ROLE
    if (sid ~= 0 and sid == (party:GetAllianceLeaderServerId() or 0)) or bit.band(fl, 0x08) ~= 0 then
        t[#t + 1] = { 'Alliance leader', R.al, 'star' }
    elseif bit.band(fl, 0x04) ~= 0 then
        t[#t + 1] = { 'Party leader', R.l, 'star' }
    end
    if bit.band(fl, 0x20) ~= 0 then t[#t + 1] = { 'Alliance quartermaster', R.aq, 'chest' }
    elseif bit.band(fl, 0x10) ~= 0 then t[#t + 1] = { 'Quartermaster', R.q, 'chest' } end
    return (#t > 0) and t or nil
end
-- one role icon, a text line high, at the cursor (an imgui item, so it takes SameLine and a hover tooltip)
C.SB_V = { { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 } }
function C.sb_role_icon(r)
    local lh = imgui.GetTextLineHeight()
    local h = math.floor(lh * 0.78 + 0.5)   -- a little under the text (dev 12-17: smaller by default)
    local x0, y0 = imgui.GetCursorScreenPos()
    imgui.Dummy({ h, lh })
    y0 = y0 + math.floor((lh - h) / 2)
    local dl = imgui.GetWindowDrawList()
    local c = r[2]
    local col = imgui.GetColorU32({ c[1], c[2], c[3], c[4] or 1 })
    local edge = imgui.GetColorU32({ 0, 0, 0, 0.85 })
    local V = C.SB_V
    if r[3] == 'star' then   -- 5 points, a fan from the centre (each slice convex)
        local cx, cy, ro = x0 + h / 2, y0 + h / 2 + h * 0.04, h * 0.5
        local ri = ro * 0.42
        local px, py = {}, {}
        for k = 0, 9 do
            local a = -math.pi / 2 + k * math.pi / 5
            local rr = (k % 2 == 0) and ro or ri
            px[k], py[k] = cx + rr * math.cos(a), cy + rr * math.sin(a)
        end
        V[1][1], V[1][2] = cx, cy
        for k = 0, 9 do
            local j = (k + 1) % 10
            V[2][1], V[2][2], V[3][1], V[3][2] = px[k], py[k], px[j], py[j]
            DL.AddTriangleFilled(dl, V[1], V[2], V[3], col)
        end
        for k = 0, 9 do
            local j = (k + 1) % 10
            V[2][1], V[2][2], V[3][1], V[3][2] = px[k], py[k], px[j], py[j]
            DL.AddLine(dl, V[2], V[3], edge, 1)
        end
    else   -- chest: lid over a body, a dark band and a lock
        local l, r2 = x0 + h * 0.08, x0 + h * 0.92
        local top, mid, bot = y0 + h * 0.18, y0 + h * 0.45, y0 + h * 0.88
        V[1][1], V[1][2], V[2][1], V[2][2] = l, top, r2, mid
        DL.AddRectFilled(dl, V[1], V[2], col, h * 0.18)
        V[1][1], V[1][2], V[2][1], V[2][2] = l, mid, r2, bot
        DL.AddRectFilled(dl, V[1], V[2], col, 1)
        V[1][1], V[1][2], V[2][1], V[2][2] = l, top, r2, bot
        DL.AddRect(dl, V[1], V[2], edge, h * 0.12, 0, 1)
        V[1][1], V[1][2], V[2][1], V[2][2] = l, mid, r2, mid
        DL.AddLine(dl, V[1], V[2], edge, 1)
        V[1][1], V[1][2] = x0 + h * 0.40, mid - h * 0.08
        V[2][1], V[2][2] = x0 + h * 0.60, mid + h * 0.14
        DL.AddRectFilled(dl, V[1], V[2], edge, 1)
    end
    if imgui.IsItemHovered() then imgui.SetTooltip(r[1]) end
end

function C.sb_num(dl, x, y, col, n, shade)
    local s = C.SB.num[n]
    if s == nil then s = tostring(n); C.SB.num[n] = s end
    if shade then
        -- inside a bar: a dark copy 1px down-right keeps it readable on any fill
        v_p1[1], v_p1[2] = x + 1, y + 1
        DL.AddText(dl, v_p1, 0xE0000000, s)
        col = 0xFFFFFFFF
    end
    v_p1[1], v_p1[2] = x, y
    DL.AddText(dl, v_p1, col, s)
end
-- the self bar's job and role icons, on its first line or at the bars' line's right end (no closure: every frame)
function C.sb_items(job, named, rx, mj, ml, sj, sl, roles, sp)
    if job ~= '' then
        -- each job in its own colour (theme.JOB_F4, as MeebSwap's HUD and the party list), the '/' dim; at the
        -- right end after your name, else at the start of the line
        if named then imgui.SameLine(rx - text_w(job)) end
        local ma = C.sb_job(mj) .. ml
        imgui.TextColored(theme.JOB_F4[C.sb_job(mj)] or theme.TXT_LABEL, ma)
        if #job > #ma then
            imgui.SameLine(0, 0)
            imgui.TextColored(theme.TXT_LABEL, '/')
            imgui.SameLine(0, 0)
            imgui.TextColored(theme.JOB_F4[C.sb_job(sj)] or theme.TXT_LABEL, C.sb_job(sj) .. sl)
        end
    end
    if roles then
        for i, r in ipairs(roles) do
            if job ~= '' or i > 1 then imgui.SameLine(0, (i == 1) and sp or theme.px(4)) end
            C.sb_role_icon(r)
        end
    end
end
function C.draw_selfbar(sx, sy)
    local party = mgr.party
    if not party then return end
    C.SB.m.on = false
    local has = SELF_L.b or SELF_L.d or SELF_L.r
    local ju, jd = rcache.join_up, rcache.join_dn
    rcache.join_up, rcache.join_dn = 0, has and rcache.h_selfj or 0
    local opened, dl, win_h = begin_panel('##thud_selfbar', sx, sy, C.PANEL_PC, C.ACC_PC)
    if opened then
        crumb.sub('target bar: self bar')
        local bw = rcache.bw
        local base = imgui.GetCursorPosX()
        -- the theme's mascot (cfg.selfbar_meeble) at the left, always there (dev 12-17: not only with a timers box
        -- under the bar); a click opens MeebSwap's set editor. The rest moves right by its width.
        local mid, mw, mh, moff = nil, 0, 0, 0
        if cfg.selfbar_meeble ~= false then
            C.gui = C.gui or package.loaded['modules/gui']
            local pw, ph
            if C.gui and C.gui.mascot_tex then mid, pw, ph = C.gui.mascot_tex() end
            if mid and (ph or 0) > 0 then
                mh = math.floor(imgui.GetTextLineHeight() * ((cfg.selfbar_oneline == true) and 1.3 or 2.1) + 0.5)   -- (one line: as tall as it)
                mw = math.floor(mh * pw / ph + 0.5)
                moff = mw + theme.px(6)
                bw = bw - moff
            else mid = nil end
        end
        local mtop = select(2, imgui.GetCursorScreenPos())
        base = base + moff
        imgui.SetCursorPosX(base + PANEL_PADDING)
        imgui.SetCursorPosY(imgui.GetCursorPosY() + TOP_PADDING)
        -- name, then main / sub job and levels at the right end
        local mj, ml = party:GetMemberMainJob(0) or 0, party:GetMemberMainJobLevel(0) or 0
        local sj, sl = party:GetMemberSubJob(0) or 0, party:GetMemberSubJobLevel(0) or 0
        local job = ''
        if mj > 0 and ml > 0 then
            job = C.sb_job(mj) .. ml
            if sj > 0 and sj ~= 23 and sl > 0 then job = job .. '/' .. C.sb_job(sj) .. sl end
        end
        if cfg.selfbar_job == false then job = '' end
        local jw = (job ~= '') and (text_w(job) + SP) or 0
        local named = false   -- your name is no longer shown (dev 12-16: "name should be removed but job could be a toggle")
        -- (the Gear button is gone: dev 12-17, the mascot opens the editor) its box only places Bags at the right end
        local lx, ly = imgui.GetCursorScreenPos()
        local gm = C.SB.g
        gm.w, gm.h = text_w('Gear') + theme.px(10), imgui.GetFontSize() + theme.px(2)
        gm.x = lx + bw - gm.w - (named and jw or 0)
        gm.y = ly + math.floor((imgui.GetTextLineHeight() - gm.h) / 2)
        gm.on = false
        if gm.on and dl then C.sb_btn(dl, gm, 'Gear') end
        -- Bags, left of Gear (or in its place when Gear is off); each button its own opt-in
        local bg = C.SB.b
        bg.w, bg.h = text_w('Bags') + theme.px(10), gm.h
        bg.x, bg.y = gm.on and (gm.x - theme.px(4) - bg.w) or (gm.x + gm.w - bg.w), gm.y
        bg.on = cfg.selfbar_btn_bags == true
        -- One line (cfg.selfbar_oneline, dev 12-20: the self bar a line shorter): job, role icons and Bags at the
        -- right end of the bars' line instead of a line of their own
        local oneline = cfg.selfbar_oneline == true
        if bg.on and dl and not oneline then
            C.sb_btn(dl, bg, 'Bags')
            if cfg.selfbar_bag_fill ~= false then
                local u, m = C.sb_inv()
                if m > 0 then C.sb_fill(dl, bg, u / m) end
            end
        end
        local roles = C.sb_roles(party)
        -- job and role icons centred in the room left of the Bags button (dev 12-17)
        if not oneline then
            local ih = math.floor(imgui.GetTextLineHeight() * 0.78 + 0.5)
            local tw = (job ~= '') and text_w(job) or 0
            if roles then for i = 1, #roles do tw = tw + ih + ((i == 1 and job ~= '') and SP or ((i > 1) and theme.px(4) or 0)) end end
            local room = (bg.on and bg.x or (lx + bw)) - lx
            if tw > 0 and room > tw then imgui.SetCursorPosX(base + PANEL_PADDING + math.floor((room - tw) / 2)) end
        end
        if not oneline then
            C.sb_items(job, named, base + PANEL_PADDING + bw, mj, ml, sj, sl, roles, SP)
            if job == '' and not roles and (gm.on or bg.on) then imgui.Dummy({ 1, imgui.GetTextLineHeight() }) end   -- the buttons' line
        end
        -- (one line) the room the job, its role icons and Bags take at the bars' right end
        local rw = 0
        if oneline then
            local ih = math.floor(imgui.GetTextLineHeight() * 0.78 + 0.5)
            rw = (job ~= '') and text_w(job) or 0
            if roles then for i = 1, #roles do rw = rw + ih + ((i == 1 and job ~= '') and SP or theme.px(4)) end end
            if bg.on then rw = rw + bg.w + ((rw > 0) and theme.px(4) or 0) end
            if rw > 0 then rw = rw + theme.px(6) end
        end
        -- the numbers over their bars, side by side: HP, MP (jobs with none: left out), TP
        local hp, hpp = party:GetMemberHP(0) or 0, party:GetMemberHPPercent(0) or 0
        local mp, mpp = party:GetMemberMP(0) or 0, party:GetMemberMPPercent(0) or 0
        local tp = party:GetMemberTP(0) or 0
        local fh, gap, bh = imgui.GetFontSize(), theme.px(2), rcache.bh
        -- (one line: no header line moved the cursor back to the line's start, so it is put there; else the bars
        -- began twice the mascot's width in and Bags fell past the right edge, dev's shot 12-20)
        if oneline then imgui.SetCursorPosX(base - moff) end
        local cx, cy = imgui.GetCursorScreenPos()
        cx = cx + PANEL_PADDING + moff
        imgui.SetCursorPosX(imgui.GetCursorPosX() + PANEL_PADDING + moff)
        local inbar = cfg.selfbar_compact ~= false
        local sbh = tonumber(cfg.selfbar_height) or 0
        if sbh > 0 then bh = theme.px(math.max(4, math.min(48, sbh))) end
        if inbar then bh, gap, fh = (sbh > 0) and bh or math.max(bh, fh + theme.px(2)), 0, 0 end
        v_size[1], v_size[2] = bw, fh + gap + bh
        imgui.Dummy(v_size)
        if dl then
            local has_mp = (mp > 0 or mpp > 0)
            local g = theme.px(6)
            local n = has_mp and 3 or 2
            local bars_w = bw - rw
            local w = math.floor((bars_w - (n - 1) * g) / n)
            local by = cy + fh + gap
            -- numbers: over the bar, or (compact) inside it, after the bar is drawn
            local ny, nx = cy, 0
            if inbar then ny, nx = by + math.floor((bh - imgui.GetFontSize()) / 2), theme.px(4) end
            local p = math.max(0, math.min(100, hpp))
            local hc = (hp == 0) and C.BAR_DEAD or HP_COLOR_LUT[p]
            theme.bar(dl, cx, by, w, bh, p / 100, hc)
            C.sb_num(dl, cx + nx, ny, hc, hp, inbar)
            local x = cx + w + g
            if has_mp then
                theme.bar(dl, x, by, w, bh, math.max(0, math.min(100, mpp)) / 100, theme.U.MP)
                C.sb_num(dl, x + nx, ny, theme.U.MP, mp, inbar)
                x = x + w + g
            end
            local tc = C.sb_tp_col(tp)
            theme.bar(dl, x, by, bars_w - (x - cx), bh, math.min(tp, 3000) / 3000, tc)
            C.sb_num(dl, x + nx, ny, tc, tp, inbar)
            if oneline and rw > 0 then
                local lh = imgui.GetTextLineHeight()
                if bg.on then
                    bg.x, bg.y = cx + bw - bg.w, by + math.floor((bh - bg.h) / 2)
                    C.sb_btn(dl, bg, 'Bags')
                    if cfg.selfbar_bag_fill ~= false then
                        local u, m = C.sb_inv()
                        if m > 0 then C.sb_fill(dl, bg, u / m) end
                    end
                end
                if job ~= '' or roles then
                    imgui.SetCursorScreenPos({ cx + bars_w + theme.px(6), by + math.floor((bh - lh) / 2) })
                    C.sb_items(job, named, base + PANEL_PADDING + bw, mj, ml, sj, sl, roles, SP)
                end
            end
            if mid then   -- the mascot, centred on the bar's two lines
                local mx = select(1, imgui.GetWindowPos()) + base - moff + PANEL_PADDING
                local my = mtop + math.floor(((by + bh) - mtop - mh) / 2)
                local m = C.SB.m
                m.on, m.x, m.y, m.w, m.h = true, mx, my, mw, mh
                v_p1[1], v_p1[2], v_p2[1], v_p2[2] = mx, my, mx + mw, my + mh
                DL.AddImage(dl, mid, v_p1, v_p2, C.UV0, C.UV1, 0xFFFFFFFF)
            end
        end
        crumb.back()
    end
    imgui.End()
    if win_h and win_h > 0 then rcache.h_selfbar = win_h end
    if has then draw_self_box(sx, sy + (rcache.h_selfbar or 0), true, true) end
    -- the mascot is a button: MeebSwap's set editor
    local m = C.SB.m
    if opened and m.on then C.click_zone(m.x, m.y, m.w, m.h, '##thud_mascot', '/meeb edit', 'Set editor (/meeb edit)') end
    local g = C.SB.g
    if opened and g.on then C.click_zone(g.x, g.y, g.w, g.h, '##thud_sbgear', C.sb_gear, 'Equipment') end
    local b = C.SB.b
    if opened and b.on then C.click_zone(b.x, b.y, b.w, b.h, '##thud_sbbags', C.sb_bags, C.sb_bags_tip) end
    rcache.join_up, rcache.join_dn = ju, jd
end

-- The strip on MeebSwap's gear grid (dev 12-28: "little things on top of the gear grid", "like the strip above/below
-- minimap"): job, party signs and Bags, as wide as the grid, in the look of the clock's strip on the minimap (vclock.lua
-- docked). x, y, w, h: the grid as MeebSwap last drew it (goomswap.lua M.strip). What doesn't fit: the levels go first,
-- then the sub job, then the job. No room on that side of the screen: the other side.
function M.grid_strip_on() return cfg ~= nil and cfg.selfbar_grid == true end
C.GS = { b = { x = 0, y = 0, w = 0, h = 0 }, p = { 0, 0 }, s = { 0, 0 }, one = { 1, 1 },
    flags = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav,
        ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoInputs) }
function C.gs_wide(a, s, slash) return imgui.CalcTextSize(a) + ((s ~= '') and (slash + imgui.CalcTextSize(s)) or 0) end
function M.grid_strip(x, y, w, h)
    local party = mgr.party
    if not party or not is_game_active() or ui.hidden() then snap.strip(0, 0) return end
    local G = C.GS
    local fp = theme.font_push(0.9)
    local lh, pad = math.ceil(imgui.GetTextLineHeight()), theme.px(2)
    local H = lh + pad * 2
    local below = cfg.selfbar_grid_side == 'below'
    if below and y + h + H > imgui.GetIO().DisplaySize.y then below = false elseif not below and y < H then below = true end
    local sy = below and (y + h - 1) or (y - H + 1)   -- (1 px over the edge, as the clock's strip on the map: the two line up)
    snap.strip(below and 0 or (H - 1), below and (H - 1) or 0, x, sy, w, H)
    local mj, ml = party:GetMemberMainJob(0) or 0, party:GetMemberMainJobLevel(0) or 0
    local sj, sl = party:GetMemberSubJob(0) or 0, party:GetMemberSubJobLevel(0) or 0
    local a = (mj > 0 and ml > 0) and C.sb_job(mj) or ''
    local s = (a ~= '' and sj > 0 and sj ~= 23 and sl > 0) and C.sb_job(sj) or ''
    local roles = C.sb_roles(party, true)
    local ih = math.floor(lh * 0.78 + 0.5)
    local b = G.b
    b.w, b.h = imgui.CalcTextSize('Bags') + theme.px(10), lh + theme.px(2)
    b.x, b.y = x + w - b.w - theme.px(1), sy + theme.px(1)
    local x0 = x + theme.px(5)
    local room = b.x - theme.px(4) - x0 - (roles and (#roles * (ih + theme.px(3)) + theme.px(1)) or 0)
    local slash = imgui.CalcTextSize('/')
    local at, st = a, s
    if a ~= '' then
        at = a .. ml
        if s ~= '' then st = s .. sl end
        if C.gs_wide(at, st, slash) > room then at, st = a, s end
        if C.gs_wide(at, st, slash) > room then st = '' end
        if C.gs_wide(at, st, slash) > room then at = '' end
    end
    G.p[1], G.p[2], G.s[1], G.s[2] = x, sy, w, H
    imgui.SetNextWindowPos(G.p, ImGuiCond_Always)
    imgui.SetNextWindowSize(G.s, ImGuiCond_Always)
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, C.FC.zero)
    imgui.PushStyleVar(ImGuiStyleVar_WindowMinSize, G.one)   -- (imgui's own least height, 32 px, is taller than it)
    if imgui.Begin('##meebui_gridstrip', true, G.flags) then
        local dl = imgui.GetWindowDrawList()
        local bg, fr = require('modules/vclock').strip_cols(require('modules/minimap').COL)
        v_p1[1], v_p1[2], v_p2[1], v_p2[2] = x, sy, x + w, sy + H
        DL.AddRectFilled(dl, v_p1, v_p2, bg, 2)
        if fr ~= nil then DL.AddRect(dl, v_p1, v_p2, fr, 2) end
        local tx = x0
        if at ~= '' then
            theme.text_outlined(dl, tx, sy + pad, imgui.GetColorU32(theme.JOB_F4[a] or theme.TXT_LABEL), at)
            tx = tx + imgui.CalcTextSize(at)
            if st ~= '' then
                theme.text_outlined(dl, tx, sy + pad, imgui.GetColorU32(theme.TXT_LABEL), '/')
                tx = tx + slash
                theme.text_outlined(dl, tx, sy + pad, imgui.GetColorU32(theme.JOB_F4[s] or theme.TXT_LABEL), st)
                tx = tx + imgui.CalcTextSize(st)
            end
            tx = tx + theme.px(4)
        end
        if roles then
            for _, r in ipairs(roles) do
                G.p[1], G.p[2] = tx, sy + pad
                imgui.SetCursorScreenPos(G.p)
                C.sb_role_icon(r)
                -- (this window takes no mouse, so the sign's own hover never fires)
                if ui.mouse_x ~= nil and ui.mouse_x >= tx and ui.mouse_x < tx + ih and ui.mouse_y >= sy and ui.mouse_y < sy + H then
                    imgui.SetTooltip(r[1])
                end
                tx = tx + ih + theme.px(3)
            end
        end
        C.sb_btn(dl, b, 'Bags')
        local u, m = C.sb_inv()
        if m > 0 then C.sb_fill(dl, b, u / m) end
    end
    imgui.End()
    imgui.PopStyleVar(2)
    theme.font_pop(fp)
    C.click_zone(b.x, b.y, b.w, b.h, '##meebui_gridbags', C.sb_bags, C.sb_bags_tip)
end

-- Focus target (Target bar > Debuffs > Focus target: cfg.split_focus, off by default): one player or mob you pick with
-- /mui focus (your target, or a name), on a panel of its own like the target bar's: HP, name, distance, the mob's
-- debuffs. Kept by server id for this session only (not saved). Out of range or gone: its name, greyed.
C.F = { cache = {}, gone = { is_self = true, is_real_npc = true, raw_name = '', display_name = '' }, idx = 0, scan = 0 }
-- the entity index of server id sid: last frame's if it still is, else a scan (at most once a second)
function C.focus_idx(entity, now)
    local F = C.F
    if F.idx ~= 0 and (entity:GetServerId(F.idx) or 0) == F.sid then return F.idx end
    F.idx = 0
    if now - F.scan < 1 then return 0 end
    F.scan = now
    -- a mob / NPC's index is its server id's low 12 bits; players need the scan
    local guess = bit.band(F.sid, 0xFFF)
    if guess < 2304 and (entity:GetServerId(guess) or 0) == F.sid then F.idx = guess; return guess end
    for i = 0, 2303 do
        if (entity:GetServerId(i) or 0) == F.sid then F.idx = i; return i end
    end
    return 0
end
-- /mui focus [clear | name]: returns the chat line
function M.focus(arg)
    local F = C.F
    if cfg.focus_on ~= true then
        return 'Focus target is off: turn it on in Settings > Target bar > Focus.'
    end
    local entity, targ = mgr.entity, mgr.targ
    if not entity then return 'No target data yet.' end
    -- (addon commands get no <t> filled in: <t> / t mean your target, as no name does)
    if arg == '<t>' or arg == 't' or arg == '<bt>' then arg = nil end
    if arg == 'clear' or arg == 'off' then
        F.sid, F.idx = nil, 0
        return 'Focus target cleared.'
    end
    local idx = 0
    if arg and arg ~= '' then
        -- by name: the nearest one with it (case does not matter)
        local want, best = arg:lower(), nil
        for i = 0, 2303 do
            local nm = entity:GetName(i)
            if nm and nm:lower() == want and (entity:GetServerId(i) or 0) ~= 0 then
                local d = entity:GetDistance(i) or 0
                if not best or d < best then best, idx = d, i end
            end
        end
        if idx == 0 then return 'Nothing called ' .. arg .. ' in range to focus.' end
    elseif targ then
        idx = targ:GetTargetIndex(0) -- (while picking: the pick, else your target)
        if idx == 0 then return 'Target someone first, or /mui focus <name>.' end
    end
    local sid = entity:GetServerId(idx) or 0
    if sid == 0 then return 'That target has no id to follow.' end
    if F.sid == sid and not (arg and arg ~= '') then
        F.sid, F.idx = nil, 0
        return 'Focus target cleared.'
    end
    F.sid, F.idx, F.name = sid, idx, entity:GetName(idx) or '?'
    F.zone = mgr.party and mgr.party:GetMemberZone(0) or nil
    F.last_hpp, F.is_mob = nil, nil
    F.cache = {}
    return 'Focus target: ' .. F.name .. '. Right click its panel (or /mui focus clear) to drop it.'
end
-- settings open on the Target bar page with no focus picked: a sample one (dev 12-18: couldn't see the focus panel there)
C.FOCUS_SAMPLE = { raw_name = 'Sample Focus', display_name = 'Sample Focus', is_mob = false, is_pc = true, is_npc = false,
    is_real_npc = false, is_self = false, sid = C.FOCUS_SID, dist_str = '8.0' }
-- inside: it sits in the target bar's stack, which goes down (down) or up; nil: on its own place
function C.draw_focus(fx, fy, inside, down)
    local F, entity = C.F, mgr.entity
    if not entity then return end
    local sample = C.prev and not C.focus_live()
    local idx = sample and 0 or C.focus_idx(entity, os.clock())
    local data = (idx ~= 0) and parse_target_data(idx, F.cache, false, entity, mgr.targ) or nil
    if sample then
        data = C.FOCUS_SAMPLE
        data.name_color, data.dist_color = C.PC_PARTY, C.DIST_NEAR
        if data.hp_pct ~= 82 then apply_hp(data, 82) end
    elseif data then
        if cfg.show_distance or cfg.show_height then refresh_pos(data, idx, entity) end
        F.last_hpp, F.is_mob = data.hp_pct, data.is_mob
    else
        -- out of range: a party / alliance member's HP from the party list (zone-wide); a mob's as last seen (the
        -- server sends a mob's HP only while it is near you; wide scan tracking sends no HP: XiPackets 0x00F4 / 0x00F5)
        local g, pt, hpp, mate = F.gone, mgr.party, nil, false
        if pt then
            for i = 0, 17 do
                if pt:GetMemberServerId(i) == F.sid and pt:GetMemberIsActive(i) ~= 0 then
                    if pt:GetMemberZone(i) == F.zone then hpp, mate = pt:GetMemberHPPercent(i) or 0, true end
                    break
                end
            end
        end
        if hpp == nil then hpp = F.last_hpp end
        local state = mate and 1 or (hpp and 2 or 3)
        if g.raw_name ~= F.name or g.state ~= state then
            g.raw_name, g.state = F.name, state
            g.display_name = (state == 1) and F.name or (F.name .. ((state == 2) and ' (last seen)' or ' (not in range)'))
        end
        g.is_real_npc = (hpp == nil)
        g.is_mob, g.is_pc, g.sid = F.is_mob == true, F.is_mob ~= true, F.sid
        g.name_color = mate and C.PC_PARTY or C.DEAD_TXT
        if hpp and g.hp_pct ~= hpp then apply_hp(g, hpp) end
        data = g
    end
    -- its windows as the target bar's, in the same order and on the same settings (C.rows, C.act_place)
    local mob = data ~= F.gone and not sample and data.is_mob and data.sid ~= nil
    local prop, step, left, amt, ago, ws, fold
    if mob and cfg.show_sc ~= false then prop, step, left = mobmarks.sc(data.sid) end
    if mob and cfg.show_absorb ~= false then amt, ago, ws = ab.get(data.sid) end
    if amt and prop and cfg.fold_events == true then fold, amt = C.ab_short(amt, ago, ws), nil end
    if not inside then   -- on its own place: up or down as the target bar's stack (Layout > Stack; Auto: by the room above)
        local mode = cfg.stack or 'auto'
        down = (mode == 'down') or (mode == 'auto'
            and fy < rcache.h_sc_focus + rcache.h_debuff_focus + 2 * DEBUFF_GAP + (amt and rcache.h_absorb_focus or 0))
    end
    local s, has_db = C.FS, data ~= F.gone
    local below = (cfg.debuffs_below == true) or down
    s.x, s.w, s.top, s.y, s.low, s.down, s.inside = fx, rcache.bw, fy, fy, 0, down, inside
    local ju, jd = rcache.join_up, rcache.join_dn
    rcache.join_up, rcache.join_dn = 0, 0
    if has_db then rcache.join_up, rcache.join_dn = C.rows_join(s, data, below, prop) end
    F.act_pend = nil
    local h = draw_bar(data, '##thud_focus', fx, fy, rcache.bh, true, false, nil, rcache.bw, cfg.show_distance,
        cfg.show_height)
    rcache.join_up, rcache.join_dn = ju, jd
    if h and h > 0 then rcache.h_focus = h end
    if not sample then C.focus_click(idx ~= 0) end
    s.h = rcache.h_focus or 32
    if has_db then C.rows(s, data, false, below, prop, step, left, fold, ws) end
    if not sample and not (has_db and C.db_row(data)) and C.focus_pbuffs(fx, fy + s.h + s.low) then
        s.low = s.low + (rcache.h_focus_b or 0)
    end
    s.dy = fy + s.h + s.low + ((s.low > 0) and DEBUFF_GAP or 0)
    local top = (s.y < fy) and (s.y + DEBUFF_GAP) or fy   -- the highest thing drawn
    if amt then
        local ay = SL.slot(rcache.h_absorb_focus, s)
        local ah = ab.draw(fx, ay, amt, ago, ws, data, false, '##thud_absorb_focus')
        if ah and ah > 0 then rcache.h_absorb_focus = ah end
        SL.advance(rcache.h_absorb_focus, s)
        if not down then top = ay end
    end
    -- how far it goes over / under the panel, for its slot in the target bar's stack (C.own_h); strip: the action
    -- strip's part, left out of Auto's up / down choice (C.stack_h) so the stack doesn't flip for one action
    F.strip = 0
    local q = F.act_pend
    F.act_pend = nil
    if q then
        local under = fy + s.h + s.low + DEBUFF_GAP
        local ay = C.act_place(q, s, under, 'focus')
        F.strip = C.act_pop_h() + DEBUFF_GAP
        if ay < fy then top = math.min(top, ay) elseif not down then s.low = s.low + F.strip end
    end
    F.up, F.dn = fy - top, down and (s.dy - fy - s.h) or s.low
end
-- A party member in focus: their buffs and debuffs under the panel, as the party list has them (0x0076, your own
-- party only; times where the party list knows them). Debuffs first, then buffs, one line, smaller to fit.
C.PB = { d = {}, b = {} }
function C.pb_fill(out, ids, keys, sid, P, now)
    local n = 0
    for i = 1, #ids do
        n = n + 1
        local r = out[n] or {}
        out[n] = r
        r.id = ids[i]
        local left = P.buff_left(sid, ids[i], keys and keys[i] or 1)
        r.endt = left and (now + left) or nil
        r.full = nil
    end
    for i = #out, n + 1, -1 do out[i] = nil end
    return n
end
function C.focus_pbuffs(fx, fy)
    if cfg.focus_buffs == false then return false end
    local P = package.loaded['modules/party']
    if type(P) ~= 'table' or not P.member_buffs then return false end
    local sb = P.member_buffs(C.F.sid)
    if not sb then return false end
    timers_mod = timers_mod or require('modules/timers')
    local now = os.clock()
    local nd = C.pb_fill(C.PB.d, sb.d or {}, sb.dk, C.F.sid, P, now)
    local nb = C.pb_fill(C.PB.b, sb.b or {}, sb.bk, C.F.sid, P, now)
    if nd + nb == 0 then return false end
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, DEBUFF_PAD)
    local opened, dl, win_h = begin_panel('##thud_focus_b', fx, fy, C.PANEL_BG, nil)
    if opened then
        crumb.sub('target bar: focus buffs')
        local size, w = rcache.icon or 18, rcache.bw
        local times = cfg.debuff_times ~= false
        imgui.SetCursorPosX(imgui.GetCursorPosX() + rcache.bar_dx - DEBUFF_PAD[1])
        local x0, y0 = imgui.GetCursorScreenPos()
        v_size[1], v_size[2] = w, timers_mod.self_row_h(nd + nb, w, size, times)
        imgui.Dummy(v_size)
        if dl then
            local g = theme.px(10)
            local dw = (nd > 0) and math.min(w, timers_mod.self_w(nd, size, times)) or 0
            if nb > 0 and nd > 0 then dw = math.min(dw, math.floor(w * 0.4)) end
            if nd > 0 then timers_mod.draw_self_row(dl, C.PB.d, x0, y0, dw, size, times, 'd') end
            if nb > 0 then
                local bx = x0 + ((nd > 0) and (dw + g) or 0)
                timers_mod.draw_self_row(dl, C.PB.b, bx, y0, w - (bx - x0), size, times, 'b')
            end
        end
        crumb.back()
    end
    imgui.End()
    imgui.PopStyleVar(1)
    if win_h and win_h > 0 then rcache.h_focus_b = win_h end
    return true
end
-- Click the focus panel: target it ('/target <server id>', as the party list's click to target and XIUI's). An
-- invisible button over the panel while the mouse is on it takes the click from the game; none in Move windows.
C.FC = { pos = { 0, 0 }, size = { 0, 0 }, zero = { 0, 0 } }
C.FC.flags = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoMove,
    ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav,
    ImGuiWindowFlags_NoBringToFrontOnFocus)
-- (live: it is in range, a left click targets it; a right click drops the focus, in range or not)
function C.focus_click(live)
    if snap.all or ui.mouse_x == nil then return end
    local r = snap.rect(SNAP_ID['##thud_focus'])
    if r == nil then return end
    local mx, my = ui.mouse_x, ui.mouse_y
    if mx < r.x or my < r.y or mx >= r.x + r.w or my >= r.y + r.h then return end
    local FC = C.FC
    FC.pos[1], FC.pos[2], FC.size[1], FC.size[2] = r.x, r.y, r.w, r.h
    imgui.SetNextWindowPos(FC.pos, ImGuiCond_Always)
    imgui.SetNextWindowSize(FC.size, ImGuiCond_Always)
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, FC.zero)
    if imgui.Begin('##thud_focus_click', true, FC.flags) then
        if imgui.InvisibleButton('##thud_fc', FC.size) and live and C.F.sid then
            AshitaCore:GetChatManager():QueueCommand(-1, '/target ' .. tostring(C.F.sid))
        end
        if imgui.IsItemHovered() then
            imgui.SetTooltip(live and 'Click: target it. Right click: stop focusing it.' or 'Right click: stop focusing it.')
            if imgui.IsMouseClicked(1) then C.F.drop = true end   -- (C.focus_live, next frame: this one still draws it)
        end
    end
    imgui.End()
    imgui.PopStyleVar(1)
end
-- A click spot over something drawn (the self bar's mascot): an invisible button window while the mouse is on it, so
-- the click is ours and not the game's; none in Move windows. cmd runs on a click, tip shows on hover.
C.CZ = { pos = { 0, 0 }, size = { 0, 0 } }
function C.click_zone(x, y, w, h, id, cmd, tip)
    if snap.all or ui.mouse_x == nil then return end
    local mx, my = ui.mouse_x, ui.mouse_y
    if mx < x or my < y or mx >= x + w or my >= y + h then return end
    local Z = C.CZ
    Z.pos[1], Z.pos[2], Z.size[1], Z.size[2] = x, y, w, h
    imgui.SetNextWindowPos(Z.pos, ImGuiCond_Always)
    imgui.SetNextWindowSize(Z.size, ImGuiCond_Always)
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, C.FC.zero)
    if imgui.Begin(id, true, C.FC.flags) then
        if imgui.InvisibleButton(id .. '_b', Z.size) then
            if type(cmd) == 'function' then cmd() else AshitaCore:GetChatManager():QueueCommand(-1, cmd) end
        end
        if tip and imgui.IsItemHovered() then
            if type(tip) == 'function' then tip() else imgui.SetTooltip(tip) end
        end
    end
    imgui.End()
    imgui.PopStyleVar(1)
end
-- the focus target, dropped once you are in another zone
function C.focus_live()
    local F = C.F
    if F.drop then F.drop, F.sid, F.idx = nil, nil, 0 end
    if F.sid == nil then return false end
    local z = mgr.party and mgr.party:GetMemberZone(0) or 0
    if z ~= 0 and F.zone ~= nil and z ~= F.zone then F.sid, F.idx, F.zone = nil, 0, nil; return false end
    return true
end
-- on this frame: the self bar (Panels > Self bar) / focus target (Panels > Focus target, and one picked)
function C.shown(k)
    if k == 'selfbar' then return cfg.selfbar_on == true end
    if k == 'focus' then return cfg.focus_on == true and (C.focus_live() or C.prev == true) end
    return true
end
-- each one's height in the stack: the self bar with your box under it, the focus panel with all that sits on it
function C.own_h(k)
    if k == 'selfbar' then
        return (rcache.h_selfbar or 40) + ((SELF_L.b or SELF_L.d or SELF_L.r) and rcache.h_selfj or 0)
    end
    return (C.F.up or 0) + (rcache.h_focus or 32) + (C.F.dn or 0)
end
C.OWN = { 'selfbar', 'focus' }
-- the self bar in the stack: under the target panel (render), not in the extra panels' stack
function C.under() return C.shown('selfbar') and not split_on('selfbar') end
function C.stack_h()
    local h = 0
    for _, k in ipairs(C.OWN) do
        if C.shown(k) and not split_on(k) and k ~= 'selfbar' then h = h + C.own_h(k) + DEBUFF_GAP - (C.F.strip or 0) end
    end
    return h
end
C.DRAW_OWN = { selfbar = function (x, y) return C.draw_selfbar(x, y) end, focus = function (x, y, inside, down) return C.draw_focus(x, y, inside, down) end }
function C.stack_own(px)
    for _, k in ipairs(C.OWN) do
        if C.shown(k) then
            if split_on(k) then
                local sx, sy = split_pos(k)
                push_w(k)
                C.DRAW_OWN[k](sx, sy)
                pop_w()
            elseif k ~= 'selfbar' then
                local h = C.own_h(k) + DEBUFF_GAP
                local y = SL.slot(h)
                C.DRAW_OWN[k](px, SL.down and (y + DEBUFF_GAP) or (y + (C.F.up or 0)), true, SL.down)
                SL.advance(h)
            end
        end
    end
end

function M.render(preview, odyssey)
    if not is_game_active() then return end
    C.act_pend = nil -- (a strip left by a frame that ended early)
    C.prev = (preview == true) or (M.test == true) or (snap.all == true)
    pop_w() -- a detached panel's width left swapped in by an error last frame

    local now = os.clock()
    local dt  = now - cast_state.last_present
    if dt < 0 then dt = 0 elseif dt > 0.1 then dt = 0.1 end
    cast_state.last_present = now
    local px  = cfg.pos_x
    local bw  = rcache.bw
    local bh  = rcache.bh

    -- Slow tick: ability recast peaks, and the mount timer armed on the Mount status (buff 252) 0->1 edge.
    if now - mount.chk >= mount.interval then
        mount.chk = now
        if mgr.recast then sample_recast_peaks(mgr.recast) end
        local mpl = mgr.player
        if mpl and mpl:GetIsZoning() == 0 then
            local is_mounted = false
            local buffs = mpl:GetBuffs()
            if buffs then
                -- (a counted loop: pairs is a bytecode moonjit can't compile, so every 0.2 s it started a trace
                -- that aborted, 155 times in 20 s in MeebUI's old perf timer. 0 to 32 covers 0- or 1-based, as party.lua)
                for i = 0, 32 do
                    if buffs[i] == 252 then
                        is_mounted = true
                        break
                    end
                end
            end
            local cur = is_mounted and 1 or 0
            if cur ~= 0 and mount.id == 0 then
                mount.cd_until = now + mount.recast
            end
            mount.id = cur
        end
    end

    local disp_frac = update_cast(now, dt)

    local has_cast = cast_state.name ~= ''
    local targ     = mgr.targ
    local entity   = mgr.entity

    if targ and entity then
        -- Ashita libs/ffxi/targets.lua: while sub-targeting, slot 0 is the pick (<st>) and slot 1 the held <t>.
        -- Main panel = held <t>, sub panel = the <st> pick.
        local sub_raw         = targ:GetIsSubTargetActive()
        local main_idx        = (sub_raw ~= 0) and targ:GetTargetIndex(1) or targ:GetTargetIndex(0)
        local current_sub_idx = (sub_raw ~= 0) and targ:GetTargetIndex(0) or 0
        -- hotbar <st> macro: '(action)' on the target line while the pick is up (its sub-target, or with no target
        -- held only its flags: modules/hotbar.lua's ST); gone when it closes, or 3 s if it never opened
        if st_pending ~= nil then
            local f = targ:GetSubTargetFlags() or 0
            if (sub_raw ~= 0) or (f ~= 0 and f == st_pending.flags) then st_pending.seen = true
            elseif st_pending.seen or now - st_pending.t > 3 then
                st_pending, last_menu_update = nil, 0
            end
        end
        C.item_pick_step(targ, sub_raw, now)
        local sub_idx
        if sub_raw ~= 0 and current_sub_idx ~= 0 then
            sub_target_persistence = current_sub_idx
            sub_target_expires     = now + 2.0
        end
        local self_pick = rcache.self_pick
        if self_pick ~= nil and now - self_pick.t > 25 then self_pick, rcache.self_pick = nil, nil end
        if self_pick ~= nil and sub_raw == 0 then
            sub_idx = (mgr.party and mgr.party:GetMemberTargetIndex(0)) or 0
        elseif sub_raw == 0 and C.st_self() then   -- the party cursor on you, your row hidden: you as the pick
            sub_idx = (mgr.party and mgr.party:GetMemberTargetIndex(0)) or 0
        elseif now < sub_target_expires then
            sub_idx = sub_target_persistence
        else
            sub_idx                = 0
            sub_target_persistence = 0
        end

        if (now - last_logic_update > UPDATE_INTERVAL)
        or (main_idx ~= last_main_idx)
        or (sub_idx  ~= last_sub_idx) then
            last_logic_update = now
            last_main_idx     = main_idx
            last_sub_idx      = sub_idx
            refresh_party_cache(now)

            crumb.sub('target bar: menu help read')
            local raw_text = GetMenuHelpText()
            crumb.back()
            if raw_text ~= last_raw_menu_text then
                last_raw_menu_text = raw_text
                -- no letter or digit (spaces, control bytes): nothing to show, not an empty '( )'
                if not string.find(raw_text, '%w') then
                    last_menu_text = ''
                else
                    last_menu_text = is_excluded_text(string.lower(raw_text))
                        and '' or ('(' .. raw_text .. ')')
                end
            end

            main_data = (main_idx ~= 0)
                and parse_target_data(main_idx, main_target_cache, false, entity, targ) or nil
            if main_data == nil and main_idx == 0 and targ:GetIsActive(0) ~= 0 then
                main_data = window_target(targ)
            end

            sub_data  = (sub_idx ~= 0)
                and parse_target_data(sub_idx, sub_target_cache, true, entity, targ) or nil

            local party = mgr.party
            local self_idx = party and party:GetMemberTargetIndex(0) or 0
            local pet_idx  = (cfg.show_pet and self_idx ~= 0)
                and (entity:GetPetTargetIndex(self_idx) or 0) or 0
            pet.data = (pet_idx ~= 0) and pet.parse(pet_idx, pet.cache, entity) or nil
            pet.idx  = pet_idx
        end

        if cfg.show_distance or cfg.show_height then
            refresh_pos(main_data, main_idx, entity)
            refresh_pos(sub_data,  sub_idx,  entity)
            refresh_pos(pet.data,  pet.idx,  entity)
        end
    else
        main_data = nil
        sub_data  = nil
        pet.data  = nil
    end
    -- settings open on Target bar with nothing targeted: a sample mob with debuffs, to see the look
    -- Test mode: the sample mob in place of the target, and sample debuffs on your row
    local test = M.testing(preview)
    if test or (preview and main_data == nil) then main_data = preview_mob(odyssey, test) end
    -- Its nameplate shows your target (bar_offplate): no target panel, only its skillchain window, in the panel's place.
    -- (a local from here on: main_data itself is kept between reads)
    local on_plate = cfg.bar_offplate == true and not C.prev and C.plate_shows(main_data) and main_data or nil
    local main_data = (on_plate == nil) and main_data or nil
    -- the target is off the screen and this panel stands in for its plate: marked as your own targeted plate is (begin_panel)
    C.away = cfg.bar_offplate == true and not C.prev and main_data ~= nil and not test and C.plates.on()
        and (main_data.sid == nil or C.plates.away(main_data.sid))

    -- Panels stack from pos_y: the target panel at pos_y, the extra panels (pet, sub-target, cast, JA, menu) above it
    -- ('up') or under it ('down'). 'auto' stacks down when the tallest stack would not fit above the bar, so a bar near
    -- the top of the screen keeps them on screen. Up: with cfg.debuffs_below the main debuff
    -- row goes under the target panel instead of above. Down: every debuff row goes under its panel, and the extra
    -- panels start under the target panel, its debuff row and the docked AAEV chart.
    local below = cfg.debuffs_below
    local extras = not cfg.single_bar
    -- Absorb-TP row: while your target has one (Single bar too: like the debuff row, it is about the mob).
    local ab_amount, ab_ago, ab_ws
    if cfg.show_absorb ~= false and main_data then ab_amount, ab_ago, ab_ws = ab.get(main_data.sid) end
    ab.fold_s = nil
    if ab_amount and cfg.fold_events == true and C.sc_open(main_data) then
        ab.fold_s, ab.fold_ws = C.ab_short(ab_amount, ab_ago, ab_ws), ab_ws
        ab_amount = nil
    end
    -- Odyssey resistances: while your target is a Nostos / Agon mob (modules/sheol.lua; Single bar too).
    local sheol_row = (cfg.show_sheol ~= false and main_data and main_data.is_mob) and ab.sheol(main_data.raw_name) or nil
    local main_blue = false
    local self_h = self_list(preview, test) -- your rows on the target bar (Timers > Show as), 0: none
    if cfg.selfbar_on == true then self_h = 0 end -- (in the self bar instead: C.draw_selfbar)
    -- a window attached under the bar (the hotbar) stays put: the bar sits on it, bottom edge pinned (snap.pin)
    do -- (its drag handle goes along)
        local pin = snap.pin('bar')
        if pin then cfg.pos_y = cfg.pos_y + pin; force_handle = true end
        -- each detached panel the same on the window it was let go on (dev 12-22: a detached self bar stayed up when
        -- the hotbar under it hid on idle; it drops into its room now, and goes back up when it shows)
        for i = 1, #SPLIT do
            local k = SPLIT[i]
            if split_on(k) then
                local p = snap.pin('bar_' .. k)
                if k == 'selfbar' and C.SB.dy then   -- your box takes a line more or less this frame
                    if snap.pinned('bar_selfbar') then p = (p or 0) - C.SB.dy end
                    C.SB.dy = nil
                end
                if p then cfg[k .. '_y'] = (tonumber(cfg[k .. '_y']) or cfg.pos_y) + p; force_handle = true end
            end
        end
    end
    local mode = cfg.stack or 'auto'
    local down = (mode == 'down')
    if mode == 'auto' then
        -- detached panels are not in the stack. Written out, not a local function: making a closure here each frame
        -- was garbage and a bytecode the JIT can't compile (abort error 7 here in MeebUI's old perf timer).
        local tallest = rcache.h_sc + DEBUFF_GAP + rcache.h_debuff + DEBUFF_GAP + (split_on('pet') and 0 or pet.bar_h)
            + (split_on('sub') and 0 or (rcache.h_sub + rcache.h_debuff_sub + DEBUFF_GAP))
            + (split_on('cast') and 0 or rcache.h_cast) + (split_on('ja') and 0 or rcache.h_ja)
            + (split_on('menu') and 0 or rcache.h_menu) + (ab_amount and rcache.h_absorb or 0)
            + (sheol_row and rcache.h_sheol or 0) + ((self_h > 0) and (self_h + DEBUFF_GAP) or 0) + C.stack_h()
            + ((rcache.strip_side == 'up' and os.clock() - (rcache.strip_at or -1) < 0.25) and (rcache.strip_h + DEBUFF_GAP) or 0)
        down = cfg.pos_y < tallest
    end
    -- Your debuffs under the target panel: the panel moves up to make room, so the block's bottom edge stays where
    -- the panel's was (a bar sitting on the hotbar stays clear of it). top0: the target panel's top this frame.
    -- self_up: your row above the target panel (Debuffs tab > Your row; Auto: the other side from the mob's row)
    local self_up = (cfg.self_side == 'above') or ((cfg.self_side == 'auto') and (below or down))
    -- One box for your rows, right under (or over) the target panel with nothing between: drawn on the panel's own
    -- plate (begin_panel join_dn / join_up), no gap, so the two read as one box.
    local self_j = (self_h > 0 and cfg.self_join ~= false and cfg.self_attach == true and main_data ~= nil)
    if self_j then
        local mob_side_up = not (below or down)
        if C.db_row(main_data) and (mob_side_up == (self_up and true or false)) then self_j = false end
        if self_up and down then self_j = false end
    end
    rcache.lift = (self_h > 0 and not (self_up or down)) and (self_h - (self_j and DEBUFF_GAP or 0)) or 0
    if C.under() and not down then rcache.lift = rcache.lift + C.own_h('selfbar') + DEBUFF_GAP end
    if sheol_row and cfg.sheol_join ~= false and not down then rcache.lift = rcache.lift + rcache.h_sheol end
    local top0 = cfg.pos_y - rcache.lift
    local y = top0
    rcache.h_below = 0
    -- the game's menu hint, else a hotbar <st> macro's action while its pick is up
    local menu_shown = last_menu_text
    if menu_shown == '' and st_pending ~= nil and st_pending.seen then menu_shown = '(' .. st_pending.name .. ')' end
    if rcache.self_pick ~= nil then menu_shown = '(' .. rcache.self_pick.name .. ')' end
    if rcache.pick_name ~= nil then menu_shown = '(' .. rcache.pick_name .. ')' end
    if menu_shown == '' and C.item_pick ~= nil then menu_shown = '(' .. C.item_pick .. ')' end

    -- the pick is the held target (an item's pick opens on you while you target yourself): one panel, the main one
    -- A pick on the held mob (Switch Target, an offensive spell) keeps both panels, as the game's own (dev 12-17 01:47).
    local sub_shown = sub_data
    local okp, pk = false, 0
    if mgr.targ ~= nil then okp, pk = pcall(mgr.targ.GetIsSubTargetActive, mgr.targ) end
    local picking = okp and (pk or 0) ~= 0
    if sub_shown and main_data and sub_shown.sid == main_data.sid and not (picking and main_data.is_mob) then sub_shown = nil end

    if main_data then
        -- Blue = the target being picked: the sub panel while sub-targeting, else main when a target menu is up.
        local force_blue = (sub_shown == nil or not extras) and (menu_shown ~= '')
        main_blue = force_blue
        -- A non-mob NPC's panel has no HP bar row: drawn that much lower, so its bottom edge stays where a mob
        -- panel's is (no gap under it). rcache.npc_pad = that row's height, from the last NPC panel drawn.
        if main_data.is_real_npc then y = y + (rcache.npc_pad or 0) end
        local prop, step, left
        if main_data.is_mob and cfg.show_sc ~= false then prop, step, left = mobmarks.sc(main_data.sid) end
        -- One box: the mob's debuff row right against the panel (C.rows_join)
        local s = C.TS
        s.x, s.w, s.top, s.y, s.down = px, bw, top0, y, down
        rcache.join_up, rcache.join_dn = C.rows_join(s, main_data, below or down, prop)
        -- the skillchain panel goes on the same side as your box: it sits between, so no join
        if self_j and prop then
            if C.sc_up(s) == (self_up and true or false) then self_j = false end
        end
        if self_j then
            if self_up then rcache.join_up = rcache.join_up + rcache.h_selfj
            else rcache.join_dn = rcache.join_dn + rcache.h_selfj end
        end
        if sheol_row and cfg.sheol_join ~= false then rcache.join_dn = rcache.join_dn + rcache.h_sheol end
        local mh, npc_pad = draw_bar(main_data, '##thud_main', px, y,
            bh, false, force_blue, menu_shown, bw, cfg.show_distance, cfg.show_height)
        if npc_pad and npc_pad > 0 then rcache.npc_pad = npc_pad end
        if mh and mh > 0 then rcache.h_main, rcache.h_main_ok = mh + npc_pad, true end
        -- Odyssey resistances right under the mob's bar, on the panel's plate (join_dn above)
        if sheol_row and cfg.sheol_join ~= false then
            rcache.h_sheol = ab.sheol_draw(px, top0 + rcache.h_main, sheol_row, main_data, force_blue, true) or rcache.h_sheol
            rcache.h_below = rcache.h_below + rcache.h_sheol
        end
        -- Skillchain burst window, then the mob's debuff row (C.rows, the focus target's too)
        s.h, s.low = rcache.h_main, rcache.h_below
        C.rows(s, main_data, force_blue, below or down, prop, step, left, ab.fold_s, ab.fold_ws)
        y, rcache.h_below = s.y, s.low
    end

    if on_plate and on_plate.is_mob and not on_plate.dead and cfg.show_sc ~= false then
        local prop, step, left = mobmarks.sc(on_plate.sid)
        if prop then
            local s = C.TS
            local sh = rcache[s.h_sc] or 0
            local sy = down and top0 or (top0 + rcache.h_main - sh)
            rcache[s.h_sc] = draw_sc_panel(s.sc, px, sy, bw, prop, step, left) or sh
            if not down then y = sy - DEBUFF_GAP end
        end
    end

    -- Your debuffs: above or below the target panel (self_up), past the mob's row when it is on the same side, a
    -- gap from it; with nothing targeted in the same slot. Above while stacking down with no room above (a bar at
    -- the screen's top): under it instead, after the mob's row.
    -- Buffs nearest the panel, then debuffs, then recasts, on the one side.
    if self_h > 0 then
        local sy = (y >= top0) and (y - DEBUFF_GAP) or y -- (y >= top0: nothing above it yet)
        if cfg.self_join ~= false then
            if self_j and self_up then
                sy = y - rcache.h_selfj -- (y: the panel's top, nothing over it)
                draw_self_box(px, sy, true)
                y = sy - DEBUFF_GAP
            elseif self_j then
                draw_self_box(px, top0 + rcache.h_main + rcache.h_below, true)
                rcache.h_below = rcache.h_below + rcache.h_selfj
            elseif self_up and not (down and sy - (self_h - DEBUFF_GAP) < 0) then
                sy = sy - rcache.h_selfj
                draw_self_box(px, sy)
                y = sy - DEBUFF_GAP
            else
                draw_self_box(px, top0 + rcache.h_main + rcache.h_below + DEBUFF_GAP)
                rcache.h_below = rcache.h_below + DEBUFF_GAP + rcache.h_selfj
            end
        elseif self_up and not (down and sy - (self_h - DEBUFF_GAP) < 0) then
            for i = 1, #SELF_ROWS do
                local e = SELF_ROWS[i]
                local l = SELF_L[e.k]
                if l then
                    sy = sy - rcache[e.h]
                    draw_self_row(e, l, px, sy)
                    y = sy - DEBUFF_GAP
                    sy = y
                end
            end
        else
            for i = 1, #SELF_ROWS do
                local e = SELF_ROWS[i]
                local l = SELF_L[e.k]
                if l then
                    draw_self_row(e, l, px, top0 + rcache.h_main + rcache.h_below + DEBUFF_GAP)
                    rcache.h_below = rcache.h_below + DEBUFF_GAP + rcache[e.h]
                end
            end
        end
    end

    -- the self bar right under the target panel (the panel lifted to make room: so it sits where the panel did, on
    -- the hotbar, the target panel on top of it)
    if C.under() then
        C.draw_selfbar(px, top0 + rcache.h_main + rcache.h_below + DEBUFF_GAP)
        rcache.h_below = rcache.h_below + DEBUFF_GAP + C.own_h('selfbar')
    end

    -- AAEV's strip: over the panel and its rows (side 'up', the up stack goes on over it), else under them (the down
    -- stack starts under it). Up with no room over the bar: under it.
    local st_h = (os.clock() - (rcache.strip_at or -1) < 0.25) and rcache.strip_h or 0
    rcache.strip_up = nil
    if st_h > 0 and rcache.strip_side == 'up' then
        local sy = ((y >= top0) and (y - 1) or y) - st_h
        if sy >= 0 then
            rcache.strip_up = sy
            y = sy - DEBUFF_GAP
            st_h = 0
        end
    end

    -- Down: the next panel's top. Under the target panel's slot even with no target, so panels do not jump.
    -- A chart height not reported in the last 0.25 s is gone (AAEV off, hidden or undocked).
    local dock_h = (os.clock() - (rcache.dock_at or -1) < 0.25) and rcache.dock_h or 0
    if st_h > 0 then dock_h = dock_h + st_h + ((dock_h > 0) and 1 or 0) end
    local dy = top0 + rcache.h_main + rcache.h_below + ((dock_h > 0) and (dock_h + 1) or 0)
    if down and rcache.h_below > 0 then dy = dy + DEBUFF_GAP end
    -- y for the next extra panel of height h: SL.slot(h); after drawing it, SL.advance(h) moves the down stack past it.
    -- (SL, above M.render: closures made here each frame were garbage and a bytecode the JIT cannot compile.)
    -- No target panel and nothing over its slot: the up stack starts at the slot's bottom, so the menu line (a spell
    -- hovered in meeb Magic with nothing targeted) sits right on the self bar, not over an empty slot (dev 12-17 02:33Z
    -- shot: ~50 px gap; the other agent's note). The panels above move up when a target comes, as the game's own line.
    if main_data == nil and not down and y == top0 then y = top0 + rcache.h_main end
    SL.down, SL.y, SL.dy = down, y, dy

    C.stack_own(px) -- the self bar and the focus target, nearest the target panel (always up: no jumping)
    if ab_amount then
        local ah = ab.draw(px, SL.slot(rcache.h_absorb), ab_amount, ab_ago, ab_ws, main_data, main_blue)
        if ah and ah > 0 then rcache.h_absorb = ah end
        SL.advance(rcache.h_absorb)
    end

    if sheol_row and cfg.sheol_join == false then
        local sh = ab.sheol_draw(px, SL.slot(rcache.h_sheol), sheol_row, main_data, main_blue)
        if sh and sh > 0 then rcache.h_sheol = sh end
        SL.advance(rcache.h_sheol)
    end

    if extras and pet.data and split_on('pet') then
        local sx, sy = split_pos('pet')
        push_w('pet')
        pet.bar_h = draw_bar(pet.data, '##thud_pet', sx, sy,
            bh, false, false, nil, rcache.bw, cfg.show_distance, cfg.show_height) or pet.bar_h
        pop_w()
    elseif extras and pet.data then
        local py = SL.slot(pet.bar_h)
        pet.bar_h = draw_bar(pet.data, '##thud_pet', px, py,
            bh, false, false, nil, bw, cfg.show_distance, cfg.show_height) or pet.bar_h
        SL.advance(pet.bar_h)
    end

    if extras and sub_shown then
        -- same mob as the main target: its row is already on the main panel
        local sub_db = not (main_data and main_data.sid == sub_data.sid) and C.db_row(sub_data)
        if split_on('sub') then
            -- its debuff row right under it (Below the HP bar) or right above it
            local sx, sy = split_pos('sub')
            push_w('sub')
            rcache.h_sub = draw_bar(sub_data, '##thud_sub', sx, sy,
                bh, true, true, menu_shown, rcache.bw, cfg.show_distance, cfg.show_height) or rcache.h_sub
            if sub_db then
                draw_debuff_row(sub_data, sx, below and (sy + rcache.h_sub) or (sy - rcache.h_debuff_sub),
                    rcache.bw, '##thud_debuff_sub', 'h_debuff_sub', true)
            end
            pop_w()
        elseif down then
            rcache.h_sub = draw_bar(sub_data, '##thud_sub', px, SL.dy,
                bh, true, true, menu_shown, bw, cfg.show_distance, cfg.show_height) or rcache.h_sub
            SL.dy = SL.dy + rcache.h_sub
            if sub_db then
                draw_debuff_row(sub_data, px, SL.dy, bw, '##thud_debuff_sub', 'h_debuff_sub', true)
                SL.dy = SL.dy + rcache.h_debuff_sub + DEBUFF_GAP
            end
        else
            local db_top
            if sub_db and below then -- row first (under the sub panel), gap below it
                SL.y = SL.y - DEBUFF_GAP - rcache.h_debuff_sub
                db_top = SL.y
            end
            SL.y = SL.y - rcache.h_sub
            rcache.h_sub = draw_bar(sub_data, '##thud_sub', px, SL.y,
                bh, true, true, menu_shown, bw, cfg.show_distance, cfg.show_height) or rcache.h_sub
            if sub_db then
                if not below then
                    SL.y = SL.y - rcache.h_debuff_sub
                    db_top = SL.y
                    SL.y = SL.y - DEBUFF_GAP
                end
                draw_debuff_row(sub_data, px, db_top, bw, '##thud_debuff_sub', 'h_debuff_sub', true)
            end
        end
    end

    -- Also at 100% before the server's finish arrives, so the bar does not blink out.
    if extras and has_cast and (cast_state.done_at > 0 or disp_frac > 0) and not C.actbar_on() then
        local frac = (cast_state.done_at > 0) and cast_state.done_frac or cast_state.render_frac
        if split_on('cast') then
            local sx, sy = split_pos('cast')
            push_w('cast')
            rcache.h_cast = draw_cast_bar(frac, sx, sy, rcache.bw) or rcache.h_cast
            pop_w()
        else
            local cy = SL.slot(rcache.h_cast)
            rcache.h_cast = draw_cast_bar(frac, px, cy, bw) or rcache.h_cast
            SL.advance(rcache.h_cast)
        end
    end

    if extras and cfg.show_jabar and now < ja_state.expires and not C.actbar_on() then
        if split_on('ja') then
            local sx, sy = split_pos('ja')
            push_w('ja')
            rcache.h_ja = draw_ja_bar(sx, sy) or rcache.h_ja
            pop_w()
        else
            local jy = SL.slot(rcache.h_ja)
            rcache.h_ja = draw_ja_bar(px, jy) or rcache.h_ja
            SL.advance(rcache.h_ja)
        end
    end

    if extras and cfg.show_menuinfo then
        if now - last_menu_update > MENU_UPDATE then
            last_menu_update = now
            rebuild_menu_info()
        end
        if menu_cache.active then -- (while a list entry is hovered)
            if split_on('menu') then
                local sx, sy = split_pos('menu')
                push_w('menu')
                rcache.h_menu = draw_menu_panel(sx, sy) or rcache.h_menu
                pop_w()
            else
                local my = SL.slot(rcache.h_menu)
                rcache.h_menu = draw_menu_panel(px, my) or rcache.h_menu
                SL.advance(rcache.h_menu)
            end
        end
    end

    -- the target's action strip (C.act_pop): over the whole up stack (a slot of its own, like the panels above), or
    -- under everything below the target panel
    if C.act_pend then
        local q = C.act_pend
        C.act_pend = nil
        C.act_place(q, SL, top0 + rcache.h_main + rcache.h_below + DEBUFF_GAP, 'main')
    end

    draw_drag_handles() -- (none while locked)
end

return M
