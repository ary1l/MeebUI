--[[
* MeebUI: meeb Magic and Abilities lists, in place of the game's own spell and ability lists (Game UI page,
* /meebui list).
*
* While the game's Magic or Abilities list is open (opened from the game's command menu as always), it is hidden and
* this list is drawn where it was: the same rows in the game's own order, the game's selected row lit. Keys and pad
* stay with the game: they move the game's hidden list, this one follows it, and Enter uses the row as the game always
* has. A click on a row sends its command instead (/ma, /ja, /ws "name" <t> or <me>). Ability groups (Stratagems,
* Sambas, Blood Pact: Rage...) do nothing on a click: Enter in the list opens them, as before.
*
* Sources:
*   window ids .... 'magic   ' (the command menu's spell list, read in game with /meebui menudbg, modules/bar.lua
*                   LIST_MENU); 'ability ' from onimitch/ffxi-ashita-minimapcontrol defines.lua (command_ability =
*                   'ability'), also in the client's own menu table as XIUI+ lists it (Team-XIUI/XIUIplus
*                   src/shared/native_menu_windows.hpp: 'ability ' Ability List, 'mount   ' Mount List); not read in
*                   game yet.
*   rows .......... modules/bar.lua M.menu_list: the list object the target bar already reads for the selected row
*                   (+0x30), its row count (+0x44, the bound the game's own item function checks) and each row's id
*                   through that function. Spell ids: GetSpellById; ability ids: GetAbilityById, 1-0x1FF weapon skills
*                   (as modules/cmdmenu.lua).
*   hiding ........ modules/ui.lua game_windows_vis / game_windows_cursor, as meeb Commands.
*   commands ...... as modules/cmdmenu.lua target_of: always a pick (<stnpc> / <stpc> / <stal> / <stpt>).
*   groups ........ modules/hbui.lua menu_group (Windower resources job_abilities.lua).
--]]

require('common');
local imgui = require('imgui');
local bit   = require('bit');
local settings = require('settings');
local theme = require('modules/theme');
local ML    = require('modules/menulook');   -- the meeb menus' shared look: panel opacity, title, row icons
local U     = require('modules/ui');
local snap  = require('modules/snap');
local DL = theme.DL;

local M = {};

-- 'mount   ': the Mount list (dev 12-18: still in the game's look), ids are mount ids (resources mounts.names, as
-- modules/bar.lua's hover reads it); a row picks in the game's list like the others
local WANT = { ['magic   '] = true, ['ability '] = true, ['mount   '] = true };
local out, rows, res_of = {}, {}, {};
local cfg = nil;
local was_open = false;
local moved = false;
local kind, last_read, last_sel, n_rows = nil, -10, 0, 0;
local P_OPEN = { true };

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);
local PANEL_BG = theme.u32(14, 12, 6, 200);
local V1, V2, UV0, UV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };
local BORDER = ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true;

local mm = AshitaCore:GetMemoryManager();
local MP = require('modules/mobpick');   -- enemy-only: meeb picks the monster; click again to send
local CF = require('modules/confirm');   -- self-only: Enter again to cast, as the game's menu

