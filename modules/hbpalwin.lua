--[[
* MeebUI hotbars: the Palettes window (dev 12-24: palettes were hard to find, name, make and delete in game, and
* nothing said what a subjob change does). For the job you are on, a bar at a time: its palettes (use, rename, copy,
* delete, new), the deleted ones (put back), Palette follows weapon, and what a subjob change does, told with the bar's own actions.
*   opened from .. right-click a slot > Palettes..., the name on the tag beside a bar, the Hotbars page, the Bind
*                  window, /meebui hb pal
*   P.panel(b) ... the same list inside a bar's settings (modules/hbpage.lua)
* Deleting asks first, by name, and keeps a copy on disk (modules/hbpalops.lua): Put it back works after a reload too.
--]]

local imgui = require('imgui');
local settings = require('settings');
local theme = require('modules/theme');
local W     = require('modules/widgets');
local ops   = require('modules/hbpalops');

local P = {};
local H = nil;   -- modules/hotbar.lua's internals
function P.init(h) H = h; return P; end

local AMBER = { 1.0, 0.72, 0.3, 1.0 };
local win = { open = false, bar = nil, place = {} };
local ask = nil;    -- the row being renamed or deleted: { job, id, i, what = 'name' | 'del', buf }
local said = nil;   -- the line under the list: { job, id, text, bad, e } (e: a deleted palette, Put it back beside it)
local bin = { path = nil, list = {}, bad = false, t = -10 };   -- hotbar_deleted.lua as read
local goners = { key = nil, t = -10, list = {} };              -- the deleted ones to offer on a bar

local function bin_path() return settings.settings_path() .. ops.FILE; end
local function bin_read(force)
    local p, now = bin_path(), os.clock();
    if (not force and bin.path == p and now - bin.t < 2) then return bin.list; end
    local list = ops.read(H.read_text(p));
    bin.path, bin.t, bin.bad, bin.list = p, now, list == nil, list or {};
    return bin.list;
end
-- a copy of the palette on disk before it goes; false: not written
local function bin_add(e)
    local p = bin_path();
    local text = ops.keep(H.read_text(p), e);
    if (text == nil) then return false; end
    local f = io.open(p, 'w');
    if (f == nil) then return false; end
    f:write(text);
    f:close();
    bin_read(true);
    return H.read_text(p) ~= nil and #bin.list > 0;
end
local function gone(job, id)
    local now, key = os.clock(), job .. '|' .. id;
    if (goners.key ~= key or now - goners.t > 1) then
        goners.key, goners.t, goners.list = key, now, ops.gone(H.store(), bin_read(), job, id);
    end
    return goners.list;
end
local function say(b, text, bad, e) said = { job = H.ctx_key(), id = b.id, text = text, bad = bad, e = e }; goners.t = -10; end

function P.open(b)
    win.open = true;
    if (b ~= nil) then win.bar = b.id; end
end
function P.is_open() return win.open; end

