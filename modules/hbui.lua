--[[
* MeebUI: hotbar set-up windows (modules/hotbar.lua draws and runs the bars).
*   Action library: stays open; pick a slot (click it, or a combo + button in controller bind mode), then click an
*     action, or drag one onto any slot. Yours (known / carried) or All; abilities, weapon skills, spells, items,
*     shared macros. Saves to the palette, the sub job, the main job, all jobs or the pet out.
*   Slot editor: lines, target, label, icon, key, layer; a shared macro is edited once for every slot using it.
*   Icon picker: the pack's pictures by folder, named from their ids.
*   Keybinds: every key of a bar, with conflicts (another MeebUI slot: red; bound by something else in Ashita: amber).
*   Key capture: press the key combination (Esc cancels).
*
* Sources:
*   id ranges, Yours = HasSpell(index) + on these jobs (hotbar spell_jobs, tHotBar) / HasAbility(id), /ja for every ability, default target <t> when
*   Targets & 0xFC else <me> ............................................ tHotBar bindinggui.lua (Thorny, MIT)
*   key_data event: e.key (DirectInput key), e.down, e.blocked ........... Ashita example addon (atom0s)
*   IKeyboard:D2S / S2D, IsBound ......................................... Ashita SDK annotations IInputManager.lua
*   ashita.fs.get_directory(path, mask) -> file names ..................... Ashita fs annotations, tHotBar configgui.lua
*   DirectInput key codes (modifiers 0x1D/0x9D ctrl, 0x2A/0x36 shift, 0x38/0xB8 alt, 0xDB/0xDC win, 0xDD apps,
*   0x01 escape) ......................................................... dinput.h DIK_* constants
*   library layout (Yours / All, categories, drag to slot, shared macros) .. XIUI+ action bar docs
--]]

require('common');
local bit   = require('bit');
local imgui = require('imgui');
local theme = require('modules/theme');
local DL = theme.DL;
local W     = require('modules/widgets');
local ops   = require('modules/hbpalops');
local pad   = require('modules/pad');

local U = {};
local H = nil;   -- hotbar internals (hotbar.lua)

local mm = AshitaCore:GetMemoryManager();
local rm = AshitaCore:GetResourceManager();

local BORDER = ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true;
local WFLAGS = ImGuiWindowFlags_NoCollapse;

function U.init(h) H = h; end

------------------------------------------------------------
-- NAMES
------------------------------------------------------------
local DIRS = { 'Up', 'Right', 'Down', 'Left' };

function U.slot_title(b, n)
    if (b == nil) then return '-'; end
    if (b.cross) then
        local set, i = math.floor((n - 1) / 8) + 1, (n - 1) % 8 + 1;
        local btn = (i <= 4) and ('Dpad ' .. DIRS[i]) or pad.face_label(i - 4);
        return ('%s: %s + %s'):fmt(b.name, pad.SET_NAMES[set] or '?', btn);
    end
    local k = H.slot_key(b, n);
    if (k ~= '') then return ('%s: slot %d [%s]'):fmt(b.name, n, H.key_label(k)); end
    return ('%s: slot %d'):fmt(b.name, n);
end

-- where an action shows, in the same words everywhere (hbpalops.lua where)
function U.layer_name(where, b)
    if (where == 'pet') then return 'pet ' .. (H.pet() or '?'); end
    local js = b and H.job_store(b);
    return ops.where(where, H.ctx_key(), H.sub_key(), js and js.pals[js.pal].name);
end