-- Target tag: always a pick, as the game's own menus ask you to confirm the target (dev 12-17, even self-only spells
-- and with a monster targeted). Spell / ability Targets flags, Ashita sdk ffxi/enums.h TargetFlags: 0x01 Self,
-- 0x02 Player, 0x04 PartyMember, 0x08 AllianceMember, 0x10 Npc, 0x20 Enemy, 0x80 CorpseOnly. Tags (bg-wiki Macro):
-- <stnpc> non-players, <stpc> players, <stal> alliance, <stpt> party (your own row first).
local function target_tag(res)
    -- tags as ffxiclopedia Macros/Placeholders lists them (aryl 12-18): <stpt> party members, <stal> alliance members,
    -- <stpc> player characters, <stnpc> NPCs, <st> any. Flags: Ashita sdk enums.h TargetFlags.
    local t = res and res.Targets or 0;
    if (bit.band(t, 0x80) ~= 0) then return '<stpc>'; end    -- Raise / Tractor: a player's corpse
    if (bit.band(t, 0x20) ~= 0 and bit.band(t, 0x1F) == 0) then return '<st>'; end   -- enemy only (meeb's own mob pick)
    if (bit.band(t, 0x08) ~= 0) then return '<stal>'; end    -- alliance members (Cure 63, Haste / Protect / Shell 29)
    if (bit.band(t, 0x04) ~= 0) then return '<stpt>'; end    -- party members (Erase, Regen, Refresh 5)
    if (bit.band(t, 0x02) ~= 0) then return '<stpc>'; end    -- player characters
    if (bit.band(t, 0x10) ~= 0) then return '<stnpc>'; end   -- NPCs
    if (bit.band(t, 0x20) ~= 0) then return '<st>'; end      -- enemy and more
    -- self only: <me>, meeb's own confirm step (modules/confirm.lua); <stpt> was refused for these (dev 12-17)
    return '<me>';
end

-- The <st..> pick: the target bar names the action while the game's arrow is up, as it does for the game's
-- own menus (dev 12-17). Same hand-off as hotbar macros: modules/bar.lua set_st_pending (flags = GetSubTargetFlags
-- while picking, modules/hotbar.lua ST); spells by Index, abilities / weapon skills by Id.
local ST_FLAGS = { ['<st>'] = false, ['<stpc>'] = 525, ['<stnpc>'] = 18, ['<stpt>'] = false, ['<stal>'] = false };   -- false: flags not read yet (bar.lua then goes by GetIsSubTargetActive)
local function st_note(kind, res, tag)
    if (ST_FLAGS[tag] == nil or res == nil) then return; end
    local okb, bar = pcall(require, 'modules/bar');
    if (not okb or type(bar) ~= 'table' or bar.set_st_pending == nil) then return; end
    pcall(bar.set_st_pending, kind, (kind == 'ma') and res.Index or res.Id, res.Name and res.Name[1], ST_FLAGS[tag] or nil);
end

local function tag_who(tag)
    return (tag == '<t>') and 'your target' or (tag == '<me>') and 'you (again to confirm)' or 'the target you pick';
end
local rm = AshitaCore:GetResourceManager();

local function send(cmd) require('modules/menukeys').send(cmd); end   -- after the Enter that picked it is let go (modules/menukeys.lua M.send)
local function need(name) local ok, m = pcall(require, name); return ok and m or nil; end
local function on_recast(e)
    if (e.res == nil) then return false; end
    if (e.kind == 'ma') then
        local okr, t = pcall(function () return mm:GetRecast():GetSpellTimer(e.res.Index); end);
        return okr and t ~= nil and t > 0;
    end
    if (e.kind ~= 'ja') then return false; end
    local bar = need('modules/bar');
    if (bar == nil or bar.ability_recast == nil) then return false; end
    if (bar.ability_charges ~= nil) then
        local okc, avail = pcall(bar.ability_charges, e.res);
        if (okc and avail ~= nil) then return avail <= 0; end
    end
    local okr, t = pcall(bar.ability_recast, e.res);
    return okr and t ~= nil and t > 0;
end

-- a row's entry: { name, res, kind ('ma' / 'ja' / 'ws') }, kept per list kind and id
local function entry(k, id)
    local c = res_of[k];
    if (c == nil) then c = {}; res_of[k] = c; end
    local e = c[id];
    if (e ~= nil) then return e or nil; end
    if (k == 'mt') then
        local nm = (id >= 0) and rm:GetString('mounts.names', id) or nil;
        if (nm == nil or nm == '') then c[id] = false; return nil; end
        e = { name = nm, res = {}, kind = 'mount' };
        c[id] = e;
        return e;
    end
    local r = (k == 'ma') and rm:GetSpellById(id) or rm:GetAbilityById(id);
    local nm = r and r.Name and r.Name[1];
    if (nm == nil or nm == '' or nm == '.') then c[id] = false; return nil; end
    e = { name = nm, res = r, kind = (k == 'ma') and 'ma' or ((id < 0x200) and 'ws' or 'ja') };
    c[id] = e;
    return e;
end

local function use(e)
    if (e.kind == 'ja') then
        local hb = need('modules/hbui');
        if (hb ~= nil and hb.menu_group ~= nil and hb.menu_group[e.name]) then return; end
    end
    local cmd = ({ ma = '/ma', ja = '/ja', ws = '/ws' })[e.kind];
    local tag = target_tag(e.res);
    if (tag == '<me>' and e.kind ~= 'item' and not CF.try(e.kind, e.res, e.name)) then return; end   -- armed: again casts
    if (tag ~= '<me>') then CF.cancel(); end
    if (MP.enemy_only(e.res)) then MP.try(e.kind, cmd, e.name); return; end   -- (modules/mobpick.lua)
    MP.cancel();
    -- a <stal> / <stpt> the game refuses goes again with <st> (modules/stfall.lua, dev 12-18: Protect)
    local okf, SF = pcall(require, 'modules/stfall');
    local base = ('%s "%s"'):format(cmd, e.name);
    if (okf) then   -- (held while the game's target arrow is still up from an earlier pick: modules/stfall.lua)
        SF.go(base, SF.tag(base, tag), function (t2) st_note(e.kind, e.res, t2); end, send);
        return;
    end
    st_note(e.kind, e.res, tag);
    send(base .. ' ' .. tag);
end

-- A click on a row picks it in the game's own (hidden) list, as Enter there would: the game then opens its own target
-- pick, limited to the spell's or ability's valid targets (dev 12-18: typed /ma ... <stpt> / <stpc> / no tag, with
-- MeebUI unloaded too, gave no such pick; the game's list with Enter did, "worked perfectly"). The game's cursor
-- moves to the row (modules/ui.lua game_pick 'move'), the row is read back, and Ok is pressed only if the game's
-- list and its selected row (modules/bar.lua menu_list) both say that row; else nothing is pressed and the numbers go
-- to chat. A row scrolled off the game's page: Down / Up go into the game's key array (key_state below) until it is
-- on the page, as its own keys scroll it (4 s at most).
local step = { on = false, row = 0, key = 0, n = 0, t = 0 };
local function native_ok(id, row)
    if (not U.game_pick(id, row, false, 'move')) then return false; end
    local got = U.game_window_row(id);
    local bar = need('modules/bar');
    local okL, _, sel = false, nil, nil;
    if (bar ~= nil and bar.menu_list ~= nil) then okL, _, sel = pcall(bar.menu_list, kind); end
    if (got ~= row or (okL and sel ~= nil and sel ~= row)) then
        print(('[meebui] meeb list: row %d picked, the game\'s list reads %s / %s, so nothing was pressed. Use Enter '
            .. 'there for now and tell the dev.'):format(row, tostring(got), tostring(okL and sel or '-')));
        return true;   -- (handled: no key stepping)
    end
    U.game_pick(id, row, false, 'ok');
    return true;
end
local function native_pick(row)
    local id = out[1];
    if (id == nil) then return; end
    step.on = false;
    if (native_ok(id, row)) then return; end
    local cur = U.game_window_row(id);
    if (cur == nil) then
        print('[meebui] meeb list: the game\'s list has no keys now (another window has them); use Enter there.');
        return;
    end
    step.on, step.row, step.n, step.t = true, row, 0, os.clock();
    step.key = (row < cur) and 0xC8 or 0xD0;   -- DIK_UP / DIK_DOWN (dinput.h)
end
-- each frame: stop when the row is on the game's page (then pick it), the list closed, or 4 s went by
local function step_tick()
    if (not step.on) then return; end
    local id = out[1];
    if (id == nil or os.clock() - step.t > 4) then step.on = false; return; end
    if (step.n % 4 == 3 and native_ok(id, step.row)) then step.on = false; end
end
ashita.events.register('key_state', 'meebui_listwin_step', function (e)
    if (not step.on or e.data_raw == nil) then return; end
    step.n = step.n + 1;
    if (step.n % 4 < 2) then require('ffi').cast('uint8_t*', e.data_raw)[step.key] = 0x80; end
end);

local function tip(e)
    local r, s = e.res, e.name;
    if (e.kind == 'ma' and (r.ManaCost or 0) > 0) then s = s .. ('\nMP cost %d'):format(r.ManaCost); end
    if (e.kind == 'ws') then s = s .. '\nWeapon skill'; end
    local grp = false;
    if (e.kind == 'ja') then
        local hb = need('modules/hbui');
        grp = (hb ~= nil and hb.menu_group ~= nil and hb.menu_group[e.name]) and true or false;
        if (grp) then s = s .. '\nClick or Enter opens it in the list'; end
    end
    -- what a click does: the game's own Enter on the row (native_pick)
    if (e.kind == 'mount') then s = s .. '\n\nClick or Enter: mount';
    elseif (not grp) then s = s .. '\n\nClick or Enter: the game\'s own target pick'; end
    imgui.SetTooltip(s);
end

-- a name cut to fit w pixels, with '...' (kept per name and width)
local fit_c = {};
local function fit(name, w)
    local k = name .. '|' .. math.floor(w);
    local v = fit_c[k];
    if (v ~= nil) then return v; end
    v = name;
    if (imgui.CalcTextSize(v) > w) then
        local n = #name;
        while (n > 1 and imgui.CalcTextSize(name:sub(1, n) .. '...') > w) do n = n - 1; end
        v = name:sub(1, n) .. '...';
    end
    fit_c[k] = v;
    return v;
end
local MP_DIM = { 0.5, 0.5, 0.55, 1 };
local function theme_mp()
    local c = theme.P.mp or { 76, 156, 255 };
    return { c[1] / 255, c[2] / 255, c[3] / 255, 1 };
end

local function my_mp()
    local ok, v = pcall(function () return mm:GetParty():GetMemberMP(0); end);
    return ok and v or 0;
end

local last_w, last_h = 0, 0;   -- the list's size last frame (to keep it off meebChat)
local function draw()
    local d = imgui.GetIO().DisplaySize;
    local ex, ey = tonumber(cfg.list_x), tonumber(cfg.list_y);
    if (ex == nil or ey == nil) then ex, ey = math.floor(out[2] * d.x), math.floor(out[3] * d.y); end
    local w = math.max(theme.px(220), math.floor((out[4] - out[2]) * d.x));
    local h = math.max(theme.px(160), math.floor((out[5] - out[3]) * d.y));
    -- over a meebChat window (dev 12-16 screenshots: the Magic list under the chat at the bottom left): moved above
    -- it, or right of it when there's no room above, as meeb Commands (modules/offchat.lua); not while dragged
    if (not snap.all and last_w > 0 and not snap.dragging('list')) then
        local oko, OC = pcall(require, 'modules/offchat');
        if (oko) then ex, ey = OC.place(ex, ey, last_w, last_h); end
    end
    imgui.SetNextWindowPos({ ex, ey }, ImGuiCond_Always);
    snap.raise('list');
    snap.pre('list', true);
    local fp = theme.font_push((tonumber(cfg.list_fs) or 100) / 100);
    if (imgui.Begin('##meebui_list', P_OPEN, FLAGS)) then
        snap.post('list', snap.all);
        snap.grab('list');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('list')) then
            if (wx ~= cfg.list_x or wy ~= cfg.list_y) then cfg.list_x, cfg.list_y, moved = wx, wy, true; end
        elseif (moved) then
            moved = false;
            pcall(settings.save, 'bar');
        end
        local ww, wh = imgui.GetWindowSize();
        last_w, last_h = ww, wh;
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');   -- the meeb Commands menu's look
        local _, ty = imgui.GetCursorScreenPos();
        -- the Abilities window's Weapon Skills list (dev 12-27 shot: titled "Abilities" over a list of weapon skills): every
        -- row an id under 0x200 (entry() reads those as weapon skills) is titled as the game's own list
        local ttl = (kind == 'ma') and 'Magic' or ((kind == 'mt') and 'Mount' or 'Abilities');
        if (kind == 'ja' and n_rows > 0) then
            local ws = true;
            for n = 1, n_rows do
                local id = rows[n];
                if (id == nil or id < 1 or id >= 0x200) then ws = false; break; end
            end
            if (ws) then ttl = 'Weapon Skills'; end
        end
        ML.title(ttl);
        -- the cost column (dev 12-16: say the numbers are MP): an "MP" head on the title line over it, the costs in
        -- the theme's MP colour, names cut short before it
        local fs = imgui.GetFontSize();
        local colR = w - theme.px(18);                     -- right edge of the costs, clear of the scroll bar
        local colW = imgui.CalcTextSize('9999') + theme.px(6);
        if (kind == 'ma') then
            local cx = imgui.GetCursorScreenPos();
            local tw = imgui.CalcTextSize('MP');
            V1[1], V1[2] = cx + colR - tw, ty + math.floor(fs * 0.2);
            DL.AddText(imgui.GetWindowDrawList(), V1, theme.U.MP, 'MP');
        end
        ML.child_push();
        imgui.BeginChild('##glist_rows', { w, h }, BORDER);
        ML.child_pop();
        local h2 = need('modules/hotbar');
        local sz = imgui.GetTextLineHeight();
        local dl = imgui.GetWindowDrawList();
        local mp = (kind == 'ma') and my_mp() or 0;
        local mpc = theme_mp();
        local sel = last_sel;
        if (n_rows == 0) then imgui.TextDisabled((kind == 'ma') and 'No spells available.' or 'Nothing here.'); end
        for n = 1, n_rows do
            local e = entry(kind, rows[n] or -1);
            if (e ~= nil) then
                local x, y = imgui.GetCursorScreenPos();
                if (h2 ~= nil and h2.action_icon ~= nil) then
                    local okI, ic = pcall(h2.action_icon, e.kind, e.res);
                    if (okI and ic ~= nil and ic.ptr ~= nil) then
                        V1[1], V1[2], V2[1], V2[2] = x, y, x + sz, y + sz;
                        DL.AddImage(dl, ic.ptr, V1, V2, UV0, UV1, 0xFFFFFFFF);
                    end
                end
                imgui.Dummy({ sz, sz });
                imgui.SameLine();
                local cost = (e.kind == 'ma') and (e.res.ManaCost or 0) or 0;
                local short = cost > mp;
                -- a spell whose buff isn't up (BLU's Unbridled spells without Unbridled Learning / Wisdom, dev 12-21;
                -- Addendum, Tabula Rasa, Elemental Seal): dimmed, as the game greys it
                if (not short and e.kind == 'ma' and h2 ~= nil and h2.spell_buffs_ok ~= nil) then
                    local okb, bok = pcall(h2.spell_buffs_ok, e.res);
                    if (okb and bok == false) then short = true; end
                end
                -- on recast: dimmed too, as the game greys it (dev 12-21); a charge ability (Stratagems...) only
                -- with no charge left
                if (not short) then short = on_recast(e); end
                local room = (kind == 'ma') and (colR - colW - sz - theme.px(8)) or (w - sz - theme.px(26));
                ML.sel_push();
                if (short) then imgui.PushStyleColor(ImGuiCol_Text, { 0.55, 0.55, 0.55, 1 }); end
                ML.lit(n == sel, false, room);
                local picked = ML.selectable(fit(e.name, room) .. '##glist_' .. n, n == sel, 0, { room, 0 }, short);
                if (short) then imgui.PopStyleColor(); end
                ML.sel_pop();
                if (picked and not snap.all) then native_pick(n); end   -- (use(e): the old /ma send, kept unused)
                if (n == sel and M.scroll) then imgui.SetScrollHereY(0.5); M.scroll = false; end
                if (imgui.IsItemHovered()) then tip(e); end
                if (cost > 0) then
                    local cs = tostring(cost);
                    imgui.SameLine(colR - imgui.CalcTextSize(cs));
                    imgui.TextColored(short and MP_DIM or mpc, cs);
                end
            end
        end
        imgui.EndChild();
        ML.back(out[1]);   -- right click: back, as Escape (dev 12-22)
        -- the lit row's description, as the game's help line shows it (dev 12-21: the meeb lists had none; Ashita's
        -- spell / ability resources, Description[1] = English)
        if (sel ~= nil and sel >= 1 and sel <= n_rows) then
            local oke, de = pcall(entry, kind, rows[sel] or -1);
            local r = (oke and de ~= nil) and de.res or nil;
            local okd, txt = pcall(function () return r ~= nil and r.Description ~= nil and r.Description[1] or nil; end);
            if (okd and type(txt) == 'string') then txt = txt:gsub('[%c]+', ' '):gsub('^%s+', ''):gsub('%s+$', ''); else txt = ''; end
            -- its full name first (dev 12-21: the rows cut long names, 'Army's Paeo...'), gold as meeb Items' box
            local nm = (oke and de ~= nil and type(de.name) == 'string') and de.name or '';
            if (nm ~= '' or txt ~= '') then
                imgui.PushTextWrapPos(imgui.GetCursorPosX() + w);
                if (nm ~= '') then imgui.TextColored({ 1, 0.85, 0.45, 1 }, nm); end
                if (txt ~= '') then imgui.TextColored({ 0.78, 0.78, 0.82, 1 }, txt); end
                imgui.PopTextWrapPos();
            end
        end
    end
    imgui.End();
    theme.font_pop(fp);
end

local dump_at = nil;   -- /mui list dump <seconds>: os.clock() when the delayed dump runs (M.render)

function M.render()
    if (cfg == nil) then return; end
    if (dump_at ~= nil and os.clock() >= dump_at) then
        dump_at = nil;
        local okd, m = pcall(M.command, 'dump');
        print('[meebui] ' .. tostring(okd and m or ('list dump failed: ' .. tostring(m))));
    end
    -- also while meeb Commands has handed Magic / Abilities to the game's own menu (modules/cmdmenu.lua handoff)
    local cm = need('modules/cmdmenu');
    local handed = cm ~= nil and cm.handed ~= nil and cm.handed();
    if (cfg.list_replace ~= true and not handed) then
        if (was_open) then M.restore(); end
        return;
    end
    local ok, n = pcall(U.game_windows, WANT, out, false, true);   -- true: still open while we hide it
    if (not ok or n == 0) then
        if (was_open) then M.restore(); end
        kind, n_rows, last_sel = nil, 0, 0;
        return;
    end
    local k = (out[1] == 'magic   ') and 'ma' or ((out[1] == 'mount   ') and 'mt' or 'ja');
    if (k ~= kind) then kind, n_rows, last_read, last_sel = k, 0, -10, 0; end
    was_open = true;
    -- the top help bar says what the list's own foot already says (dev 12-27 shot: both, the bar under the MeebSwap bar):
    -- hidden while the list shows, given back while the game picks a target (modules/ui.lua U.help_bar)
    local oks, sub = pcall(function () return AshitaCore:GetMemoryManager():GetTarget():GetIsSubTargetActive(); end);
    pcall(U.help_bar, 'list', not (oks and (tonumber(sub) or 0) ~= 0));
    pcall(U.game_windows_vis, WANT, 0);
    pcall(U.game_windows_cursor, WANT, 0);
    local bar = need('modules/bar');
    if (bar ~= nil and bar.menu_list ~= nil) then
        local now = os.clock();
        local okL, c, s;
        if (now - last_read >= 0.1) then
            last_read = now;
            okL, c, s = pcall(bar.menu_list, kind, rows);
            -- a run of one id at the end (dev 12-16: Cure six times after the last Geomancy / Blue Magic row): rows past
            -- the game's own, never real (a list has each spell once), so the whole run is dropped
            if (okL and c > 1 and rows[c] == rows[c - 1]) then
                local v = rows[c];
                while (c > 0 and rows[c] == v) do rows[c] = nil; c = c - 1; end
            end
            if (okL and c > 0) then n_rows = c; end
        else
            okL, c, s = pcall(bar.menu_list, kind);
        end
        -- 0 rows (target pick after a row was used...): the last rows and selection stay
        if (okL and c > 0 and s ~= last_sel) then last_sel, M.scroll = s, true; end
    end
    step_tick();
    draw();
end

-- Unload, switched off or the list closed: give the game its windows back.
function M.restore()
    if (was_open) then pcall(U.game_windows_vis, WANT, 1); pcall(U.game_windows_cursor, WANT, 1); was_open = false; end
    pcall(U.help_bar, 'list', false);
end

function M.set_cfg(t) cfg = t; end

function M.command(arg, arg2)
    if (cfg == nil) then return nil; end
    local wait = tonumber(arg2 or '');
    if (arg == 'dump' and wait ~= nil and wait > 0) then   -- dev 12-17: typed with the list open, the dump read no rows
        dump_at = os.clock() + math.min(wait, 60);
        return ('list dump in %d seconds: open the game\'s Magic list now.'):format(math.min(wait, 60));
    end
    if (arg == 'spell') then   -- /mui list spell <name>: the buff check's reading (hotbar.lua spell_probe)
        local hb = need('modules/hotbar');
        local name = tostring(arg2 or ''):gsub('_', ' ');
        local res = AshitaCore:GetResourceManager():GetSpellByName(name, 0);
        if (res == nil) then return 'list spell: no spell named ' .. name .. ' (spaces as _ or in quotes)'; end
        if (hb == nil or hb.spell_probe == nil) then return 'list spell: hotbars not loaded.'; end
        local ok, msg = pcall(hb.spell_probe, res);
        return tostring(msg);
    end
    if (arg == 'dump') then   -- open the game's Magic or Abilities list first
        local bar = need('modules/bar');
        if (bar == nil or bar.menu_list_dump == nil) then return 'list dump: target bar module not loaded.'; end
        local lines = {};
        for _, k in ipairs({ 'ma', 'ja' }) do
            local ok, words, ids = pcall(bar.menu_list_dump, k);
            lines[#lines + 1] = ('[%s] %s'):format(k, ok and (words and 'object' or 'no object') or ('error ' .. tostring(words)));
            if (ok and words ~= nil) then
                lines[#lines + 1] = table.concat(words, '  ');
                for i, id in ipairs(ids) do
                    local r = (k == 'ma') and rm:GetSpellById(id) or rm:GetAbilityById(id);
                    lines[#lines + 1] = ('%3d  id %d  %s'):format(i, id, (r and r.Name and r.Name[1]) or '-');
                end
            end
        end
        local path = addon.path .. '\\listdump.txt';
        local f = io.open(path, 'w');
        if (f == nil) then return 'list dump: could not write ' .. path; end
        f:write(table.concat(lines, '\n'), '\n');
        f:close();
        return 'list dump written to ' .. path;
    end
    if (arg == 'reset') then
        cfg.list_x, cfg.list_y = nil, nil;
        pcall(snap.detach, 'list');
        pcall(settings.save, 'bar');
        return 'meeb Magic / Abilities list: back where the game\'s list opens.';
    end
    cfg.list_replace = (cfg.list_replace ~= true);
    pcall(settings.save, 'bar');
    return 'meeb Magic / Abilities list ' .. (cfg.list_replace and 'on: it takes the place of the game\'s spell and ability lists.' or 'off.');
end

return M;