-- == changes (each one save = one Undo step) ==
local function use(b, i) H.pal.set(b, i); end
function P.add(b)
    local js = H.job_store(b);
    js.pals[#js.pals + 1] = { name = ops.free_name(js.pals, 'Palette ' .. (#js.pals + 1)), slots = {} };
    js.last, js.pal = js.pal, #js.pals;
    H.pal.changed(b);
    H.save();
    ask = { job = H.ctx_key(), id = b.id, i = js.pal, what = 'name', buf = { js.pals[js.pal].name } };
    say(b, 'New palette, and it is on. It starts empty: the job\'s own slots show through until you put something on it '
        .. '(Bind window, Save to: Palette).');
end
function P.copy(b, i)
    local js = H.job_store(b);
    local c = H.deep_copy(js.pals[i]);
    c.name = ops.free_name(js.pals, tostring(c.name):sub(1, 26) .. ' copy');
    c.weapons = nil;   -- (a weapon type goes to one palette)
    table.insert(js.pals, i + 1, c);
    js.last = nil;
    js.pal = i + 1;
    H.pal.changed(b);
    H.save();
    ask = { job = H.ctx_key(), id = b.id, i = i + 1, what = 'name', buf = { c.name } };
    say(b, 'Copied, and the copy is on. Give it a name.');
end
function P.rename(b, i, name)
    local js = H.job_store(b);
    name = tostring(name):gsub('^%s+', ''):gsub('%s+$', '');
    if (js.pals[i] == nil or name == '' or name == js.pals[i].name) then return; end
    js.pals[i].name = ops.free_name(js.pals, name, i);
    H.save();
    said = nil;
end
function P.delete(b, i)
    local js = H.job_store(b);
    if (js.pals[i] == nil or #js.pals < 2) then return false; end
    local e = ops.entry(H.store(), b, H.ctx_key(), i, os.time());
    if (e == nil or not bin_add(e)) then
        say(b, ('Not deleted: a copy could not be kept in %s first.'):format(ops.FILE), true);
        return false;
    end
    local was_on = js.pal == i;
    ops.remove(js, i);
    if (was_on) then H.pal.changed(b); end
    H.save();
    say(b, ('Deleted "%s" (%s).%s'):format(e.pal.name, ops.slots_word(ops.count(e.pal.slots)),
        was_on and (' "%s" is on now.'):format(js.pals[js.pal].name) or ''), false, e);
    return true;
end
function P.put_back(b, e)
    local js = H.job_store(b, e.job);
    local at = ops.put_back(H.store(), js, e);
    H.save();
    say(b, ('"%s" is back. Click it to use it.'):format(js.pals[at].name));
end

-- == drawing ==
local function when(at) return tonumber(at) and os.date('%b %d, %H:%M', tonumber(at)) or ''; end

-- the row being renamed / deleted: its own lines under the list
local function draw_ask(b, js)
    local a = ask;
    local p = js.pals[a.i];
    if (a.what == 'name') then
        imgui.AlignTextToFramePadding();
        imgui.Text(('Name for "%s":'):format(p.name));
        imgui.SameLine();
        imgui.PushItemWidth(imgui.GetFontSize() * 11);
        local enter = imgui.InputText('##hbpw_name', a.buf, 32, ImGuiInputTextFlags_EnterReturnsTrue);
        imgui.PopItemWidth();
        imgui.SameLine();
        if (imgui.Button('OK##hbpw_nok') or enter) then P.rename(b, a.i, a.buf[1]); ask = nil; return; end
        imgui.SameLine();
        if (imgui.Button('Cancel##hbpw_nno')) then ask = nil; end
        return;
    end
    imgui.PushTextWrapPos(0);
    imgui.TextColored(AMBER, ('Delete "%s" (%s)?'):format(p.name, ops.slots_word(ops.count(p.slots))));
    local names = ops.names(H.store(), p.slots, 12);
    if (names ~= '') then imgui.TextDisabled(names); end
    imgui.PopTextWrapPos();
    if (imgui.Button(('Yes, delete "%s"###hbpw_dyes'):format(p.name))) then ask = nil; P.delete(b, a.i); return; end
    imgui.SameLine();
    if (imgui.Button('Keep it##hbpw_dno')) then ask = nil; end
end

local function draw_list(b, js)
    if (imgui.BeginTable('##hbpw_t', 5, ImGuiTableFlags_SizingFixedFit)) then
        for i, p in ipairs(js.pals) do
            imgui.PushID('hbpw' .. i);
            imgui.TableNextRow();
            imgui.TableNextColumn();
            local on = js.pal == i;
            if (W.choice(p.name, on, 'use')) then use(b, i); said = nil; end
            local names = ops.names(H.store(), p.slots, 40);
            W.hover((on and 'On now. ' or 'Click: use it. ') .. ((names ~= '') and ('It holds: ' .. names)
                or 'Empty: the job\'s own slots show through.'));
            imgui.TableNextColumn();
            imgui.AlignTextToFramePadding();
            local n = ops.slots_word(ops.count(p.slots));
            if (on) then imgui.TextColored(W.accent(), n .. ', on now'); else imgui.TextDisabled(n); end
            imgui.TableNextColumn();
            if (imgui.Button('Rename')) then
                ask = { job = H.ctx_key(), id = b.id, i = i, what = 'name', buf = { p.name } };
            end
            imgui.TableNextColumn();
            if (imgui.Button('Copy')) then P.copy(b, i); end
            W.hover('A new palette with the same slots, to change a little.');
            imgui.TableNextColumn();
            if (#js.pals > 1) then
                if (imgui.Button('Delete...')) then ask = { job = H.ctx_key(), id = b.id, i = i, what = 'del' }; said = nil; end
                W.hover(('Delete "%s". It asks first, and you can put it back.'):format(p.name));
            else
                imgui.AlignTextToFramePadding();
                imgui.TextDisabled('the only one');
            end
            imgui.PopID();
        end
        imgui.EndTable();
    end
end

local function draw_said(b)
    if (said == nil or said.id ~= b.id or said.job ~= H.ctx_key()) then return; end
    if (said.e ~= nil and ops.is_back(H.store(), said.e) ~= nil) then said = nil; return; end   -- (Undo brought it back)
    imgui.PushTextWrapPos(0);
    if (said.bad) then imgui.TextColored(AMBER, said.text); else imgui.TextColored(W.accent(), said.text); end
    imgui.PopTextWrapPos();
    if (said.e ~= nil) then
        if (imgui.Button(('Put "%s" back###hbpw_back'):format(said.e.pal.name))) then P.put_back(b, said.e); end
    end
end

local function draw_gone(b)
    local list = gone(H.ctx_key(), tostring(b.id));
    if (bin.bad) then W.warn(ops.FILE .. ' does not read, so palettes can\'t be deleted. Rename or remove that file.'); end
    if (#list == 0) then return; end
    if (W.fold(('Deleted palettes (%d)'):format(#list), 'hbpw_gone')) then
        for i, e in ipairs(list) do
            if (imgui.Button(('Put back##hbpw_g%d'):format(i))) then P.put_back(b, e); end
            imgui.SameLine();
            imgui.AlignTextToFramePadding();
            imgui.Text(e.pal.name);
            W.hover(ops.names(H.store(), e.pal.slots, 40));
            imgui.SameLine();
            imgui.TextDisabled(('%s, deleted %s'):format(ops.slots_word(ops.count(e.pal.slots)), when(e.at)));
        end
        W.fold_end();
    end
end

local function draw_weapon(b, js)
    local v = { b.wpal == true };
    if (imgui.Checkbox(('Switch palette by itself with my main weapon##hbpw_wpal%d'):format(b.id), v)) then
        b.wpal = v[1];
        H.save();
    end
    W.hover('When your main weapon changes type, this bar takes the palette ticked for that type, else the one named '
        .. 'after it: Sword, Dagger, Great Katana (or GK), Great Sword (GS), Great Axe (GA), Polearm, Scythe, Katana, '
        .. 'Axe, Club, Staff, Hand-to-Hand (H2H; also with no weapon). Neither: it stays as it is.');
    if (not b.wpal) then return; end
    local p = js.pals[js.pal];
    imgui.BeginGroup();
    imgui.TextDisabled(('"%s" comes on for:'):format(p.name));
    for n, w in ipairs(H.WPN) do
        if (n % 6 ~= 1) then imgui.SameLine(); end
        local on = false;
        for _, x in ipairs(p.weapons or {}) do if (x == w[1]) then on = true; break; end end
        local t = { on };
        if (imgui.Checkbox(w[2] .. '##hbpw_wpn' .. w[1], t)) then
            local out = {};
            for _, x in ipairs(p.weapons or {}) do if (x ~= w[1]) then out[#out + 1] = x; end end
            if (t[1]) then out[#out + 1] = w[1]; end
            p.weapons = (#out > 0) and out or nil;
            H.save();
        end
    end
    imgui.EndGroup();
    W.hover('The weapon types the palette that is on is for (ticks beat names). A type ticked on two palettes: the first.');
end

local function draw_story(b, js)
    local job, sub = H.ctx_key(), H.sub_key();
    W.section('If you change subjob');
    for _, l in ipairs(ops.story(H.store(), b, job, sub, js.pal)) do
        imgui.PushTextWrapPos(0);
        if (l[1] == 'head') then imgui.Text(l[2]);
        elseif (l[1] == 'go' or l[1] == 'get') then imgui.TextColored(W.accent(), l[2]);
        else imgui.TextDisabled(l[2]); end
        imgui.PopTextWrapPos();
    end
    imgui.PushTextWrapPos(0);
    imgui.Text(ops.how(job, sub));
    imgui.PopTextWrapPos();
end

-- the slot menu's part: which subjobs the slot's action shows on
function P.slot_menu(b, n, where)
    local job, sub, pal = H.ctx_key(), H.sub_key(), H.job_store(b).pal;
    local list = ops.moves(H.store(), b, job, sub, pal, n, where);
    if (#list == 0) then return; end
    local function go(m) if (ops.move(H.store(), b, job, sub, pal, n, where, m)) then H.save(); end end
    if (list[1][1] == 'job' and imgui.MenuItem(list[1][3] .. '###hbpw_any')) then go(list[1]); return; end
    if (imgui.BeginMenu('Show only on###hbpw_only')) then
        if (where == 'sub') then imgui.TextDisabled('Now: ' .. (sub or '?') .. ' only'); end
        for i, m in ipairs(list) do
            if (m[1] == 'sub' and imgui.MenuItem(('%s%s##hbpw_o%d'):format(m[3], (m[2] == sub) and '  (on now)' or '', i))) then
                go(m);
            end
        end
        imgui.EndMenu();
    end
end

function P.panel(b)
    local js, job = H.job_store(b), H.ctx_key();
    if (ask ~= nil and (ask.job ~= job or (ask.id == b.id and js.pals[ask.i] == nil))) then ask = nil; end
    draw_list(b, js);
    if (ask ~= nil and ask.id == b.id) then draw_ask(b, js); end
    if (imgui.Button('+ New palette##hbpw_new')) then P.add(b); end
    draw_said(b);
    draw_gone(b);
    draw_weapon(b, js);
    draw_story(b, js);
end

function P.draw()
    if (not win.open) then return; end
    local nc, nv = W.style_push();
    imgui.SetNextWindowSize({ theme.px(600), theme.px(520) }, ImGuiCond_Appearing);
    W.keep_on(win.place);
    local open = { true };
    if (imgui.Begin('Palettes###meebui_hb_pals', open, ImGuiWindowFlags_NoCollapse)) then
        W.keep_note(win.place);
        local items = {};
        for _, x in ipairs(H.bars()) do if (x.on or x.id == win.bar) then items[#items + 1] = { x.id, x.name }; end end
        local b = win.bar and H.find_bar(win.bar) or nil;
        if (b == nil and items[1] ~= nil) then b = H.find_bar(items[1][1]); win.bar = b.id; end
        if (b == nil) then
            W.warn('No bar is on: /meebui > Hotbars.', true);
        else
            if (#items > 1) then
                local p = W.choice_row('Bar', items, b.id, 'hbpw_bar', imgui.CalcTextSize('Bar') + imgui.GetFontSize() * 2);
                if (p ~= nil) then b, win.bar, ask, said = H.find_bar(p), p, nil, nil; end
            end
            imgui.TextColored(W.accent(), ('%s palettes on %s'):format(H.ctx_key(), b.name));
            W.warn(b.cross and 'Click one to use it. In play: hold L2 and tap L1, or hold R2 and tap R1 (as set under Buttons).'
                or 'Click one to use it. In play: hold Ctrl or Alt and click < or > beside the bar.', true);
            P.panel(b);
            if (H.undo_count() > 0) then
                imgui.Dummy({ 0, imgui.GetFontSize() * 0.3 });
                if (imgui.Button(('Undo last hotbar change (%d)##hbpw_undo'):format(H.undo_count()))) then
                    H.undo();
                    ask, said = nil, nil;
                    goners.t = -10;
                end
            end
        end
    end
    imgui.End();
    W.style_pop(nc, nv);
    if (not open[1]) then win.open, ask, said = false, nil, nil; end
end

return P;
