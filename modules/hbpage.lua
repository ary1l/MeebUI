--[[
* MeebUI: the Hotbars settings page (/meebui > Hotbars), moved out of modules/hotbar.lua. Its internals come
* through H (hotbar.lua's table for modules/hbui.lua too); M is hotbar.lua's module (layouts, import).
--]]

local imgui   = require('imgui');
local W       = require('modules/widgets');
local pad     = require('modules/pad');
local nomacro = require('modules/nomacro');
local ui      = require('modules/hbui');
local boxpick = require('modules/boxpick');   -- which characters the layout copy goes to

local P = {};
local H, M = nil, nil;
local S = nil;   -- hotbar.lua's settings, read at the start of each draw (a load replaces the table)
function P.init(h, m) H, M = h, m; end
local function save() H.save(); end
local function rebind() H.rebind(); end
local hb_confirm_all, hb_confirm_load = false, false;
local hb_all_actions = { false };   -- Copy hotbar layout: also every job's actions and the macros (not saved: ticked each time)
local hb_import_msg = nil;   -- the last import's result
local sh = { pick = 1, msg = nil, P = nil, R = nil, drop = { false }, files = nil, at = 0 };   -- Share with friends
-- a share read (P, the line, R): its preview, or why it could not be read
local function share_pick(P, line, R)
    if (P == nil) then sh.P, sh.R, sh.msg = nil, nil, line; else sh.P, sh.R, sh.msg = P, R, nil; end
end
-- the preview: what it is, how many go in, then what you can't use by reason (a colour each), then the slots with
-- their own command lines in the warning colour
local AMBER, RED, VIOLET = { 1.0, 0.72, 0.3, 1.0 }, { 1.0, 0.42, 0.38, 1.0 }, { 0.78, 0.62, 1.0, 1.0 };
local function why_colour(why)
    if (why:find('^not learned')) then return W.accent(); end
    if (why:find('^not a ')) then return RED; end
    if (why:find('^not on your')) then return VIOLET; end
    return AMBER;
end
local function share_preview(P, R)
    imgui.PushTextWrapPos(0);
    imgui.Text(M.share_describe(P));
    imgui.TextDisabled(('%d slot(s) to put in.'):format(R.n));
    if (#R.groups > 0) then
        imgui.TextDisabled(('%d you can\'t use (greyed, or left out with the box below):'):format(#R.flagged));
        for _, g in ipairs(R.groups) do
            imgui.TextColored(why_colour(g.why), ('- %s%s (%d): %s'):format(g.why:sub(1, 1):upper(), g.why:sub(2),
                #g.names, table.concat(g.names, ', ')));
        end
    end
    if (#R.gone > 0) then imgui.TextDisabled(('%d left out: %s'):format(#R.gone, table.concat(R.gone, ', '))); end
    if (#R.nobar > 0) then imgui.TextDisabled('No bar here for: ' .. table.concat(R.nobar, ', ')); end
    if (R.outside > 0) then imgui.TextDisabled(('%d past the end of your bars.'):format(R.outside)); end
    if (R.cmds > 0) then
        imgui.TextColored(AMBER, ('%d slot(s) run their own command lines or macros: read them before you use them: %s')
            :format(R.cmds, table.concat(R.cmdList, ', ')));
    end
    imgui.PopTextWrapPos();
end

------------------------------------------------------------
-- SETTINGS PAGE (modules/gui.lua: Hotbars)
------------------------------------------------------------
local name_buf = {};

local function int_slider(label, t, key, lo, hi, after)
    local n = W.number(label, t[key], lo, hi, { int = true });
    if (n ~= nil) then t[key] = n; if (after) then after(); end save(); rebind(); end
end

local function check(label, t, key, after)
    local v = { t[key] == true };
    if (imgui.Checkbox(label, v)) then t[key] = v[1]; if (after) then after(); end save(); end
end

local function float_slider(label, t, key, lo, hi, fmt, def)
    local n = W.number(label, tonumber(t[key]) or def, lo, hi, { fmt = fmt, def = def });
    if (n ~= nil) then t[key] = n; save(); end
end

-- controller remap: one row per control, a combo of the device's buttons
local function remap(b)
    local dk = b.device or 'xbox';
    local dev = pad.DEVICES[dk];
    b.map = (type(b.map) == 'table') and b.map or {};
    b.map[dk] = (type(b.map[dk]) == 'table') and b.map[dk] or {};
    local mp = b.map[dk];
    local lw = imgui.GetFontSize() * 9;
    for _, c in ipairs(pad.CONTROLS) do
        local cur = pad.control(c[1], b, dk);
        imgui.PushItemWidth(lw);
        if (imgui.BeginCombo(c[2] .. '##hbmap' .. b.id .. c[1], cur:gsub('_', ' '))) then
            for _, name in ipairs(dev.list) do
                if (imgui.Selectable(name:gsub('_', ' ') .. '##' .. name, name == cur)) then
                    mp[c[1]] = (name ~= dev.def[c[1]]) and name or nil;
                    save();
                end
            end
            imgui.EndCombo();
        end
        imgui.PopItemWidth();
    end
    if (imgui.SmallButton('Defaults##hbmapdef' .. b.id)) then b.map[dk] = {}; save(); end
end

-- Icon set check (Hotbars page): missing, the original pack (96 px tiles with strips) or the refined set.
local icon_state = { t = -10, txt = '', bad = false };
local function icon_status()
    local now = os.clock();
    if (now - icon_state.t < 5) then return icon_state; end
    icon_state.t = now;
    local n = 0;
    for _, f in ipairs({ 'spells', 'abilities', 'weaponskills' }) do
        local got = ashita.fs.get_directory(H.icon_dir() .. f, '.*\\.png');
        n = n + ((type(got) == 'table') and #got or 0);
    end
    H.tex_drop('spells/1.png');   -- read again: icons may have been put in since
    local probe = H.tex_from_file('spells/1.png');   -- Cure
    if (n == 0) then
        icon_state.txt, icon_state.bad = 'No icons found: MeebUI\'s assets\\icons is missing (MeebSwap\'s app puts it in; or the assets branch zip, see MeebUI\'s README), or put a set in Ashita\\config\\addons\\meebui\\icons.', true;
    elseif (probe ~= nil and probe.pack) then
        icon_state.txt, icon_state.bad = ('%d icons: the original pack (labels baked in). The refined set (scripts/refine_icons.py) reads better.'):fmt(n), true;
    else
        icon_state.txt, icon_state.bad = ('%d icons found.'):fmt(n), false;
    end
    return icon_state;
end

-- Hotbars > Look: labels, recast, icons
-- checkboxes in even columns (as many as fit): cell() before each one
local grid = { n = 0, ncol = 1, w = 0, x = 0 };
local function grid_start(colw)
    local avail = imgui.GetContentRegionAvail();
    if (type(avail) == 'table') then avail = avail[1] or avail.x; end
    grid.n, grid.w, grid.x = 0, colw, imgui.GetCursorPosX();
    grid.ncol = math.max(1, math.min(3, math.floor((tonumber(avail) or colw) / colw)));
end
local function cell()
    local col = grid.n % grid.ncol;
    if (col > 0) then imgui.SameLine(grid.x + grid.w * col); end
    grid.n = grid.n + 1;
end

local function page_look()
    W.section('Look');
    grid_start(imgui.GetFontSize() * 13);
    cell();
    check('Key on each slot##hb_keys', S, 'show_keys');
    cell();
    check('Recast##hb_recast', S, 'show_recast');
    cell();
    check('Show empty slots##hb_empty', S, 'show_empty');
    W.hover('Off: empty slots only while this window or the bind window is open, the bars are unlocked, a drag is on, '
        .. 'or nothing is bound yet.');
    cell();
    check('Cost##hb_cost', S, 'show_cost');
    W.hover('MP, TP, tools and items; charges always show.');
    cell();
    check('Badges##hb_sub', S, 'sub_badges');
    W.hover('Bottom left of actions that share one picture: STR, ACC, HAS ... (Boost-, Gain-, Absorb-, Indi-, Geo-, etudes), '
        .. 'SLP, PSN ... (Bar- and -na spells), and a dot in the element\'s colour (storms, carols, threnodies, helixes, '
        .. 'spirits, maneuvers, shots, spikes, Bar- / En- spells, runes).');
    cell();
    check('Skillchain hints##hb_sc', S, 'sc_hints');
    W.hover('On weapon skills (and spells while Immanence, Chain Affinity or Azure Lore is up), for your target: the skillchain it would make (chip, dim until the window opens), the '
        .. 'window draining along the bottom, and a marching border on the highest-level one while you have 1000 TP. '
        .. 'Under 1000 TP weapon skills sit slightly dimmed; a gold line on top at 3000.');
    cell();
    check('Burst hints##hb_mb', S, 'mb_hints');
    W.hover('After a skillchain on your target: spells of its elements that burst (elemental, dark, divine magic, '
        .. 'elemental ninjutsu; blue magic with Burst Affinity; Cure I-VI on undead) and that you can cast now get a pulsing border in the '
        .. 'element\'s colour, and the 10 s burst window drains along the bottom.');
    cell();
    check('Slot details on hover##hb_tips', S, 'slot_tips');
    W.hover('Cost, cast / recast, why it is greyed (not on this job, status effect, no MP / tools / charges), its lines, key and layer.');
    cell();
    check('Palette name and switch##hb_paltag', S, 'pal_tag');
    W.hover('A bar with two palettes or more. Hotbars: hold Ctrl or Alt and a small tag beside the bar names the palette '
        .. 'that is on; click < or > on it to switch. Crossbar: while L2 or R2 is held, the button that switches, and after a switch how to go back.');
    cell();
    check('Sharp item pictures##hb_isharp', S, 'item_sharp');
    W.hover('The game\'s item picture is 32 px: drawn at a whole-number size (32, 64 ...) it stays sharp; off, it fills '
        .. 'the slot (blurred).');
    cell();
    check('Hide in cutscenes##hb_hideev', S, 'hide_event');
    W.hover('Bars hidden during events (cutscenes, NPC dialogue) and while the game\'s interface is hidden; the crossbar '
        .. 'leaves the controller to the game meanwhile. Shown while this window is open.');

    imgui.Dummy({ 0, imgui.GetFontSize() * 0.3 });
    local x = math.max(imgui.CalcTextSize('Labels'), imgui.CalcTextSize('Recast'), imgui.CalcTextSize('Hide when idle')) + imgui.GetFontSize() * 2;
    local pick = W.choice_row('Labels', { { 'goomui', 'MeebUI text' }, { 'hover', 'On hover' }, { 'none', 'None' },
        { 'pack', 'Icon\'s own' } }, S.labels, 'hb_labels', x);
    W.hover('MeebUI text: the name on a strip over the bottom of the icon. On hover: icons only, no badges either; the '
        .. 'name and badges show on the slot under the mouse. None: icons only. Icon\'s own: the original pack\'s picture with its own label strip '
        .. '(the refined set from scripts/refine_icons.py has none).');
    if (pick ~= nil) then S.labels = pick; save(); end
    local rpick = W.choice_row('Recast', { { 'drain', 'Drain' }, { 'clock', 'Clock' } }, S.recast_look or 'drain', 'hb_rlook', x);
    W.hover('Drain: a dark fill sinking from the top. Clock: the dark part sweeps round clockwise from 12 o\'clock.');
    if (rpick ~= nil) then S.recast_look = rpick; save(); end
    imgui.SameLine();
    check('Pulse under 5 s##hb_rflash', S, 'recast_flash');
    W.hover('The recast time pulses in its last 5 seconds.');
    local ipick = W.choice_row('Hide when idle', { { '0', 'Off' }, { '10', '10 s' }, { '30', '30 s' }, { '60', '1 min' } },
        tostring(math.floor(tonumber(S.idle_hide) or 0)), 'hb_idle', x);
    W.hover('As meebChat\'s Hide when idle: the bars hide after this long unused, and come back as you use a slot (key, '
        .. 'click, controller), hold a crossbar trigger, Ctrl or Alt, move the mouse over where a bar is, or engage. Off: '
        .. 'always shown.');
    if (ipick ~= nil) then S.idle_hide = tonumber(ipick) or 0; save(); end

    -- Text: sizes (% of the built-in) and colours, every bar (hotbar.lua H.text_look); Theme keeps the built-in
    imgui.Dummy({ 0, imgui.GetFontSize() * 0.3 });
    imgui.TextDisabled('Text');
    local tx = imgui.CalcTextSize('Can\'t pay') + imgui.GetFontSize() * 2;
    W.colour_opt(S, 'Text', 'hb_tcol', 'hb_tc', tx, 'White (default)', P.rgb_txt, save);
    W.hover('Names, badges and costs. Theme: white, or one of the preset\'s swatch (Look page). Own: any colour.');
    W.colour_opt(S, 'Key', 'hb_kcol', 'hb_kc', tx, 'Light grey (default)', P.rgb_key, save);
    W.hover('The key on each slot, and the name of a slot you can\'t use now.');
    W.colour_opt(S, 'Recast', 'hb_rcol', 'hb_rc', tx, 'Yellow (default)', P.rgb_rc, save);
    W.hover('The time left in the middle of a slot on recast.');
    W.colour_opt(S, 'Can\'t pay', 'hb_wcol', 'hb_wc', tx, 'Red (default)', P.rgb_bad, save);
    W.hover('The cost when you are short of it: MP, TP, tools or items.');
    for _, d in ipairs({ { 'Text size##hb_tfs', 'hb_text_fs', 'Names, keys, costs and badges' },
        { 'Recast size##hb_rfs', 'hb_recast_fs', 'The recast time' } }) do
        local n = W.number(d[1], tonumber(S[d[2]]) or 100, 50, 200, { int = true, fmt = '%.0f%%', def = 100 });
        if (n ~= nil) then S[d[2]] = n; save(); end
        W.hover(d[3] .. ', as a % of their built-in size on each bar (the bar\'s Scale sets the rest). '
            .. 'Needs Ashita 4.3 or later.');
    end
end
function P.rgb_txt() return 235, 238, 242; end
function P.rgb_key() return 200, 205, 215; end
function P.rgb_rc() return 255, 236, 120; end
function P.rgb_bad() return 255, 110, 100; end
-- Hotbars > All characters: what is shared, saved job layouts, share with friends, import
local function page_all_chars()
    W.section('All characters');
    imgui.TextDisabled('Copy hotbar layout to:');
    local nbox = boxpick.draw('hb');
    imgui.Checkbox('With every job\'s actions and macros##hb_all_act', hb_all_actions);
    W.hover('Also copy what is on the bars, for every job, and the macros they use. The ticked characters\' own actions '
        .. 'and macros are replaced. Off: only the bars and their look go, and each keeps its own actions.');
    if (not hb_confirm_all) then
        if (nbox > 0 and imgui.Button(((hb_all_actions[1] and 'Copy hotbars and actions to %d character(s)' or 'Copy hotbar layout to %d character(s)') .. '##hb_all'):fmt(nbox))) then hb_confirm_all = true; end
        W.hover('Bars (size, place, rows, columns, scale, keys, crossbar) and the Look options above go to the ticked '
            .. 'characters\' folders in config/addons/meebui/. Their actions and macros stay their own. Logged-in boxes '
            .. 'pick it up within 2 s. The ticks are shared with Settings > All characters.');
    else
        imgui.TextColored({ 1.0, 0.75, 0.3, 1.0 }, (hb_all_actions[1] and 'Replace the bars, actions and macros of %d character(s) with these?'
            or 'Replace the bars of %d character(s) with these?'):fmt(nbox));
        if (imgui.Button('Yes, copy##hb_all_yes')) then hb_confirm_all = false; M.layout_apply_all((boxpick.targets()), hb_all_actions[1]); end
        imgui.SameLine();
        if (imgui.Button('Cancel##hb_all_no')) then hb_confirm_all = false; end
    end
    do -- saved job layouts: this job's actions, shared by every character
        local ctx = H.ctx_key()
        local saved = M.job_saved(ctx)
        imgui.TextDisabled(('Job layouts (%s):'):fmt(ctx))
        imgui.SameLine()
        if (imgui.Button(('Save %s layout##hb_jsave'):fmt(ctx))) then M.job_save() end
        W.hover('This main job\'s actions on every bar (palettes, pet and sub job layers) and the macros they use, into a file every '
            .. 'character can load (config/addons/meebui/hotbar_jobs/). Saving again replaces it.')
        if (saved ~= nil) then
            imgui.SameLine()
            if (not hb_confirm_load) then
                if (imgui.Button(('Load %s layout##hb_jload'):fmt(ctx))) then hb_confirm_load = true; end
                W.hover(('Saved by %s, %s. Puts its actions on this character\'s bars (Undo puts back these).'):fmt(
                    tostring(saved.by or '?'), os.date('%Y-%m-%d %H:%M', tonumber(saved.at) or 0)))
            else
                if (imgui.Button('Yes, load##hb_jload_yes')) then hb_confirm_load = false; M.job_load(); end
                imgui.SameLine()
                if (imgui.Button('Cancel##hb_jload_no')) then hb_confirm_load = false; end
            end
        end
    end

    do -- share with friends: a text to paste or a file (modules/hbshare.lua via hblayout)
        local ch = M.share_choices()
        if (sh.pick > #ch) then sh.pick = 1 end
        imgui.TextDisabled('Share with friends:')
        imgui.SameLine()
        imgui.PushItemWidth(-1) -- (the rest of the line; Copy text and Save file under it)
        if (imgui.BeginCombo('##hb_share_what', ch[sh.pick][1])) then
            for i, c in ipairs(ch) do
                if (imgui.Selectable(c[1] .. '##hb_sh' .. i, i == sh.pick)) then sh.pick = i end
            end
            imgui.EndCombo()
        end
        imgui.PopItemWidth()
        W.hover('What to share: this main job\'s whole layout (every bar), or one bar\'s palette or layer. Actions go by '
            .. 'their id, so any character with MeebUI (or MeebSwap\'s app) reads them; shared macros go with them.')
        if (imgui.Button('Copy text##hb_sh_copy')) then sh.msg = M.share_out(ch[sh.pick], false) end
        W.hover('Copies a text (starts MEEBHB1:) to paste in chat, Discord ...')
        imgui.SameLine()
        if (imgui.Button('Save file##hb_sh_file')) then sh.msg = M.share_out(ch[sh.pick], true) end
        W.hover('A .txt in config/addons/meebui/hotbar_share/.')
        imgui.TextDisabled('Import a share:')
        imgui.SameLine()
        if (imgui.Button('Paste##hb_sh_paste')) then share_pick(M.share_read(imgui.GetClipboardText() or '')) end
        W.hover('Reads a share text you copied. Shows what it holds first; nothing changes until Import.')
        local now = os.clock()
        if (sh.files == nil or now - sh.at > 2) then sh.files, sh.at = M.share_files(), now end
        local fs = imgui.GetFontSize()
        local avail = imgui.GetContentRegionAvail() or 0
        local used = (imgui.CalcTextSize('Import a share:Paste') or 0) + fs * 2
        for i, f in ipairs(sh.files) do
            local name = f:gsub('%.txt$', '')
            local w = (imgui.CalcTextSize(name) or 0) + fs * 1.3
            if (used + w <= avail) then imgui.SameLine(); used = used + w; else used = w; end -- (a full line: the next)
            if (imgui.Button(name .. '##hb_sh_f' .. i)) then share_pick(M.share_read(M.share_file_text(f))) end
            W.hover('config/addons/meebui/hotbar_share/' .. f)
        end
        if (sh.msg ~= nil) then imgui.TextWrapped(sh.msg) end
        if (sh.P ~= nil and sh.R ~= nil) then share_preview(sh.P, sh.R) end
        if (sh.P ~= nil) then
            imgui.Checkbox('Leave out what I can\'t use##hb_sh_drop', sh.drop)
            W.hover('Spells not learned or not castable by that job; job abilities this job does not have (checked only '
                .. 'while you are on that job). Off: they go in greyed.')
            imgui.SameLine()
            if (imgui.Button('Import##hb_sh_in')) then sh.msg = M.share_in(sh.P, sh.drop[1]); sh.P, sh.R = nil, nil end
            W.hover('Into the share\'s job, on your bars of the same kind (by name, else in order). Each layer it has '
                .. 'replaces yours on that bar; a palette of the same name is replaced, others added. Undo puts it back.')
            imgui.SameLine()
            if (imgui.Button('Cancel##hb_sh_no')) then sh.P, sh.R, sh.msg = nil, nil, nil end
        end
    end

    imgui.TextDisabled('Import from Thorny\'s:');
    for _, w in ipairs({ { 'thotbar', 'tHotBar' }, { 'tcrossbar', 'tCrossBar' } }) do
        imgui.SameLine();
        if (imgui.Button(w[2] .. '##hb_imp_' .. w[1])) then hb_import_msg = M.import_thorny(w[1]); end
    end
    W.hover('This character\'s bindings from tHotBar (keys: onto the MeebUI slot with the same key) or tCrossBar (onto '
        .. 'the first crossbar): all jobs, each job and each palette. They replace what is on those slots; Undo puts it back.');
    if (hb_import_msg ~= nil) then imgui.TextWrapped(hb_import_msg); end

end
-- Hotbars > Bars: one bar's settings (closed: its line only). True when it was deleted (the list changed).
local function page_bar(idx, b)
    imgui.PushID('hb_bar_' .. b.id);
    if (not imgui.TreeNode(('%s  (%s %d, %s)###hbbar'):fmt(b.name, b.cross and 'crossbar' or 'bar', b.id, b.on and 'on' or 'off'))) then
        imgui.PopID();
        return;
    end
    name_buf[b.id] = name_buf[b.id] or { b.name };
    imgui.PushItemWidth(imgui.GetFontSize() * 10);
    if (imgui.InputText('Name', name_buf[b.id], 32) and name_buf[b.id][1] ~= '') then b.name = name_buf[b.id][1]; end
    if (imgui.IsItemDeactivatedAfterEdit()) then save(); end
    imgui.PopItemWidth();
    if (b.cross) then
        check('On', b, 'on');
        W.hover('Hold L2 / R2 (or both, or double tap) and press a dpad or face button. Holding L2 + L1 / R2 + R1 '
            .. 'switches palette. Only the first crossbar that is on takes the controller.');
        local lx = imgui.CalcTextSize('Controller') + imgui.GetFontSize() * 2;
        local opts = {};
        for _, k in ipairs(pad.ORDER) do opts[#opts + 1] = { k, pad.DEVICES[k].name }; end
        local p2 = W.choice_row('Controller', opts, b.device, 'hb_dev' .. b.id, lx);
        if (p2 ~= nil) then b.device = p2; save(); end
        W.hover('DualSense works for most DirectInput pads, Xbox for most XInput pads (as in tCrossBar).');
        p2 = W.choice_row('When idle', { { 'show', 'Show' }, { 'faint', 'Dim' }, { 'hide', 'Hide' } }, b.idle or 'show', 'hb_idle' .. b.id, lx);
        if (p2 ~= nil) then b.idle = p2; save(); end
        check('Double tap sets (L2 x2, R2 x2)', b, 'dbl_tap');
        check('R2 > L2 set', b, 'priority');
        W.hover('On: holding R2 then L2 is its own set. Off: it shows the L2 > R2 set.');
        check('Triggers to the game in inventory / bank', b, 'inv_pass');
        float_slider('Double tap time', b, 'tap', 0.1, 1.5, '%.2f s', 0.4);
        float_slider('Bind mode hold', b, 'bind_hold', 0.3, 3.0, '%.1f s', 1.0);
        W.hover('Hold both combo buttons and both palette buttons this long to turn bind mode on / off. In bind mode a '
            .. 'combo + button opens the library for that slot; with the library open the dpad moves, confirm '
            .. 'binds, cancel closes, the category button switches category.');
        if (pad.bind_mode()) then
            imgui.TextColored({ 1.0, 0.82, 0.47, 1.0 }, 'Bind mode is on.');
            imgui.SameLine();
            if (imgui.SmallButton('Turn off')) then pad.set_bind_mode(false); end
        end
        if (imgui.TreeNode('Buttons (' .. pad.DEVICES[b.device or 'xbox'].name .. ')')) then
            remap(b);
            imgui.TreePop();
        end
    else
        check('On', b, 'on', rebind);
        imgui.SameLine();
        check('Vertical', b, 'vertical');
        imgui.SameLine();
        check('Default keys', b, 'keyrows', rebind);
        W.hover('Row 1: 1-0, row 2: Ctrl, 3: Alt, 4: Shift, 5: Win. A slot\'s own key (keybinds) wins.');
        int_slider('Rows', b, 'rows', 1, 12);
        int_slider('Columns', b, 'cols', 1, 12);
        local lx = imgui.CalcTextSize('Out of combat') + imgui.GetFontSize() * 2;
        local p2 = W.choice_row('Out of combat', { { 'show', 'Show' }, { 'faint', 'Dim' }, { 'hide', 'Hide' } },
            b.calm or 'show', 'hb_calm' .. b.id, lx);
        if (p2 ~= nil) then b.calm = (p2 ~= 'show') and p2 or nil; save(); end
        W.hover('While you are not engaged. Its keys work either way; hidden, it shows while /meebui or the bind '
            .. 'window is open or the bars are unlocked.');
    end
    float_slider('Scale', b, 'scale', 0.5, 2.0, '%.2f', 1.0);
    W.hover('Slots, gaps and text together. 1.00 = 44 px slots.');
    int_slider('Gap', b, 'gap', 0, 20);

    -- palettes (this job)
    local js = H.job_store(b);
    imgui.TextDisabled(('Palettes (%s):'):fmt(H.ctx_key()));
    for i, p in ipairs(js.pals) do
        imgui.SameLine();
        if (W.choice(p.name, js.pal == i, 'hb_pal' .. i)) then H.pal.set(b, i); end
    end
    imgui.SameLine();
    if (imgui.SmallButton('+##hb_paladd')) then
        js.pals[#js.pals + 1] = { name = 'Palette ' .. (#js.pals + 1), slots = {} };
        js.last, js.pal = js.pal, #js.pals;
        save();
    end
    W.hover(('A new palette, and switch to it. Switch in play: %s, or right-click a slot > Palette, or '
        .. '/meebui hb pal %d next | prev | last | <name>  (on a key: /bind ^up /meebui hb pal %d prev)')
        :fmt(b.cross and 'hold L2 and tap L1 (previous) or hold R2 and tap R1 (next), as set under Buttons'
            or 'hold Ctrl or Alt and click < or > on the name beside the bar', b.id, b.id));
    check(('Palette follows weapon##hb_wpal%d'):fmt(b.id), b, 'wpal');
    W.hover('When your main weapon changes type, this bar takes the palette given that type (the ticks under the '
        .. 'palette name), else the one named after it: Sword, Dagger, Great Katana (or GK), Great Sword (GS), '
        .. 'Great Axe (GA), Polearm, Scythe, Katana, Axe, Club, Staff, Hand-to-Hand (H2H; also with no weapon). '
        .. 'Neither: it stays as it is.');
    local pn = { js.pals[js.pal].name };
    imgui.PushItemWidth(imgui.GetFontSize() * 10);
    if (imgui.InputText('Palette name', pn, 32) and pn[1] ~= '') then js.pals[js.pal].name = pn[1]; end
    if (imgui.IsItemDeactivatedAfterEdit()) then save(); end
    imgui.PopItemWidth();
    if (b.wpal) then   -- weapon types this palette is for (any name)
        local p = js.pals[js.pal];
        imgui.BeginGroup();
        imgui.TextDisabled('For:');
        for n, w in ipairs(H.WPN) do
            if (n == 1 or n % 6 ~= 1) then imgui.SameLine(); end
            local on = false;
            for _, x in ipairs(p.weapons or {}) do if (x == w[1]) then on = true; break; end end
            local v = { on };
            if (imgui.Checkbox(w[2] .. '##hb_wpn' .. w[1], v)) then
                local out = {};
                for _, x in ipairs(p.weapons or {}) do if (x ~= w[1]) then out[#out + 1] = x; end end
                if (v[1]) then out[#out + 1] = w[1]; end
                p.weapons = (#out > 0) and out or nil;
                save();
            end
        end
        imgui.EndGroup();
        W.hover('The weapon types this palette is for (ticks beat names). A type ticked on two palettes: the first.');
    end
    if (#js.pals > 1) then
        imgui.SameLine();
        if (W.confirm('Delete palette', 'hb_paldel' .. idx)) then table.remove(js.pals, js.pal); js.pal, js.last = 1, nil; save(); end
    end

    if (#S.bars > 1) then
        if (W.confirm('Delete bar', 'hb_bardel' .. idx)) then
            table.remove(S.bars, idx);
            save(); rebind();
            imgui.TreePop();
            imgui.PopID();
            return true; -- (the list changed: stop)
        end
    end
    imgui.TreePop();
    imgui.PopID();
end
-- Hotbars > Bars: each bar, then New bar
local function page_bars()
    W.section('Bars', 'Click a bar to open its settings.');
    for idx, b in ipairs(S.bars) do
        if (page_bar(idx, b)) then break; end
    end

    imgui.TextDisabled('New bar:');
    imgui.SameLine();
    if (imgui.Button('Add 1 x 10')) then
        S.bars[#S.bars + 1] = H.new_bar(S.next_id, 'Bar ' .. S.next_id, 1, 10, false); S.next_id = S.next_id + 1; save();
    end
    imgui.SameLine();
    if (imgui.Button('Add 4 x 1 (items)')) then
        local b = H.new_bar(S.next_id, 'Items', 4, 1, false); S.next_id = S.next_id + 1;
        S.bars[#S.bars + 1] = b; save();
    end
    imgui.SameLine();
    if (imgui.Button('Add crossbar')) then
        S.bars[#S.bars + 1] = H.new_cross(S.next_id); S.next_id = S.next_id + 1; save();
    end
end
function P.page()
    S = H.store();
    W.section('Hotbars', 'Right-click a slot for its menu (bind, key, test, clear, undo). Shift-drag a slot onto another '
        .. 'to move or swap it, hold Ctrl when dropping to copy, drop it away from every bar to clear it (locked). '
        .. 'Unlock to drag bars.');
    if (imgui.Button('Bind window')) then ui.open_library(nil, nil); end
    W.hover('Actions on the left, the picked slot on the right. Click a slot to pick it, then click an action; or drag '
        .. 'an action onto any slot. Hover an action for its details. Also /meebui hb lib.');
    imgui.SameLine();
    if (imgui.Button('Keybinds')) then ui.open_keybinds(); end
    W.hover('Every slot\'s key; press a key to set it. Clashes are marked. Also /meebui hb keys.');
    if (H.undo_count() > 0) then
        imgui.SameLine();
        if (imgui.Button(('Undo (%d)'):fmt(H.undo_count()))) then H.undo(); end
        W.hover('Puts back the slots and macros from before the last change (bind, clear, move, macro edit). Also /meebui hb undo.');
    end
    if (not W.lock_all_box('Lock position##hb_lock')) then check('Lock position##hb_lock', S, 'locked'); end
    local ist = icon_status();
    if (ist.bad) then imgui.TextColored({ 1.0, 0.82, 0.47, 1.0 }, ist.txt); else imgui.TextDisabled(ist.txt); end
    W.hover('Icons folder: ' .. H.icon_dir());

    page_look();
    W.section('Storage and macros');
    W.warn('Layers: Palette > Sub job > Main job > All jobs', true);
    W.hover('Set where an action goes with Save to in the Bind window. Sub job (WAR/SAM) slots cover the main job\'s '
        .. '(WAR) on that subjob only; palettes belong to the main job and cover both.');
    check('A new macro stops running ones##hb_int', S, 'interrupt');
    W.hover('As the game\'s own macros. Off: macros run side by side. /meebui hb stop stops them all either way.');
    check('Replace the game\'s macros##hb_native', S, 'replace_native', function () nomacro.set(S.replace_native); rebind(); end);
    W.hover('Hides the game\'s Ctrl / Alt (and controller trigger) macro bars, and Ctrl / Alt + 1-0 no longer run game '
        .. 'macros (keys no slot uses do nothing).');
    if (S.replace_native) then imgui.TextDisabled('Game macro bars: ' .. nomacro.status); end

    page_all_chars();
    page_bars();
end

return P;
