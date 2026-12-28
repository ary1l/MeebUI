--[[
* MeebUI: settings window. Every value here lives in the settings lib's
* per-character files: config/addons/meebui/<Name>_<id>/{bar,ring,aaev,settings,minimap}.lua
* (settings.lua = party list). Layout: Home (the theme's mascot, a tile per page with On / Off) opens first; a page
* fills the window, with Home, a page picker and the search box above it.
--]]

require('common');
local bit      = require('bit');
local imgui    = require('imgui');
local settings = require('settings');
local theme    = require('modules/theme');
local DL = theme.DL;
local hidegame = require('modules/hidegame');
local W        = require('modules/widgets');
local timers   = require('modules/timers');   -- recast filter list (names seen this session)
local chat     = require('chat');
local boxpick  = require('modules/boxpick');   -- which characters a copy goes to
local FP       = require('modules/fontpick');  -- the Font rows
local guifind  = require('modules/guifind');   -- the search box: where each option is
local undo     = require('modules/undo');      -- Undo / Redo (meebui.lua sets it up)
local hilite   = require('modules/hilite');    -- hover preview: a page's name outlines its part on screen
local snap     = require('modules/snap');      -- Move windows: every MeebUI window unlocked, snapping together
local chatpage = require('modules/chatpage');  -- Battle log page: the battle log's messages, filters, colours
local ffi      = require('ffi');
local d3d8     = require('d3d8');

-- the settings files a copy can take (meebui.lua ALIASES): alias, label, checkbox buffer, what is in it
local COPY_PARTS = {
    { 'spots', 'Window positions##cp_spots', { true }, 'Where every window is, its size, lock and what it is attached to: meeb '
        .. 'menus, bars, party list, minimap, meebChat, hotbars and the MeebSwap gear grid. Unticked: they keep their own.' },
    { 'bar', 'Look & target bar##cp_bar', { true }, 'bar.lua: look, panels, target bar, timers, recasts, treasure pool, '
        .. 'Sortie radar, game UI hiding, UI scale.' },
    { 'settings', 'Party list##cp_party', { true }, 'settings.lua: the party list.' },
    { 'ring', 'Rings##cp_ring', { true }, 'ring.lua: rings, cursor, GEO.' },
    { 'plates', 'Nameplates##cp_plates', { true }, 'plates.lua.' },
    { 'combatsnd', 'Combat sounds##cp_combatsnd', { true }, 'combatsnd.lua: which moments have a sound, and which one.' },
    { 'minimap', 'Minimap##cp_map', { true }, 'minimap.lua.' },
    { 'aaev', 'AAEV##cp_aaev', { true }, 'aaev.lua.' },
    { 'chatlog', 'Battle log##cp_chat', { true }, 'chatlog folder: the battle log\'s settings, filters and colours.' },
    { 'roe', 'RoE##cp_roe', { true }, 'roe.lua: RoE profiles, keep list and options.' },
    { 'vanish', 'Vanish##cp_vanish', { true }, 'vanish.lua: Vanish mode, blacklist and whitelist.' },
    { 'autojoin', 'Autojoin##cp_autojoin', { true }, 'autojoin.lua: who is joined, declined or asked.' },
    { 'tourist', 'Tourist##cp_tourist', { true }, 'tourist.lua: picture size and options.' },
    { 'hivemind', 'Hivemind##cp_hivemind', { true }, 'hivemind.lua: what is relayed and its colours.' },
    { 'goomchat', 'meebChat##cp_meebchat', { true }, 'meebchat.lua: its tabs, look and window place.' },
    { 'zonelines', 'ZoneLines##cp_zonelines', { true }, 'zonelines.lua: its options and per-line adjustments.' },
    { 'hotbar', 'Hotbar layout##cp_hotbar', { true }, 'hotbar.lua: the bars and crossbar, their places, sizes and look. '
        .. 'Each character keeps its own actions and macros.' },
};

local G = { open = { false }, page = 'home', aaev_page = 1, chat_page = 1, gc_page = 1, timers_page = 1, bar_page = 1, zl_page = 1, gu_page = 1, ring_page = 1, q = { '' }, place = { } };

local WARN = { 1.0, 0.45, 0.40, 1.0 };
local BIG  = 16384;

local function char_label()
    local name = settings.settings_path():match('([^\\]+)\\+$') or 'defaults';
    if (name == 'defaults') then return 'Not logged in: editing defaults'; end
    return (name:gsub('_%d+$', ''));   -- the folder is <Name>_<id>; the id only tells same-name characters apart
end
local function char_folder() return settings.settings_path():match('([^\\]+)\\+$') or 'defaults'; end

local function check(c, alias, label, key, hook)
    local v = { c[key] };
    if (imgui.Checkbox(label, v)) then
        c[key] = v[1];
        if (hook) then hook(key); end
        settings.save(alias);
    end
end

local function slider(c, alias, label, key, lo, hi, fmt, is_int, hook)
    local d = G.DEF and G.DEF[alias] and G.DEF[alias][key];
    local n = W.number(label, c[key], lo, hi, { int = is_int, fmt = fmt, def = (type(d) == 'number') and d or nil });
    if (n ~= nil) then
        c[key] = n;
        if (hook) then hook(key); end
        settings.save(alias);
    end
end

local function edit_int(c, defaults, label, key, lo, hi)
    local d = defaults[key];
    local n = W.number(label, c[key], lo, hi, { int = true, def = (type(d) == 'number') and d or nil });
    if (n ~= nil) then c[key] = n; end
    return n ~= nil;
end

-- defaults into c, but not the keys keep names (a table, or a function: true = keep); tables copied, so later edits
-- never change the defaults themselves
local copy = undo.copy; -- deep copy keeping metatables
local function reset(c, defaults, keep)
    local f = (type(keep) == 'function') and keep or nil;
    for k, v in pairs(defaults) do
        if (k ~= 'migrated' and k:sub(-4) ~= '_mig' and not (f and f(k) or (not f and keep and keep[k]))) then
            c[k] = copy(v);
        end
    end
end

-- Left column for row labels: the widest of these texts plus a gap.
local function label_col(...)
    local w = 0;
    for _, t in ipairs({ ... }) do
        local tw = imgui.CalcTextSize(t) or 0;
        if (tw > w) then w = tw; end
    end
    return math.max(W.col(), w + imgui.GetFontSize());   -- the same column as the number rows, on every page
end

-- Look keys live in bar.lua but belong to the Look page: Reset bar defaults leaves them alone.
local PANEL_FX = { { 'bar', 'Target bar' }, { 'hotbar', 'Hotbars' }, { 'timers', 'Timers' }, { 'party', 'Party list' }, { 'aaev', 'AAEV' }, { 'pool', 'Pool' },
    { 'sortie', 'Sortie' }, { 'minimap', 'Minimap' }, { 'gui', 'Settings windows' }, { 'goomchat', 'meebChat' },
    { 'vclock', 'meeb clock' }, { 'equip', 'meeb equipment' }, { 'cmd', 'meeb Commands' },
    { 'conq', 'meeb Conquest' } };
local LOOK_KEYS = { bar_round = true, theme = true, bar_style = true, bar_texture = true, bar_frame = true, panel_style = true,
    panel_alpha = true, ui_scale = true, panel_bg_on = true, panel_bg_col = true, panel_border = true,
    panel_border_col = true, panel_border_w = true, panel_round = true, panel_stripe = true, panel_fx_bar = true,
    panel_fx_party = true, panel_fx_hotbar = true, panel_fx_timers = true, panel_fx_aaev = true, panel_fx_pool = true, panel_fx_sortie = true,
    panel_fx_minimap = true, panel_fx_gui = true, panel_fx_goomchat = true, panel_fx_vclock = true, panel_fx_equip = true,
    panel_fx_cmd = true, panel_fx_conq = true };   -- (cmd was missing: its tick wasn't kept with the Look)
-- bar.lua's keys that other pages own (Timers, Odyssey / Sortie / Pool, Game UI page, Look): the target bar's
-- reset leaves them alone
-- Game UI's meeb menus / windows switches and the addon's other parts' on/off switches (12-17: a target bar reset
-- turned off meeb menus, Conquest, Merits and the rest)
local GAMEUI_KEYS = { native_frame = true, trade_frame = true, mode_frames = true, lift_menus = true, bag_fs = true,
    pool_hide_native = true, chatlog_on = true, roe_on = true, vanish_on = true, autojoin_on = true, tourist_on = true,
    zonelines_on = true, goomchat_on = true, hivemind_on = true, lock_all = true, migrated = true, jobset_fs = true,
    block_num5 = true, meebhide_load = true };
-- the You page's own keys that aren't timers_: the self bar and your rows on the target bar
local function you_key(k)
    return k:find('^selfbar') ~= nil or k:find('^self_') ~= nil or k:find('^debuff_self_') ~= nil or k == 'split_selfbar';
end
local function not_bar_page(k)
    return you_key(k) or LOOK_KEYS[k] or k:find('^timers_') ~= nil or k:find('^pool_') ~= nil or k:find('^sortie_') ~= nil
        or k:find('^hide_game_') ~= nil or k == 'show_pool' or k == 'show_sortie' or k == 'show_sheol'
        or k == 'show_vclock' or k:find('^vclock_') ~= nil or k:find('^equip_') ~= nil or GAMEUI_KEYS[k]
        or k:find('_replace$') ~= nil
        or k:find('^cmd_') ~= nil or k:find('^stat_') ~= nil or k:find('^items_') ~= nil or k:find('^yesno_') ~= nil
        or k:find('^choice_') ~= nil or k:find('^invite_') ~= nil or k:find('^lists?_') ~= nil or k:find('^ki_') ~= nil
        or k:find('^main_') ~= nil or k:find('^net_') ~= nil or k:find('^points_') ~= nil or k:find('^conq_') ~= nil
        or k:find('^mapw_') ~= nil or k:find('^merit_') ~= nil or k:find('^ctimer_') ~= nil or k:find('^menu_') ~= nil;
end

----------------------------------------------------------------------------------------------------
-- Target bar
----------------------------------------------------------------------------------------------------
-- Controls that belong to two pages (dev 12-27: no page or button that only sends you to another one). Each is one
-- function on the one saved setting, drawn on both. A new pointer to another page: put the control itself there instead.
local SH = { };
G.SH = SH;   -- (party.lua, goomchat.lua)
-- one tick: id: this place's own, so two on one page stay apart
function SH.tick(alias, id, key, label, tip, hook)
    local c = (G.cfg ~= nil) and G.cfg[(alias == 'minimap') and 'map' or alias] or nil;
    if (c == nil) then return; end
    check(c, alias, label .. '##sh_' .. id .. key, key, hook);
    if (tip ~= nil) then W.hover(tip); end
end
-- the game's own window that a MeebUI part replaces: hidden from that part's page (all of them: Hide game frames)
local HIDE_TIP = {
    hide_game_party = 'The game\'s own party list, on this character.', hide_game_alliance = 'The game\'s own alliance lists, on this character.',
    hide_game_target = 'The game\'s target frame, and its target arrow with it: MeebUI\'s cursor takes the arrow\'s place.',
    hide_game_status = 'Your own buffs and debuffs as the game draws them.',
    hide_game_compass = 'The game\'s compass. Unload hudbegone, UIBegone or FancyCompass if you use this.',
    hide_game_clock = 'Sends the game\'s own /clock off (switched off: /clock on). Stays hidden after MeebUI unloads.',
};
function SH.offplate(id)
    SH.tick('bar', id, 'bar_offplate', 'Target bar only when the nameplate is out of view', 'Off screen, behind you or out of nameplate range. '
        .. 'While the nameplate shows, only the skillchain window stays in the target bar\'s place.');
end
function SH.hide(id, key, label) SH.tick('bar', id, key, label, HIDE_TIP[key]); end
-- the mob's and your rows' icons on the target bar: one size for both
function SH.row_icons(c)
    slider(c, 'bar', 'Icon size##thud_dbsz', 'debuff_icon', 12, 32, '%.0f', true);
    W.hover('On the target bar, for both rows: the mob\'s debuffs and yours. Each row is one line at the bar\'s width: '
        .. 'past what fits, the icons get smaller. Hover an icon for its name and time.');
    check(c, 'bar', 'Timers under icons##thud_dbtimes', 'debuff_times');
    W.hover('Each icon\'s time in small text under it, both rows. Left off under an icon too small for it.');
end
-- yourself: on the self bar, and not in the party list
function SH.hide_me(id)
    local P = package.loaded['modules/party'];
    if (P == nil or P.hide_self == nil) then return; end
    local v = { P.hide_self() };
    if (imgui.Checkbox('Hide me in party list##' .. id, v)) then P.set_hide_self(v[1]); end
    W.hover('Leaves you out of the party list, while the self bar shows you.');
end
-- a detached panel's X / Y / Width boxes, on one line
function SH.place(c, bar, k)
    local fs = imgui.GetFontSize();
    for j, b in ipairs({ { 'X', '_x', -8192, 16384 }, { 'Y', '_y', -8192, 16384 }, { 'Width', '_w', 0, 800 } }) do
        if (j > 1) then imgui.SameLine(0, fs * 0.6); end
        imgui.AlignTextToFramePadding();
        imgui.Text(b[1]);
        imgui.SameLine(0, fs * 0.3);
        if (edit_int(c, bar.defaults, '##thud_s' .. b[2] .. '_' .. k, k .. b[2], b[3], b[4])) then
            if (b[2] ~= '_w') then bar.force_handle(); end
            settings.save('bar');
        end
        if (b[2] == '_w') then W.hover('0: the target bar\'s width. Else 100 - 800.'); end
    end
end
-- the target bar's own lock (its detached panels too)
function SH.lock(c, bar, id)
    local lk = { c.locked };
    if (W.lock_all_box('Lock position' .. id)) then
    elseif (imgui.Checkbox('Lock position' .. id, lk)) then
        c.locked = lk[1];
        if (c.locked) then settings.save('bar'); else bar.force_handle(); end
    end
    W.hover('Untick to drag the target bar, and each detached panel by its own handle.');
end

local STACK_ITEMS = { { 'auto', 'Auto' }, { 'up', 'Up' }, { 'down', 'Down' } };
-- the extra panels: key, name, its on/off setting (nil: shows when there is something to show)
local SPLIT_ITEMS = { { 'pet', 'Own pet HP bar', 'show_pet' }, { 'sub', 'Sub-target' }, { 'cast', 'Cast bar' },
    { 'ja', 'JA flash bar', 'show_jabar' }, { 'menu', 'Menu recast info', 'show_menuinfo' },
    { 'selfbar', 'Self bar', 'selfbar_on', 'You like a party list row: name, job, HP / MP / TP, with your buffs, debuffs '
        .. 'and recasts under it instead of on the target panel.' },
    { 'focus', 'Focus target', 'focus_on', 'One player or mob you pick, like the target panel (HP, name, distance, '
        .. 'debuffs). /mui focus: your target (again: drop it). /mui focus <name>: the nearest one called that. '
        .. '/mui focus clear. Dropped when you change zones. Out of range: party / alliance HP still updates, a mob shows its last HP.' } };

-- Target bar page: its tabs (the strip under the page's search box, like Timers)
-- (dev 12-16: Panels + Position as Layout, Mob info under Target)
local BAR_TABS = { 'Layout', 'Target', 'Mob debuffs', 'Focus' };
-- The You page's tabs (page 'timers': its first tab is the self bar and where your boxes show, dev 12-27)
local YOU_TABS = { 'Layout', unpack(timers.TABS) };

-- Panels: a row per panel, Show and Detach; detached, its X / Y / Width boxes on that row (the next line if it is
-- too narrow)
local function tab_tb_panels(c, bar)
    W.section('Panels');
    if (G.plates ~= nil and G.plates.on()) then SH.offplate('tb'); end
    check(c, 'bar', 'Single bar', 'single_bar');
    W.hover('Only the target panel: no pet, sub-target, cast, JA or menu panel.');
    if (c.single_bar == true) then return; end
    local fs, fh = imgui.GetFontSize(), imgui.GetFrameHeight();
    local names = {};
    for i, d in ipairs(SPLIT_ITEMS) do names[i] = d[2]; end
    local ncol = label_col(unpack(names)) + fh + fs * 0.5;
    local dcol = ncol + fh + (imgui.CalcTextSize('Detach') or 0) + fs;
    local boxw = fh * 2 + fs * 4.5 + 4;
    local need = 3 * (boxw + (imgui.CalcTextSize('Width') or 0) + fs * 0.9);
    for i, d in ipairs(SPLIT_ITEMS) do
        local k = d[1];
        local wide = (imgui.GetContentRegionAvail() or 0) >= dcol + need;
        local x0 = imgui.GetCursorPosX();
        if (d[3] ~= nil) then
            check(c, 'bar', d[2] .. '##thud_show_' .. k, d[3]);
            if (d[4] ~= nil) then W.hover(d[4]); end
        else
            imgui.AlignTextToFramePadding();
            imgui.Text(d[2]);
            W.hover('Shows when there is one.');
        end
        imgui.SameLine(x0 + ncol);
        check(c, 'bar', 'Detach##thud_split_' .. k, 'split_' .. k, function ()
            -- first detach: start next to the target bar, each a step above the last
            if (c['split_' .. k] and c[k .. '_x'] == nil) then
                c[k .. '_x'], c[k .. '_y'] = c.pos_x, c.pos_y - 40 * i;
            end
            bar.force_handle();
        end);
        W.hover('Its own place and width, out of the stack. Untick Lock position (below) to drag it by its own handle.');
        if (k == 'selfbar') then
            -- the party list's own Hide your own row, here too (dev 12-15)
            imgui.SameLine(0, fs * 1.2);
            SH.hide_me('thud_hideself');
        end
        if (c['split_' .. k]) then
            if (c[k .. '_x'] == nil) then c[k .. '_x'], c[k .. '_y'] = c.pos_x, c.pos_y - 40 * i; end
            if (wide and k ~= 'selfbar') then imgui.SameLine(x0 + dcol); else imgui.SetCursorPosX(x0 + fs * 1.5); end   -- selfbar: Hide me is there
            SH.place(c, bar, k);
        end
    end
    imgui.Dummy({ 0, fs * 0.3 });
    local pick = W.choice_row('Extra panels stack', STACK_ITEMS, c.stack or 'auto', 'thud_stack',
        label_col('Extra panels stack'));
    W.hover('Panels not detached. Auto: above the target panel, or under it when they would not all fit above the bar. The focus target\'s own windows go the same way.');
    if (pick ~= nil) then c.stack = pick; settings.save('bar'); end
    if (G.alpha == true) then
        SH.tick('bar', 'tb', 'mode_frames', 'Frame colour per mode', 'The sub-target and focus panels get a coloured frame: Switch Target '
            .. 'from meeb Commands in your theme\'s low-HP orange, any other pick (spell, ability, item) in its MP blue, the focus '
            .. 'target in its TP-max gold. /mui modeframes');
    end
end

-- Target > Text colours' built-in look, for the swatch beside Theme and the start of Own
local TB_RGB = { txt = function () return 204, 204, 204; end, warn = function () return 255, 51, 51; end,
    save = function () settings.save('bar'); end, white = function () return 255, 255, 255; end,
    pool_warn = function () return 255, 115, 89; end };
local function tab_tb_target(c, bar)
    W.section('Target');
    check(c, 'bar', 'Distance', 'show_distance');
    check(c, 'bar', 'Height offset', 'show_height');
    W.hover('+ = target above you.');
    check(c, 'bar', 'Range colours account for hitbox size', 'dynamic_range');
    W.hover('Off: fixed 22 / 30 yalm colour cuts.');
    slider(c, 'bar', 'Hold finished cast / JA (s)##thud_linger', 'cast_linger', 0.5, 6.0, '%.1f', false);
    SH.hide('tb', 'hide_game_target', 'Hide the game\'s target frame');

    -- Text: size and colours of the whole bar (bar.lua M.text_begin / C.TL)
    W.section('Text');
    FP.setting('Font', 'bar', imgui.GetFontSize() * (tonumber(c.bar_fs) or 100) / 100, 'The font of the target bar and all that goes with it (its text size is below): sub-target, cast, skillchain, debuff and Absorb-TP '
        .. 'panels, focus target, self bar and meeb action bar. For every character on this PC: any font installed in Windows. Point at one in the list to see it.');
    slider(c, 'bar', 'Text size##thud_fs', 'bar_fs', 50, 200, '%.0f%%', true, function () bar.update_rcache(); end);
    W.hover('Every panel\'s text, as a % of MeebUI\'s text size. Panels grow or shrink '
        .. 'to fit. Needs Ashita 4.3 or later.');
    local x = label_col('Warning');
    W.colour_opt(c, 'Text', 'bar_tcol', 'thud_tcol', x, 'Built-in (default)', TB_RGB.txt, TB_RGB.save);
    W.hover('HP %, the arrow on cast / JA lines, and the plain text on Mob info rows. Names keep their colours '
        .. '(claimed, party, NPC ...). Built-in: light grey HP %, white elsewhere. Theme: one of your colour '
        .. 'preset\'s. Own: any colour.');
    W.colour_opt(c, 'Warning', 'bar_wcol', 'thud_wcol', x, 'Red (default)', TB_RGB.warn, TB_RGB.save);
    W.hover('Distance past casting range, and Height offset past range.');
end

local SIDE_ITEMS = { { 'above', 'Above' }, { 'below', 'Below' } };
local SELF_SIDE_ITEMS = { { 'auto', 'Auto' }, { 'above', 'Above' }, { 'below', 'Below' } };
local SELF_TAG_ITEMS = { { 'self', 'Self' }, { 'kinds', 'Each group' }, { 'off', 'Off' } };
local COL_ITEMS = { { 'theme', 'Theme' }, { 'own', 'Own' } };
local COL_ITEMS_P = { { 'panel', 'Panel' }, { 'theme', 'Theme' }, { 'own', 'Own' } };
-- a debuff row's colour: the theme's (def: its rgb 0-255, the Look page's preset) or the player's own (a picker)
-- items: COL_ITEMS, or COL_ITEMS_P (with Panel: 'panel', the target panel's colours)
local function row_colour(c, key, id, x, def, tip, items)
    local own = type(c[key]) == 'table';
    local pick = W.choice_row('Colour', items or COL_ITEMS, own and 'own' or ((c[key] == 'panel') and 'panel' or 'theme'), id, x);
    if (pick ~= nil) then
        if (pick == 'own' and not own) then c[key] = T{ def[1] / 255, def[2] / 255, def[3] / 255 };
        elseif (pick == 'theme') then c[key] = false;
        elseif (pick == 'panel') then c[key] = 'panel'; end
        settings.save('bar');
    end
    W.hover(tip);
    if (type(c[key]) == 'table') then
        local v = { tonumber(c[key][1]) or 1, tonumber(c[key][2]) or 1, tonumber(c[key][3]) or 1, 1.0 };
        imgui.SameLine();
        local changed = imgui.ColorEdit4('##' .. id .. '_col', v,
            bit.bor(ImGuiColorEditFlags_NoAlpha, ImGuiColorEditFlags_NoInputs));
        if (changed) then c[key] = T{ v[1], v[2], v[3] }; end
        if (W.released(changed)) then settings.save('bar'); end
    end
end
local function tab_tb_debuffs(c, bar)
    W.section('Mob debuffs');
    check(c, 'bar', 'Show debuffs on the targeted mob', 'show_debuffs');
    local tv = { bar.test == true };
    if (imgui.Checkbox('Test mode##thud_test', tv)) then bar.test = tv[1]; end
    W.hover('Shows a sample mob in place of your target, its debuffs counting down and their count going up and down, '
        .. 'and sample debuffs on your row (when it is on), to see the layout. Turns off when you leave this page. '
        .. 'Move windows shows them too.');
    check(c, 'bar', 'Next to the mob\'s name##thud_dbinl', 'debuff_inline');
    W.hover('On the name line, after the name, as tall as the text: no row of their own, so the bar is shorter. '
        .. 'Timers go beside each icon. When they don\'t fit there (a long name, many debuffs) they get their own row.');
    local x = label_col('Mob\'s row', 'Your row', 'Icon size', 'Colour');
    local pick = W.choice_row('Mob\'s row', SIDE_ITEMS, (c.debuffs_below == true) and 'below' or 'above', 'thud_dbside', x);
    if (pick ~= nil) then c.debuffs_below = (pick == 'below'); settings.save('bar'); end
    W.hover('Above or below the target panel. When the extra panels stack down it is below either way.');
    SH.row_icons(c);
    row_colour(c, 'debuff_mob_col', 'thud_dbcol', x, theme.P.hp_0,
        'The row\'s tint and stripe. Panel: the same as the mob\'s target panel, so the two read as one block. '
        .. 'Theme: your colour preset\'s HP 0 colour, with a wash. Own: pick one.', COL_ITEMS_P);
    if (c.debuff_mob_col == 'panel') then
        check(c, 'bar', 'One box with the panel##thud_dbjoin', 'debuff_join');
        W.hover('The mob\'s row and its target panel drawn as one box: one background, stripe and frame.');
    end
end

-- You & focus: the self bar, your own buffs / debuffs / recasts, and the focus target, in one place
local function you_detach(c, bar, k)
    imgui.SameLine();
    check(c, 'bar', 'Detach##thud_ysplit_' .. k, 'split_' .. k, function ()
        if (c['split_' .. k] and c[k .. '_x'] == nil) then c[k .. '_x'], c[k .. '_y'] = c.pos_x, c.pos_y - 60; end
        bar.force_handle();
    end);
    W.hover('Its own place, out of the stack: drag it, or type where it goes.');
    if (c['split_' .. k]) then
        SH.place(c, bar, k);
        SH.lock(c, bar, '##thud_ylock_' .. k);
    end
end
-- You > Where they show: your buffs, debuffs and recasts, a row each: Off / Own box / Target bar. A box's own settings
-- are on its tab. { label, mode key, its own box's default mode, on/off key (nil: no Off) }. Own box puts back the own
-- mode it had before Target bar (this session), else the default.
local YOU_WHERE = { { 'Buffs', 'timers_bmode', 'list' }, { 'Debuffs', 'timers_dmode', 'bar', 'timers_debuff' },
    { 'Recasts', 'timers_rcmode', 'list', 'timers_rc' }, prev = { } };
local function you_where(c, r, i, x)
    local mode, onk = c[r[2]] or r[3], r[4];
    local cur = (onk ~= nil and c[onk] == false) and 'off' or ((mode == 'tbar') and 'tbar' or 'own');
    local items = (onk ~= nil) and { { 'off', 'Off' }, { 'own', 'Own box' }, { 'tbar', 'Target bar' } }
        or { { 'own', 'Own box' }, { 'tbar', 'Target bar' } };
    local pick = W.choice_row(r[1], items, cur, 'thud_where' .. i, x);
    W.hover(('Your %s. Own box: a box of their own, anywhere on screen. Target bar: a row by the target panel '
        .. '(under the self bar when it is on), laid out below. Which ones show: the %s tab.'):format(r[1]:lower(), r[1]));
    if (pick ~= nil and pick ~= cur) then
        if (mode ~= 'tbar') then YOU_WHERE.prev[r[2]] = mode; end
        if (pick == 'off') then c[onk] = false;
        else
            if (onk ~= nil) then c[onk] = true; end
            c[r[2]] = (pick == 'tbar') and 'tbar' or (YOU_WHERE.prev[r[2]] or r[3]);
        end
        settings.save('bar');
    end
    return cur ~= 'off' and c[r[2]] == 'tbar';
end
-- Your rows on the target bar: their layout (the You page: its first tab, and each tab whose box is on the target bar)
function SH.your_rows(c)
    local x = label_col('Labels', 'Your rows', 'Colour', 'Recasts');
    W.section('On the target bar', 'Buffs nearest the panel, then debuffs, then recasts. For all three.');
    check(c, 'bar', 'One box for your rows##thud_selfjoin', 'self_join');
    W.hover('Your buffs, debuffs and recasts in one box: buffs, '
        .. 'then your debuffs after a divider, recasts on the right, a line each only when they do not fit. Off: a box each.');
    check(c, 'bar', 'Join your box to the target box##thud_selfattach', 'self_attach');
    W.hover('On: your box sits on the target panel\'s own plate. Off: a box of its own with a gap, so it never reads as '
        .. 'the target\'s buffs.');
    local tg = c.self_tag; if (tg == true or tg == nil) then tg = 'self'; elseif (tg == false) then tg = 'off'; end
    local tv = W.choice_row('Labels', SELF_TAG_ITEMS, tg, 'thud_selftag', x);
    if (tv ~= nil) then c.self_tag = tv; settings.save('bar'); end
    W.hover('Self: one Self at the start of your box. Each group: Buffs, Debuffs and Recasts before their icons. Off: none.');
    local sp = W.choice_row('Your rows', SELF_SIDE_ITEMS, c.self_side or 'below', 'thud_selfside', x);
    if (sp ~= nil) then c.self_side = sp; settings.save('bar'); end
    W.hover('Above or below the target panel. Auto: the other side from the mob\'s row. On the same side as the '
        .. 'mob\'s row, past it. Above with the panels stacking down and no room above: below.');
    SH.row_icons(c);
    row_colour(c, 'debuff_self_col', 'thud_selfcol', x, theme.P.zero,
        'The row\'s tint, stripe and wash. Theme: your colour preset\'s grey. Own: pick one.');
    check(c, 'bar', 'Frame in the debuff colour##thud_selfframe', 'debuff_self_frame');
    W.hover('A frame round the whole row in the colour of what is in it (the frame colours below), so it reads as '
        .. 'debuffs on you. The icons have their own frames either way.');
    SH.frame_cols(c);
end

local function tab_you(c, bar)
    W.section('Where they show', 'Your buffs, debuffs and recasts: off, in a box of their own or on the target bar.');
    local any = false;
    for i, r in ipairs(YOU_WHERE) do
        if (you_where(c, r, i, W.col())) then any = true; end
    end
    W.section('Self bar', 'You like a party list row: job, HP / MP / TP, your box under it.');
    check(c, 'bar', 'Self bar##thud_yshow_selfbar', 'selfbar_on');
    W.hover('On top of the target panel in the stack, your buffs / debuffs / recasts box under it (turn those on above). '
        .. 'Hide me in party list, below, leaves you out there.');
    if (c.selfbar_on == true) then
        you_detach(c, bar, 'selfbar');
        check(c, 'bar', 'Your job##thud_sbjob', 'selfbar_job');
        W.hover('Your main / sub job and levels at the start of the top line.');
        imgui.AlignTextToFramePadding();
        imgui.Text('Buttons');
        W.hover('Small buttons on the self bar\'s top line, each off until you tick it.');
        imgui.SameLine();
        check(c, 'bar', 'Bags##thud_sbbags', 'selfbar_btn_bags');
        W.hover('Opens / closes meeb Bags.');
        check(c, 'bar', 'One line##thud_sboneline', 'selfbar_oneline');
        W.hover('Your job, role icons and Bags at the right end of the HP / MP / TP line instead of a line of their own: '
            .. 'the self bar one line shorter.');
        if (c.selfbar_btn_bags == true) then
            check(c, 'bar', 'Bags button fills as your inventory fills##thud_sbbagfill', 'selfbar_bag_fill');
            W.hover('The Bags button\'s frame draws round it as your inventory fills: amber at 90%, red when full.');
        end
        check(c, 'bar', 'Meeble on the self bar##thud_sbmeeble', 'selfbar_meeble');
        W.hover('The theme\'s mascot at the left of the self bar. Click it: MeebSwap\'s set editor (/meeb edit).');
        check(c, 'bar', 'Numbers inside the bars##thud_sbcompact', 'selfbar_compact');
        W.hover('HP, MP and TP numbers drawn inside their bars: one row shorter. Off: numbers over the bars.');
        slider(c, 'bar', 'Self bar height (0: auto)##thud_sbh', 'selfbar_height', 0, 48, '%.0f', true);
        W.hover('Height of your HP, MP and TP bars. 0: as the target bar, or a text line when numbers are inside.');
        slider(c, 'bar', 'Box rows##thud_selfrows', 'self_rows', 1, 4, '%.0f', true);
        W.hover('Most lines your box takes. More icons than fit: smaller icons, and the frame shows the time left.');
        check(c, 'bar', 'Fixed size##thud_selflock', 'self_lock');
        W.hover('Your box keeps one size, as in Move windows: buffs on the first line, your debuffs and recasts on the '
            .. 'second, with room held when they are empty, so the bar never grows or shrinks. Recasts off: one line, a second only while needed. With Box rows at 1: '
            .. 'all on one line, recasts at the right end (icons shrink when they don\'t all fit).');
        SH.hide_me('thud_yhideself');
    end
    W.section('Strip on the gear grid', 'Your job, party signs and Bags on MeebSwap\'s gear grid, as the clock on the minimap.');
    check(c, 'bar', 'Job, party signs and Bags on the gear grid##thud_gstrip', 'selfbar_grid');
    W.hover('With or without the self bar. Signs: party leader, alliance leader, quartermaster, while you are one. Bags opens '
        .. 'and closes meeb Bags, its frame fills as your inventory fills. It goes where the grid goes.');
    if (c.selfbar_grid == true) then
        local pick = W.choice_row('Strip', SIDE_ITEMS, (c.selfbar_grid_side == 'below') and 'below' or 'above', 'thud_gstrip_side', W.col());
        if (pick ~= nil) then c.selfbar_grid_side = pick; settings.save('bar'); end
        W.hover('Over the top edge of the gear grid or under its bottom edge.');
        if (not require('modules/goomswap').grid_seen()) then imgui.TextDisabled('The gear grid is not up: type /meeb grid (MeebSwap).'); end
    end
    if (any) then SH.your_rows(c); end
end

local function tab_tb_focus(c, bar)
    W.section('Focus target', 'One player or mob you pick, like the target panel.');
    check(c, 'bar', 'Focus target##thud_yshow_focus', 'focus_on');
    W.hover('/mui focus: your current target (again: drop it). /mui focus <name>: the nearest one called that. '
        .. '/mui focus clear. Click the panel to target it, right click it to drop it. Dropped when you change zones.');
    if (c.focus_on == true) then
        you_detach(c, bar, 'focus');
        check(c, 'bar', 'Party member\'s buffs and debuffs##thud_fbuffs', 'focus_buffs');
        W.hover('Focus on someone in your party: their buffs and debuffs under the panel, as the party list has them. '
            .. 'The game sends these for your own party only, not the alliance.');
        SH.tick('bar', 'fo', 'actbar_focus', 'What it casts', 'The focus target\'s action on its panel, after its name, with a thin fill under it.');
        imgui.TextDisabled('Pick: target it, then /mui focus (or bind it: /bind ^f /mui focus).');
    end
    W.section('Your own bar');
    imgui.AlignTextToFramePadding();
    imgui.TextDisabled('Self bar, buffs, debuffs and recasts:');
    imgui.SameLine();
    if (imgui.Button('You##thud_goyou')) then G.page, G.timers_page = 'timers', 1; end
end

-- Odyssey resistances (Target bar > Target, and the Odyssey, Sortie, Pool page)
function SH.sheol(c)
    check(c, 'bar', 'Odyssey resistances##thud_sheol', 'show_sheol');
    W.hover('Target a Nostos / Agon mob (or any mob in Odyssey): sheolhelper\'s table. Its type, Slash / Pierce / Blunt '
        .. 'and element damage taken in % (green: weak / best element, red: resists, dim: 100), CJ pill (green: Cruel '
        .. 'Joke lands, red: it cannot). '
        .. 'Community-sourced data, not exact.');
    if (c.show_sheol ~= false) then
        imgui.SameLine();
        check(c, 'bar', 'Under the mob\'s bar##thud_sheol_join', 'sheol_join');
        W.hover('On the target panel, right under the HP bar. Off: its own panel in the stack.');
    end
end
local function tab_tb_mobinfo(c)
    W.section('Mob info', 'What MeebUI saw happen to your target.');
    check(c, 'bar', 'Treasure Hunter on the name line', 'show_th');
    W.hover('TH 9: the level from the last TH proc seen on that mob. Outlined TH: you tagged it, shown while '
        .. 'MeebSwap\'s /th is on or you are THF.');
    check(c, 'bar', 'Skillchain and burst window', 'show_sc');
    W.hover('Own panel right above the target panel: the last skillchain on that mob, its level, step, burst elements '
        .. 'and the 10 s burst window left. Another weapon skill on it ends the window, except ones with no '
        .. 'skillchain property (Sanguine Blade, Spirits Within).');
    check(c, 'bar', 'Absorb-TP row', 'show_absorb');
    W.hover('While your target has one: the last Absorb-TP your party or alliance landed on it, TP drained, weapon skills on it since, '
        .. 'time since. Above its debuff row. Forgotten when the mob dies or you zone.');
    if (c.show_absorb ~= false and c.show_sc ~= false) then
        check(c, 'bar', 'Share a row with the skillchain window (alpha)##thud_fold', 'fold_events');
        W.hover('While a skillchain burst window shows on your target, the Absorb-TP info sits at the right end of its first '
            .. 'line instead of on a row of its own, so the bar is a row shorter. Hover it for the full line. Untested in game.');
    end
    SH.sheol(c);

    W.section('Action bars (alpha)', 'Who is casting, using an item or a weapon skill, at a glance. Untested in game.');
    check(c, 'bar', 'meeb action bar##thud_actbar', 'actbar_on');
    W.hover('Your spell, item, weapon skill or ability in its own small panel: its name, who it\'s aimed at, a fill, then '
        .. 'done, the damage, missed or interrupted. Takes the place of the target bar\'s cast and ability panels. '
        .. 'Drag it while Move windows is on: let go on the top or bottom edge of a window (your self bar, say), it takes '
        .. 'that window\'s width. /mui actbar');
    if (c.actbar_on == true) then
        check(c, 'bar', 'Hide the game\'s cast bar##thud_actbar_hide', 'actbar_hide');
        W.hover('The game\'s own cast bar goes while the meeb action bar is on, and comes back when it\'s off.');
        imgui.SameLine();
        check(c, 'bar', 'Abilities too##thud_actbar_ja', 'actbar_ja');
        W.hover('Job abilities show on it as they go off.');
    end
    check(c, 'bar', 'Party list##thud_actbar_party', 'actbar_party');
    W.hover('A member\'s action in its colour with a thin fill, while they cast, use an item or a WS. The name stays. '
        .. 'No added height.');
    if (c.actbar_party == true) then
        check(c, 'bar', '  Pop-up under the name##thud_actbar_pbelow', 'actbar_party_below');
        W.hover('On: a small pop-up just under the name, over the top of their HP row while they act (the HP number '
            .. 'under it hides meanwhile). Off: on the name line, beside the name. Low-fi alliance rows always use beside.');
    end
    check(c, 'bar', 'Target##thud_actbar_target', 'actbar_target');
    W.hover('Your target\'s action (a mob readying a skill, a player casting) on its own panel, after its name, with '
        .. 'a thin fill under it. Its debuffs on that line step aside while it acts. No added height.');
    check(c, 'bar', 'Focus##thud_actbar_focus', 'actbar_focus');
    W.hover('The focus target\'s action, the same way on its panel.');
    if (c.actbar_target == true or c.actbar_focus == true) then
        check(c, 'bar', '  Strip over the panel instead##thud_actbar_strip', 'actbar_strip');
        W.hover('The earlier look: a strip of its own above the target bar (and the focus panel), with who acts.');
        if (c.actbar_strip == true) then
            check(c, 'bar', '  Strip below the bar##thud_actbar_pbelow2', 'actbar_pop_below');
            W.hover('On: the strip goes under the target bar and the focus panel. Off: above them.');
        end
    end
    check(c, 'bar', 'Slim: one line each##thud_bar_slim', 'bar_slim');
    W.hover('The meeb action bar, the action strip and the skillchain / magic burst panel as one thin line each '
        .. '(the fill drawn behind the text), and the target bar\'s panels with the HP fill behind the name line.');
    imgui.TextDisabled('Others\' casts fill by the spell\'s base cast time (their Fast Cast can\'t be seen).');
end

local function tab_tb_position(c, bar)
    W.section('Position and size', 'Pixels.');
    SH.lock(c, bar, '');
    imgui.SameLine(0, imgui.GetFontSize() * 2);
    if (imgui.Button('Reset position##thud_pos_reset')) then
        c.pos_x, c.pos_y = bar.defaults.pos_x, bar.defaults.pos_y;
        bar.force_handle();
        settings.save('bar');
    end
    W.hover('Back to where it starts. Detached panels stay where they are.');
    if (edit_int(c, bar.defaults, 'X##thud_pos', 'pos_x', -8192, 16384)) then bar.force_handle(); settings.save('bar'); end
    if (edit_int(c, bar.defaults, 'Y##thud_pos', 'pos_y', -8192, 16384)) then bar.force_handle(); settings.save('bar'); end
    local w_done = edit_int(c, bar.defaults, 'Width##thud_bw',  'bar_width',  100, 800);
    local h_done = edit_int(c, bar.defaults, 'Height##thud_bh', 'bar_height',   6,  48);
    bar.update_rcache();                     -- live preview while typing
    if (w_done or h_done) then settings.save('bar'); end

    W.section('Reset');
    if (W.confirm('Reset target bar defaults', 'thud_bar_reset')) then
        reset(c, bar.defaults, not_bar_page);
        bar.set_cfg(c);
        settings.save('bar');
    end
    W.hover('Every tab of this page, position too. Look, You, Odyssey / Sortie / Pool, Game UI and meeb menus / windows settings, and which parts of MeebUI are on, are kept.');
end

local function page_bar(c, bar)
    local i = G.bar_page;
    if (i == 2) then tab_tb_target(c, bar); tab_tb_mobinfo(c);
    elseif (i == 3) then tab_tb_debuffs(c, bar); elseif (i == 4) then tab_tb_focus(c, bar);
    else G.bar_page = 1; tab_tb_panels(c, bar); tab_tb_position(c, bar); end
end

----------------------------------------------------------------------------------------------------
-- Cursor colour picker
----------------------------------------------------------------------------------------------------
-- Target cursor colour: White or a palette colour, each shown with its swatch in the current preset.
local CURSOR_NAMES = { white = 'White', kind = 'Target kind', hp_full = 'HP', hp_50 = 'HP half', hp_0 = 'HP low',
    mp = 'MP', tp = 'TP',
    tp_rdy = 'TP ready', tp_max = 'TP 3000', spell = 'Spell', item = 'Item', hit = 'Hit', crit = 'Crit', ws = 'WS',
    heal = 'Heal', counter = 'Counter', r3 = 'Roll' };
local SWATCH = { 12, 12 };
local KIND_SWATCH = { 255, 106, 60 }; -- Target kind: mobs (the ring colours; players blue, NPCs green)
local function cursor_f4(key)
    local p = (key == 'kind') and KIND_SWATCH or ((key ~= 'white') and theme.P[key] or nil);
    if (p == nil) then return theme.f4(245, 245, 245); end
    return theme.f4(p[1], p[2], p[3]);
end
local colour_name = theme.colour_name;
local function cursor_label(k)
    local role = CURSOR_NAMES[k] or tostring(k);
    local p = (k ~= 'white' and k ~= 'kind') and theme.P[k] or nil;
    if (p == nil) then return role; end
    return ('%s (%s)'):fmt(colour_name(p[1], p[2], p[3]), role);
end
local function cursor_colour(c, ring, label, key)
    local cur = c[key];
    imgui.BeginGroup();   -- (so a W.hover after the row covers all of it)
    W.row_label(label:match('^(.-)##') or label, W.col());
    imgui.ColorButton('##cur_' .. key, cursor_f4(cur), ImGuiColorEditFlags_NoTooltip, SWATCH);
    imgui.SameLine();
    if (imgui.BeginCombo('##' .. key, cursor_label(cur))) then
        for _, k in ipairs(ring.CURSOR_COLORS) do
            imgui.ColorButton('##sw_' .. key .. k, cursor_f4(k), ImGuiColorEditFlags_NoTooltip, SWATCH);
            imgui.SameLine();
            if (imgui.Selectable(cursor_label(k) .. '##' .. key .. k, k == cur)) then
                c[key] = k;
                settings.save('ring');
            end
        end
        imgui.EndCombo();
    end
    imgui.EndGroup();
end

----------------------------------------------------------------------------------------------------
-- Rings / cursor / GEO
----------------------------------------------------------------------------------------------------
-- Content: Odyssey, Sortie and the treasure pool, in one place (settings of the target bar and minimap)
local function page_content(c, m)
    imgui.PushTextWrapPos(0);
    imgui.TextDisabled('While this page is open: a sample Nostos mob on the target bar (nothing targeted), the Sortie '
        .. 'radar (outside Sortie) and a sample treasure pool (pool empty; its buttons send nothing).');
    imgui.PopTextWrapPos();
    W.section('Odyssey (Sheol)');
    SH.sheol(c);
    if (m ~= nil) then
        check(m, 'minimap', 'Sheol floor pictures on the minimap##gui_map_sheol', 'sheol');
        W.hover('Sheol A / B / C: sheolhelper\'s floor pictures (shipped with MeebUI), conflux and translocator labels '
            .. 'included, lined up with the zone so the dots sit on them. Off: the floor drawn from the zone\'s own mesh.');
    end

    W.section('Sortie');
    check(c, 'bar', 'Sortie radar', 'show_sortie');
    W.hover('In Outer Ra\'Kaznar [U1-3]: the sector\'s NM and Bitzer (E-H), distance, direction, position. '
        .. 'Drag to move. Wrong index: /meebui sortie index <A-H> <nm|bitzer> <n>');
    do
        local sortie = require('modules/sortie');
        local now = sortie.sector();
        imgui.TextDisabled(now and ('Sector now: ' .. now) or 'Sector: (not in Sortie)');
        imgui.SameLine();
        if (imgui.SmallButton('Where am I##sortie_where')) then
            print(chat.header(addon.name):append(chat.message(sortie.command({ nil, nil, 'where' }) or '')));
        end
        W.hover('Prints your position and the nearest warp spot: send it if the radar shows the wrong sector.');
        imgui.TextDisabled('Set by hand:');
        for _, k in ipairs({ 'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'Boss' }) do
            imgui.SameLine();
            if (imgui.SmallButton(k .. '##sortie_set')) then sortie.command({ nil, nil, k }); end
        end
        W.hover('Only when it shows the wrong sector: it moves on by itself at the next warp.');
    end

    if (G.alpha == true) then
        W.section('Content timer');
        SH.tick('bar', 'co', 'ctimer_on', 'Time left in Odyssey, Limbus and the like', 'In a panel of its own while it runs, with the content\'s bars '
            .. 'under it. Drag it where you like. /mui timer');
    end

    W.section('Treasure pool');
    check(c, 'bar', 'Treasure pool window', 'show_pool');
    W.hover('Lots and passes per member. Shown while the pool has items.');
    if (G.alpha == true) then
        SH.tick('bar', 'co', 'pool_hide_native', 'Hide the game\'s treasure pool window', 'While MeebUI\'s shows in its place. /mui poolhide');
    end
    check(c, 'bar', 'One-line summary by the party list', 'pool_dock');
    W.hover('Click the summary for the full window. Off: window only.');
    check(c, 'bar', 'Lotting here makes my other characters pass', 'pool_mine');
    W.hover('Game menu or pool window: once the server takes the lot, your other characters in this party / alliance '
        .. 'and zone pass that item. Needs MultiSend and MeebUI on each. Once only: /meebui pool mine');
    slider(c, 'bar', 'Text size##pool_fs', 'pool_fs', 50, 200, '%.0f%%', true);
    W.hover('The pool window\'s and summary\'s text, as a % of MeebUI\'s text size. Needs Ashita 4.3 or later.');
    local px = label_col('Warning');
    W.colour_opt(c, 'Text', 'pool_tcol', 'pool_tcol', px, 'White (default)', TB_RGB.white, TB_RGB.save);
    W.hover('Item names, in the window and the summary. Theme: white, or one of the preset\'s swatch. Own: any colour.');
    W.colour_opt(c, 'Warning', 'pool_wcol', 'pool_wcol', px, 'Red (default)', TB_RGB.pool_warn, TB_RGB.save);
    W.hover('An item\'s time left under 60 s.');
end

local function page_ring(c, ring)
    local hook = ring.on_change;

    W.section('Target ring');
    local col2 = imgui.GetFontSize() * 11;
    check(c, 'ring', 'Target rings', 'enabled', hook);
    imgui.SameLine(col2);
    check(c, 'ring', 'Facing arrow', 'arrow', hook);
    check(c, 'ring', 'Runes', 'runes', hook);
    imgui.SameLine(col2);
    check(c, 'ring', 'Rear fade', 'fade', hook);
    slider(c, 'ring', 'Scale##thud_scale', 'scale', 0.1, 8.0, '%.2f', false, hook);
    if (W.advanced('ring')) then
        check(c, 'ring', 'Flip arrow heading', 'flip', hook);
        W.hover('Use if the arrow points the wrong way.');
        slider(c, 'ring', 'Slices##thud_slices', 'slices', 8, 128, '%.0f', true, hook);
        W.hover('Segments in a ring: more = rounder, a little more work each frame.');
        W.advanced_end();
    end

    W.section('Range fill', 'In range the ring is lightly filled; out of range it is an empty outline.');
    check(c, 'ring', 'Fill when in range', 'range', hook);
    check(c, 'ring', 'Add both hitboxes', 'range_hitbox', hook);
    W.hover('So a big NM reads correctly.');
    check(c, 'ring', 'Fill GEO rings too', 'range_geo', hook);
    slider(c, 'ring', 'Base range##thud_rbase', 'range_base', 1.0, 50.0, '%.1f', false, hook);
    slider(c, 'ring', 'Fill strength##thud_rfill', 'range_fill', 0.02, 0.60, '%.2f', false, hook);

    W.section('Reset');
    if (W.confirm('Reset ring defaults', 'thud_ring_reset')) then
        reset(c, ring.defaults, { geo = true, geo_slices = true, geo_radius = true, geo_cap = true, geo_scan = true,
            geo_cure = true, geo_buffs = true, geo_town = true, geo_bubble = true, geo_indi_jp = true, cursor = true, cursor_color = true,
            cursor_sub = true, cursor_size = true, cursor_style = true, cursor_float = true, cursor_spin = true,
            cursor_lift = true });
        ring.set_cfg(c);
        settings.save('ring');
    end
    W.hover('Cursor and GEO settings are kept.');
end

local CURSOR_STYLE_NAMES = { gem = 'Gem', flat = 'Flat', hollow = 'Hollow', crystal = 'Crystal' };
local cursor_items = nil;

local function page_cursor(c, ring)
    if (cursor_items == nil) then
        cursor_items = { };
        for _, k in ipairs(ring.CURSOR_STYLES) do cursor_items[#cursor_items + 1] = { k, CURSOR_STYLE_NAMES[k] or k }; end
    end

    W.section('Target cursor');
    check(c, 'ring', 'Cursor over your target', 'cursor');
    SH.hide('cu', 'hide_game_target', 'Hide the game\'s target frame and arrow');
    local pick = W.choice_row('Style', cursor_items, c.cursor_style, 'gui_cstyle', W.col());
    if (pick ~= nil) then c.cursor_style = pick; settings.save('ring'); end
    cursor_colour(c, ring, 'Colour##thud_ccol', 'cursor_color');
    W.hover('Your held target. Target kind: the ring colours.');
    cursor_colour(c, ring, 'Sub-target colour##thud_csub', 'cursor_sub');
    W.hover('The target you are picking (<st>), and item / <stnpc> / <stpc> picks.');
    slider(c, 'ring', 'Size##thud_csize', 'cursor_size', 0.5, 3.0, '%.2f', false);
    slider(c, 'ring', 'Lift over players##thud_clift', 'cursor_lift', 0, 40, '%.0f px', true);
    W.hover('Clears the master level stars on their nameplate.');
    check(c, 'ring', 'Float', 'cursor_float');
    W.hover('Drifts up and down.');
    check(c, 'ring', 'Spin (crystal)', 'cursor_spin');

    W.section('All characters');
    if (W.confirm('Apply cursor to all characters', 'gui_cursor_all')) then ring.cursor_apply_all(); end
    W.hover('Sends these cursor settings to every character with /mss (MultiSend).');
end

local function page_geo(c, ring)
    local hook = ring.on_change;

    W.section('GEO bubbles');
    check(c, 'ring', 'GEO bubble rings', 'geo', hook);
    local town = { c.geo_town ~= false };   -- (on unless turned off: older files lack the key)
    if (imgui.Checkbox('Disable in towns##thud_gtown', town)) then c.geo_town = town[1]; hook('geo_town'); settings.save('ring'); end
    W.hover('GEO spells can\'t be cast in towns: no GEO tracking or drawing there.');
    check(c, 'ring', 'Draw bubble boundary', 'geo_bubble', hook);
    check(c, 'ring', 'Ring party in buff bubbles', 'geo_buffs', hook);
    check(c, 'ring', 'Cure on ally tags that ally\'s mobs', 'geo_cure', hook);
    slider(c, 'ring', 'Bubble radius##thud_grad', 'geo_radius', 1.0, 40.0, '%.1f', false, hook);
    W.hover('Base Geo- / Indi- bubble radius in yalms.');
    if (W.advanced('geo')) then
        slider(c, 'ring', 'Max rings##thud_gcap', 'geo_cap', 1, 50, '%.0f', true, hook);
        slider(c, 'ring', 'Scan radius##thud_gscan', 'geo_scan', 5.0, 60.0, '%.0f', false, hook);
        W.hover('Yalms around the luopan to consider.');
        slider(c, 'ring', 'GEO slices##thud_gslices', 'geo_slices', 8, 96, '%.0f', true, hook);
        if (imgui.Button('Clear tags##thud_gclear')) then ring.clear_tags(); end
        imgui.TextDisabled((ring.geo_status():gsub(' | ', '\n')));
        W.advanced_end();
    end

    W.section('Reset');
    if (W.confirm('Reset GEO defaults', 'thud_geo_reset')) then
        local keep = { };
        for k in pairs(ring.defaults) do
            if (k:sub(1, 4) ~= 'geo_' and k ~= 'geo') then keep[k] = true; end
        end
        keep.geo_indi_jp = true;
        reset(c, ring.defaults, keep);
        ring.set_cfg(c);
        settings.save('ring');
    end
end

----------------------------------------------------------------------------------------------------
-- Look
----------------------------------------------------------------------------------------------------
local SWATCH_KEYS = theme.SWATCH_KEYS;

-- A strip of a preset's bar colours, as tall as a button.
local function swatch_strip(p, sw, fh)
    local cx, cy = imgui.GetCursorScreenPos();
    local dl = imgui.GetWindowDrawList();
    if (dl ~= nil) then
        local y1, y2 = cy + fh * 0.28, cy + fh * 0.72;
        for j, k in ipairs(SWATCH_KEYS) do
            local c, x = p[k], cx + (j - 1) * (sw + 2);
            DL.AddRectFilled(dl, { x, y1 }, { x + sw, y2 }, theme.u32(c[1], c[2], c[3]), 2.0);
        end
    end
    imgui.Dummy({ #SWATCH_KEYS * (sw + 2) - 2, fh });
end

local look_items = nil;
local preset_w = { fs = nil, w = 0 };

local function items_of(order)
    local t = { };
    for _, k in ipairs(order) do t[#t + 1] = { k, theme.STYLE_LABEL[k] or k }; end
    return t;
end

local function page_look()
    if (look_items == nil) then
        look_items = { shape = items_of(theme.SHAPE_ORDER), texture = items_of(theme.TEXTURE_ORDER),
            panel = items_of(theme.PANEL_ORDER) };
    end
    local fs = imgui.GetFontSize();
    local fh = imgui.GetFrameHeight();

    W.section('Colour preset', 'Bar colours of the target bar, party list and AAEV (and this window\'s accent). '
        .. 'Panel tints, stripes and text stay the same. AAEV keeps its own colours when you turned its MeebUI colours '
        .. 'off. In game: /meebui look next | prev | <preset>');
    if (preset_w.fs ~= fs) then             -- widest preset name, re-measured when the font size changes
        local w = 0;
        for _, name in ipairs(theme.PRESET_ORDER) do
            local tw = imgui.CalcTextSize(theme.PRESET_LABEL[name]) or 0;
            if (tw > w) then w = tw; end
        end
        preset_w.fs, preset_w.w = fs, math.floor(w + 0.5);
    end
    -- < [preset, a dropdown of every preset with its colours] > and the chosen one's colours
    local sw, th = math.max(6, math.floor(fs * 0.8)), imgui.GetTextLineHeight();
    local order, cur, at = theme.PRESET_ORDER, theme.current, 1;
    for i, n in ipairs(order) do if (n == cur) then at = i; end end
    if (imgui.Button(' < ##gui_theme_prev') and G.on_theme ~= nil) then G.on_theme(order[(at - 2) % #order + 1]); end
    imgui.SameLine(0, 4);
    imgui.PushItemWidth(preset_w.w + fs * 2.5);
    -- (tall enough for every preset without scrolling: ImGuiComboFlags_HeightLarge, 20 rows, = 1 << 3 in imgui.h)
    if (imgui.BeginCombo('##gui_theme', theme.PRESET_LABEL[cur] or cur or '?', ImGuiComboFlags_HeightLarge or 8)) then
        for _, name in ipairs(order) do
            if (imgui.Selectable(theme.PRESET_LABEL[name] .. '##gui_theme_' .. name, name == cur, 0,
                    { preset_w.w + fs, 0 }) and G.on_theme ~= nil) then
                G.on_theme(name);
            end
            imgui.SameLine(0, 4);
            swatch_strip(theme.PRESETS[name], sw, th);
        end
        imgui.EndCombo();
    end
    imgui.PopItemWidth();
    imgui.SameLine(0, 4);
    if (imgui.Button(' > ##gui_theme_next') and G.on_theme ~= nil) then G.on_theme(order[at % #order + 1]); end
    if (theme.PRESETS[cur] ~= nil) then
        imgui.SameLine(0, fs);
        swatch_strip(theme.PRESETS[cur], sw, fh);
    end

    local x = label_col('Texture', 'Opacity', 'Scale', 'Rounding', 'Border px', 'Apply to');

    W.section('Bar look', 'Shape, texture and frame combine freely.');
    local pick = W.choice_row('Shape', look_items.shape, theme.shape, 'gui_shape', x);
    if (pick ~= nil and G.on_look ~= nil) then G.on_look(pick, theme.texture, theme.frame); end
    pick = W.choice_row('Texture', look_items.texture, theme.texture, 'gui_tex', x);
    if (pick ~= nil and G.on_look ~= nil) then G.on_look(theme.shape, pick, theme.frame); end
    imgui.SetCursorPosX(x);
    local fr = { theme.frame };
    if (imgui.Checkbox('Frame##gui_frame', fr) and G.on_look ~= nil) then
        G.on_look(theme.shape, theme.texture, fr[1]);
    end
    W.hover('An outline in a lighter shade of the fill colour, the fill inset.');
    W.row_label('Rounding', x);
    local brn = W.number('##gui_bar_round', theme.bar_round or -1, -1, 12,
        { int = true, show = function(n) return (n < 0) and 'shape' or ('%d px'):format(n); end });
    if (brn ~= nil and G.on_bar_round ~= nil) then G.on_bar_round(brn, true); end
    imgui.SameLine();
    if (imgui.Button('Shape##gui_bar_round_reset') and G.on_bar_round ~= nil) then G.on_bar_round(-1, true); end
    W.hover('Bar corner radius. Shape (far left): the shape\'s own (Soft / Glass 2 px, Flat square). '
        .. 'Not with Frame. Target bar panels (HP, cast, menu, skillchain) and the party list (Shape: its bars stay square).');

    W.section('Panels', 'Target / cast / JA / menu panels and the AAEV plate.');
    pick = W.choice_row('Style', look_items.panel, theme.panel_style, 'gui_panel', x);
    if (pick ~= nil and G.on_panel ~= nil) then G.on_panel(pick, theme.panel_alpha); end
    W.row_label('Opacity', x);
    local opn = W.number('##gui_panel_alpha', theme.panel_alpha, 0.25, 2.0, { fmt = '%.2f' });
    if (opn ~= nil and G.on_panel ~= nil) then G.on_panel(theme.panel_style, opn); end
    local pc = (G.panel_cfg ~= nil) and G.panel_cfg() or nil;
    if (pc ~= nil) then
        local function extra(save) if (G.on_panel_extra ~= nil) then G.on_panel_extra(save); end end
        -- colour row: checkbox, then its picker (alpha from Opacity / full)
        local function colour(label, on_key, col_key, def, tip)
            imgui.SetCursorPosX(x);
            local on = { pc[on_key] == true };
            if (imgui.Checkbox(label .. '##gui_' .. on_key, on)) then pc[on_key] = on[1]; extra(true); end
            W.hover(tip);
            if (pc[on_key]) then
                local c = (type(pc[col_key]) == 'table') and pc[col_key] or def;
                local v = { c[1] or def[1], c[2] or def[2], c[3] or def[3], 1.0 };
                imgui.SameLine();
                local changed = imgui.ColorEdit4('##gui_' .. col_key, v,
                    bit.bor(ImGuiColorEditFlags_NoAlpha, ImGuiColorEditFlags_NoInputs));
                if (changed) then pc[col_key] = T{ v[1], v[2], v[3] }; extra(false); end
                if (W.released(changed)) then extra(true); end
            end
        end
        colour('Own colour', 'panel_bg_on', 'panel_bg_col', theme.PANEL_BG_DEF,
            'One plate colour for every panel (any style; Clear keeps it faint). Opacity still applies.');
        colour('Border', 'panel_border', 'panel_border_col', theme.PANEL_BORDER_DEF,
            'A border round every panel, in this colour.');
        local function num(label, key, lo, hi, def)
            W.row_label(label, x);
            local n = W.number('##gui_' .. key, tonumber(pc[key]) or def, lo, hi, { int = true, def = def });
            if (n ~= nil) then pc[key] = n; extra(true); end
        end
        if (pc.panel_border) then num('Border px', 'panel_border_w', 1, 4, 1); end
        num('Rounding', 'panel_round', 0, 12, 4);
        imgui.SetCursorPosX(x);
        local st = { pc.panel_stripe ~= false };
        if (imgui.Checkbox('Kind stripe##gui_panel_stripe', st)) then pc.panel_stripe = st[1]; extra(true); end
        W.hover('The coloured bar on a panel\'s left edge.');
        imgui.BeginGroup();
        W.row_label('Apply to', x);
        -- checkboxes on a grid of fixed cells (lined up row to row); wraps under the first when the row is full
        local avail = imgui.GetContentRegionAvail();
        local fs, fh = imgui.GetFontSize(), imgui.GetFrameHeight();
        local cell, col = fs * 9.5, 0;
        local fx = { };   -- meeb equipment / Commands: alpha builds only (G.alpha)
        for _, m in ipairs(PANEL_FX) do if (G.alpha == true or (m[1] ~= 'equip' and m[1] ~= 'cmd')) then fx[#fx + 1] = m; end end
        for i, m in ipairs(fx) do
            local cells = math.max(1, math.ceil(((imgui.CalcTextSize(m[2]) or 0) + fh + fs * 0.8) / cell));
            if (i > 1) then
                if ((col + cells) * cell > avail) then col = 0; else imgui.SameLine(); end
                imgui.SetCursorPosX(x + col * cell);
            end
            col = col + cells;
            local key = 'panel_fx_' .. m[1];
            local v = { theme.panel_fx[m[1]] == true };
            if (imgui.Checkbox(m[2] .. '##gui_' .. key, v)) then pc[key] = v[1]; extra(true); end
        end
        imgui.EndGroup();
        W.hover('Windows that take Own colour, Border and Rounding. Off: their usual plate '
            .. '(the party list: none).');
    end

    W.section('UI scale', 'Text and sizes of every MeebUI window. Also: /meebui scale <0.5-3>. '
        .. 'Party lists keep their own scale on top of this.');
    W.row_label('Scale', x);
    local scn = W.number('##gui_ui_scale', theme.ui_scale, 0.5, 3.0, { fmt = '%.2f', def = 1.0 });
    if (scn ~= nil and G.on_scale ~= nil) then G.on_scale(scn); end
    imgui.SameLine();
    if (imgui.Button('1x##gui_ui_scale_reset') and G.on_scale ~= nil) then G.on_scale(1.0); end

    W.section('Font', 'Every MeebUI window\'s font: any font installed in Windows, for every character on this PC. Also: /meebui font reset '
        .. 'puts the default back.');
    FP.setting('Font everywhere', 'all', imgui.GetFontSize(), 'The font of every MeebUI window: settings, hotbars, timers, meeb menus, treasure pool, minimap and the rest. '
        .. 'Point at one in the list to see it.');
    -- the windows that can have another one (each also on its own page)
    local own = FP.own();
    if (own ~= nil) then W.warn('With a font of their own: ' .. own .. '.', true); end
    if (W.fold('Another font for one window', 'gui_fonts')) then
        FP.setting('meebChat', 'chat', fs, 'The font of meebChat\'s lines, tabs and typing bar. For every character on this PC.');
        FP.setting('Target bar', 'bar', fs, 'The target bar and all that goes with it: sub-target, cast, skillchain and debuff panels, '
            .. 'focus target, self bar, meeb action bar. For every character on this PC.');
        FP.setting('Nameplates', 'plates', fs, 'The nameplates\' text. No pick: the target bar\'s font. For every character on this PC.');
        local P = package.loaded['modules/party'];
        if (P ~= nil and P.font_row ~= nil) then P.font_row('Party list'); end
        W.fold_end();
    end

    W.section('All characters');
    if (imgui.Button('Apply look to all characters##gui_look_all')) then
        AshitaCore:GetChatManager():QueueCommand(-1, ('/mss /meebui look set %s %s %s %s %s %.2f'):fmt(
            theme.current or theme.DEFAULT, theme.shape, theme.texture, theme.frame and 'on' or 'off', theme.panel_style,
            theme.panel_alpha));
    end
    W.hover('Sends preset, bar look and panel style to every character with /mss (MultiSend). '
        .. 'Each saves it in its own bar.lua.');

    W.section('Window spots', 'Lost a window off screen? Every MeebUI window, the hotbars, the party list and the '
        .. 'MeebSwap gear grid go back where a new install puts them, then MeebUI reloads. Sizes and every other setting '
        .. 'stay. In game: /meebui resetspots');
    if (W.confirm('Reset all window spots', 'gui_spots_reset')) then
        AshitaCore:GetChatManager():QueueCommand(-1, '/meebui resetspots');
    end
end

-- Your characters (a page of its own, dev 12-27: it was the foot of the Look tab): copy settings between them, and what a
-- new one starts with
local function page_chars()
    W.section('Copy settings', 'Between this character and your others on this PC: tick the parts, then copy to or from.');
    imgui.TextDisabled('Parts:');
    do  -- checkboxes on a grid of fixed cells, as Apply to
        local avail = imgui.GetContentRegionAvail();
        local fs, fh = imgui.GetFontSize(), imgui.GetFrameHeight();
        local cell, col, x0 = fs * 9.5, 0, imgui.GetCursorPosX();
        for k, p in ipairs(COPY_PARTS) do
            local cells = math.max(1, math.ceil(((imgui.CalcTextSize((p[2]:gsub('##.*$', ''))) or 0) + fh + fs * 0.8) / cell));
            if (k > 1) then
                if ((col + cells) * cell > avail) then col = 0; else imgui.SameLine(); end
                imgui.SetCursorPosX(x0 + col * cell);
            end
            col = col + cells;
            imgui.Checkbox(p[2], p[3]);
            if (imgui.IsItemHovered()) then imgui.SetTooltip(p[4]); end
        end
    end
    local parts, npart = {}, 0;
    for _, p in ipairs(COPY_PARTS) do if (p[3][1]) then parts[p[1]] = true; npart = npart + 1; end end
    if (npart == 0) then imgui.TextDisabled('Tick at least one part to copy.'); end

    imgui.Dummy({ 0, imgui.GetFontSize() * 0.3 });
    imgui.TextDisabled('To these characters:');
    local nbox = boxpick.draw('gui');
    if (not G.confirm_all) then
        if (nbox > 0 and npart > 0) then
            if (imgui.Button(('Copy to %d character(s)##gui_all'):fmt(nbox))) then G.confirm_all = true; end
            W.hover('The ticked parts of this character\'s settings over the ticked characters\' (their files in '
                .. 'config/addons/meebui/). Logged-in ones take them within 2 seconds. The files before go to each one\'s backup folder.');
        end
    else
        imgui.TextColored(WARN, ('Overwrite those parts on %d character(s)?'):fmt(nbox));
        if (imgui.Button('Yes, overwrite##gui_all_yes')) then
            G.confirm_all = false;
            if (G.on_apply_all ~= nil) then G.on_apply_all((boxpick.targets()), parts); end
        end
        imgui.SameLine();
        if (imgui.Button('Cancel##gui_all_no')) then G.confirm_all = false; end
    end

    -- the other way: another character's ticked parts over this one's
    if (G.other_chars ~= nil) then
        local now = os.clock();
        if (G.chars == nil or now - (G.chars_at or 0) > 5) then G.chars, G.chars_at = G.other_chars(), now; end
        local has = false;
        for _, d in ipairs(G.chars) do if (d == G.copy_src) then has = true; end end
        if (not has) then G.copy_src = nil; end
        imgui.Dummy({ 0, imgui.GetFontSize() * 0.3 });
        imgui.AlignTextToFramePadding();
        imgui.TextDisabled('From:');
        imgui.SameLine();
        local fs = imgui.GetFontSize();
        imgui.SetNextItemWidth(math.max(fs * 6, math.min(fs * 14,   -- (room for Copy here beside it)
            (imgui.GetContentRegionAvail() or 0) - (imgui.CalcTextSize('Copy here') or 0) - fs * 1.5)));
        if (imgui.BeginCombo('##gui_from', G.copy_src or 'pick a character')) then
            for _, d in ipairs(G.chars) do
                if (imgui.Selectable(d .. '##gui_from_' .. d, d == G.copy_src)) then G.copy_src = d; end
            end
            imgui.EndCombo();
        end
        if (G.copy_src ~= nil and npart > 0) then
            imgui.SameLine();
            if (W.confirm('Copy here', 'gui_from_go')) then G.on_copy_from(G.copy_src, parts); end
            W.hover('The ticked parts (above) of that character\'s settings over this character\'s. The files before go to its backup folder.');
        end
    end

    -- the starter: the settings new characters on this PC begin with (/meebui starter)
    if (G.on_starter ~= nil) then
        W.section('Starter', 'The settings new characters on this PC begin with. Also: /meebui starter');
        if (W.confirm('Save this character as starter', 'gui_starter_save')) then G.on_starter('save'); end
        W.hover('Every page of this character becomes what new characters on this PC start with (starter.lua).');
        imgui.SameLine();
        if (W.confirm('Put starter here', 'gui_starter_apply')) then G.on_starter('apply'); end
        W.hover('The starter over this character\'s settings; its old files go to its backup folder.');
    end
end

----------------------------------------------------------------------------------------------------
-- Party
----------------------------------------------------------------------------------------------------
local function page_party(party, c)
    party.draw_options();
end

-- Look & game UI page (its own Home tile, dev 12-16: it was a long scroll at the foot of Home; dev 12-17: the Look
-- page joined it as its first tab, so Home has one tile for both): tabs Look, Hide game frames, meeb clock, and
-- meeb menus (alpha builds only, G.alpha). The old 'look' page id still opens the Look tab (G.render).
local function gu_tabs()
    return (G.alpha == true) and { 'Look', 'Hide game frames', 'meeb clock', 'meeb menus' } or { 'Look', 'Hide game frames', 'meeb clock' };
end
local function gu_hide(c)
    W.section('Hide the game\'s frames', 'This character only. Same as Ashita\'s hideparty: '
        .. 'unload hideparty if you use these, it keeps showing them.');
    if (not hidegame.available()) then
        imgui.TextColored(WARN, 'Not found in this client: these do nothing.');
    end
    -- two columns so the switches fit on Home without scrolling; notes about a missing frame go under them
    local fs = imgui.GetFontSize();
    local cx = imgui.GetCursorPosX() + math.max(fs * 14, math.floor((imgui.GetContentRegionAvail() or fs * 28) / 2));
    local HIDES = {
        { "Party list##gui_hide_party", 'hide_game_party', nil },
        { "Spell cost box##gui_hide_cast", 'hide_game_castinfo', 'MP cost / Next box the game shows by its party list '
            .. 'while a spell or ability list is open. MeebUI\'s Menu recast info shows the same.' },
        { "Alliance lists##gui_hide_ally", 'hide_game_alliance', nil },
        { "Target frame##gui_hide_target", 'hide_game_target', "The game's target arrow goes with it (MeebUI's cursor takes its place)." },
        { "Status icons##gui_hide_status", 'hide_game_status', 'Your own buffs and debuffs the game draws (MeebUI\'s party '
            .. 'list shows them on your row). Method of statustimers (signatures by atom0s): statustimers hides them too, no need for both.' },
        { "Compass##gui_hide_compass", 'hide_game_compass', 'Method of hudbegone / UIBegone (one byte of the game\'s code, '
            .. 'put back when switched off). Unload hudbegone, UIBegone or FancyCompass if you use this.' },
        { "Clock##gui_hide_clock", 'hide_game_clock', 'Sends the game\'s own /clock off (switched off: /clock on). Stays hidden after MeebUI unloads.' },
    };
    for n, h in ipairs(HIDES) do
        if (n % 2 == 0) then imgui.SameLine(cx); end
        check(c, 'bar', h[1], h[2]);
        if (h[3] ~= nil) then W.hover(h[3]); end
    end
    local other = hidegame.castinfo_mismatch();
    if (other ~= nil) then
        imgui.TextColored(WARN, ('Spell cost box: not this client\'s (found %q), does nothing.'):format(other));
    end
    if (not hidegame.icons_found()) then
        imgui.TextColored(WARN, 'Status icons: the game code this changes was not found, does nothing.');
    elseif (hidegame.icons_kept()) then
        W.warn('Status icons already hidden since an earlier load: switched off, they come back after a game restart.', true);
    end
    if (hidegame.compass_state() == false) then
        imgui.TextColored(WARN, 'Compass: not found in this client, or another addon already changed it, does nothing.');
    end
    -- what MeebUI has for them (each also on its own page)
    W.section('MeebUI\'s in their place');
    SH.tick('bar', 'gh', 'show_menuinfo', 'Menu recast info', 'For the spell cost box, on the target bar: the cost and recast of the spell or ability '
        .. 'you point at in a list.');
    imgui.SameLine(cx);
    SH.tick('ring', 'gh', 'cursor', 'Cursor over your target');
    SH.tick('minimap', 'gh', 'compass', 'N E S W on the map', 'For the compass, on the minimap. North at the top, at the middle of each side of the map.');
    imgui.SameLine(cx);
    SH.tick('bar', 'gh', 'show_vclock', 'meeb clock', 'Vana\'diel time, day and weather.');
end
-- (on_map: the Minimap page's copy, only its switch while it is off)
local function gu_clock(c, on_map)
    W.section('meeb clock', 'Vana\'diel time, day of the week and weather, in place of the game\'s compass and clock.');
    check(c, 'bar', 'meeb clock##gui_vclock', 'show_vclock');
    W.hover('Drag it anywhere. Weather is read when you zone and when it changes. /meebui clock');
    if (on_map and c.show_vclock ~= true) then return; end
    if (not on_map) then
        SH.hide('ck', 'hide_game_clock', 'Hide the game\'s clock');
        SH.hide('ck', 'hide_game_compass', 'Hide the game\'s compass');
    end
    check(c, 'bar', 'On the minimap##gui_vclock_map', 'vclock_on_map');
    W.hover('A strip on meebMinimap, as wide as the map: the day\'s colour dot, time, day, weather icons. Off, or with '
        .. 'the minimap hidden: drag it anywhere.');
    if (c.vclock_on_map ~= false) then
        check(c, 'bar', 'Short strip##gui_vclock_icons', 'vclock_icons');
        W.hover('A dot in the day\'s colour, the time and the weather\'s icon; the day and weather in words when you '
            .. 'hover it. Off: the day in words too, across the map.');
        local x = label_col('Strip', 'Background', 'Frame');
        local pick = W.choice_row('Strip', SIDE_ITEMS, (c.vclock_map_top == true) and 'above' or 'below', 'gui_vclock_side', x);
        if (pick ~= nil) then c.vclock_map_top = (pick == 'above'); settings.save('bar'); end
        W.hover('Over the top edge of the map or under its bottom edge.');
        for _, e in ipairs({ { 'vclock_bg', 'Background', { 0.06, 0.05, 0.03, 0.75 } }, { 'vclock_frame', 'Frame', { 0.55, 0.45, 0.25, 1 } } }) do
            local key = e[1];
            local own = type(c[key]) == 'table';
            local p2 = W.choice_row(e[2], { { 'map', 'Map' }, { 'own', 'Own' } }, own and 'own' or 'map', 'gui_' .. key, x);
            if (p2 ~= nil) then
                c[key] = (p2 == 'own') and T{ e[3][1], e[3][2], e[3][3], e[3][4] } or false;
                settings.save('bar');
            end
            W.hover('Map: meebMinimap\'s own colours. Own: pick a colour; the bar under the square sets its opacity.');
            if (type(c[key]) == 'table') then
                local t = c[key];
                local v = { tonumber(t[1]) or 1, tonumber(t[2]) or 1, tonumber(t[3]) or 1, tonumber(t[4]) or 1 };
                imgui.SameLine();
                local changed = imgui.ColorEdit4('##gui_' .. key .. '_col', v,
                    bit.bor(ImGuiColorEditFlags_AlphaBar, ImGuiColorEditFlags_AlphaPreviewHalf, ImGuiColorEditFlags_NoInputs));
                if (changed) then c[key] = T{ v[1], v[2], v[3], v[4] }; end
                if (W.released(changed)) then settings.save('bar'); end
            end
        end
        slider(c, 'bar', 'Background opacity##vclock_bg_op', 'vclock_bg_op', 0, 100, '%.0f%%', true);
        slider(c, 'bar', 'Frame opacity##vclock_frame_op', 'vclock_frame_op', 0, 100, '%.0f%%', true);
    end
    check(c, 'bar', 'One line##gui_vclock_one', 'vclock_one_line');
    W.hover('Time, day and weather side by side. Off: three lines.');
    slider(c, 'bar', 'Text size##vclock_fs', 'vclock_fs', 50, 300, '%.0f%%', true);
end
-- meeb menus: a row each, its switch, text size and command. { key, name, text size key, command, what it does }
local GU_MENUS = {
    { 'cmd_replace', 'Commands', 'cmd_fs', '/mui cmd', 'In place of the game\'s command menu (the menu on the left). '
        .. 'Magic, Abilities, Trust and Items list what you can use; a click sends the same command the game would. '
        .. 'Arrows / numpad and Enter move and pick here (the pad: the crossbar\'s library buttons). Escape closes it as usual.' },
    { 'main_replace', 'Main menu', 'main_fs', '/mui main', 'Beside the game\'s main menu, which it hides: its two '
        .. 'command pages, rows in order. Keys and pad still move the game\'s hidden menu, and this one follows it; Enter '
        .. 'opens the row as usual. The Status, Magic, Synthesis, Abilities, Search and Region Info lists show beside it.' },
    { 'list_replace', 'Magic / Abilities list', 'list_fs', '/mui list', 'In place of the game\'s spell and ability lists: '
        .. 'its own rows in its order. Keys and pad still move the game\'s hidden list, and this one follows it; a click '
        .. 'sends the row\'s command.' },
    { 'equip_replace', 'Equipment', 'equip_fs', '/mui equip', 'In place of the game\'s Equipment menu. Click a slot, '
        .. 'then an item to wear it; right click a slot to take it off. Arrows / numpad and Enter move and pick here.' },
    { 'stat_replace', 'Status', 'stat_fs', '/mui status', 'Your character page drawn where the game\'s is, while the '
        .. 'game\'s Status menu is open.' },
    { 'items_replace', 'Items and shop list', 'items_fs', '/mui items', 'In place of the game\'s Items window and a '
        .. 'shop\'s buy list or another player\'s bazaar: the same rows, lit by the game\'s cursor, with the item\'s description. The game keeps the keys.' },
    { 'ki_replace', 'Key items', 'ki_fs', '/mui ki', 'Every key item you have, by name, with a Find box; a click shows '
        .. 'its description. Read only. /mui ki open: without the game\'s window.' },
    { 'yesno_replace', 'Yes / No', 'yesno_fs', '/mui yesno', 'In place of the game\'s yes/no questions (shop buy / sell, '
        .. 'merits, raise ...), and the KO box (time left, Back to Home Point). A click picks Yes or No, except on shop '
        .. 'questions, where only the keys do.' },
    { 'invite_replace', 'Party invites', 'invite_fs', '/mui invite', 'In place of the game\'s party and alliance '
        .. 'invites: who asks, and Join / Decline. Invites Autojoin answers itself are left to it.' },
    { 'choice_replace', 'NPC choices', 'choice_fs', '/mui choice', 'In place of the list an NPC shows when it asks you '
        .. 'to choose. A click on a row moves the game\'s cursor there; a click on the lit row picks it. When an NPC asks '
        .. 'for a number or a word, a box shows what you type; the game\'s own box stays too. The item an NPC is talking '
        .. 'about shows in a meeb box in place of the game\'s.' },
    { 'lists_replace', 'Other game lists', 'lists_fs', '/mui lists', 'Linkshell, Level Sync, Missions, Quests, the Mog '
        .. 'House and Auction House menus, the auction\'s item list (with a Find box) and price history, Help, Friend List, Blacklist, Titles, Search filters, Synthesis History and '
        .. 'Emotes as meeb lists with the game\'s own rows. Beside the game\'s windows: what is in the Delivery Box, your '
        .. 'auction sales, a trade and a guild shop, by name. /mui lists off <group> leaves one group to the game.' },
    { 'mapw_on', 'Map', nil, '/mui map window', 'The whole map of your zone and floor in place of the game\'s map '
        .. '(Menu > Map). The mouse wheel over it changes its size.' },
    { 'jobset_replace', 'Blue Magic / Automaton', 'jobset_fs', '/mui blu or /mui pup', 'Beside the game\'s Set Blue Magic and '
        .. 'automaton equipment menus: everything you can set, with a Find box. One click sets it or takes it off. The '
        .. 'commands open it anywhere.' },
};
local function gu_menus(c)
    W.section('meeb menus', 'Drawn in place of the game\'s own menus while they are open. The game keeps its keys; '
        .. 'Escape or a right click closes them. Hover a name for what it does.');
    W.warn('EXPERIMENTAL: some menus may not match the game yet. Untick to get the game\'s own back. Turning them on asks you to confirm once.');
    -- dev 12-22: "very easy to use, for players who don't read", not "an absolute clickbox infinite mess": one switch,
    -- one text size and easy-to-read text up front; one menu at a time and the rest folded away
    do
        local any = false;
        for _, m in ipairs(GU_MENUS) do if (c[m[1]] == true) then any = true; break; end end
        local v = { any };
        if (imgui.Checkbox('Use meeb menus##gui_menus_all', v)) then
            for _, m in ipairs(GU_MENUS) do c[m[1]] = v[1]; end
            settings.save('bar');
        end
        W.hover('Every meeb menu at once: Commands, the main menu, Magic / Abilities, Equipment, Status, Items, Key '
            .. 'items, Yes / No, invites, NPC choices, the other game lists and the map. Untick: the game\'s own menus '
            .. 'back. Choose menus below turns one at a time.');
        local n = W.number('Text size##gui_menus_fs', tonumber(c.cmd_fs) or 100, 50, 300, { int = true, fmt = '%.0f%%', def = 100 });
        if (n ~= nil) then
            for _, m in ipairs(GU_MENUS) do if (m[3] ~= nil) then c[m[3]] = n; end end
            settings.save('bar');
        end
        W.hover('Text size of every meeb menu (one menu\'s own size is under Choose menus).');
        local easy = { (c.menu_text_edge or 'off') ~= 'off' };
        if (imgui.Checkbox('Easy to read text##gui_menu_easy', easy)) then
            c.menu_text_edge = easy[1] and 'shadow' or 'off';
            settings.save('bar');
        end
        W.hover('A dark shadow round the meeb menus\' row text, easier to read over bright places. More has an outline instead.');
    end
    slider(c, 'bar', 'Panel opacity##gui_menu_op', 'menu_op', 10, 100, '%.0f%%', true);
    W.hover('How see-through the meeb menus are. The Look tab\'s Panels options (colour, border, corners) apply too.');
    check(c, 'bar', 'Load the meebhide plugin##gui_meebhide', 'meebhide_load', function () pcall(function () require('modules/hideplug').changed(); end); end);
    W.hover('MeebUI\'s small Ashita plugin: game windows a meeb menu replaces stop drawing altogether (their edge lines '
        .. 'and boxes too) and stop taking clicks. MeebUI puts it in Ashita\'s plugins folder and loads it; it needs a '
        .. 'recent Ashita. Off: unloaded, nothing changes. /mui meebhide on|off. For every game start, add /load meebhide '
        .. 'to your Ashita boot script (scripts\\default.txt unless your launcher names another).');
    if (W.fold('Choose menus', 'gui_menus_pick')) then
        if (imgui.BeginTable('##gu_menus', 2, ImGuiTableFlags_SizingFixedFit)) then
            imgui.TableSetupColumn('Menu');
            imgui.TableSetupColumn('Text size');
            imgui.TableHeadersRow();
            for _, m in ipairs(GU_MENUS) do
                imgui.TableNextRow();
                imgui.TableNextColumn();
                check(c, 'bar', m[2] .. '##gui_gum_' .. m[1], m[1]);
                W.hover(m[5] .. '  (' .. m[4] .. ')');
                imgui.TableNextColumn();
                if (c[m[1]] == true and m[3] ~= nil) then
                    slider(c, 'bar', '##gui_gumfs_' .. m[3], m[3], 50, 300, '%.0f%%', true);
                else
                    imgui.TextDisabled('-');
                end
            end
            imgui.EndTable();
        end
        W.fold_end();
    end
    W.section('Extra windows', 'Windows of their own, not in place of a game menu.');
    check(c, 'bar', 'meeb Network bar##gui_netbar', 'net_bar');
    W.hover('A small box with the game\'s connection value (0 = R0: the Meeble shows) and the packet bytes in / out '
        .. 'per second that MeebUI counts. Drag it where you like. /mui netbar');
    check(c, 'bar', 'EXP/LP+CP+EP tracker##gui_points', 'points_on');
    W.hover('The points tracker: EXP, capacity, limit and exemplar points per hour (last 10 minutes) and totals, plus job points and '
        .. 'merits earned. Capped gains still count. Drag it where you like. /mui points, /mui points reset');
    check(c, 'bar', 'meeb Conquest##gui_conq', 'conq_on');
    W.hover('Who holds each conquest region, days to the tally, your conquest points and the nations\' standing, from '
        .. 'the game\'s last conquest update. Read only. /mui conquest');
    check(c, 'bar', 'Content timer##gui_ctimer', 'ctimer_on');
    W.hover('Time left in Odyssey, Limbus and other timed content, in a panel of its own while it runs, with the '
        .. 'content\'s bars under it. /mui timer');
    check(c, 'bar', 'Also show the game\'s content gauges##gui_ctgauges', 'ctimer_gauges_show');
    W.hover('While the timer is on, the game\'s Izzat and Limbus gauges at the top left go off screen (the panel shows '
        .. 'their bars). Tick to keep them. /mui timer gauges');
    check(c, 'bar', 'meeb Merits beside the game\'s merit menus##gui_meritauto', 'merit_auto');
    W.hover('Your merits and job points in one window, shown while the game\'s Merit Points or Job Points menu is '
        .. 'open. Read only. /mui merits auto');
    imgui.SameLine();
    if (imgui.SmallButton('Show / hide##gui_merit_open')) then AshitaCore:GetChatManager():QueueCommand(-1, '/mui merits'); end
    W.hover('Shows or hides meeb Merits now (/mui merits).');
    if (W.more('menus')) then
        W.section('Rows and lists');
        local fs = imgui.GetFontSize();
        check(c, 'bar', 'Hide game menus before they show##gui_menu_prehide', 'menu_prehide');
        W.hover('Needs the meebhide plugin. A game menu a meeb menu has replaced once is kept hidden from its first frame '
            .. 'the next time it opens, so it no longer flashes. If no meeb menu takes it, the game\'s own shows a quarter '
            .. 'second later. Experimental.');
        check(c, 'bar', 'Commands lists A to Z##gui_cmd_az', 'cmd_az');
        W.hover('Magic, Abilities, Weapon Skills and Items in meeb Commands sorted by name. Off: the game\'s own order.');
        slider(c, 'bar', 'List background##gui_menu_list_op', 'menu_list_op', 0, 100, '%.0f%%', true);
        W.hover('How dark the box behind a menu\'s rows is (Magic, Abilities, Items...), over the panel. 0: just the panel.');
        do   -- dev 12-19: easier to read over bright places
            local EDGES = { { 'off', 'Off' }, { 'shadow', 'Shadow' }, { 'outline', 'Outline' } };
            local pk = W.choice_row('Row text edge', EDGES, c.menu_text_edge or 'off', 'gui_menu_edge', W.col());
            W.hover('A dark shadow or outline round the meeb menus\' row text.');
            if (pk ~= nil) then c.menu_text_edge = pk; pcall(settings.save, 'bar'); end
        end
        do   -- row text colour (dev 12-18)
            local TXT_OPTS = { { 'theme', 'Theme tint' }, { 'white', 'White' }, { 'accent', 'Theme accent' } };
            local cur = c.menu_text or 'theme';
            local lbl = TXT_OPTS[1][2];
            for _, o in ipairs(TXT_OPTS) do if (o[1] == cur) then lbl = o[2]; end end
            W.row_label('Row text', W.col());
            imgui.SetNextItemWidth(fs * 7);
            if (imgui.BeginCombo('##gui_menu_text', lbl)) then
                for _, o in ipairs(TXT_OPTS) do
                    if (imgui.Selectable(o[2] .. '##gui_menu_text_' .. o[1], cur == o[1])) then
                        c.menu_text = o[1];
                        settings.save('bar');
                    end
                end
                imgui.EndCombo();
            end
            W.hover('Colour of the meeb menus\' row names: white tinted toward the colour preset\'s accent, plain white, '
                .. 'or the accent itself.');
        end
        check(c, 'bar', 'Icons on rows##gui_menu_icons', 'menu_icons');
        W.hover('A small picture before each row of the main menu and Commands, and each item\'s own icon in Items.');
        check(c, 'bar', 'Mascot on titles##gui_menu_mascot', 'menu_mascot');
        W.hover('The theme\'s mascot (Meeble, or Daifuku with the Daifuku theme) before each menu\'s title.');
        check(c, 'bar', 'Border##gui_menu_border', 'menu_border', function () theme.set_panel_extra(c); end);
        W.hover('A border round each meeb menu, in the Look tab\'s border colour and width. On by default; '
            .. 'separate from Look > Border, which covers every window.');
        do   -- which side of a menu its nested list opens on (dev 12-17)
            local cur = (c.main_sub_side == 'right') and 'right' or 'left';
            W.row_label('Nested lists open', W.col());
            imgui.SetNextItemWidth(fs * 5);
            if (imgui.BeginCombo('##gui_sub_side', cur)) then
                for _, v in ipairs({ 'left', 'right' }) do
                    if (imgui.Selectable(v .. '##gui_sub_side_' .. v, v == cur)) then c.main_sub_side = v; settings.save('bar'); end
                end
                imgui.EndCombo();
            end
            W.hover('Which side of the menu a list opened from it shows on (Status, Region Info, Trust Ascension ...). '
                .. 'It goes on the other side when there is no room.');
        end
        if (c.ki_replace == true) then   -- where a picked key item's description shows (dev 12-15)
            local cur = c.ki_desc or 'below';
            W.row_label('Key item description', W.col());
            imgui.SetNextItemWidth(fs * 7);
            if (imgui.BeginCombo('##gui_ki_desc', cur)) then
                for _, v in ipairs({ 'below', 'above', 'left', 'right', 'detached' }) do
                    if (imgui.Selectable(v .. '##gui_kid_' .. v, v == cur)) then c.ki_desc = v; settings.save('bar'); end
                end
                imgui.EndCombo();
            end
            W.hover('Where a picked key item\'s description shows: under, over or beside the list, or detached in a window '
                .. 'of its own that you drag where you like. /mui ki desc <side>');
        end
        W.section('With meebChat');
        check(c, 'bar', 'Menus make room for meebChat and each other##gui_room', 'menu_room');
        W.hover('A meeb menu that would open over meebChat, another menu, your bars or the game\'s gil box is drawn at the nearest '
            .. 'clear place instead, and goes back to its own place once that is free. Where you put it stays saved. /mui room');
        check(c, 'bar', 'Lift game menus above meebChat##gui_lift', 'lift_menus');
        W.hover('A game menu or prompt in the lower half of the screen that meebChat covers (NPC choices, shop prompts, '
            .. 'spell lists...) moves up to just above meebChat, and goes back when it closes. Keys and clicks stay the '
            .. 'game\'s. /mui lift');
        check(c, 'bar', 'Hide the game\'s treasure pool window##gui_poolhide', 'pool_hide_native');
        W.hover('MeebUI\'s treasure pool shows in its place. /mui poolhide');
        check(c, 'bar', 'Hide the game\'s Network box##gui_nethide', 'net_hide_native');
        W.hover('The connection box at the top right (arrows, %, S and R). /mui nethide');
        W.section('Keys');
        check(c, 'bar', 'Numpad 5 doesn\'t switch to first person##gui_num5', 'block_num5');
        W.hover('Off by default. On: numpad 5 is kept from the game, so it no longer switches the camera between first and '
            .. 'third person. Stuck in first person? Press numpad 5 twice quickly: the second press goes to the game. (V on '
            .. 'the full keyboard layout and pressing the right stick switch the view too.) Typing a 5 in chat still works.');
        W.section('Frames on the game\'s windows');
        check(c, 'bar', 'meeb frame on the game\'s trade window##gui_tradeframe', 'trade_frame');
        W.hover('A frame and title (mascot, Trade, who you trade with) round the game\'s trade window and its gil box. '
            .. 'The trade itself stays the game\'s. /mui tradeframe');
        check(c, 'bar', 'meeb frame on the game\'s own lists##gui_nativeframe', 'native_frame');
        W.hover('Trust Ascension, Alter Ego Points, Merit Points, Job Points and Unity stay the game\'s lists; this puts the '
            .. 'meeb frame and title round them. /mui tradeframe native');
        check(c, 'bar', 'Target bar: frame colour per mode##gui_modeframes', 'mode_frames');
        W.hover('The sub-target and focus panels get a coloured frame: Switch Target from meeb Commands in your theme\'s '
            .. 'low-HP orange, any other pick (spell, ability, item) in its MP blue, the focus target in its TP-max gold. '
            .. '/mui modeframes');
    end
end
local function page_gameui(c)
    local i = G.gu_page;
    if (i == 2) then gu_hide(c); elseif (i == 3) then gu_clock(c); elseif (i == 4 and G.alpha == true) then gu_menus(c);
    else G.gu_page = 1; page_look(); end
end

----------------------------------------------------------------------------------------------------
-- Minimap (test)
----------------------------------------------------------------------------------------------------
local EDGES = { { 'map', 'Map edge' }, { 'off', 'None' } };

local function map_cmd(s) AshitaCore:GetChatManager():QueueCommand(-1, '/meebui map ' .. s); end

local function page_map(c, bar_cfg)
    local fs = imgui.GetFontSize();
    W.section('Minimap', 'The game\'s own map of the zone (an XIPivot overlay such as Remapster when you use one), '
        .. 'with dots. Mouse wheel over it: zoom, kept per zone and per character. Unload the Minimap plugin.');
    check(c, 'minimap', 'Use the minimap##gui_map_on', 'enabled');
    imgui.SameLine(0, fs * 2);
    if (not W.lock_all_box('Lock position##gui_map_lock')) then check(c, 'minimap', 'Lock position##gui_map_lock', 'lock'); end
    slider(c, 'minimap', 'Size##gui_map_size', 'size', 120, 600, '%.0f px', true);
    slider(c, 'minimap', 'Zoom in a new zone##gui_map_zoom', 'zoom', 1, 8, 'x%.2f');
    W.hover('Zones you zoomed in keep their own zoom.');
    local pick = W.choice_row('Grid edge', EDGES, c.edges, 'gui_map_edges', W.col());
    if (pick ~= nil) then c.edges = pick; settings.save('minimap'); end
    W.hover('Map edge: the map\'s own lettered border pinned to the sides (XIUI+ style), about as thick as the text '
        .. 'so its letters read. None: the map only.');
    check(c, 'minimap', 'N E S W letters##gui_map_compass', 'compass');
    W.hover('North at the top (the map is north-up), at the middle of each side, inside the grid edge.');
    SH.hide('mm', 'hide_game_compass', 'Hide the game\'s compass');
    slider(c, 'minimap', 'Map brightness##gui_map_bright', 'bright', 0.3, 1, '%.2f');
    W.hover('0.40: about as dark and warm as the game\'s own map window draws the map. 1: the image as it is.');
    slider(c, 'minimap', 'Map opacity##gui_map_alpha', 'opacity', 0.2, 1, '%.2f');
    slider(c, 'minimap', 'Dot size##gui_map_dot', 'dot', 2, 8, '%.0f px', true);
    check(c, 'minimap', 'Full colour art for the older maps##gui_map_art', 'art', function () map_cmd('reload'); end);
    W.hover('Remapster\'s own full colour pictures (shipped with MeebUI, CC BY-SA 4.0) for the 110 maps its DATs keep at '
        .. '256 colours: Bastok, Windurst, Jeuno, the older fields and dungeons. Off: those maps from their DATs, cleaned.');

    W.section('Dots');
    check(c, 'minimap', 'Party##gui_map_party', 'party');
    imgui.SameLine(fs * 9);
    check(c, 'minimap', 'Alliance##gui_map_ally', 'alliance');
    check(c, 'minimap', 'Players##gui_map_pcs', 'pcs');
    W.hover('Other players within 120 yalms, not in your party or alliance: small light grey dots, under NPCs and '
        .. 'monsters.');
    imgui.SameLine(fs * 9);
    check(c, 'minimap', 'Pet##gui_map_pet', 'pet');
    check(c, 'minimap', 'NPCs##gui_map_npcs', 'npcs');
    imgui.SameLine(fs * 9);
    check(c, 'minimap', 'Monsters##gui_map_mobs', 'mobs');
    W.hover('Yellow: unclaimed. Red: claimed by your party or alliance. Pink: claimed by others.');
    check(c, 'minimap', 'Target ring##gui_map_target', 'target');

    gu_clock(bar_cfg, true);

    if (not W.more('map')) then return; end
    W.section('Floors');
    check(c, 'minimap', 'Ask the game which floor you are on##gui_map_floors', 'floors');
    W.hover('Calls one of the game\'s own functions (XIUI+ method). Picks the map in zones with several maps, and '
        .. 'tells spots a zone\'s one map leaves out (Reisenjima\'s Domain Invasion area). If MeebUI ever reports a '
        .. 'crash during "minimap: floor lookup", switch this off: zones with several maps then show no map.');
    if (imgui.Button('Map details (only you see them)##gui_map_info')) then map_cmd('info'); end
    W.hover('Writes the minimap\'s details to your own chat log: map table, floor lookup, zone, maps, your position. '
        .. 'Only on your screen: nothing is sent to party, linkshell or anyone. For a bug report. '
        .. 'Also: /meebui map info.');
    imgui.SameLine();
    if (imgui.Button('Reload map images##gui_map_reload')) then map_cmd('reload'); end
    W.hover('Reads the map pictures again (after adding or changing an XIPivot map pack). Also: /meebui map reload.');
end

----------------------------------------------------------------------------------------------------
-- Battle log (SimpleLog inside MeebUI: modules/chatlog.lua; key in bar.lua)
----------------------------------------------------------------------------------------------------
function SH.chatlog(c)
    local on = { c.chatlog_on == true };
    if (imgui.Checkbox('Use the battle log##gui_chat_on', on)) then
        c.chatlog_on = on[1];
        if (G.chatlog ~= nil) then
            if (on[1]) then G.chatlog.start(); else G.chatlog.stop(); end
        end
        settings.save('bar');
    end
    W.hover('This character. The first time, its old SimpleLog settings are brought over. Changes here are saved '
        .. 'at once. /bmod opens this page.');
end
local function page_chat(c, tab)
    if ((tab or 1) > 1 and not (c.chatlog_on and G.chatlog ~= nil and G.chatlog.running())) then
        SH.chatlog(c);
        imgui.TextDisabled('Its options show here while it is on.');
        return;
    end
    if ((tab or 1) == 1) then
    W.section('Battle log', 'SimpleLog (Battlemod for Ashita, by Spike2D) inside MeebUI: battle messages on one line, '
        .. 'filters and colours. Unload the simplelog addon when this is on, or lines show twice.');
    SH.chatlog(c);
    end
    if (c.chatlog_on and G.chatlog ~= nil and G.chatlog.running()) then
        local i = tab or G.chat_page;
        i = (i >= 1 and i <= #chatpage.TABS) and i or 1;
        chatpage.draw(i, G.chatlog); -- (each tab opens with its own sections: no heading of the tab's name over them)
    end
end

----------------------------------------------------------------------------------------------------
-- AAEV
----------------------------------------------------------------------------------------------------
local function page_aaev(c, aaev)
    local on = { c.enabled == true };
    if (imgui.Checkbox('Use AAEV (auto-attack chart)', on)) then
        aaev.set_enabled(on[1]);
    end
    if (not c.enabled) then
        W.hover('Off: no 0x028 parsing, no chart.');
        return;
    end
    local pages = aaev.CONFIG_PAGES;
    local i = (G.aaev_page >= 1 and G.aaev_page <= #pages) and G.aaev_page or 1;
    W.section(pages[i]);
    aaev.draw_config_page(i);
    W.section('Tools');
    aaev.draw_config_footer();
end

----------------------------------------------------------------------------------------------------
-- Window
----------------------------------------------------------------------------------------------------
----------------------------------------------------------------------------------------------------
-- meebTimers (keys in bar.lua)
----------------------------------------------------------------------------------------------------
local TIMER_KINDS = { { 'song', 'Songs' }, { 'roll', 'Rolls' }, { 'sp', 'SP abilities' }, { 'ja', 'Job abilities' },
    { 'magic', 'Magic buffs' }, { 'other', 'Other (food, etc.)' } };
local TM_KIND_KEY = { }; for _, k in ipairs(TIMER_KINDS) do TM_KIND_KEY[k[1]] = true; end

local rc_spell_q, rc_spell_known = { '' }, true;
local buff_q, rc_q = { '' }, { '' };

-- ticks laid out in as many columns of 11 font-widths as fit (one on a narrow window)
local function grid_cols()
    local fs = imgui.GetFontSize();
    local avail = imgui.GetContentRegionAvail();
    if (type(avail) == 'table') then avail = avail[1] or avail.x; end
    return math.max(1, math.min(3, math.floor((tonumber(avail) or fs * 33) / (fs * 11)))), fs * 11;
end

-- searchable, bordered tick list (Buffs, Abilities, Spells look and work the same)
local function tick_box(id, q, hint)
    imgui.PushItemWidth(imgui.GetFontSize() * 12);
    imgui.InputText('Search##' .. id .. 'q', q, 48);
    imgui.PopItemWidth();
    if (hint ~= nil) then imgui.SameLine(); imgui.TextDisabled(hint); end
    imgui.BeginChild('##' .. id .. 'l', { 0, imgui.GetFontSize() * 9 }, ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true);
    return (q[1] or ''):lower();
end

local function show_mode(c, key, id)
    local x = W.col();
    local pick = W.choice_row('Show', { { 'all', 'All but hidden' }, { 'only', 'Only ticked' } }, c[key] or 'all', id, x);
    if (pick ~= nil) then c[key] = pick; settings.save('bar'); end
    return c[key] == 'only';
end

-- Which buffs show. Two saved things decide it (timers.lua): the kind's own switch (timers_song ...) and the list of the
-- mode picked. The page asks once: All but hidden has the kind switches and ticks that hide; Only ticked has one tick
-- per kind that is both. A tick always says what happens: a buff that a whole kind or group already shows or hides is
-- ticked and grey, and in Only ticked a buff of a switched-off kind is unticked, whatever the list still has.
local function kind_on(c, kind) return c['timers_' .. kind] ~= false; end
-- a pick in a switched-off kind: the kind back on, for that pick only (not all of the kind)
local function kind_wake(c, kind)
    if (kind_on(c, kind)) then return; end
    c['timers_' .. kind] = true;
    if (timers.rc_listed(c.timers_buff_only, 'g.' .. kind)) then c.timers_buff_only = timers.rc_toggle(c.timers_buff_only, 'g.' .. kind); end
end
local function pick_set(c, key, name, on)
    if (timers.rc_listed(c[key], name) ~= on) then c[key] = timers.rc_toggle(c[key], name); end
end
local function buff_picker(c, timers)
    local only = show_mode(c, 'timers_buff_mode', 'tm_bmode');
    W.hover('All but hidden: every buff of the ticked kinds, less the ones you hide. Only ticked: nothing but what you tick.');
    local key = only and 'timers_buff_only' or 'timers_buff_hide';
    local ncol, cw = grid_cols();
    local cx, i = imgui.GetCursorPosX(), 0;
    local function cell()
        local col = i % ncol;
        if (col > 0) then imgui.SameLine(cx + cw * col); end
        i = i + 1;
    end
    imgui.TextDisabled(only and 'Show all of a kind' or 'Kinds shown');
    if (not only) then
        for _, k in ipairs(TIMER_KINDS) do cell(); check(c, 'bar', k[2] .. '##tm_' .. k[1], 'timers_' .. k[1]); end
        imgui.TextDisabled('Hide whole groups');
        i = 0;
    end
    -- (a kind in Only ticked: ticked when it is switched on and all of it is in the list)
    local function whole(kind) return only and kind_on(c, kind) and timers.rc_listed(c[key], 'g.' .. kind); end
    -- one tick: covered: already so through its whole kind or group
    local function tick(label, covered, on, kind, name)
        if (covered) then
            imgui.BeginDisabled();
            imgui.Checkbox(label, { true });
            imgui.EndDisabled();
            return;
        end
        local v = { on };
        if (imgui.Checkbox(label, v)) then
            if (only and v[1] and name == 'g.' .. kind) then c['timers_' .. kind] = true;
            elseif (only and v[1]) then kind_wake(c, kind); end
            pick_set(c, key, name, v[1]);
            settings.save('bar');
        end
    end
    for _, g in ipairs(timers.GROUPS) do
        if (only or g.kind == nil) then
            cell();
            local kind = g.kind or g.of;
            local covered = g.kind == nil and (whole(kind) or (not only and not kind_on(c, kind)));
            local on = timers.rc_listed(c[key], 'g.' .. g.key) and (not only or kind_on(c, kind));
            tick(g.label .. '##tm_bg_' .. g.key, covered, on, kind, 'g.' .. g.key);
        end
    end
    local list = c[key] or '|';
    local q = tick_box('tm_b', buff_q, only and 'or one by one' or 'Tick to hide');
    local shown, done = 0, {};
    local function row(e, on)
        done[e.id] = true;
        shown = shown + 1;
        local kind = (TM_KIND_KEY[e.kind] ~= nil) and e.kind or 'other';
        local by = (whole(kind) or (not only and not kind_on(c, kind))) and (timers.KIND_LABEL[kind] or '') or nil;
        if (by == nil and kind_on(c, kind)) then
            for _, g in ipairs(timers.GROUPS) do
                if (timers.group_has(g, e.id) and timers.rc_listed(c[key], 'g.' .. g.key)) then by = g.label; end
            end
        end
        tick(e.name .. '##tm_b_' .. e.id, by ~= nil, on and (not only or kind_on(c, kind)), kind, tostring(e.id));
        imgui.SameLine();
        imgui.TextDisabled((by ~= nil) and (by .. (only and ': all shown' or ': all hidden')) or (timers.KIND_LABEL[e.kind] or ''));
    end
    local function match(e) return q == '' or e.low:find(q, 1, true) ~= nil; end
    -- ticked first, then this session's buffs, then (searching) every other buff
    for n in list:gmatch('%d+') do
        local e = timers.buff_entry(tonumber(n));
        if (e ~= nil and not done[e.id] and match(e)) then row(e, true); end
    end
    for _, e in ipairs(timers.buffs_seen()) do
        if (not done[e.id] and match(e)) then row(e, false); end
    end
    if (q ~= '') then
        for _, e in ipairs(timers.buffs_all()) do
            if (not done[e.id] and match(e)) then
                if (shown >= 300) then imgui.TextDisabled('... type more to narrow'); break; end
                row(e, false);
            end
        end
    end
    if (shown == 0) then imgui.TextDisabled((q == '') and 'Buffs you get show here. Or type a name to find one.' or 'No buff by that name.'); end
    imgui.EndChild();
end

-- Recasts: abilities seen this session (and any already listed), in the same box as buffs
local function rc_picker(c, timers)
    local only = show_mode(c, 'timers_rc_mode', 'tm_rcmode');
    W.hover('All but hidden: tick an ability to hide it. Only ticked: only ticked abilities show.');
    local key = only and 'timers_rc_only' or 'timers_rc_hide';
    local seen = timers.rc_seen();
    -- names already in the list but not seen this session stay listed (so they can be unticked)
    local have = {};
    for _, e in ipairs(seen) do have[e.name] = true; end
    for nm in (c[key] or ''):gmatch('[^|]+') do if (not have[nm]) then seen[#seen + 1] = { name = nm, cat = '' }; end end
    local q = tick_box('tm_rcp', rc_q, only and 'Tick to show' or 'Tick to hide');
    local shown = 0;
    for _, e in ipairs(seen) do
        if (q == '' or e.name:lower():find(q, 1, true)) then
            shown = shown + 1;
            local v = { timers.rc_listed(c[key], e.name) };
            if (imgui.Checkbox(e.name .. '##tm_rcp_' .. e.name, v)) then
                c[key] = timers.rc_toggle(c[key], e.name);
                settings.save('bar');
            end
        end
    end
    if (shown == 0) then imgui.TextDisabled((#seen == 0) and 'Use an ability: it shows up here to pick.' or 'No ability by that name.'); end
    imgui.EndChild();
end

local function rc_spells(c, timers)
    local q = tick_box('tm_rcs', rc_spell_q);
    local pl = AshitaCore:GetMemoryManager():GetPlayer();
    local list = c.timers_rc_spell_list or '|';
    local shown = 0;
    local function row(e, on)
        local v = { on };
        if (imgui.Checkbox(e.name .. '##tm_rcs_' .. e.id, v)) then
            c.timers_rc_spell_list = timers.rc_toggle(c.timers_rc_spell_list, e.name);
            settings.save('bar');
        end
    end
    -- picked first, then the rest matching the search
    for _, e in ipairs(timers.spells()) do
        if (timers.rc_listed(list, e.name) and (q == '' or e.low:find(q, 1, true))) then shown = shown + 1; row(e, true); end
    end
    if (q ~= '' or rc_spell_known) then
        for _, e in ipairs(timers.spells()) do
            if (not timers.rc_listed(list, e.name) and (q == '' or e.low:find(q, 1, true))
                and (not rc_spell_known or (pl ~= nil and pl:HasSpell(e.index)))) then
                shown = shown + 1;
                if (shown > 300) then imgui.TextDisabled('... type to narrow'); break; end
                row(e, false);
            end
        end
    end
    if (shown == 0) then imgui.TextDisabled('Type a spell name, or tick Known only.'); end
    imgui.EndChild();
    local m = { rc_spell_known };
    if (imgui.Checkbox('Known only##tm_rcsk', m)) then rc_spell_known = m[1]; end
    W.hover('List only spells you know (searching still finds the rest).');
end

-- the You page's Buffs, Debuffs and Recasts tabs (timers.TABS)
-- Timers: how a box is drawn, 'list' (rows with bars) or 'bar' (one row of icons, the time under each)
local VIEW_MODES = { { 'list', 'List' }, { 'bar', 'Row of icons' }, { 'tbar', 'On target bar' } };
-- the Timers tabs' row labels' column: past the widest (Show as, Time bar, Warning)
local tm_x = W.col;
local function view_mode(c, key, def, id)
    local x = tm_x();
    local pick = W.choice_row('Show as', VIEW_MODES, c[key] or def, id, x);
    if (pick ~= nil) then c[key] = pick; settings.save('bar'); end
    W.hover('List: a row per timer with its bar. Row of icons: side by side, the time under each, more rows when '
        .. 'there are more than the per-row number. Each box (buffs, debuffs, recasts) has its own.');
    return (c[key] or def) == 'bar';
end
-- List: the time bar as a line under the icon (the row beside it all text) or under the name, as before
local function bar_pos(c, key, id)
    local x = tm_x();
    local pick = W.choice_row('Time bar', { { 'icon', 'Under icon' }, { 'text', 'Under name' } }, c[key] or 'icon', id, x);
    if (pick ~= nil) then c[key] = pick; settings.save('bar'); end
    W.hover('Under icon: a thin line as wide as the icon, so the name and time get the whole row. '
        .. 'Under name: the longer bar under the text.');
end
-- Grow leftward (row of icons): the right edge (rkey) stays put; the left edge follows it, so nothing to convert off
local function grow_left(c, key, rkey, id)
    check(c, 'bar', 'Grow leftward##' .. id, key, function () c[rkey] = nil; end);
    W.hover('The right edge stays put and new icons go to its left, for a spot with something on its right.');
end

-- A box's colours and text (the same on Buffs, Debuffs and Recasts): Colour (the wash and left stripe), Text, Warning
-- (the time near its end), Flash (recasts: READY), each Theme (its own, or a swatch of the colour preset) or Own;
-- then Background and Text size. timers.lua: M.accent, box_cols.
local TM_DEF_ACC = { b = 'hp_full', d = 'hp_0', r = 'menu_ja' };
local function tm_save() settings.save('bar'); end
local function rgb_white() return 232, 236, 240; end
local function rgb_amber() return 255, 190, 90; end
local function rgb_green() return 120, 230, 150; end
local function box_colour(c, which, col_key, id)
    imgui.TextDisabled('Colours and text');
    local x = tm_x();
    local dk = TM_DEF_ACC[which];
    W.colour_opt(c, 'Colour', col_key, id, x, 'The box\'s own',
        function () local p = theme.P[dk]; return p[1], p[2], p[3]; end, tm_save);
    W.hover('A wash over the box and a stripe on its left edge, so buffs, debuffs and recasts tell apart at a glance. '
        .. 'Theme: its own colour from the preset (buffs HP, debuffs low HP, recasts job ability), or pick one of your '
        .. 'colour preset\'s; it follows the preset. Own: any colour.');
    W.colour_opt(c, 'Text', 'timers_tcol_' .. which, id .. '_t', x, 'White (default)', rgb_white, tm_save);
    W.hover('Names and times. Theme: white, or one of the preset\'s swatch. Own: any colour.');
    W.colour_opt(c, 'Warning', 'timers_wcol_' .. which, id .. '_w', x, 'Amber (default)', rgb_amber, tm_save);
    W.hover((which == 'b') and 'The time left at Warn at or fewer seconds.'
        or ((which == 'd') and 'The time left near its end: its last 10 s (row of icons), or Warn at on the Buffs tab (list).'
            or 'Charges: the count while none is back.'));
    if (which == 'r') then
        W.colour_opt(c, 'Flash', 'timers_fcol_r', id .. '_f', x, 'Green (default)', rgb_green, tm_save);
        W.hover('READY: its text, bar and the frame that flashes as a recast comes back, and charges that are back.');
    end
    slider(c, 'bar', 'Background##tm_card_' .. which, 'timers_bg_' .. which, 0, 100, '%.0f%%', true);
    W.hover('How solid this box\'s card is: its background and the Colour wash over it. 0: no card, the icons and '
        .. 'text only. The panel opacity you picked for every window applies on top.');
    slider(c, 'bar', 'Text size##tm_fs_' .. which, 'timers_fs_' .. which, 50, 200, '%.0f%%', true);
    W.hover('This box\'s names and times, as a % of MeebUI\'s text size. '
        .. 'Rows grow or shrink to fit. Needs Ashita 4.3 or later.');
end

-- Your rows on the target bar: the frame round each icon, per kind (its box's Colour), for the kinds that are there
local function frame_col(c, label, which, key, x)
    local dk = TM_DEF_ACC[which];
    W.colour_opt(c, label, key, 'tm_fr' .. which, x, 'Default',
        function () local p = theme.P[dk]; return p[1], p[2], p[3]; end, tm_save);
    W.hover('The frame round each icon. Theme: its own colour from the preset (buffs HP, debuffs low HP, recasts job '
        .. 'ability), or pick one. Own: any colour. The same setting as its own box\'s Colour.');
end
function SH.frame_cols(c)
    local x = math.max(tm_x(), imgui.CalcTextSize('Recast frames') + imgui.GetFontSize());
    if (c.timers_bmode == 'tbar') then frame_col(c, 'Buff frames', 'b', 'timers_bcol', x); end
    if (c.timers_dmode == 'tbar' and c.timers_debuff ~= false) then frame_col(c, 'Debuff frames', 'd', 'timers_dcol', x); end
    if (c.timers_rcmode == 'tbar' and c.timers_rc ~= false) then frame_col(c, 'Recast frames', 'r', 'timers_rccol', x); end
end

-- Width's low end: the narrowest the box can be drawn as it is now (timers.minw; 60 before it has been drawn).
-- At it, 'narrowest' beside the number, so the grey - reads as the limit.
local function width_lo(key)
    local m = timers.minw and tonumber(timers.minw[key]);
    return math.min(400, math.max(40, math.ceil(m or 60)));
end
local function width_slider(c, label, key)
    local d = G.DEF and G.DEF.bar and G.DEF.bar[key];
    local n = W.number(label, c[key], width_lo(key), 400,
        { int = true, fmt = '%.0f', def = (type(d) == 'number') and d or nil, lo_note = 'narrowest' });
    if (n ~= nil) then c[key] = n; settings.save('bar'); end
end

-- Fixed size: the box keeps one size (a card) whatever comes and goes; its contents fit inside it
local function fixed_card(c, pre, row, id)
    check(c, 'bar', 'Fixed size##' .. id, pre .. 'fix');
    W.hover(row and 'The box stays this size, set by Icons per row (0: 8) and Rows, and hides when empty. '
            .. 'It grows only when more come than fit.'
        or 'The box stays this size, set by Rows per column (0: 4) and Columns, and hides when empty, so it never '
            .. 'changes shape as timers come and go. It grows only when more come than fit.');
    if (c[pre .. 'fix'] == true) then
        slider(c, 'bar', (row and 'Rows##' or 'Columns##') .. id .. 'n', pre .. 'fixn', 1, 10, '%.0f', true);
    end
end

-- The three tabs keep one order, so a control is where it is on the others: the box's switch, Show as; sizes (Width or
-- Icon size, Time bar, per row / per column); Grow upward, Grow leftward; Fixed size; Colours and text; its timing
-- (Warn at, READY for); the kinds.
local function grow_up(c, key, ykey, bykey, h, id)
    check(c, 'bar', 'Grow upward##' .. id, key, function ()
        -- keep the box where it is: off, its top goes back to where the bottom-anchored box's top is now
        local bh = timers[h];
        if (c[key] ~= true and c[bykey] ~= nil and bh ~= nil) then c[ykey] = c[bykey] - bh; end
        c[bykey] = nil;
    end);
    W.hover('The bottom edge stays put and the box grows up from it, so it can sit on top of the minimap or hotbar '
        .. 'and stay there whatever its size.');
end

-- (you: drawn under its row on Target bar > You & focus, which picks where the box is and lays out the target bar's rows)
local function tab_tm_buffs(c)
    W.section('Buff bars');
    local row = view_mode(c, 'timers_bmode', 'list', 'tm_bview');
    local tbar = (c.timers_bmode == 'tbar');   -- Kinds shown and the buff list apply there too (timers.lua self_buffs)
    if (tbar) then
        SH.your_rows(c);
        W.section('Buffs shown');
    elseif (row) then
        slider(c, 'bar', 'Icon size##tm_bsz', 'timers_bsize', 12, 64, '%.0f', true);
        slider(c, 'bar', 'Icons per row##tm_brows', 'timers_rows', 0, 20, '%.0f', true);
        W.hover('More buffs than this go on in another row. 0: one row.');
    else
        width_slider(c, 'Width##tm_w', 'timers_w');
        W.hover('The narrowest it can go is set by the icon size, the time and the columns: at it, the - button '
            .. 'greys out and \'narrowest\' shows. A smaller icon size or fewer columns lets it go narrower.');
        local was = tonumber(c.timers_lsize) or 0;
        slider(c, 'bar', 'Icon size##tm_lsz', 'timers_lsize', 0, 48, '%.0f', true, function (k)
            -- 1 - 11 is too small to see: up from 0 goes straight to 12, down from 12 back to 0
            local v = tonumber(c[k]) or 0;
            if (v > 0 and v < 12) then c[k] = (v > was) and 12 or 0; end
        end);
        W.hover('Bigger icons make taller rows. 0: as tall as the text.');
        bar_pos(c, 'timers_bbarpos', 'tm_bbar');
        slider(c, 'bar', 'Rows per column##tm_brows', 'timers_rows', 0, 20, '%.0f', true);
        W.hover('More rows than this go on in another column. The columns share the Width, so the list never gets wider: '
            .. 'each bar shows its icon and a short time (23m), and its name and exact time when you hover it. 0: one column.');
    end
    if (not tbar) then
        grow_up(c, 'timers_up', 'timers_y', 'timers_by', 'b_h', 'tm_bup');
        if (row) then grow_left(c, 'timers_bleft', 'timers_brx', 'tm_bleft'); end
        fixed_card(c, 'timers_b', row, 'tm_bfix');
        box_colour(c, 'b', 'timers_bcol', 'tm_bcol');
        slider(c, 'bar', 'Warn at (s left)##tm_warn', 'timers_warn', 0, 60, '%.0f', true);
        W.hover('The time left changes to the Warning colour at this many seconds or fewer.');
    end
    imgui.Dummy({ 0, imgui.GetFontSize() * 0.3 });
    buff_picker(c, timers);
end

local function tab_tm_debuffs(c)
    W.section('Debuffs on you');
    check(c, 'bar', 'Debuff strip##tm_deb', 'timers_debuff');
    W.hover('Icon and time left on a box in its Colour (theme: red), no names (hover an icon for its name and exact time). '
        .. 'Row of icons: a frame in that colour that pulses in the last 10 s.');
    local row = view_mode(c, 'timers_dmode', 'bar', 'tm_dview');
    if (c.timers_dmode == 'tbar') then
        if (c.timers_debuff ~= false) then SH.your_rows(c); end
        return;
    end
    if (row) then
        slider(c, 'bar', 'Icon size##tm_dsz', 'timers_dsize', 12, 64, '%.0f', true);
        slider(c, 'bar', 'Icons per row##tm_drow', 'timers_drow', 0, 20, '%.0f', true);
        W.hover('More debuffs than this go on in another row. 0: one row.');
    else
        width_slider(c, 'Width##tm_dw', 'timers_dw');
        bar_pos(c, 'timers_dbarpos', 'tm_dbar');
        slider(c, 'bar', 'Rows per column##tm_drow', 'timers_drow', 0, 20, '%.0f', true);
        W.hover('More rows than this go on in another column, sharing the Width. 0: one column.');
    end
    grow_up(c, 'timers_dup', 'timers_dy', 'timers_dby', 'd_h', 'tm_dup');
    if (row) then grow_left(c, 'timers_dleft', 'timers_drx', 'tm_dleft'); end
    fixed_card(c, 'timers_d', row, 'tm_dfix');
    box_colour(c, 'd', 'timers_dcol', 'tm_dcol');
end

local function tab_tm_recasts(c)
    W.section('Recasts');
    check(c, 'bar', 'Recast list##tm_rc', 'timers_rc');
    W.hover('Your abilities on recast, soonest first, with a bar that fills back up. READY in its Flash colour when one '
        .. 'comes back. Off: the sample still shows on this page.');
    if (c.timers_rc == false) then imgui.SameLine(); imgui.TextDisabled('off: the sample shows only on this page'); end
    local row = view_mode(c, 'timers_rcmode', 'list', 'tm_rcview');
    local tbar = (c.timers_rcmode == 'tbar');   -- the kinds and the ability list apply there too (timers.lua rc_shown)
    if (tbar) then
        if (c.timers_rc ~= false) then SH.your_rows(c); end
        W.section('Recasts shown');
    elseif (row) then
        slider(c, 'bar', 'Icon size##tm_rsz', 'timers_rsize', 12, 64, '%.0f', true);
        W.hover('Each recast shows its hotbar picture, dimmed while on recast (from the hotbar icon pack).');
        slider(c, 'bar', 'Icons per row##tm_rcrows', 'timers_rc_rows', 0, 20, '%.0f', true);
        W.hover('More recasts than this go on in another row. 0: one row.');
    else
        width_slider(c, 'Width##tm_rw', 'timers_rw');
        slider(c, 'bar', 'Rows per column##tm_rcrows', 'timers_rc_rows', 0, 20, '%.0f', true);
        W.hover('More rows than this go on in another column. The columns share the Width, so the box never gets wider: '
            .. 'names are shortened (Flourishes III: Flou. III) and READY shows as the full bar. 0: one column.');
        check(c, 'bar', 'Soonest column on the right##tm_rcleft', 'timers_rc_left');
        W.hover('With more than one column: the soonest rows in the right column, nearest a minimap at the bottom right. '
            .. 'Unchecked: in the left one.');
    end
    if (not tbar) then
        grow_up(c, 'timers_rc_up', 'timers_ry', 'timers_rby', 'rc_h', 'tm_rcup');
        if (row) then grow_left(c, 'timers_rc_bleft', 'timers_rc_brx', 'tm_rcbleft'); end
        fixed_card(c, 'timers_rc', row, 'tm_rcfix');
        box_colour(c, 'r', 'timers_rccol', 'tm_rccol');
    end
    slider(c, 'bar', 'READY for (s)##tm_rcr', 'timers_rc_ready', 0, 30, '%.0f', true);
    W.hover('0: gone as soon as it is back.');
    imgui.TextDisabled('Kinds tracked');
    check(c, 'bar', 'SP abilities##tm_rcsp', 'timers_rc_sp');
    imgui.SameLine();
    check(c, 'bar', 'Job abilities##tm_rcja', 'timers_rc_ja');
    imgui.SameLine();
    check(c, 'bar', 'Pet commands##tm_rcpet', 'timers_rc_pet');
    W.hover('Pet commands: Blood Pact Rage / Ward, Ready / Sic, Reward, Call Beast, Call Wyvern, Spirit Link, '
        .. 'Deep Breathing, Steady Wing, Activate, Repair, Deploy, Deactivate, Retrieve.');
    local right = (imgui.GetCursorPosX() or 0) + (imgui.GetContentRegionAvail() or 0);
    imgui.SameLine();
    if (imgui.GetCursorPosX() + imgui.GetFrameHeight() + W.button_w('Spells') > right) then imgui.NewLine(); end   -- (no room: the next row)
    check(c, 'bar', 'Spells##tm_rcs', 'timers_rc_spells');
    W.hover('Only the spells you tick (in the list that opens below) are tracked.');
    imgui.Dummy({ 0, imgui.GetFontSize() * 0.3 });
    rc_picker(c, timers);
    if (c.timers_rc_spells == true) then
        imgui.Dummy({ 0, imgui.GetFontSize() * 0.3 });
        imgui.TextDisabled('Spells to track');
        rc_spells(c, timers);
    end
end

-- the target bar shows its samples too while the You page lays out the self bar or your rows on it (meebui.lua)
function G.bar_preview()
    if (not G.open[1]) then return false; end
    if (G.page == 'bar' or G.page == 'content') then return true; end
    local c = G.cfg and G.cfg.bar;
    return G.page == 'timers' and c ~= nil and (c.selfbar_on == true or c.timers_bmode == 'tbar' or c.timers_dmode == 'tbar' or c.timers_rcmode == 'tbar');
end

local function page_timers(c, bar)
    W.section('meebTimers', 'Your own buffs, debuffs and recasts with their timers (meebTimers), and the self bar. '
        .. 'Party members: hover their buffs on the party list. With this page open, empty windows show a preview.');
    check(c, 'bar', 'Use meebTimers##tm_on', 'timers_on');
    W.hover('Your buffs, debuffs and recasts, in a box or on the target bar. Off: none of them show. The self bar has its own switch.');
    imgui.SameLine(0, imgui.GetFontSize() * 2);
    if (not W.lock_all_box('Lock position##tm_lock')) then check(c, 'bar', 'Lock position##tm_lock', 'timers_locked'); end
    W.hover('Uncheck, then drag the buff list, the debuff strip and the recast list.');
    imgui.SameLine(0, imgui.GetFontSize() * 2);
    local tv = { timers.test == true };
    if (imgui.Checkbox('Test mode##tm_test', tv)) then timers.test, bar.test = tv[1], tv[1]; end
    W.hover('Fills your boxes, and your rows on the target bar, with lots of sample timers, their count '
        .. 'going up and down, to see how each grows and shrinks. Turns off when you leave this page.');
    SH.hide('tm', 'hide_game_status', 'Hide the game\'s own status icons');

    local i = G.timers_page;
    if (i == 2) then tab_tm_buffs(c); elseif (i == 3) then tab_tm_debuffs(c); elseif (i == 4) then tab_tm_recasts(c);
    else G.timers_page = 1; tab_you(c, bar); end

    W.section('Reset');
    if (W.confirm('Reset your bars and timers', 'tm_reset')) then
        reset(c, bar.defaults, function (k) return k:find('^timers_') == nil and not you_key(k); end);
        c.timers_rby, c.timers_by, c.timers_dby, c.timers_drx, c.timers_brx, c.timers_rc_brx = nil, nil, nil, nil, nil, nil;
        c.timers_bcol, c.timers_dcol, c.timers_rccol = nil, nil, nil;   -- own box colours   -- (not defaults: worked out from timers_ry / timers_y while Grow upward is on)
        bar.set_cfg(c);
        settings.save('bar');
    end
    W.hover('Every tab of this page (positions too). Other pages are kept.');
end

local PAGES = {
    { 'gameui', 'Look & game UI' },
    { 'party',  'Party list' },
    { 'bar',    'Target bar' },
    { 'plates', 'Nameplates' },   -- modules/plates.lua
    { 'hotbar', 'Hotbars' },
    { 'timers', 'You' },   -- your self bar, buffs, debuffs, recasts
    { 'ring',   'Rings' },   -- Rings, Cursor and GEO: one page in the list, three tabs (RING_TABS)
    { 'cursor', 'Cursor' },
    { 'geo',    'GEO' },
    { 'map',    'Minimap' },
    { 'content', 'Odyssey, Sortie, Pool' },
    { 'aaev',   'AAEV' },
    { 'sounds', 'Combat sounds' },   -- modules/combatsnd.lua
    { 'chat',   'Battle log' },
    { 'roe',    'RoE' },
    { 'vanish', 'Vanish' },
    { 'autojoin', 'Autojoin' },
    { 'tourist', 'Tourist' },
    { 'hivemind', 'Hivemind' },
    { 'goomchat', 'meebChat' },
    { 'zonelines', 'ZoneLines' },
    { 'jobchange', 'Job Change' },
    { 'shorthand', 'Shorthand' },
    { 'chars', 'Your characters' },
    { 'cmds', 'Commands' },
};
-- what each page is, one line (Home's tiles)
local BLURB = {
    gameui = 'Colours, font, meeb menus', party = 'Your party and alliance', bar = 'Target, cast, debuffs', plates = 'Name, HP, debuffs overhead',
    hotbar = 'Macro and action bars', timers = 'Self bar, buffs, recasts', ring = 'A ring under your target',
    cursor = 'A cursor over your target', geo = 'Rings for GEO bubbles', map = 'A map of the zone',
    content = 'Content helpers', aaev = 'Auto-attack chart', sounds = 'A sound for crits, KOs ...', chat = 'Battle messages, filtered',
    roe = 'RoE objective profiles', vanish = 'Hide other players', autojoin = 'Answers party invites',
    tourist = 'Zone pictures on zoning', hivemind = 'Relays tells between alts', goomchat = 'Chat window with tabs', zonelines = 'Zone exits in the world',
    jobchange = 'Change jobs at a moogle', cmds = 'Every slash command', chars = 'Copy settings to them', shorthand = 'Shorthand names, commands',
};
-- On / Off for the pages that have a switch (the others have none: no badge)
local function bar_on(k) return function (c) return c.bar[k] == true; end; end
local ON = {
    timers = bar_on('timers_on'), chat = bar_on('chatlog_on'), roe = bar_on('roe_on'), vanish = bar_on('vanish_on'),
    autojoin = bar_on('autojoin_on'), tourist = bar_on('tourist_on'), hivemind = bar_on('hivemind_on'), goomchat = bar_on('goomchat_on'),
    zonelines = bar_on('zonelines_on'),
    plates = function () return G.plates ~= nil and G.plates.on(); end,
    sounds = function () return G.sounds ~= nil and G.sounds.on(); end,
    ring = function (c) return c.ring.enabled == true; end,
    cursor = function (c) return c.ring.cursor == true; end,
    geo = function (c) return c.ring.geo == true; end,
    map = function (c) return c.map ~= nil and c.map.enabled == true; end,
    aaev = function (c) return c.aaev.enabled == true; end,
    content = function (c) return c.bar.show_sheol == true or c.bar.show_sortie == true or c.bar.show_pool == true; end,
};

-- The mascot: the theme's own (Meeble, Daifuku: MeebSwap's), else Meeble. Pictures from MeebSwap's common/, in
-- modules/art/; made into a texture once, as MeebSwap's editor does (gcedit.lua png()). nil when it can't be made.
local MASCOT = { meeble = { 'meeble_sit.png', 150, 163 }, daifuku = { 'daifuku_body.png', 203, 168 } };
local pngs = {};
local function png(name)
    local t = pngs[name];
    if (t ~= nil) then return t or nil; end
    pngs[name] = false;
    local dev = d3d8.get_device();
    local f = io.open(('%s\\modules\\art\\%s'):fmt(addon.path, name), 'rb');
    if (f == nil) then return nil; end
    local data = f:read('*a');
    f:close();
    if (dev == nil or data == nil or #data == 0) then return nil; end
    local buf = ffi.new('uint8_t[?]', #data);
    ffi.copy(buf, data, #data);
    local ptr = ffi.new('IDirect3DTexture8*[1]');
    if (ffi.C.D3DXCreateTextureFromFileInMemoryEx(dev, buf, #data, 0xFFFFFFFF, 0xFFFFFFFF, 1, 0,
            ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED, ffi.C.D3DX_DEFAULT, ffi.C.D3DX_DEFAULT, 0, nil, nil,
            ptr) ~= ffi.C.S_OK) then
        return nil;
    end
    local tex = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', ptr[0]));
    pngs[name] = { tex = tex, id = tonumber(ffi.cast('uint32_t', tex)) };
    return pngs[name];
end
-- the mascot h pixels tall (its width from the picture); false when there is no picture
local function mascot(h)
    local m = MASCOT[theme.current] or MASCOT.meeble;
    local t = png(m[1]);
    if (t == nil) then return false; end
    imgui.Image(t.id, { math.floor(h * m[2] / m[3] + 0.5), h });
    return true;
end
G.mascot = mascot;
G.png = png;   -- a picture from modules/art as { tex, id } (meeb Network bar's R0 Meeble), nil when it can't be made
-- the mascot's texture id and picture size (meebChat's faint corner picture); nil when there is no picture
function G.mascot_tex()
    local m = MASCOT[theme.current] or MASCOT.meeble;
    local t = png(m[1]);
    if (t == nil) then return nil; end
    return t.id, m[2], m[3];
end

-- meebChat's tabs: its own two, then the battle log's (Battle log page folded in here)
local GC_TABS = { 'Window', 'Tabs', 'Battle log', 'Filters', 'Colours', 'Alerts' };
local GC_ORDER = { 1, 2, 6, 3, 4, 5 };   -- (as shown: Alerts after Tabs)
local function page_label(id)
    for _, p in ipairs(PAGES) do if (p[1] == id) then return p[2]; end end
    return 'Home';
end

-- Above every page: Home (back), the page picker (AAEV and Battle log list their tabs under them) and the search box.
local RING_TABS = { 'Target ring', 'Cursor', 'GEO' };
local function top_strip(aaev, aaev_on, chat_on, party)
    local fs = imgui.GetFontSize();
    -- Home's tiles are the page picker again (dev 12-18: "drop page list"): < Home, the page combo and Commands
    local home = (G.page == 'home') and #(G.q[1] or '') < 2;
    if (home) then imgui.BeginDisabled(); end
    if (imgui.Button('< Home##gui_home')) then G.page, G.q[1] = 'home', ''; end
    if (home) then imgui.EndDisabled(); end
    W.hover('Back to the page tiles.');
    imgui.SameLine();
    imgui.PushItemWidth(((imgui.GetContentRegionAvail() or 0) > fs * 36) and fs * 12.5 or fs * 11);
    if (imgui.BeginCombo('##gui_pick', page_label(G.page), ImGuiComboFlags_HeightLarge or 8)) then W.within(imgui.EndCombo, function ()
        for _, p in ipairs(PAGES) do
            if ((p[1] ~= 'party' or party ~= nil) and p[1] ~= 'chat' and p[1] ~= 'cursor' and p[1] ~= 'geo') then
                if (imgui.Selectable(p[2] .. '##gui_pick_' .. p[1], G.page == p[1])) then G.page, G.q[1] = p[1], ''; end
                if (imgui.IsItemHovered()) then hilite.hover(p[1]); end
            end
        end
    end); end
    imgui.PopItemWidth();
    W.hover('Go straight to another page.');
    imgui.SameLine();
    if (imgui.Button('Commands##gui_cmdsbtn')) then G.page, G.q[1] = 'cmds', ''; end
    W.hover('Every slash command, by module, with a Find box.');
    imgui.SameLine();
    -- dev 12-19: Edit layout (Move windows, /mui move) from every page, not only Home
    if (imgui.Button(snap.all and 'Done editing##gui_layout_top' or 'Edit layout##gui_layout_top')) then snap.toggle(); end
    W.hover('Drag any MeebUI window to move it; they snap to each other and the screen edges. Also /mui move.');
    imgui.SameLine();
    imgui.PushItemWidth(-1);
    if (imgui.InputTextWithHint ~= nil) then imgui.InputTextWithHint('##gui_find', 'Search every option', G.q, 48);
    else imgui.InputText('##gui_find', G.q, 48); end
    imgui.PopItemWidth();
    W.hover('Type part of an option\'s name (e.g. sortie, scale, hide): click a result to go to it.');
    if (#(G.q[1] or '') >= 2) then return; end
    -- the page's own tabs
    local tabs, cur, key = nil, nil, nil;
    if (G.page == 'aaev' and aaev_on) then tabs, cur, key = aaev.CONFIG_PAGES, G.aaev_page, 'aaev_page';
    elseif (G.page == 'goomchat') then tabs, cur, key = GC_TABS, G.gc_page, 'gc_page';
    elseif (G.page == 'timers') then tabs, cur, key = YOU_TABS, G.timers_page, 'timers_page';
    elseif (G.page == 'bar') then tabs, cur, key = BAR_TABS, G.bar_page, 'bar_page';
    elseif (G.page == 'ring') then tabs, cur, key = RING_TABS, G.ring_page, 'ring_page';
    elseif (G.page == 'gameui') then tabs, cur, key = gu_tabs(), G.gu_page, 'gu_page';
    elseif (G.page == 'zonelines' and G.zonelines ~= nil and G.zonelines.tabs ~= nil) then
        tabs, cur, key = G.zonelines.tabs(), G.zl_page, 'zl_page';
    end
    if (tabs ~= nil) then
        for k = 1, #tabs do
            local i = (tabs == GC_TABS) and GC_ORDER[k] or k;
            if (k > 1) then imgui.SameLine(0, fs * 0.35); end
            if (W.choice(tabs[i], cur == i, 'gui_tab_' .. key .. i)) then G[key] = i; end
        end
    end
    imgui.Separator();
end

-- Home: the mascot, Move windows / Lock all, the gear grid and Share settings (pages: the list on the left).
-- Commands: read from docs/commands.md (one source for the docs and Home), once. CMDS = { {name, {{cmd, does}}} }.
-- A Home tile shows its page's main command (CMD_MAIN) on its third line; hovering it lists all of that page's.
local CMD_SECT = {
    gameui = { 'General' }, party = { 'Party list' }, content = { 'Sortie radar', 'Treasure pool', 'Einherjar' },
    map = { 'Minimap' }, ring = { 'Rings and GEO' }, geo = { 'Rings and GEO' }, cursor = { 'Target cursor' },
    aaev = { 'AAEV' }, hotbar = { 'Hotbars' }, roe = { 'RoE' }, vanish = { 'Vanish' }, autojoin = { 'Autojoin' },
    tourist = { 'Tourist' }, hivemind = { 'Hivemind' }, goomchat = { 'meebChat', 'Battle log' },
    zonelines = { 'ZoneLines' }, jobchange = { 'Job Change' }, plates = { 'Nameplates' }, sounds = { 'Combat sounds' },
};
local CMD_MAIN = {
    gameui = '/meebui look', party = '/meebui setup', content = '/meebui sortie', map = '/meebui map', ring = '/meebui ring',
    geo = '/meebui geo', cursor = '/meebui cursor', aaev = '/meebui aaev', hotbar = '/meebui hb lib', roe = '/roe',
    vanish = '/vanish', autojoin = '/autojoin', tourist = '/tourist', hivemind = '/hivemind', goomchat = '/mchat',
    zonelines = '/zl', jobchange = '/jc', plates = '/meebui plates', sounds = '/meebui sounds', chars = '/meebui applyall',
};
local CMDS = nil;
local function md_plain(t)
    t = t:gsub('\\|', '\1'):gsub('%[([^%]]*)%]%([^%)]*%)', '%1'):gsub('%*%*', ''):gsub('%*([^%*]+)%*', '%1')
        :gsub('`', ''):gsub('\1', '|');
    return (t:gsub('^%s+', ''):gsub('%s+$', ''));
end
local function cmds()
    if (CMDS ~= nil) then return CMDS; end
    CMDS = { };
    local f = io.open(('%s\\docs\\commands.md'):fmt(addon.path), 'r');
    if (f == nil) then return CMDS; end
    local cur = nil;
    for ln in f:lines() do
        ln = ln:gsub('\r$', '');
        local h = ln:match('^## (.+)$');
        if (h ~= nil) then cur = { h, { } }; CMDS[#CMDS + 1] = cur;
        elseif (cur ~= nil and ln:sub(1, 2) == '| ' and not ln:match('^| Command') and not ln:match('^|%-')) then
            local a, b = ln:gsub('\\|', '\1'):match('^|%s*(.-)%s*|%s*(.-)%s*|%s*$');
            if (a ~= nil) then
                local c = md_plain(a:gsub('\1', '\\|'));
                -- shown as the words after /meebui (the page says /mui and /meebui are the same) and, dim under the
                -- description, the rest from the first <x>, [x], a|b or number on (dev 12-17: long commands wrapped)
                local words, args = c:gsub('^/meebui%s*', ''):gsub('^/mui%s*', ''), '';
                local at = nil;
                local pos = 1;
                for tok, e in words:gmatch('(%S+)()') do
                    if (tok:find('[<%[|]') or tok:match('^[%d%.%-]+$')) then at = pos; break; end
                    pos = e;
                end
                if (at ~= nil) then args = words:sub(at):gsub('^%s+', ''); words = words:sub(1, at - 1):gsub('%s+$', ''); end
                if (words == '') then words = (args == '') and '/meebui' or '(on its own)'; end
                cur[2][#cur[2] + 1] = { c, md_plain(b:gsub('\1', '\\|')), words, args };
            end
        end
    end
    f:close();
    return CMDS;
end
local function cmds_of(page)
    local out, want = { }, CMD_SECT[page];
    if (want == nil) then return out; end
    for _, w in ipairs(want) do
        for _, s in ipairs(cmds()) do
            if (s[1] == w) then for _, r in ipairs(s[2]) do out[#out + 1] = r[1]; end end
        end
    end
    return out;
end
-- Commands page (the Commands button above every page, dev 12-16): docs/commands.md, a section each, with a Find box
G.cmd_q = { '' };
local function page_cmds()
    local fs = imgui.GetFontSize();
    imgui.SetNextItemWidth(fs * 16);
    if (imgui.InputTextWithHint ~= nil) then imgui.InputTextWithHint('##gui_cmdq', 'Find a command', G.cmd_q, 48);
    else imgui.InputText('##gui_cmdq', G.cmd_q, 48); end
    W.hover('Part of a command or of what it does (e.g. move, clock, hide).');
    imgui.SameLine();
    imgui.TextDisabled('/mui and /meebui are the same.');
    local q = (G.cmd_q[1] or ''):lower();
    local list = cmds();
    if (#list == 0) then imgui.TextDisabled('docs/commands.md not found.'); return; end
    local shown = 0;
    -- one command column width for every section (dev 12-17: sections had their own widths, so a long command left
    -- its description one or two words a line): the longest command, capped at 40% of the page
    local avail = imgui.GetContentRegionAvail();
    if (type(avail) == 'table') then avail = avail.x or avail[1]; end
    avail = tonumber(avail) or (fs * 40);
    if (G.cmd_w == nil or G.cmd_fs ~= fs) then
        G.cmd_fs = fs;
        local m = 0;
        for _, sec in ipairs(list) do for _, r in ipairs(sec[2]) do
            local w = imgui.CalcTextSize(r[3] or r[1]);
            if (type(w) == 'table') then w = w.x or w[1]; end
            m = math.max(m, tonumber(w) or 0);
        end end
        G.cmd_w = m;
    end
    local cw = math.max(fs * 8, math.min(G.cmd_w + fs, avail * 0.4));
    for si, sec in ipairs(list) do
        local rows = { };
        for _, r in ipairs(sec[2]) do
            if (q == '' or r[1]:lower():find(q, 1, true) or r[2]:lower():find(q, 1, true)) then rows[#rows + 1] = r; end
        end
        if (#rows > 0) then
            shown = shown + #rows;
            if (q ~= '' and imgui.SetNextItemOpen ~= nil) then imgui.SetNextItemOpen(true); end
            -- quieter group headers: the accent at low strength, not the solid bars (other agent's R26, dev 12-17)
            local hp = theme.P.tp_rdy;
            local hr, hg, hb = hp[1] / 255, hp[2] / 255, hp[3] / 255;
            imgui.PushStyleColor(ImGuiCol_Header, { hr, hg, hb, 0.18 });
            imgui.PushStyleColor(ImGuiCol_HeaderHovered, { hr, hg, hb, 0.28 });
            imgui.PushStyleColor(ImGuiCol_HeaderActive, { hr, hg, hb, 0.35 });
            local gopen = imgui.CollapsingHeader(('%s  (%d)##gui_cmds_%d'):format(sec[1], #rows, si));
            imgui.PopStyleColor(3);
            if (gopen) then
                if (imgui.BeginTable('##gui_cmdt_' .. si, 2, bit.bor(ImGuiTableFlags_SizingFixedFit, ImGuiTableFlags_RowBg or 0))) then
                    imgui.TableSetupColumn('c', ImGuiTableColumnFlags_WidthFixed or 0, cw);
                    imgui.TableSetupColumn('d', ImGuiTableColumnFlags_WidthStretch or 0);
                    for ri, r in ipairs(rows) do
                        imgui.TableNextRow();
                        imgui.TableNextColumn();
                        imgui.PushTextWrapPos(0);   -- (a command longer than the column wraps in it)
                        imgui.TextColored(W.accent(), r[3] or r[1]);
                        imgui.PopTextWrapPos();
                        if (imgui.IsItemClicked()) then imgui.SetClipboardText((r[1]:gsub('^/meebui', '/mui'))); end
                        W.hover(r[1] .. '\nClick to copy.');
                        imgui.TableNextColumn();
                        if ((r[4] or '') ~= '') then imgui.PushTextWrapPos(0); imgui.TextDisabled(r[4]); imgui.PopTextWrapPos(); end
                        -- long ones cut to about two lines, the rest on hover
                        local d = r[2];
                        if (#d > 170) then
                            local cut = d:sub(1, 160):gsub('%s+%S*$', '');
                            imgui.TextWrapped(cut .. ' ...');
                            W.hover(d);
                        else
                            imgui.TextWrapped(d);
                        end
                    end
                    imgui.EndTable();
                end
            end
        end
    end
    if (shown == 0) then imgui.TextDisabled('Nothing matches.'); end
end
-- Home: pages with no tile (Battle log is in meebChat; Job Change has no settings worth a tile; Shorthand is the
-- button at the top right), and tiles that hold two pages side by side
local NO_TILE = { chat = true, jobchange = true, shorthand = true, tourist = true, cmds = true, cursor = true, geo = true };   -- (Cursor, GEO: tabs of the Rings tile)
-- Home tiles for another addon's settings (not MeebUI pages): a click runs its command, which opens them there.
-- MeebSwap's /meeb grid: its Gear grid page in MeebSwap settings (needs MeebSwap loaded; without it the game says so).
local OUTSIDE = { { 'gcgrid', 'Gear grid', 'MeebSwap worn-gear window', '/meeb grid settings' } };
local SHARE = { zonelines = { { 'zonelines', 'ZoneLines' }, { 'tourist', 'Tourist' } } };
local SHORT = { zonelines = 'Zone exits', tourist = 'Zone pictures' };
-- Home's App button: MeebSuite.exe, where the app last wrote it (MeebSwap companion main.lua note_app_path:
-- config\addons\luashitacast\meebswap\app.txt), started with CreateProcessA (kernel32): it only starts it,
-- where ShellExecute runs Windows' message loop in the middle of a frame (modules/copypath.lua).
local function start_app()
    local function say(t) print(chat.header(addon.name):append(chat.message(t))); end
    local f = io.open(AshitaCore:GetInstallPath() .. 'config\\addons\\luashitacast\\meebswap\\app.txt', 'rb');
    local path = f and f:read('*a') or nil;
    if (f ~= nil) then f:close(); end
    path = path and path:match('^%s*(.-%.[Ee][Xx][Ee])%s*$') or nil;
    local e = path and io.open(path, 'rb') or nil;
    if (e == nil) then
        say('MeebSuite app not found yet: open MeebSuite.exe once yourself (it tells the game where it is).');
        return;
    end
    e:close();
    if (not require('modules/startexe').run(path)) then say('Could not start ' .. path); end
end
-- a page's switch for its tile (nil: none); Rings counts rings, cursor and GEO
local function nav_on(cfg, id)
    if (id == 'ring') then return cfg.ring.enabled == true or cfg.ring.cursor == true or cfg.ring.geo == true; end
    local f = ON[id];
    if (f == nil) then return nil; end
    local ok, on = pcall(f, cfg);
    return ok and on;
end

local function page_home(cfg, party)
    local fs = imgui.GetFontSize();
    imgui.Dummy({ 0, fs * 0.3 });
    -- Shorthand (config, not a meebsuite module): a button at the header's top right, across from the mascot
    local hx, hy = imgui.GetCursorPosX(), imgui.GetCursorPosY();
    local sw = math.floor((imgui.CalcTextSize('Shorthand') or fs * 5) + fs);
    local ew = math.floor((imgui.CalcTextSize('Gear editor') or fs * 6) + fs);
    local aw = math.floor((imgui.CalcTextSize('App') or fs * 2) + fs);
    local sp = (imgui.GetStyle().ItemSpacing.x or 8);
    imgui.SetCursorPosX(hx + (imgui.GetContentRegionAvail() or 0) - sw - ew - aw - sp * 2);
    imgui.SetCursorPosY(hy + fs * 0.8);
    if (imgui.Button('Gear editor##gui_home_ed', { ew, 0 })) then
        AshitaCore:GetChatManager():QueueCommand(-1, '/meeb edit');
    end
    W.hover('MeebSwap\'s set editor in game: /meeb edit (was /gcedit; /mb edit too).');
    imgui.SameLine();
    if (imgui.Button('App##gui_home_app', { aw, 0 })) then start_app(); end
    W.hover('Opens the MeebSuite app (MeebSuite.exe). It has to have been opened once by hand first.');
    imgui.SameLine();
    if (imgui.Button('Shorthand##gui_home_sh', { sw, 0 })) then G.page, G.q[1] = 'shorthand', ''; end
    W.hover(BLURB.shorthand .. '.');
    imgui.SetCursorPosX(hx);
    imgui.SetCursorPosY(hy);
    if (mascot(math.floor(fs * 4.5))) then imgui.SameLine(0, fs); end
    imgui.BeginGroup();
    imgui.Dummy({ 0, fs * 0.8 });
    imgui.TextColored(W.accent(), 'Your settings');
    imgui.TextDisabled('Click a page to open it. < Home comes back here.');
    local n_on, n_sw = 0, 0;
    for k, f in pairs(ON) do
        if (k ~= 'map' or cfg.map ~= nil) then n_sw = n_sw + 1; if (f(cfg)) then n_on = n_on + 1; end end
    end
    imgui.TextDisabled(('%d of %d switches on'):fmt(n_on, n_sw));
    if (imgui.Button(snap.all and 'Done editing layout##gui_layout' or 'Edit layout##gui_layout')) then snap.toggle(); end
    W.hover('Unlocks every MeebUI window at once: target bar, timers, party list, hotbars, minimap. A window you drag '
        .. 'snaps to the edges of the others and of the screen; hold Shift to place it freely. Let go flush on an edge, it '
        .. 'stays attached and moves when that window grows; drag it off to detach. The timers show sample timers meanwhile. '
        .. 'Each one\'s own lock comes back when you press Done or close this window. Also /meebui move.');
    -- Lock all: every window stays put whatever its own lock says (snap.held)
    imgui.SameLine(0, fs);
    check(cfg.bar, 'bar', 'Lock all##gui_lockall', 'lock_all');
    W.hover('Every MeebUI window stays where it is: target bar, timers, hotbars, minimap, treasure pool, Sortie. '
        .. 'Their own Lock position boxes show ticked meanwhile, with Lock all beside them; each one\'s own setting is kept, so unticking this gives them back. Move windows still moves '
        .. 'them all while it is on.');
    imgui.EndGroup();
    imgui.Dummy({ 0, fs * 0.4 });

    local avail = imgui.GetContentRegionAvail();
    local sp = fs * 0.4;
    -- a tile per page again (dev 12-18: "change main menu back to card style"), the page list on the left kept
    local tw = fs * 14;
    local cols = math.max(1, math.floor((avail + sp) / (tw + sp)));
    tw = math.floor((avail - sp * (cols - 1)) / cols);
    local th = math.floor(fs * 3.95);
    local dl = imgui.GetWindowDrawList();
    local col_name = imgui.GetColorU32(ImGuiCol_Text);
    local col_dim = imgui.GetColorU32(ImGuiCol_TextDisabled);
    local acc = W.accent();
    local col_on = imgui.GetColorU32(acc);
    local col_cmd = imgui.GetColorU32({ acc[1], acc[2], acc[3], 0.8 });
    local col_box = imgui.GetColorU32(ImGuiCol_FrameBg);
    local col_edge = imgui.GetColorU32({ acc[1], acc[2], acc[3], 0.55 });
    local i = 0;
    for _, p in ipairs(PAGES) do
        if ((p[1] ~= 'party' or party ~= nil) and (p[1] ~= 'map' or cfg.map ~= nil) and not NO_TILE[p[1]]) then
            if (i % cols ~= 0) then imgui.SameLine(0, sp); end
            i = i + 1;
            local x0, y = imgui.GetCursorScreenPos();
            -- a shared tile (SHARE) is split in two halves, each its own page
            local parts = SHARE[p[1]] or { p };
            local pw = math.floor((tw - sp * (#parts - 1)) / #parts);
            for k, q in ipairs(parts) do
                if (k > 1) then imgui.SameLine(0, sp); end
                local x = x0 + (k - 1) * (pw + sp);
                local hit = imgui.InvisibleButton('##gui_tile_' .. q[1], { pw, th });
                local hov = imgui.IsItemHovered();
                local on = nav_on(cfg, q[1]);   -- nil: no switch (no badge); Rings: any of rings, cursor, GEO
                DL.AddRectFilled(dl, { x, y }, { x + pw, y + th }, hov and imgui.GetColorU32(ImGuiCol_FrameBgHovered) or col_box, fs * 0.3);
                if (on) then DL.AddRect(dl, { x, y }, { x + pw, y + th }, col_edge, fs * 0.3, 0, 1); end
                local pad = fs * 0.5;
                if (DL.PushClipRect) then DL.PushClipRect(dl, { x, y }, { x + pw, y + th }, true); end
                DL.AddText(dl, { x + pad, y + fs * 0.35 }, col_name, q[2]);
                DL.AddText(dl, { x + pad, y + fs * 1.45 }, col_dim, ((#parts > 1) and SHORT[q[1]] or BLURB[q[1]]) or '');
                if (CMD_MAIN[q[1]] ~= nil) then DL.AddText(dl, { x + pad, y + fs * 2.5 }, col_cmd, CMD_MAIN[q[1]]); end
                if (on ~= nil) then
                    local t = on and 'On' or 'Off';
                    local w = imgui.CalcTextSize(t) or 0;
                    -- (no room beside a long name in a wide font: the edge still says On)
                    if (2 * pad + w + (imgui.CalcTextSize(q[2]) or 0) <= pw) then DL.AddText(dl, { x + pw - pad - w, y + fs * 0.35 }, on and col_on or col_dim, t); end
                end
                if (DL.PushClipRect and DL.PopClipRect) then DL.PopClipRect(dl); end
                if (hov) then hilite.hover(q[1]); end
                -- the page's commands only over the tile's command line (a tooltip over the whole tile hid the page)
                local my = select(2, imgui.GetMousePos());
                if (hov and CMD_MAIN[q[1]] ~= nil and my ~= nil and my >= y + fs * 2.4) then
                    local cl = cmds_of(q[1]);
                    if (#cl > 0) then
                        local n = math.min(#cl, 5);
                        local t = table.concat(cl, '\n', 1, n) .. ((#cl > n) and ('\n... %d more (docs/commands.md)'):fmt(#cl - n) or '');
                        imgui.SetTooltip(t);
                    end
                end
                if (hit) then G.page, G.q[1] = q[1], ''; end
            end
        end
    end
    for _, o in ipairs(OUTSIDE) do -- after MeebUI's own: same tile, a click runs the other addon's command
        if (i % cols ~= 0) then imgui.SameLine(0, sp); end
        i = i + 1;
        local x, y = imgui.GetCursorScreenPos();
        local hit = imgui.InvisibleButton('##gui_tile_' .. o[1], { tw, th });
        local hov = imgui.IsItemHovered();
        DL.AddRectFilled(dl, { x, y }, { x + tw, y + th }, hov and imgui.GetColorU32(ImGuiCol_FrameBgHovered) or col_box, fs * 0.3);
        local pad = fs * 0.5;
        if (DL.PushClipRect) then DL.PushClipRect(dl, { x, y }, { x + tw, y + th }, true); end
        DL.AddText(dl, { x + pad, y + fs * 0.35 }, col_name, o[2]);
        DL.AddText(dl, { x + pad, y + fs * 1.45 }, col_dim, o[3]);
        DL.AddText(dl, { x + pad, y + fs * 2.5 }, col_cmd, o[4]);
        if (DL.PushClipRect and DL.PopClipRect) then DL.PopClipRect(dl); end
        if (hov) then imgui.SetTooltip('Quick settings here; All settings opens MeebSwap\'s page (' .. o[4] .. ').'); end
        if (hit) then imgui.OpenPopup('##gui_grid_pop'); end
    end
    -- the gear grid's quick settings: each button runs /meeb grid <word> (MeebSwap says the result in chat)
    if (imgui.BeginPopup('##gui_grid_pop')) then
        local function run(w) AshitaCore:GetChatManager():QueueCommand(-1, '/meeb grid ' .. w); end
        local function row(label, items)
            imgui.TextDisabled(label);
            for _, it in ipairs(items) do
                imgui.SameLine(it == items[1] and fs * 6 or 0);
                if (imgui.SmallButton(it[1] .. '##gp_' .. it[2])) then run(it[2]); end
            end
        end
        imgui.TextColored(W.accent(), 'MeebSwap gear grid');
        row('Grid', { { 'Show', 'on' }, { 'Hide', 'off' } });
        row('Position', { { 'Lock', 'lock on' }, { 'Unlock', 'lock off' } });
        row('Background', { { 'On', 'bg on' }, { 'Off', 'bg off' } });
        row('Size', { { 'Auto', 'scale auto' }, { '0.75x', 'scale 0.75' }, { '1x', 'scale 1' }, { '1.25x', 'scale 1.25' }, { '1.5x', 'scale 1.5' }, { '2x', 'scale 2' } });
        row('Opacity', { { '40%', 'alpha 0.4' }, { '60%', 'alpha 0.6' }, { '80%', 'alpha 0.8' }, { '100%', 'alpha 1' } });
        if (imgui.SmallButton('Reset spot, size, opacity##gp_reset')) then run('reset'); end
        imgui.SameLine();
        if (imgui.SmallButton('Copy to all characters##gp_copy')) then run('copy'); end
        W.hover('This character\'s grid spot, size, opacity, background and lock on every other character '
            .. '(/meeb grid copy). Logged-in characters take it within a few seconds.');
        imgui.SameLine();
        if (imgui.SmallButton('All settings##gp_all')) then run('settings'); imgui.CloseCurrentPopup(); end
        W.hover('Opens MeebSwap\'s set editor on its Gear grid page.');
        imgui.EndPopup();
    end
    imgui.Dummy({ 0, fs * 0.2 });
    W.section('Share settings', 'All of MeebUI\'s settings, or one module\'s, as a text to paste on another character '
        .. 'or send to a friend.');
    require('modules/setshare').ui('home_share');
end

-- search results (the body, while the box holds 2+ letters): label, then page > section; a click goes there
local function page_name(id, sub)
    if (id == 'home') then return 'Home'; end
    for _, p in ipairs(PAGES) do
        if (p[1] == id) then
            local names = (id == 'chat') and chatpage.TABS or (id == 'timers') and YOU_TABS
                or (id == 'bar') and BAR_TABS or (id == 'gameui') and gu_tabs() or (id == 'goomchat') and GC_TABS
                or (id == 'zonelines') and ((G.zonelines ~= nil and G.zonelines.tabs ~= nil) and G.zonelines.tabs() or { }) or G.aaev_names;
            return (sub ~= nil) and (p[2] .. ' > ' .. (names[sub] or '')) or p[2];
        end
    end
    return id;
end
local function find_results(party)
    local q = G.q[1] or '';
    local res = guifind.find(q, 60, page_name);
    if (#res == 0) then
        imgui.TextDisabled(('Nothing called "%s". Try one word, e.g. ring, sortie, scale.'):format(q));
        return;
    end
    for i, r in ipairs(res) do
        if (r[3] ~= 'party' or party ~= nil) then
            if (imgui.Selectable(r[1] .. '##gui_find_' .. i)) then
                G.page, G.q[1] = r[3], '';
                if (r[4] ~= nil) then
                    if (r[3] == 'chat') then G.chat_page = r[4];
                    elseif (r[3] == 'timers') then G.timers_page = r[4];
                    elseif (r[3] == 'bar') then G.bar_page = r[4];
                    elseif (r[3] == 'gameui') then G.gu_page = r[4];
                    elseif (r[3] == 'goomchat') then G.gc_page = r[4];
                    elseif (r[3] == 'zonelines') then G.zl_page = r[4];
                    else G.aaev_page = r[4]; end
                end
                if (r[5] ~= nil) then W.jump(r[5]); end
            end
            imgui.SameLine();
            imgui.TextDisabled(page_name(r[3], r[4]) .. ((r[5] ~= nil and r[5] ~= r[1]) and (' > ' .. r[5]) or ''));
        end
    end
end

function G.toggle() G.open[1] = not G.open[1]; end
-- open settings on a page and one of its tabs (key: 'bar_page', 'timers_page' ...), from other modules' pages
function G.go(page, key, i)
    G.page, G.open[1], G.q[1] = page, true, '';
    if (key ~= nil) then G[key] = i; end
end
function G.open_window() G.open[1] = true; end
-- a page's own command (/ajoin, /bmod...): opens its page, or closes settings when that page is already open
function G.show_page(name)
    if (G.open[1] and G.page == name) then G.open[1] = false; return; end
    G.page = name; G.open[1] = true;
end
-- /mui help [word]: the Commands page, searched for that word (dev 12-24: the whole list filled the chat)
function G.show_commands(word)
    G.page, G.open[1], G.q[1], G.cmd_q[1] = 'cmds', true, '', word or '';
end

-- First run (once per PC, after login): a short start. meebui.lua sets G.want_welcome when
-- config/addons/meebui/welcome.txt is missing, G.char_ok (logged in), G.on_welcome_done (writes that file).
G.welcome = { false };
local SCALES = { 1.0, 1.25, 1.5, 2.0 };
local function welcome(cfg, ring, aaev, party)
    if (G.want_welcome and G.char_ok ~= nil and G.char_ok()) then G.want_welcome, G.welcome[1] = false, true; end
    if (not G.welcome[1]) then return; end
    local bar_cfg, ring_cfg = cfg.bar, cfg.ring;
    if (bar_cfg == nil or ring_cfg == nil) then return; end
    local fs = imgui.GetFontSize();
    imgui.SetNextWindowPos({ fs * 12, fs * 8 }, ImGuiCond_FirstUseEver);
    imgui.SetNextWindowSize({ fs * 28, 0 }, ImGuiCond_Always);
    local nc, nv = W.style_push();
    if (imgui.Begin('Welcome to meebui##gui_welcome', G.welcome, ImGuiWindowFlags_NoCollapse)) then
        if (mascot(math.floor(fs * 3.5))) then imgui.SameLine(0, fs * 0.8); end
        imgui.BeginGroup();
        imgui.Dummy({ 0, fs * 0.5 });
        imgui.TextColored(W.accent(), 'Hi! A quick start.');
        imgui.PushTextWrapPos(0);
        imgui.TextDisabled('All of it (and much more) is in the settings: /meebui (or /mui).');
        imgui.PopTextWrapPos();
        imgui.EndGroup();

        -- the commands, with the goom-era ones they replace (those are gone: an old key bind needs the new word)
        W.section('Commands');
        for _, r in ipairs({
            { '/mui', 'MeebUI settings', '/goomui' },
            { '/mui move', 'move MeebUI\'s windows' },
            { '/mchat', 'meebChat settings', '/gchat' },
            { '/mb help', 'every MeebSwap command', '/gc...' },
            { '/mb edit', 'set editor', '/gcedit' },
            { '/mbu <item>', 'use an enchanted item', '/gce' },
        }) do
            imgui.TextColored(W.accent(), r[1]);
            imgui.SameLine(fs * 7);
            -- the old names only for someone who had goomui or GoomSwap (dev 12-24: new players were told of them)
            imgui.TextDisabled(r[2] .. ((G.from_goom == true and r[3] ~= nil) and (' (was ' .. r[3] .. ')') or ''));
        end
        if (G.from_goom == true) then
            imgui.PushTextWrapPos(0);
            imgui.TextDisabled('The old /goomui, /gchat and /gc... commands are gone: change any bind or macro that uses them.');
            imgui.PopTextWrapPos();
        end

        W.section('Colours');
        local order, cur = theme.PRESET_ORDER, 1;
        for i, n in ipairs(order) do if (n == theme.current) then cur = i; end end
        if (imgui.Button(' < ##wl_prev') and G.on_theme ~= nil) then
            G.on_theme(order[(cur - 2) % #order + 1]);
        end
        imgui.SameLine();
        if (imgui.Button(' > ##wl_next') and G.on_theme ~= nil) then
            G.on_theme(order[cur % #order + 1]);
        end
        imgui.SameLine();
        imgui.Text(theme.PRESET_LABEL[order[cur]] or order[cur] or '?');

        W.section('What to show');
        check(ring_cfg, 'ring', 'Ring under your target##wl_ring', 'enabled', ring.on_change);
        check(ring_cfg, 'ring', 'Cursor over your target##wl_cursor', 'cursor');
        check(ring_cfg, 'ring', 'GEO bubble rings##wl_geo', 'geo', ring.on_change);
        check(bar_cfg, 'bar', 'Timers: your buffs and recasts##wl_timers', 'timers_on');
        if (cfg.map ~= nil) then check(cfg.map, 'minimap', 'Minimap##wl_map', 'enabled'); end
        local on = { cfg.aaev ~= nil and cfg.aaev.enabled == true };
        if (imgui.Checkbox('Auto-attack chart (AAEV)##wl_aaev', on)) then aaev.set_enabled(on[1]); end
        local bl = { bar_cfg.chatlog_on == true };
        if (imgui.Checkbox('Battle log (SimpleLog inside MeebUI)##wl_chat', bl)) then
            bar_cfg.chatlog_on = bl[1];
            if (G.chatlog ~= nil) then if (bl[1]) then G.chatlog.start(); else G.chatlog.stop(); end end
            settings.save('bar');
        end
        W.hover('Battle messages on one line, with filters and colours. Unload the simplelog addon if you use this.');
        local ro = { bar_cfg.roe_on == true };
        if (imgui.Checkbox('RoE profiles (the roe addon inside MeebUI)##wl_roe', ro)) then
            bar_cfg.roe_on = ro[1];
            if (G.roe ~= nil) then G.roe.set_bar(bar_cfg); end
            settings.save('bar');
        end
        W.hover('Unload the roe addon if you use this, or /roe runs twice.');
        check(bar_cfg, 'bar', 'Odyssey resistances on the target bar##wl_sheol', 'show_sheol');
        check(bar_cfg, 'bar', 'Sortie radar##wl_sortie', 'show_sortie');
        check(bar_cfg, 'bar', 'Treasure pool window##wl_pool', 'show_pool');
        if (G.hotbar ~= nil and G.hotbar.layout_kind ~= nil) then
            W.section('Bars');
            local k = G.hotbar.layout_kind();
            local right = (imgui.GetCursorPosX() or 0) + (imgui.GetContentRegionAvail() or 0);
            for i, c in ipairs({ { 'hotbar', 'Hotbar (keyboard)' }, { 'crossbar', 'Crossbar (controller)' }, { 'both', 'Both' }, { 'none', 'None' } }) do
                if (i > 1) then
                    imgui.SameLine();
                    if (imgui.GetCursorPosX() + W.button_w(c[2]) > right) then imgui.NewLine(); end   -- no room: the next row
                end
                if (W.choice(c[2], k == c[1], 'wl_kind_' .. c[1])) then G.hotbar.set_layout_kind(c[1]); end
            end
            W.hover('The other kind is turned off, not deleted (None: every bar): tick it back on any time at the top of the Hotbars page, or /mui hb on.');
        end
        if (imgui.Button('Set up hotbars##wl_hb')) then G.show_page('hotbar'); end
        W.hover('Opens the Hotbars page: bind each bar\'s slots, or import your macros.');

        W.section('Size and place');
        imgui.TextDisabled('Text size:');
        for _, s in ipairs(SCALES) do
            imgui.SameLine();
            if (W.choice(('%gx'):fmt(s), math.abs(theme.ui_scale - s) < 0.01, 'wl_scale' .. s) and G.on_scale ~= nil) then
                G.on_scale(s);
            end
        end
        if (party ~= nil) then
            if (imgui.Button((party.in_setup() and 'Done moving##wl_move' or 'Move the party list##wl_move'))) then
                party.toggle_setup();
            end
            W.hover('Drag boxes show where the lists go. Click again to save.');
            imgui.SameLine();
        end
        if (imgui.Button('All settings##wl_all')) then G.page, G.q[1], G.open[1] = 'home', '', true; end
        W.hover('Edit layout, at the top of the settings, unlocks every window at once to drag.');

        imgui.Dummy({ 0, fs * 0.4 });
        if (imgui.Button('Done##wl_done', { fs * 6, 0 })) then G.welcome[1] = false; end
    end
    imgui.End();
    W.style_pop(nc, nv);
    if (not G.welcome[1]) then
        if (party ~= nil and party.in_setup()) then party.toggle_setup(); end
        if (G.on_welcome_done ~= nil) then G.on_welcome_done(); end
    end
end

-- Undo / Redo in the header: a filled button while there is a step (hover: what it changes), greyed when not.
local function undo_button(which, label, can, run)
    if (not can) then
        imgui.BeginDisabled();
        imgui.Button(label .. '##gui_' .. which);
        imgui.EndDisabled();
        return;
    end
    local what, n = undo.describe(which);
    if (W.choice(('%s (%d)'):fmt(label, n or 0), true, 'gui_' .. which)) then run(); end
    W.hover(((which == 'undo') and 'Undo sets back:\n' or 'Redo sets again:\n') .. (what or 'a change') .. '\n\nUp to 30 steps. Party list and hotbar changes are '
        .. 'not included.');
end

function G.render(cfg, bar, ring, aaev, party)
    hilite.draw(); -- last frame's hover: outline what the parts measured this frame (nothing when not hovered)
    welcome(cfg, ring, aaev, party);
    local bar_cfg, ring_cfg, aaev_cfg = cfg.bar, cfg.ring, cfg.aaev;
    G.cfg = cfg;   -- (SH.tick, G.bar_preview)
    if (not G.open[1] or bar_cfg == nil or ring_cfg == nil or aaev_cfg == nil) then return; end
    if (G.page == 'party' and party == nil) then G.page = 'home'; end
    if (G.page == 'look') then G.page, G.gu_page = 'gameui', 1; end   -- Look is the first tab of Look & game UI now
    if (G.page == 'cursor') then G.page, G.ring_page = 'ring', 2; end   -- Cursor and GEO are tabs of Rings now
    if (G.page == 'geo') then G.page, G.ring_page = 'ring', 3; end

    local fs = imgui.GetFontSize();
    -- UI scale changed: grow / shrink the window with its text.
    if (G.win_scale ~= nil and G.win_scale ~= theme.ui_scale and G.win_w ~= nil) then
        local r = theme.ui_scale / G.win_scale;
        imgui.SetNextWindowSize({ G.win_w * r, G.win_h * r }, ImGuiCond_Always);
    else
        imgui.SetNextWindowSize({ fs * 46, fs * 38 }, ImGuiCond_FirstUseEver);
    end
    G.win_scale = theme.ui_scale;
    imgui.SetNextWindowSizeConstraints({ fs * 30, fs * 18 }, { BIG, BIG });
    W.keep_on(G.place);
    -- A bar or sample that shows for the first time while this is open would land on top of it: to the front again, a few
    -- frames after a page opens or a click in here. Only while the focus is still in here: a sample never takes it, but a
    -- window that a click in here opened does (Keybinds, the EXPERIMENTAL box), and that one stays in front.
    local at = G.page .. ':' .. (({ bar = G.bar_page, timers = G.timers_page, ring = G.ring_page, gameui = G.gu_page })[G.page] or '');
    if (at ~= G.front_at) then G.front_at, G.front = at, 3; end
    if (G.page ~= G.test_at) then G.test_at, bar.test, timers.test = G.page, false, false; end   -- (Test mode is one page's own)

    local nc, nv = W.style_push();
    -- (an error in here: what this window opened is closed all the same, then it's reported as before. Left open, ImGui can fault
    -- later: modules/copypath.lua. Groups, colours and ids left behind go with the window: ImGui's End clears them)
    local shown, body, ok, err = imgui.Begin('meebui##gui_main', G.open, ImGuiWindowFlags_NoCollapse), false, true, nil;
    if (shown) then ok, err = xpcall(function ()
        snap.cover('gui');   -- ground rings stay out of it (ring.lua LATE)
        W.keep_note(G.place);
        G.win_w, G.win_h = imgui.GetWindowSize();
        if (imgui.IsWindowFocused == nil or not imgui.IsWindowFocused(ImGuiFocusedFlags_RootAndChildWindows or 3)) then G.front = 0;
        elseif (imgui.IsMouseReleased(0)) then G.front = 3;
        elseif ((G.front or 0) > 0 and snap.front_ok()) then imgui.SetWindowFocus(); G.front = G.front - 1; end
        imgui.Text(char_label());
        W.hover('Saved per character, in config/addons/meebui/' .. char_folder() .. '/');
        -- Undo / Redo: the last 30 saved changes (party list and hotbars not included)
        imgui.SameLine(0, fs * 1.5);
        undo_button('undo', 'Undo', undo.can_undo(), undo.undo);
        imgui.SameLine(0, fs * 0.35);
        undo_button('redo', 'Redo', undo.can_redo(), undo.redo);
        if (G.report ~= nil) then -- the bug, at the header's right end
            imgui.SameLine(0, 0);
            local avail = imgui.GetContentRegionAvail();
            imgui.SameLine(0, math.max(fs, avail - imgui.GetFrameHeight()));
            if (G.report.bug_button('##gui_bug')) then G.report.open(); end
        end

        top_strip(aaev, aaev_cfg.enabled == true,
            bar_cfg.chatlog_on == true and G.chatlog ~= nil and G.chatlog.running(), party);
        local p = G.page;
        -- (room each side for the cards' edges: W.section)
        imgui.SetCursorPosX(imgui.GetCursorPosX() + fs * 0.5);
        imgui.BeginChild('##gui_body', { -fs * 0.5, 0 });
        body = true;
        imgui.PushItemWidth(fs * 14);
        W.cards(p .. (({ bar = G.bar_page, timers = G.timers_page, ring = G.ring_page, gameui = G.gu_page, aaev = G.aaev_page, goomchat = G.gc_page })[p] or ''));
        G.aaev_names = aaev.CONFIG_PAGES;
        if (#(G.q[1] or '') >= 2) then find_results(party);
        elseif (p == 'home') then page_home(cfg, party);
        elseif (p == 'gameui') then page_gameui(bar_cfg);
        elseif (p == 'cmds') then page_cmds();
        elseif (p == 'chars') then page_chars();
        elseif (p == 'party') then page_party(party, bar_cfg);
        elseif (p == 'bar') then page_bar(bar_cfg, bar);
        elseif (p == 'plates' and G.plates ~= nil) then G.plates.page();
        elseif (p == 'sounds' and G.sounds ~= nil) then G.sounds.page();
        elseif (p == 'content') then page_content(bar_cfg, cfg.map);
        elseif (p == 'hotbar' and G.hotbar ~= nil) then G.hotbar.page();
        elseif (p == 'timers') then page_timers(bar_cfg, bar);
        elseif (p == 'ring' and G.ring_page == 2) then page_cursor(ring_cfg, ring);
        elseif (p == 'ring' and G.ring_page == 3) then page_geo(ring_cfg, ring);
        elseif (p == 'ring') then G.ring_page = 1; page_ring(ring_cfg, ring);
        elseif (p == 'map' and cfg.map ~= nil) then page_map(cfg.map, bar_cfg);
        elseif (p == 'aaev') then page_aaev(aaev_cfg, aaev);
        elseif (p == 'chat') then G.page, G.gc_page = 'goomchat', 2 + ((G.chat_page >= 1 and G.chat_page <= 3) and G.chat_page or 1);
        elseif (p == 'roe' and G.roe ~= nil) then G.roe.page();
        elseif (p == 'vanish' and G.vanish ~= nil) then G.vanish.page();
        elseif (p == 'autojoin' and G.autojoin ~= nil) then G.autojoin.page();
        elseif (p == 'tourist' and G.tourist ~= nil) then G.tourist.page();
        elseif (p == 'hivemind' and G.hivemind ~= nil) then G.hivemind.page();
        elseif (p == 'goomchat' and G.gc_page >= 3 and G.gc_page <= 5) then
            if (G.gc_page == 5 and G.goomchat ~= nil) then G.goomchat.page(3); W.section('Battle log colours'); end
            page_chat(bar_cfg, G.gc_page - 2);
        elseif (p == 'goomchat' and G.goomchat ~= nil) then G.goomchat.page(G.gc_page);
        elseif (p == 'zonelines' and G.zonelines ~= nil) then G.zonelines.page(G.zl_page);
        elseif (p == 'jobchange' and G.jobchange ~= nil) then G.jobchange.page(); if (G.nofile ~= nil) then G.nofile.setting(); end
        elseif (p == 'shorthand' and G.shorthand ~= nil) then G.shorthand.page();
        end
        W.cards_end();
        imgui.PopItemWidth();
    end, function (e) return debug.traceback(tostring(e), 1); end); end
    if (body) then imgui.EndChild(); end
    imgui.End();
    W.style_pop(nc, nv);
    if (not ok) then error(err, 0); end

    -- Closing with X: flush every block once; party setup (drag boxes) ends with the window.
    if (not G.open[1]) then
        settings.save('bar');
        settings.save('ring');
        settings.save('aaev');
        if (cfg.map ~= nil) then settings.save('minimap'); end
        if (party ~= nil and party.in_setup()) then party.toggle_setup(); end
        if (snap.all) then snap.toggle(); end   -- Move windows ends with the window too (hotbars fire again)
    end
end

return G;