local function scope_items()
    local t = { { 'job', U.layer_name('job') } };   -- the default; palettes are extras over it
    if (H.sub_key() ~= nil) then t[#t + 1] = { 'sub', U.layer_name('sub') }; end
    t[#t + 1] = { 'pal', 'This palette' };
    t[#t + 1] = { 'all', 'Every job' };
    if (H.pet() ~= nil) then t[#t + 1] = { 'pet', 'Pet (' .. H.pet() .. ')' }; end
    return t;
end
local function scope_ok(s)
    if (s == 'pet') then return H.pet() ~= nil; end
    if (s == 'sub') then return H.sub_key() ~= nil; end
    return true;
end

------------------------------------------------------------
-- ACTION LISTS
------------------------------------------------------------
local CMD = { ja = '/ja', ma = '/ma', ws = '/ws', item = '/item' };
local TARGETS = { '<t>', '<st>', '<me>', '<stpc>', '<stnpc>', '<bt>', '<stal>' };
local TARGET_OPTS = { { 'auto', 'Auto' } };   -- Bind window Target: Auto = <t>, or <me> for self-only actions
for _, t in ipairs(TARGETS) do if (t ~= '<me>') then TARGET_OPTS[#TARGET_OPTS + 1] = { t, t }; end end
local CARRIED = { 0, 3, 8, 10, 11, 12, 13, 14, 15, 16 };   -- inventory, temporary, wardrobes 1-8

local lists = {};   -- kind -> sorted { name, low, id, res }

local function rname(res)
    local nm = res and res.Name and res.Name[1];
    if (nm == nil or nm == '' or nm == '.') then return nil; end
    return nm;
end

local function sort_list(out) table.sort(out, function (a, b) return a.low < b.low; end); end

-- Job ability menu groups: each opens a list in the game's menu, it is not an ability to use (its own abilities are
-- listed). Names and ids from Windower resources job_abilities.lua. Ready (251, /pet) is left in: whether using it
-- alone does anything is not checked yet.
local MENU_GROUP = {
    ['Stratagems'] = true,        -- 223 SCH
    ['Phantom Roll'] = true,      -- 97 COR
    ['Quick Draw'] = true,        -- 124 COR
    ['Sambas'] = true,            -- 182 DNC
    ['Waltzes'] = true,           -- 183 DNC
    ['Jigs'] = true,              -- 198 DNC
    ['Steps'] = true,             -- 199 DNC
    ['Flourishes I'] = true,      -- 200 DNC
    ['Flourishes II'] = true,     -- 213 DNC
    ['Flourishes III'] = true,    -- 263 DNC
    ['Rune Enchantment'] = true,  -- 357 RUN
    ['Ward'] = true,              -- 379 RUN
    ['Effusion'] = true,          -- 380 RUN
    ['Blood Pact: Rage'] = true,  -- 91 SMN
    ['Blood Pact: Ward'] = true,  -- 172 SMN
};
U.menu_group = MENU_GROUP;   -- for modules/listwin.lua: a click on one of these does nothing (the game's list opens it)

local function build_list(kind)
    if (lists[kind] ~= nil) then return lists[kind]; end
    local out, seen = {}, {};
    local function add(res, id)
        local nm = rname(res);
        if (kind == 'ja' and MENU_GROUP[nm]) then return; end   -- a menu group, not an ability (MENU_GROUP)
        if (nm == nil) then return; end
        local e = seen[nm];
        if (e == nil) then
            e = { name = nm, low = nm:lower(), id = id, res = res };
            seen[nm] = e;
            out[#out + 1] = e;
        end
        -- a name any trust spell has is a trust (another id of the same name may not read as one)
        if (kind == 'ma' and H.is_trust(res)) then e.trust = true; end
    end
    if (kind == 'gs') then
        -- MeebSwap modes (modules/hotbar.lua GS): kept in MeebSwap's bar order, not sorted
        for _, g in ipairs(H.GS) do
            local m = H.gs_mode(g[1]);
            out[#out + 1] = { name = ('%s  /%s'):fmt(g[3], g[1]), low = (g[3] .. ' /' .. g[1]):lower(), id = g[1], gs = m,
                head = g[3], tail = '  /' .. g[1] };
        end
        lists[kind] = out;
        return out;
    end
    if (kind == 'ma') then for i = 1, 0x400 do add(rm:GetSpellById(i), i); end
    elseif (kind == 'ws') then for i = 1, 0x1FF do add(rm:GetAbilityById(i), i); end
    elseif (kind == 'ja') then for i = 0x200, 0x600 do add(rm:GetAbilityById(i), i); end end
    sort_list(out);
    lists[kind] = out;
    return out;
end

-- carried items (inventory changes: rebuilt every 2 s while shown)
local carried = { t = -10, list = {} };
local function carried_items()
    local now = os.clock();
    if (now - carried.t < 2) then return carried.list; end
    carried.t = now;
    local out, seen = {}, {};
    local inv = mm:GetInventory();
    for _, c in ipairs(CARRIED) do
        for s = 1, (inv and inv:GetContainerCountMax(c) or 0) do
            local it = inv:GetContainerItem(c, s);
            if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535 and not seen[it.Id]) then
                seen[it.Id] = true;
                local res = rm:GetItemById(it.Id);
                local nm = rname(res);
                if (nm ~= nil) then out[#out + 1] = { name = nm, low = nm:lower(), id = it.Id, res = res }; end
            end
        end
    end
    sort_list(out);
    carried.list = out;
    return out;
end

-- every item: read in chunks over frames (about 30k names)
local all_items = { next = 1, list = {}, done = false };
local function all_items_step()
    if (all_items.done) then return; end
    local last = math.min(all_items.next + 1999, 0xFFFE);
    for i = all_items.next, last do
        local res = rm:GetItemById(i);
        local nm = rname(res);
        if (nm ~= nil) then all_items.list[#all_items.list + 1] = { name = nm, low = nm:lower(), id = i, res = res }; end
    end
    all_items.next = last + 1;
    if (last >= 0xFFFE) then sort_list(all_items.list); all_items.done = true; end
end

local function knows(kind, e)
    local pl = mm:GetPlayer();
    if (pl == nil) then return false; end
    if (kind == 'ma') then return pl:HasSpell(e.res.Index) and H.spell_on_job(e.res); end   -- learned and castable on these jobs
    if (kind == 'ja' or kind == 'ws') then return pl:HasAbility(e.id); end
    if (kind == 'gs') then return H.gs_has(e.gs); end
    return true;
end

-- <t> when the action can target others (Targets & 0xFC), else <me>: weapon skills too,
-- as tHotBar bindinggui.lua Update.Weaponskill
local function default_target(kind, e)
    local t = e.res and e.res.Targets or 0;
    return (bit.band(t, 0xFC) ~= 0) and '<t>' or '<me>';
end

-- tgt: the Bind window's Target pick ('auto' or nil: the default); a self-only action keeps <me>
local function action_entry(kind, e, tgt)
    if (kind == 'gs') then return { kind = 'cmd', name = e.gs.name, lines = { '/' .. e.gs.word }, label = e.gs.short }; end
    local t = default_target(kind, e);
    if (tgt ~= nil and tgt ~= 'auto' and t ~= '<me>') then t = tgt; end
    return { kind = kind, id = e.id, name = e.name, lines = { ('%s "%s" %s'):fmt(CMD[kind], e.name, t) } };
end

local function lines_of(text)
    local out = {};
    for l in (text or ''):gmatch('[^\r\n]+') do
        if (l:match('%S')) then out[#out + 1] = l; end
    end
    return out;
end

------------------------------------------------------------
-- ICON DRAWING (window draw list)
------------------------------------------------------------
local P1, P2, UV0, UV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };
-- crop: a pack icon shows the square centre of its art (above the pack's label strip), filling sz x sz
local function draw_icon(dl, ic, x, y, sz, crop)
    P1[1], P1[2], P2[1], P2[2] = x, y, x + sz, y + sz;
    if (ic == nil or ic == false) then DL.AddRectFilled(dl, P1, P2, H.C.empty, 3); return; end
    if (crop and ic.pack) then
        local a = ic.art;
        UV0[1], UV0[2], UV1[1], UV1[2] = (1 - a) / 2, 0, (1 + a) / 2, a;
    end
    DL.AddImage(dl, ic.ptr, P1, P2, UV0, UV1, 0xFFFFFFFF);
    UV0[1], UV0[2], UV1[1], UV1[2] = 0, 0, 1, 1;
end

------------------------------------------------------------
-- KEY CAPTURE (key_data: DirectInput keys; every key blocked from the game while capturing)
------------------------------------------------------------
local MOD = { [0x1D] = 'ctrl', [0x9D] = 'ctrl', [0x2A] = 'shift', [0x36] = 'shift', [0x38] = 'alt', [0xB8] = 'alt',
    [0xDB] = 'win', [0xDC] = 'win', [0xDD] = 'apps' };
local cap = nil;   -- { b, n, mods = {}, got = nil }

function U.capture_key(b, n)
    if (b == nil or b.cross) then return; end
    cap = { b = b, n = n, mods = {} };
    H.unbind_all();
end

local function capture_end(key)
    local c = cap;
    cap = nil;
    if (key ~= nil) then H.set_key(c.b, c.n, key); else H.rebind(); end
end

ashita.events.register('key_data', 'goomui_hbui_key', require('modules/report').wrap('Hotbar keys', function (e)
    if (cap == nil) then return; end
    e.blocked = true;
    local m = MOD[e.key];
    if (m ~= nil) then cap.mods[m] = e.down and true or nil; return; end
    if (not e.down) then return; end
    if (e.key == 0x01) then cap.done = false; return; end   -- Esc: cancel (finished on the next frame)
    local kb = AshitaCore:GetInputManager():GetKeyboard();
    local name = kb:D2S(e.key);
    if (name == nil or name == '') then return; end
    local p = '';
    if (cap.mods.ctrl) then p = p .. '^'; end
    if (cap.mods.alt) then p = p .. '!'; end
    if (cap.mods.shift) then p = p .. '+'; end
    if (cap.mods.win) then p = p .. '@'; end
    if (cap.mods.apps) then p = p .. '#'; end
    cap.done = p .. name;
end));

local function draw_capture()
    if (cap == nil) then return; end
    if (cap.done ~= nil) then capture_end(cap.done or nil); return; end
    local nc, nv = W.style_push();
    imgui.SetNextWindowSize({ theme.px(340), 0 }, ImGuiCond_Always);
    imgui.SetNextWindowFocus();
    if (imgui.Begin('Set key###meebui_hb_cap', { true }, bit.bor(WFLAGS, ImGuiWindowFlags_NoResize))) then
        imgui.Text(U.slot_title(cap.b, cap.n));
        local held = {};
        for _, k in ipairs({ 'ctrl', 'alt', 'shift', 'win', 'apps' }) do if (cap.mods[k]) then held[#held + 1] = k; end end
        imgui.TextColored(W.accent(), (#held > 0) and (table.concat(held, ' + ') .. ' + ...') or 'Press a key or combination');
        W.warn('Esc cancels. The game does not see these keys while this is open.', true);
        if (imgui.Button('No key##hbcap_none')) then cap.done = ''; end
        imgui.SameLine();
        if (imgui.Button('Cancel##hbcap_x')) then cap.done = false; end
    end
    imgui.End();
    W.style_pop(nc, nv);
end

------------------------------------------------------------
-- ICON PICKER
------------------------------------------------------------
local FOLDERS = { { 'abilities', 'Abilities' }, { 'spells', 'Spells' }, { 'weaponskills', 'Weapon skills' },
    { 'misc', 'Misc' }, { 'skillchains', 'Skillchains' }, { 'custom', 'Custom' } };
-- custom: MeebUI's own pictures for commands (assets/icons/custom, by @hulnivar, 12-16), shipped with the addon
local PAGE = 60;
local pick = nil;          -- { set = fn(path or nil), folder, page, search = {''}, shown = {} }
local folder_files = {};   -- folder -> sorted { file, name, low }
local spell_by_index = nil;

local function icon_name(folder, base)
    local id = tonumber(base);
    if (id == nil) then return base; end
    if (folder == 'abilities') then return rname(rm:GetAbilityById(id + 0x200)) or base; end
    if (folder == 'weaponskills') then return rname(rm:GetAbilityById(id)) or base; end
    if (folder == 'spells') then
        if (spell_by_index == nil) then
            spell_by_index = {};
            for _, e in ipairs(build_list('ma')) do spell_by_index[e.res.Index] = e.name; end
        end
        return spell_by_index[id] or base;
    end
    return base;
end

local function files_of(folder)
    if (folder_files[folder] ~= nil) then return folder_files[folder]; end
    local out = {};
    local root = (folder == 'custom' and H.shipped_icon_dir ~= nil) and H.shipped_icon_dir() or H.icon_dir();
    local got = ashita.fs.get_directory(root .. folder, '.*\\.png') or {};
    for _, f in pairs(got) do
        local file = tostring(f):match('([^\\/]+)$') or tostring(f);
        local base = file:match('^(.-)%.[Pp][Nn][Gg]$');
        if (base ~= nil) then
            local nm = (folder == 'custom') and base:gsub('_', ' ') or icon_name(folder, base);
            out[#out + 1] = { file = folder .. '/' .. file, name = nm, low = (nm .. ' ' .. base):lower(), n = tonumber(base) };
        end
    end
    table.sort(out, function (a, b)
        if (a.n ~= nil and b.n ~= nil) then return a.n < b.n; end
        if ((a.n ~= nil) ~= (b.n ~= nil)) then return a.n == nil; end
        return a.low < b.low;
    end);
    folder_files[folder] = out;
    return out;
end

local function pick_free()
    if (pick == nil) then return; end
    for rel in pairs(pick.shown) do H.tex_drop(rel); end
    pick.shown = {};
end

local function open_picker(set)
    pick_free();
    pick = { set = set, folder = (pick and pick.folder) or 'abilities', page = 1, search = { '' }, shown = {} };
end

local function draw_picker()
    if (pick == nil) then return; end
    local nc, nv = W.style_push();
    imgui.SetNextWindowSize({ theme.px(520), theme.px(520) }, ImGuiCond_Appearing);
    local open = { true };
    if (imgui.Begin('Pick an icon###meebui_hb_icons', open, WFLAGS)) then
        local lw = imgui.CalcTextSize('Search') + imgui.GetFontSize() * 2;
        local f = W.choice_row('Folder', FOLDERS, pick.folder, 'hbic_f', lw);
        if (f ~= nil and f ~= pick.folder) then pick_free(); pick.folder, pick.page = f, 1; end
        W.row_label('Search', lw);
        imgui.PushItemWidth(-imgui.GetFontSize() * 8);
        if (imgui.InputText('##hbic_q', pick.search, 64)) then pick_free(); pick.page = 1; end
        imgui.PopItemWidth();
        imgui.SameLine();
        if (imgui.Button('Automatic##hbic_auto')) then pick.set(nil); pick_free(); pick = nil; end
        W.hover('The icon of the action (a command or macro: its last action line).');
        if (pick ~= nil) then
            local q = (pick.search[1] or ''):lower();
            local view = {};
            for _, e in ipairs(files_of(pick.folder)) do
                if (q == '' or e.low:find(q, 1, true)) then view[#view + 1] = e; end
            end
            local pages = math.max(1, math.ceil(#view / PAGE));
            if (pick.page > pages) then pick.page = pages; end
            if (imgui.SmallButton('<##hbic_prev') and pick.page > 1) then pick_free(); pick.page = pick.page - 1; end
            imgui.SameLine();
            imgui.Text(('Page %d / %d  (%d)'):fmt(pick.page, pages, #view));
            imgui.SameLine();
            if (imgui.SmallButton('>##hbic_next') and pick.page < pages) then pick_free(); pick.page = pick.page + 1; end
            if (#view == 0) then
                imgui.TextDisabled(#files_of(pick.folder) == 0 and ('No pictures in ' .. H.icon_dir() .. pick.folder) or 'No match');
            end
            imgui.BeginChild('##hbic_grid', { 0, 0 }, BORDER);
            local dl = imgui.GetWindowDrawList();
            local cell = theme.px(44);
            local per = math.max(1, math.floor((imgui.GetContentRegionAvail() or cell) / (cell + 4)));
            local first = (pick.page - 1) * PAGE + 1;
            for i = first, math.min(first + PAGE - 1, #view) do
                local e = view[i];
                local k = i - first;
                if (k % per ~= 0) then imgui.SameLine(0, 4); end
                local x, y = imgui.GetCursorScreenPos();
                if (imgui.InvisibleButton('##hbic' .. i, { cell, cell })) then
                    local set = pick.set;
                    pick_free(); pick = nil;
                    set(e.file);
                end
                local hov = imgui.IsItemHovered();
                if (pick ~= nil) then pick.shown[e.file] = true; end
                if (hov) then
                    P1[1], P1[2], P2[1], P2[2] = x - 1, y - 1, x + cell + 1, y + cell + 1;
                    DL.AddRectFilled(dl, P1, P2, H.C.drop, 3);
                    imgui.BeginTooltip(); imgui.Text(e.name); imgui.TextDisabled(e.file); imgui.EndTooltip();
                end
                draw_icon(dl, H.tex_from_file(e.file), x + 2, y + 2, cell - 4, false);
            end
            imgui.EndChild();
        end
    end
    imgui.End();
    W.style_pop(nc, nv);
    if (not open[1]) then pick_free(); pick = nil; end
end

------------------------------------------------------------
-- MACRO EDITOR (shared macros)
------------------------------------------------------------
local med = nil;   -- { id (nil = new), name, lines, label, icon, then = fn(m) }

local function open_macro(m, after)
    med = { id = m and m.id or nil, name = { m and m.name or 'New macro' }, lines = { m and table.concat(m.lines or {}, '\n') or '' },
        label = { m and m.label or '' }, icon = m and m.icon or nil, after = after };
end

local function draw_icon_row(id, lw, get, set)
    W.row_label('Icon', lw);
    local cur = get();
    local dl = imgui.GetWindowDrawList();
    local x, y = imgui.GetCursorScreenPos();
    local s = imgui.GetFrameHeight();
    imgui.Dummy({ s, s });
    local ic = (cur ~= nil) and H.icon_path(cur) or nil;
    if (ic ~= nil) then draw_icon(dl, ic, x, y, s, false); end
    imgui.SameLine();
    imgui.Text(cur or 'Automatic');
    imgui.SameLine();
    if (imgui.Button('Pick...##' .. id)) then open_picker(set); end
    if (cur ~= nil) then
        imgui.SameLine();
        if (imgui.Button('Automatic##' .. id)) then set(nil); end
    end
end

local function draw_macro_editor()
    if (med == nil) then return; end
    local nc, nv = W.style_push();
    imgui.SetNextWindowSize({ theme.px(460), theme.px(380) }, ImGuiCond_Appearing);
    local open = { true };
    local title = med.id and 'Edit shared macro' or 'New shared macro';
    if (imgui.Begin(title .. '###meebui_hb_macro', open, WFLAGS)) then
        local lw = imgui.CalcTextSize('Label') + imgui.GetFontSize() * 2;
        W.row_label('Name', lw);
        imgui.PushItemWidth(-1);
        imgui.InputText('##hbm_name', med.name, 48);
        imgui.PopItemWidth();
        if (med.id ~= nil) then imgui.TextDisabled(('Used in %d slot(s): a change shows in all of them.'):fmt(H.macro_uses(med.id))); end
        W.warn('Lines: one command each; /wait 2 or a trailing <wait 2> pauses', true);
        imgui.InputTextMultiline('##hbm_lines', med.lines, 4096, { -1, theme.px(120) });
        W.row_label('Label', lw);
        imgui.PushItemWidth(theme.px(180));
        imgui.InputText('##hbm_label', med.label, 32);
        imgui.PopItemWidth();
        W.hover('Text on the slot. Empty: the macro name.');
        draw_icon_row('hbm_icon', lw, function () return med and med.icon; end, function (p) if (med) then med.icon = p; end end);
        imgui.Separator();
        local lines = lines_of(med.lines[1]);
        if (imgui.Button('Save##hbm_save') and #lines > 0) then
            local name = (med.name[1] ~= '') and med.name[1] or 'Macro';
            local label = (med.label[1] ~= '') and med.label[1] or nil;
            local m;
            if (med.id ~= nil and H.macros()[tostring(med.id)] ~= nil) then
                m = H.macros()[tostring(med.id)];
                m.name, m.lines, m.label, m.icon = name, lines, label, med.icon;
                H.forget(m);
                H.save();
            else
                m = H.macro_new(name, lines, label, med.icon);
            end
            local after = med.after;
            med = nil;
            if (after) then after(m); end
        end
        if (#lines == 0) then imgui.SameLine(); imgui.TextDisabled('(no lines)'); end
        imgui.SameLine();
        if (imgui.Button('Cancel##hbm_x')) then med = nil; end
    end
    imgui.End();
    W.style_pop(nc, nv);
    if (not open[1]) then med = nil; end
end

------------------------------------------------------------
-- BIND WINDOW: the action list (left) and the picked slot (right), one window
------------------------------------------------------------
local CATS = { { 'ja', 'Abilities' }, { 'ws', 'Weapon skills' }, { 'ma', 'Spells' }, { 'item', 'Items' }, { 'macro', 'Macros' },
    { 'gs', 'MeebSwap' } };
-- cat / mine / scope / matype / wstype / target stay as picked until changed (picking a slot does not change them)
local lib = { open = false, place = { }, b = nil, n = nil, cat = 'ja', mine = true, scope = 'job', search = { '' }, matype = 'notrust', wstype = 'all', target = 'auto',
    sel = 1, view = {}, key = '', vt = 0, scroll = false, confirm = nil };
local ed = nil;   -- the picked slot as loaded: { b, n, where, macro | kind, id, name, lines, orig, label, icon }
local PRI = { pet = 5, pal = 4, sub = 3, job = 2, all = 1 };   -- which layer wins (hotbar.lua slot_raw order)

function U.library_open() return lib.open; end
function U.target() return lib.open and lib.b or nil, lib.n; end
function U.scope() return scope_ok(lib.scope) and lib.scope or 'job'; end

-- (re)load the right-hand side from the slot as it is now
local function load_ed()
    if (lib.b == nil) then ed = nil; return; end
    local raw, where = H.slot_raw(lib.b, lib.n);
    ed = { b = lib.b, n = lib.n, where = where, raw = raw };
    if (raw ~= nil and raw.macro ~= nil) then ed.macro = raw.macro; return; end
    local text = raw and table.concat(raw.lines or {}, '\n') or '';
    ed.kind, ed.id, ed.name = raw and raw.kind or 'cmd', raw and raw.id or nil, raw and raw.name or nil;
    ed.lines, ed.orig = { text }, text;
    ed.label = { raw and raw.label or '' };
    ed.icon = raw and raw.icon or nil;
end

function U.set_target(b, n)
    lib.b, lib.n = b, n;   -- Save to stays as picked; the slot panel's Save keeps an edit in the slot's own layer
    load_ed();
end

function U.open_library(b, n)
    lib.open = true;
    if (b ~= nil) then U.set_target(b, n); end
end
U.open_editor = U.open_library;

-- Put an entry in slot n of bar b, in layer scope (default: the window's). A slot's entry in a layer over that
-- one would hide it, so that one is taken out (a move); one under it stays (it shows again when this is cleared).
function U.put(b, n, entry, scope)
    scope = scope or U.scope();
    if (not scope_ok(scope)) then return false; end
    local key = tostring(n);
    local t = H.layer(b, scope);
    if (t == nil) then return false; end
    local _, where = H.slot_raw(b, n);
    if (where ~= nil and where ~= scope and PRI[where] > PRI[scope]) then
        local o = H.layer(b, where);
        if (o ~= nil) then o[key] = nil; end
    end
    t[key] = entry;
    H.save();
    if (entry ~= nil) then H.forget(entry); end
    if (b == lib.b and n == lib.n) then load_ed(); end
    return true;
end

-- Spell types: ISpell Skill (magic skill ids, Windower resources skills.lua). Trusts: H.is_trust.
local MA_TYPES = { { 'notrust', 'All but trusts' }, { 'all', 'All' }, { 33, 'Healing' }, { 34, 'Enhancing' },
    { 35, 'Enfeebling' }, { 36, 'Elemental' }, { 37, 'Dark' }, { 32, 'Divine' }, { 38, 'Summoning' }, { 39, 'Ninjutsu' },
    { 40, 'Songs' }, { 43, 'Blue magic' }, { 44, 'Geomancy' }, { 'trust', 'Trusts' } };
local function ma_type_ok(e)
    local t = lib.matype;
    if (t == 'all') then return true; end
    local res, trust = e.res, e.trust == true;
    if (t == 'notrust') then return not trust; end
    if (t == 'trust') then return trust; end
    return not trust and res ~= nil and res.Skill == t;
end

-- Weapon skills by weapon: id -> its weapon's skill (Windower resources weapon_skills.lua `skill`; 158 Tachi:
-- Suikawari has none there: Great Katana)
local WS_TYPES = { { 'all', 'All' }, { 1, 'Hand-to-Hand' }, { 2, 'Dagger' }, { 3, 'Sword' }, { 4, 'Great Sword' },
    { 5, 'Axe' }, { 6, 'Great Axe' }, { 7, 'Scythe' }, { 8, 'Polearm' }, { 9, 'Katana' }, { 10, 'Great Katana' },
    { 11, 'Club' }, { 12, 'Staff' }, { 25, 'Archery' }, { 26, 'Marksmanship' } };
local WS_SKILL = {};
for sk, spans in pairs({ [1] = '1-15,228,230-231', [2] = '16-31,224,232', [3] = '32-47,225-227,229,233,238-239',
    [4] = '48-62', [5] = '64-78', [6] = '80-94', [7] = '96-110', [8] = '112-126', [9] = '128-142', [10] = '144-159',
    [11] = '160-175,234', [12] = '176-191,235,240', [25] = '192-194,196-204', [26] = '208-210,212-222' }) do
    for a, b in (spans .. ','):gmatch('(%d+)%-?(%d*),') do
        for id = tonumber(a), tonumber(b ~= '' and b or a) do WS_SKILL[id] = sk; end
    end
end

local function cat_entry(e)
    if (lib.cat == 'macro') then return { macro = e.id }; end
    return action_entry(lib.cat, e, lib.target);
end

local function macro_view()
    local out = {};
    for _, m in pairs(H.macros()) do
        out[#out + 1] = { id = m.id, name = m.name or ('Macro ' .. m.id), low = (m.name or ''):lower(), m = m };
    end
    sort_list(out);
    return out;
end

local function compute_view()
    local q = (lib.search[1] or ''):lower();
    local key = table.concat({ lib.cat, tostring(lib.mine), q, tostring(lib.matype), tostring(lib.wstype) }, '\0');
    local now = os.clock();
    if (lib.cat ~= 'macro' and key == lib.key and now - lib.vt < 1 and not (lib.cat == 'item' and not lib.mine and not all_items.done)) then
        return lib.view;
    end
    lib.key, lib.vt = key, now;
    local src;
    if (lib.cat == 'macro') then src = macro_view();
    elseif (lib.cat == 'item') then
        if (lib.mine) then src = carried_items();
        else
            all_items_step();
            src = (#q >= 3) and all_items.list or {};
        end
    else src = build_list(lib.cat); end
    local out = {};
    for _, e in ipairs(src) do
        if ((q == '' or e.low:find(q, 1, true)) and (not lib.mine or lib.cat == 'item' or lib.cat == 'macro' or knows(lib.cat, e))
            and (lib.cat ~= 'ma' or ma_type_ok(e))
            and (lib.cat ~= 'ws' or lib.wstype == 'all' or WS_SKILL[e.id] == lib.wstype)) then
            out[#out + 1] = e;
        end
    end
    lib.view = out;
    if (lib.sel > #out) then lib.sel = math.max(1, #out); end
    return out;
end

local function entry_icon(e)
    if (lib.cat == 'macro') then local i = H.get_info(e.m); return i.icon or nil; end
    if (lib.cat == 'gs') then return nil; end
    return H.action_icon(lib.cat, e.res);
end

local function assign(e)
    if (lib.b == nil or e == nil) then return; end
    U.put(lib.b, lib.n, cat_entry(e));
end

-- the item after (dir 1) / before (-1) key cur in { { key, name } }, wrapping; the first when cur is not there
local function cycle(items, cur, dir)
    for i, it in ipairs(items) do
        if (it[1] == cur) then return items[(i - 1 + dir) % #items + 1][1]; end
    end
    return items[1][1];
end

-- What the controller buttons do in bind mode (crossbar prompt, window footer)
function U.pad_help(short)
    local function nm(k) return ((pad.control(k) or '?'):gsub('_', ' ')); end
    if (not lib.open) then
        return ('BIND: combo + button picks a slot   hold %s+%s+%s+%s to leave'):fmt(nm('ComboLeft'), nm('ComboRight'),
            nm('PreviousPalette'), nm('NextPalette'));
    end
    local t = ('dpad moves   %s puts it in   %s category   %s/%s save to   %s Yours/All   %s type   %s target   %s closes')
        :fmt(nm('BindingConfirm'), nm('BindingTab'), nm('BindingScopePrev'), nm('BindingScopeNext'), nm('BindingFrom'),
            nm('BindingType'), nm('BindingTarget'), nm('BindingCancel'));
    return short and ('BIND: ' .. t) or t;
end

function U.nav(cmd)
    if (not lib.open) then return; end
    local n = #lib.view;
    if (cmd == 'BindingUp') then lib.sel = math.max(1, lib.sel - 2);
    elseif (cmd == 'BindingDown') then lib.sel = math.min(math.max(n, 1), lib.sel + 2);
    elseif (cmd == 'BindingPrevious') then lib.sel = math.max(1, lib.sel - 1);
    elseif (cmd == 'BindingNext') then lib.sel = math.min(math.max(n, 1), lib.sel + 1);
    elseif (cmd == 'BindingTab') then
        for i, c in ipairs(CATS) do
            if (c[1] == lib.cat) then lib.cat = CATS[i % #CATS + 1][1]; break; end
        end
        lib.sel = 1;
    elseif (cmd == 'BindingScopePrev' or cmd == 'BindingScopeNext') then
        lib.scope = cycle(scope_items(), U.scope(), (cmd == 'BindingScopeNext') and 1 or -1);
        return;
    elseif (cmd == 'BindingFrom') then
        if (lib.cat == 'macro') then return; end
        lib.mine, lib.sel = not lib.mine, 1;
    elseif (cmd == 'BindingType') then
        if (lib.cat == 'ma') then lib.matype = cycle(MA_TYPES, lib.matype, 1);
        elseif (lib.cat == 'ws') then lib.wstype = cycle(WS_TYPES, lib.wstype, 1);
        else return; end
        lib.sel = 1;
    elseif (cmd == 'BindingTarget') then lib.target = cycle(TARGET_OPTS, lib.target, 1); return;
    elseif (cmd == 'BindingConfirm') then assign(lib.view[lib.sel]);
    elseif (cmd == 'BindingCancel') then lib.open = false; return;   -- bind mode stays: combo + button opens it again
    end
    lib.scroll = true;
end

-- slots (this job, every bar) holding this action or macro
local function uses_of(e)
    local out = {};
    for _, b in ipairs(H.bars()) do
        for n = 1, b.rows * b.cols do
            local raw = H.slot_raw(b, n);
            if (raw ~= nil) then
                local hit;
                if (lib.cat == 'macro') then hit = raw.macro ~= nil and tostring(raw.macro) == tostring(e.id);
                elseif (lib.cat == 'gs') then hit = type(raw.lines) == 'table' and #raw.lines == 1 and raw.lines[1] == '/' .. e.id;
                else hit = raw.kind == lib.cat and raw.id == e.id; end
                if (hit) then out[#out + 1] = U.slot_title(b, n); end
            end
        end
    end
    return out;
end

local function fmt_s(q) local s = (q or 0) / 4; return (s == math.floor(s)) and ('%ds'):fmt(s) or ('%.1fs'):fmt(s); end

-- Hover on a bar slot (Hotbars page > Slot details): a small card. The name; one line of cost, cast, recast and
-- Ready in; why it is greyed; the game's description (whole when short, else cut at a sentence end); a macro's
-- lines (first 4); the slot, its key and its layer on one dim line.
-- Ability recast: the full length is not in client data; shown once seen (modules/bar.lua).
local function short_desc(d)
    d = d:gsub('%s+', ' ');
    if (#d <= 90) then return d; end
    local cut = d:sub(1, 90):match('^(.*[%.!?])%s');
    return cut or (d:sub(1, 86):gsub('%s+%S*$', '') .. '..');
end
function U.slot_tooltip(b, n, bd, i)
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { theme.px(6), theme.px(4) });
    imgui.PushStyleVar(ImGuiStyleVar_ItemSpacing, { theme.px(4), theme.px(1) });
    imgui.BeginTooltip();
    imgui.PushTextWrapPos(imgui.GetFontSize() * 17);
    local r = i.res;
    imgui.TextColored(W.accent(), rname(r) or bd.label or bd.name or '?');
    local t = {};
    if (i.kind == 'ma' and r ~= nil) then
        t[1] = (i.cost ~= '' and r.ManaCost == 0) and ('Tools ' .. i.cost) or (((i.cost ~= '') and i.cost or '0') .. ' MP');
        t[2] = fmt_s(r.CastTime) .. ' cast';
        t[3] = fmt_s(r.RecastDelay) .. ' recast';
    elseif (i.kind == 'ja' and r ~= nil) then
        if (i.charges ~= nil) then t[#t + 1] = ('%d charges'):fmt(i.charges);
        elseif (i.cost ~= '') then t[#t + 1] = 'Cost ' .. i.cost; end
        if (i.full > 0) then t[#t + 1] = fmt_s(i.full * 4) .. ' recast (seen)'; end
    elseif (i.kind == 'ws') then
        t[1] = i.ready and 'TP ready' or 'Needs 1000 TP';
    elseif (i.kind == 'item' and r ~= nil) then
        t[1] = 'Carried ' .. i.cost;
    elseif (i.kind == 'gs' and r ~= nil) then
        t[1] = ('MeebSwap %s: %s'):fmt(r.name, i.gs_val or '-');
    end
    if (i.rem > 0) then t[#t + 1] = 'ready in ' .. fmt_s(i.rem * 4); end
    if (#t > 0) then imgui.Text(table.concat(t, '   ')); end
    if (i.why ~= nil) then imgui.TextColored(H.C.bad_v4, i.why); end
    local d = r and r.Description and r.Description[1];
    if (d ~= nil and d ~= '') then imgui.TextDisabled(short_desc(d)); end
    if (bd.lines ~= nil and (#bd.lines > 1 or i.kind == 'cmd' or i.kind == 'ra')) then
        for k = 1, math.min(#bd.lines, 4) do imgui.TextDisabled(bd.lines[k]); end
        if (#bd.lines > 4) then imgui.TextDisabled(('+%d more lines'):fmt(#bd.lines - 4)); end
    end
    local _, where = H.slot_raw(b, n);
    imgui.TextDisabled(U.slot_title(b, n));
    if (where ~= nil) then imgui.TextDisabled('Shows on: ' .. U.layer_name(where, b)); end
    imgui.PopTextWrapPos();
    imgui.EndTooltip();
    imgui.PopStyleVar(2);
end

-- hover: cost / cast / recast (spells: resource values in 1/4 s), the game's description, the slots using it
local function entry_tooltip(e)
    imgui.BeginTooltip();
    imgui.PushTextWrapPos(imgui.GetFontSize() * 24);
    imgui.TextColored(W.accent(), e.name);
    local r = e.res;
    if (lib.cat == 'ma' and r ~= nil) then
        imgui.Text(('MP %d   Cast %s   Recast %s'):fmt(r.ManaCost or 0, fmt_s(r.CastTime), fmt_s(r.RecastDelay)));
    elseif ((lib.cat == 'ja' or lib.cat == 'ws') and r ~= nil) then
        -- TP / MP cost from the resource; the recast length is not in client data: shown once seen this session
        local t = {};
        if ((r.TPCost or 0) > 0) then t[#t + 1] = ('TP %d'):fmt(r.TPCost); end
        if ((r.ManaCost or 0) > 0) then t[#t + 1] = ('MP %d'):fmt(r.ManaCost); end
        local full = H.ability_full(r);
        if (full > 0) then t[#t + 1] = ('Recast %s (seen)'):fmt(fmt_s(full * 4)); end
        if (#t > 0) then imgui.Text(table.concat(t, '   ')); end
    elseif (lib.cat == 'gs') then
        imgui.TextDisabled(e.gs.toggle and ('/%s turns it on / off.'):fmt(e.gs.word)
            or ('/%s: the next value (/%s <name> sets one).'):fmt(e.gs.word, e.gs.word));
        W.warn('The slot shows the value now (lit: on, or changed from the value it loads with). Needs MeebSwap.', true);
    elseif (lib.cat == 'macro') then
        for _, l in ipairs(e.m.lines or {}) do imgui.TextDisabled(l); end
    end
    local d = r and r.Description and r.Description[1];
    if (d ~= nil and d ~= '') then imgui.TextDisabled(d); end
    local u = uses_of(e);
    if (#u > 0) then
        imgui.Separator();
        imgui.Text('In: ' .. table.concat(u, ', '));
    end
    imgui.PopTextWrapPos();
    imgui.EndTooltip();
end

-- an entry's name cut with '..' to the room beside its icon (a MeebSwap mode keeps its /command); kept per width
local function fit_name(e, room, fs)
    if (e.fit ~= nil and e.fit_room == room and e.fit_fs == fs) then return e.fit; end
    local t = e.name;
    if ((imgui.CalcTextSize(t) or 0) > room) then
        local head, tail = e.head or e.name, e.tail or '';
        while (#head > 1 and (imgui.CalcTextSize(head .. '..' .. tail) or 0) > room) do head = head:sub(1, -2); end
        t = head .. '..' .. tail;
    end
    e.fit, e.fit_room, e.fit_fs = t, room, fs;
    return t;
end

local function draw_list(view, foot)
    imgui.BeginChild('##hbl_list', { 0, -foot }, BORDER);
    local dl = imgui.GetWindowDrawList();
    local isz = theme.px(32);
    local rh = isz + theme.px(4);
    local avail = imgui.GetContentRegionAvail() or 200;
    local cw = math.floor((avail - 4) / 2);
    local x0, y0 = imgui.GetCursorPosX(), imgui.GetCursorPosY();
    local rows = math.ceil(#view / 2);
    if (lib.scroll) then
        local r = math.floor((lib.sel - 1) / 2);
        imgui.SetScrollY(math.max(0, r * rh - imgui.GetWindowHeight() / 2 + rh / 2));
        lib.scroll = false;
    end
    local sy, wh = imgui.GetScrollY(), imgui.GetWindowHeight();
    local r0 = math.max(0, math.floor((sy - y0) / rh) - 1);
    local r1 = math.min(rows - 1, math.ceil((sy + wh) / rh) + 1);
    local fs = imgui.GetFontSize();
    for r = r0, r1 do
        for c = 0, 1 do
            local i = r * 2 + c + 1;
            local e = view[i];
            if (e ~= nil) then
                imgui.SetCursorPosX(x0 + c * (cw + 4));
                imgui.SetCursorPosY(y0 + r * rh);
                local x, y = imgui.GetCursorScreenPos();
                if (imgui.InvisibleButton('##hbl' .. i, { cw, rh - 2 })) then
                    lib.sel = i;
                    if (lib.b ~= nil) then assign(e); end
                end
                local hov, act = imgui.IsItemHovered(), imgui.IsItemActive();
                if (act and imgui.IsMouseDragging(0)) then H.lib_drag(cat_entry(e), e.name); end
                if (hov and lib.cat == 'macro' and imgui.IsMouseDoubleClicked(0)) then open_macro(e.m); end
                if (hov and not H.dragging()) then entry_tooltip(e); end
                if (i == lib.sel or hov) then
                    P1[1], P1[2], P2[1], P2[2] = x, y, x + cw, y + rh - 2;
                    DL.AddRectFilled(dl, P1, P2, (i == lib.sel) and theme.scale_alpha(H.C.drop, 0.35) or H.C.empty, 3);
                end
                draw_icon(dl, entry_icon(e), x + 2, y + 1, isz, true);
                P1[1], P1[2] = x + isz + 8, y + (rh - 2 - fs) / 2;
                DL.AddText(dl, P1, H.C.txt, fit_name(e, cw - isz - 14, fs));
            end
        end
    end
    imgui.SetCursorPosX(x0);
    imgui.SetCursorPosY(y0 + rows * rh);
    imgui.Dummy({ 1, 1 });
    if (#view == 0) then
        imgui.SetCursorPosY(y0);
        if (lib.cat == 'item' and not lib.mine) then
            imgui.TextDisabled(all_items.done and 'Type 3+ letters of an item name' or ('Reading items... %d%%'):fmt(math.floor(all_items.next / 0xFFFE * 100)));
        elseif (lib.cat == 'macro') then imgui.TextDisabled('No shared macros yet: New... below');
        else imgui.TextDisabled(lib.mine and 'None known: try All' or 'No match'); end
    end
    imgui.EndChild();
end

-- buttons on one row, wrapping when the row is full
local function wrap_buttons(items, id, small)
    local avail = imgui.GetContentRegionAvail() or 200;
    local used, hit = 0, nil;
    for i, t in ipairs(items) do
        local w = W.button_w(t) - (small and imgui.GetFontSize() * 0.5 or 0);
        if (i > 1) then
            if (used + 4 + w > avail) then used = 0; else imgui.SameLine(0, 4); used = used + 4; end
        end
        local pressed;
        if (small) then pressed = imgui.SmallButton(t .. '##' .. id .. i); else pressed = imgui.Button(t .. '##' .. id .. i); end
        if (pressed) then hit = i; end
        used = used + w;
    end
    return hit;
end

local function ed_entry()
    local lines = lines_of(ed.lines[1]);
    if (#lines == 0) then return nil; end
    local e = { kind = ed.kind, id = ed.id, name = ed.name, lines = lines,
        label = (ed.label[1] ~= '') and ed.label[1] or nil, icon = ed.icon };
    if (ed.lines[1] ~= ed.orig or e.kind == nil or CMD[e.kind] == nil) then
        -- edited lines: a command; its icon and name come from its last action line
        e.kind, e.id = 'cmd', nil;
        local _, res = H.build_meta(e);
        e.name = rname(res) or e.label or 'Command';
    end
    return e;
end

local function clear_slot()
    local t = ed.where and H.layer(ed.b, ed.where);
    if (t ~= nil) then t[tostring(ed.n)] = nil; H.save(); end
    load_ed();
end

-- right-hand side: the picked slot
local function draw_slot_panel()
    if (ed == nil) then
        imgui.TextDisabled('No slot picked.');
        imgui.PushTextWrapPos(0);
        imgui.TextDisabled('Click a slot on a bar to pick it, then click an action on the left. Or drag an action onto '
            .. 'any slot. Controller: bind mode, then a combo + button picks that slot.');
        imgui.PopTextWrapPos();
        return;
    end
    imgui.TextColored(W.accent(), U.slot_title(ed.b, ed.n));
    imgui.TextDisabled(ed.where and ('Shows on: ' .. U.layer_name(ed.where, ed.b)) or 'Empty');
    imgui.Separator();
    local lw = imgui.CalcTextSize('Label') + imgui.GetFontSize();
    if (ed.macro ~= nil) then
        local m = H.macros()[tostring(ed.macro)];
        if (m == nil) then
            imgui.TextDisabled('This macro was deleted.');
        else
            imgui.Text('Shared macro: ' .. m.name);
            imgui.TextDisabled(('Used in %d slot(s): a change shows in all.'):fmt(H.macro_uses(m.id)));
            for _, l in ipairs(m.lines or {}) do imgui.TextDisabled('  ' .. l); end
            local hit = wrap_buttons({ 'Edit macro', 'Own copy' }, 'hbe_m');
            if (hit == 1) then open_macro(m); end
            if (hit == 2) then
                local raw = { kind = 'cmd', name = m.name, lines = {}, label = m.label or m.name, icon = m.icon };
                for i, l in ipairs(m.lines or {}) do raw.lines[i] = l; end
                U.put(ed.b, ed.n, raw, ed.where);
            end
        end
    else
        imgui.TextDisabled('Lines (/wait 2 or <wait 2> pauses)');
        imgui.InputTextMultiline('##hbe_lines', ed.lines, 4096, { -1, theme.px(84) });
        imgui.TextDisabled('Target');
        local t = wrap_buttons(TARGETS, 'hbe_t', true);
        if (t ~= nil) then
            -- the last line's trailing <target> (kept as an action when nothing else changed)
            local txt = ed.lines[1] or '';
            local head, last = txt:match('^(.*\n)([^\n]*)$');
            if (last == nil) then head, last = '', txt; end
            local nl, cnt = last:gsub('<%a+>(%s*)$', TARGETS[t] .. '%1', 1);
            if (cnt == 0 and last:match('%S')) then nl = last .. ' ' .. TARGETS[t]; end
            local new = head .. nl;
            if (ed.kind ~= 'cmd' and CMD[ed.kind] ~= nil) then ed.orig = new; end
            ed.lines[1] = new;
        end
        W.row_label('Label', lw);
        imgui.PushItemWidth(-1);
        imgui.InputText('##hbe_label', ed.label, 32);
        imgui.PopItemWidth();
        draw_icon_row('hbe_icon', lw, function () return ed and ed.icon; end, function (p) if (ed) then ed.icon = p; end end);
    end
    if (ed ~= nil and not ed.b.cross) then
        W.row_label('Key', lw);
        local k = H.slot_key(ed.b, ed.n);
        imgui.Text((k ~= '') and H.key_label(k) or 'none');
        imgui.SameLine();
        if (imgui.SmallButton('Set##hbe_key')) then U.capture_key(ed.b, ed.n); end
        imgui.SameLine();
        if (imgui.SmallButton('None##hbe_nokey')) then H.set_key(ed.b, ed.n, ''); end
    end
    if (ed == nil) then return; end
    imgui.Separator();
    local items, acts = {}, {};
    local own = (ed.where ~= nil and scope_ok(ed.where)) and ed.where or U.scope();   -- an edit stays in the slot's layer
    if (ed.macro == nil) then
        items[#items + 1], acts[#acts + 1] = 'Save', 'save';
        items[#items + 1], acts[#acts + 1] = 'As shared macro', 'macro';
        if (own ~= U.scope()) then items[#items + 1], acts[#acts + 1] = 'Move to ' .. U.layer_name(U.scope()), 'move'; end
    elseif (ed.where ~= U.scope()) then
        items[#items + 1], acts[#acts + 1] = 'Move to ' .. U.layer_name(U.scope()), 'move';
    end
    if (ed.where ~= nil) then items[#items + 1], acts[#acts + 1] = 'Clear', 'clear'; end
    items[#items + 1], acts[#acts + 1] = 'Test', 'test';
    if (H.undo_count() > 0) then items[#items + 1], acts[#acts + 1] = ('Undo (%d)'):fmt(H.undo_count()), 'undo'; end
    local hit = wrap_buttons(items, 'hbe_act');
    local a = hit and acts[hit];
    if (a == 'test') then
        -- runs what the panel shows now (unsaved edits included); a shared macro: its lines
        local e = (ed.macro ~= nil) and H.macros()[tostring(ed.macro)] or ed_entry();
        if (e ~= nil) then H.run_binding(e); end
    elseif (a == 'undo') then H.undo();
    elseif (a == 'save') then U.put(ed.b, ed.n, ed_entry(), own);
    elseif (a == 'macro') then
        local e = ed_entry();
        if (e ~= nil) then
            local m = H.macro_new(e.label or e.name or 'Macro', e.lines, e.label, e.icon);
            U.put(ed.b, ed.n, { macro = m.id }, own);
        end
    elseif (a == 'move') then
        local e = (ed.macro ~= nil) and { macro = ed.macro } or ed_entry();
        if (e ~= nil and U.put(ed.b, ed.n, e)) then
            local o = H.layer(ed.b, own);   -- a move: out of the old layer (put only clears a layer over the new one)
            if (o ~= nil and own ~= U.scope()) then o[tostring(ed.n)] = nil; H.save(); load_ed(); end
        end
    elseif (a == 'clear') then clear_slot(); end
    if (ed ~= nil and ed.macro == nil) then
        W.warn('Save: it shows on ' .. U.layer_name(own, ed.b), true);
    end
end

local function draw_bind_window()
    if (not lib.open) then return; end
    local nc, nv = W.style_push();
    imgui.SetNextWindowSize({ theme.px(860), theme.px(560) }, ImGuiCond_Appearing);
    W.keep_on(lib.place);
    local open = { true };
    if (imgui.Begin('Bind###meebui_hb_lib', open, WFLAGS)) then
        W.keep_note(lib.place);
        local lw = imgui.CalcTextSize('Save to') + imgui.GetFontSize() * 2;
        local s = W.choice_row('Save to', scope_items(), U.scope(), 'hbl_scope', lw);
        if (s ~= nil) then lib.scope = s; end
        W.hover(('Where the action will show. "%s": every time you are on %s. "%s only": it goes away when you change '
            .. 'subjob. This palette: only while the palette is on; you switch palettes yourself (Palettes, below). Every '
            .. 'job: on all of them. Two on one slot: the pet\'s shows first, then the palette\'s, then the subjob\'s.'):fmt(
            U.layer_name('job'), H.ctx_key(), H.sub_key() or (H.ctx_key() .. '/DNC')));
        local tg = W.choice_row('Target', TARGET_OPTS, lib.target, 'hbl_tgt', lw);
        if (tg ~= nil) then lib.target = tg; end
        W.hover('Target for new binds. Auto: <t>, or <me> for actions that only target you. Self-only actions always keep <me>.');
        if (lib.scope == 'pet' and H.pet() == nil) then imgui.TextColored({ 1, 0.6, 0.3, 1 }, 'No pet out: it goes to ' .. U.layer_name('job') .. '.'); end
        if (lib.scope == 'sub' and H.sub_key() == nil) then imgui.TextColored({ 1, 0.6, 0.3, 1 }, 'No subjob: it goes to ' .. U.layer_name('job') .. '.'); end
        local foot = imgui.GetFrameHeightWithSpacing();
        local avail = imgui.GetContentRegionAvail() or 600;
        local leftw = math.floor(avail * 0.58);
        -- left: the actions
        imgui.BeginChild('##hbl_left', { leftw, -foot });
        local c = W.choice_row('Show', CATS, lib.cat, 'hbl_cat', lw);
        if (c ~= nil and c ~= lib.cat) then lib.cat, lib.sel = c, 1; end
        if (lib.cat ~= 'macro') then
            local m = W.choice_row('From', { { 'mine', (lib.cat == 'item') and 'Carried' or 'Yours' }, { 'all', 'All' } },
                lib.mine and 'mine' or 'all', 'hbl_mine', lw);
            if (m ~= nil) then lib.mine, lib.sel = (m == 'mine'), 1; end
        end
        if (lib.cat == 'ma' or lib.cat == 'ws') then   -- spells by type, weapon skills by weapon
            local ma = lib.cat == 'ma';
            local T, field = ma and MA_TYPES or WS_TYPES, ma and 'matype' or 'wstype';
            W.row_label(ma and 'Type' or 'Weapon', lw);
            local cur = 'All';
            for _, t in ipairs(T) do if (t[1] == lib[field]) then cur = t[2]; end end
            imgui.PushItemWidth(-1);
            if (imgui.BeginCombo('##hbl_type', cur)) then
                for _, t in ipairs(T) do
                    if (imgui.Selectable(t[2] .. '##hbl_t' .. tostring(t[1]), t[1] == lib[field])) then lib[field], lib.sel = t[1], 1; end
                end
                imgui.EndCombo();
            end
            imgui.PopItemWidth();
        end
        W.row_label('Search', lw);
        imgui.PushItemWidth(-1);
        if (imgui.InputText('##hbl_q', lib.search, 64)) then lib.sel = 1; end
        imgui.PopItemWidth();
        local view = compute_view();
        draw_list(view, (lib.cat == 'macro') and imgui.GetFrameHeightWithSpacing() or 0);
        if (lib.cat == 'macro') then
            local e = view[lib.sel];
            local items = { 'New...' };
            if (e ~= nil) then
                items[2], items[3] = 'Edit...', 'Duplicate';
                items[4] = (lib.confirm == e.id) and ('Delete (%d keep a copy)?'):fmt(H.macro_uses(e.id)) or 'Delete';
            end
            local hit = wrap_buttons(items, 'hbl_mac');
            if (hit == 1) then open_macro(nil);
            elseif (hit == 2) then open_macro(e.m);
            elseif (hit == 3) then
                local l = {};
                for i, x in ipairs(e.m.lines or {}) do l[i] = x; end
                H.macro_new(e.m.name .. ' copy', l, e.m.label, e.m.icon);
            elseif (hit == 4) then
                if (lib.confirm == e.id) then H.macro_delete(e.id); lib.confirm = nil; load_ed();
                else lib.confirm = e.id; end
            end
        end
        imgui.EndChild();
        imgui.SameLine();
        -- right: the slot
        imgui.BeginChild('##hbl_right', { 0, -foot }, BORDER);
        draw_slot_panel();
        imgui.EndChild();
        -- footer: controller bind mode
        local cross = false;
        for _, b in ipairs(H.bars()) do if (b.on and b.cross) then cross = true; end end
        if (cross) then
            local on = { pad.bind_mode() };
            if (imgui.Checkbox('Controller bind mode##hbl_bm', on)) then pad.set_bind_mode(on[1]); end
            W.hover('On: a combo + button picks that crossbar slot here. No combo held: ' .. U.pad_help(false)
                .. '. Closing with the controller keeps bind mode on.');
            imgui.SameLine();
        end
        if (imgui.Button('Palettes##hbl_pals')) then H.palwin.open(lib.b); end
        W.hover('This job\'s palettes: use, make, rename, copy, delete, and what a subjob change does to the bar.');
        imgui.SameLine();
        W.warn('Click an action: into the slot. Drag: onto any slot. Hover: details.', true);
    end
    imgui.End();
    W.style_pop(nc, nv);
    if (not open[1]) then lib.open = false; pad.set_bind_mode(false); end
end

------------------------------------------------------------
-- KEYBINDS
------------------------------------------------------------
local kbw = { open = false, bar = nil };
local AMBER, RED = { 1.0, 0.72, 0.3, 1.0 }, { 1.0, 0.42, 0.38, 1.0 };

function U.open_keybinds() kbw.open = true; end

local function key_users()
    local t = {};
    for _, b in ipairs(H.bars()) do
        if (b.on and not b.cross) then
            for n = 1, b.rows * b.cols do
                local k = H.slot_key(b, n);
                if (k ~= '') then t[k] = t[k] or {}; t[k][#t[k] + 1] = { b = b, n = n }; end
            end
        end
    end
    return t;
end

local function draw_keybinds()
    if (not kbw.open) then return; end
    local nc, nv = W.style_push();
    imgui.SetNextWindowSize({ theme.px(520), theme.px(520) }, ImGuiCond_Appearing);
    local open = { true };
    if (imgui.Begin('Hotbar keys###meebui_hb_keys', open, WFLAGS)) then
        local items = {};
        for _, b in ipairs(H.bars()) do if (not b.cross) then items[#items + 1] = { b.id, b.name }; end end
        if (#items == 0) then
            W.warn('No keyboard bars (the crossbar uses the controller).', true);
        else
            if (kbw.bar == nil or H.find_bar(kbw.bar) == nil or H.find_bar(kbw.bar).cross) then kbw.bar = items[1][1]; end
            local lw = imgui.CalcTextSize('Bar') + imgui.GetFontSize() * 2;
            local p = W.choice_row('Bar', items, kbw.bar, 'hbk_bar', lw);
            if (p ~= nil) then kbw.bar = p; end
            local b = H.find_bar(kbw.bar);
            local users = key_users();
            imgui.TextColored(RED, 'red');
            imgui.SameLine(); W.warn('= used by another MeebUI slot (only the first gets it).', true);
            imgui.TextColored(AMBER, 'amber');
            imgui.SameLine(); W.warn('= also bound in Ashita by something else (a script or addon).', true);
            if (not b.on) then imgui.TextDisabled('This bar is off: its keys are not bound.');
            elseif (not H.start.used(b)) then imgui.TextDisabled('This bar is empty: the game keeps these keys until you put an action on it.'); end
            imgui.BeginChild('##hbk_list', { 0, 0 }, BORDER);
            if (imgui.BeginTable('##hbk_t', 4, ImGuiTableFlags_SizingFixedFit)) then
                for n = 1, b.rows * b.cols do
                    imgui.PushID('hbk' .. n);
                    imgui.TableNextRow();
                    imgui.TableNextColumn();
                    imgui.AlignTextToFramePadding();
                    imgui.Text(tostring(n));
                    imgui.TableNextColumn();
                    local bd = H.slot_binding(b, n);
                    local lb = bd and ((bd.label ~= nil and bd.label ~= '') and bd.label or bd.name) or '-';
                    imgui.Text(lb);
                    imgui.TableNextColumn();
                    local k = H.slot_key(b, n);
                    local u = users[k];
                    if (k == '') then imgui.TextDisabled('none');
                    elseif (u ~= nil and #u > 1) then
                        imgui.TextColored(RED, H.key_label(k));
                        if (imgui.IsItemHovered()) then
                            imgui.BeginTooltip();
                            for _, x in ipairs(u) do imgui.Text(U.slot_title(x.b, x.n)); end
                            imgui.EndTooltip();
                        end
                    elseif (H.bound_elsewhere(k)) then imgui.TextColored(AMBER, H.key_label(k));
                    else imgui.Text(H.key_label(k)); end
                    imgui.TableNextColumn();
                    if (imgui.SmallButton('Set')) then U.capture_key(b, n); end
                    imgui.SameLine();
                    if (imgui.SmallButton('None')) then H.set_key(b, n, ''); end
                    if (b.keys ~= nil and b.keys[tostring(n)] ~= nil and b.keyrows) then
                        imgui.SameLine();
                        if (imgui.SmallButton('Default')) then b.keys[tostring(n)] = nil; H.save(); H.rebind(); end
                    end
                    imgui.PopID();
                end
                imgui.EndTable();
            end
            imgui.EndChild();
        end
    end
    imgui.End();
    W.style_pop(nc, nv);
    if (not open[1]) then kbw.open = false; end
end

------------------------------------------------------------
function U.draw()
    -- a bar or slot that went away closes what pointed at it
    if (lib.b ~= nil and H.find_bar(lib.b.id) ~= lib.b) then U.set_target(nil, nil); end
    -- the slot changed under the window (cleared from its menu, moved, another pet / palette): show it as it is now
    if (lib.open and ed ~= nil and (H.slot_raw(ed.b, ed.n)) ~= ed.raw) then load_ed(); end
    if (cap ~= nil and H.find_bar(cap.b.id) ~= cap.b) then cap = nil; H.rebind(); end
    draw_bind_window();
    draw_macro_editor();
    draw_keybinds();
    draw_picker();
    draw_capture();
    H.palwin.draw();
end

return U;
