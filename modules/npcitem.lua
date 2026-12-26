--[[
* MeebUI: meeb item box, part of meeb Choices (its switch and text size: choice_replace, choice_fs).
*
* While an NPC talks about an item, the game shows its own item box ('iteminfo': the Temenos / Apollyon Furnace's "Fusing
* your ...", a Porter Moogle's storage slip). This shows the same item in meeb's look, where the game's box was, and the
* game's is put away until it closes. meeb Choices uses the same read for the item under an NPC's list (M.read, M.body).
* Read only but for the game's window being hidden / moved, as the other meeb menus do. Nothing is sent.
* When the item can't be read, the game's box stays as it is.
*
* Sources:
*   when it opens .. atom0s XiEvents OpCode 0x0093 and 0x00CC: an event opens CTkItemInfo with an item number, 0 closes it.
*   the item ....... the window's object (+0x0C) holds the item's data at +0x1C and its number at +0x24 (u16): seen in game by the dev's
*                    /mui listprobe 12-25 (a shop's Gysahl Greens: 4545 at +0x24), the same order as the PS2 client's own symbols
*                    (sruon/FFXI-PS2 include/CTkItemInfo.h: m_pIDM, m_Price, m_ItemNo).
*   the check ...... in the data, +0x14B8 points at the item's number and +0x14C8 at its name (layout facts from CatsAndBoats/VanaCore
*                    src/core/itemrarity.cpp, which gives another build's 0xCB8 / 0xCC8 and retail's as 0x800 further on; the name's
*                    also in lenonk/vana-client docs/modlog/items.md). When they read as another item, the game's box stays.
*   item flags ..... 0x8000 Rare, 0x4000 Ex; Slots bit n = slot n, Jobs bit n = job n (Ashita v4 SDK IItem; LandSandBoat).
* Untested in game.
--]]

require('common');
local imgui = require('imgui');
local bit   = require('bit');
local ffi   = require('ffi');
local settings = require('settings');
local theme = require('modules/theme');
local ML    = require('modules/menulook');
local U     = require('modules/ui');
local snap  = require('modules/snap');
local MW    = require('modules/mainwin');   -- move_one / unmove_id

local M = {};
local cfg = nil;
function M.set_cfg(t) cfg = t; end

local ID = 'iteminfo';
local WANT = { [ID] = true };
local OBJ, DATA, NUM, P_ID, P_NAME = 0x0C, 0x1C, 0x24, 0x14B8, 0x14C8;
local rd8, rd16, rd32 = ashita.memory.read_uint8, ashita.memory.read_uint16, ashita.memory.read_uint32;

-- windows that show an item list or a question of their own: the box is theirs there
local OTHERS = {};
for _, id in ipairs({ 'query', 'inventor', 'bank', 'shop', 'loot', 'inspect', 'equip', 'mnstorag', 'storage', 'storage2', 'mogcont', 'handover',
    'trade', 'guildsho', 'auc1', 'auclist', 'auchisto', 'tskill1', 'tskill2', 'delivery', 'post1', 'post2', 'rmpost' }) do
    OTHERS[(id .. '        '):sub(1, 8)] = true;
end

pcall(ffi.cdef, [[
typedef struct { uint32_t BaseAddress, AllocationBase, AllocationProtect, RegionSize, State, Protect, Type; } MEEB_MBI;
size_t __stdcall VirtualQuery(uint32_t lpAddress, MEEB_MBI* lpBuffer, size_t dwLength);
]]);
local mbi = nil;
-- how many bytes can be read from p on (0: none)
local function room(p)
    if (p == nil or p < 0x10000 or p >= 0xFFFF0000) then return 0; end
    mbi = mbi or ffi.new('MEEB_MBI');
    if (ffi.C.VirtualQuery(p, mbi, ffi.sizeof('MEEB_MBI')) == 0) then return 0; end
    if (mbi.State ~= 0x1000 or mbi.Protect == 0x01 or bit.band(mbi.Protect, 0x100) ~= 0) then return 0; end
    return mbi.BaseAddress + mbi.RegionSize - p;
end
M.room = room;   -- (the test outside the game puts its own here)

local function text_at(p)
    local n = math.min(M.room(p), 64);
    local t = {};
    for i = 0, n - 1 do
        local c = rd8(p + i);
        if (c == 0) then return table.concat(t); end
        t[#t + 1] = string.char(c);
    end
    return nil;
end

local function same(a, b) return a ~= nil and b ~= nil and a ~= '' and a:lower() == b:lower(); end

-- The item in the game's open item box, as Ashita's item; else nil and why (nil: no box open, or no item in it).
local function read()
    local win = U.game_window_addr(ID);
    if (win == nil) then return nil; end
    local obj = rd32(win + OBJ);
    if (M.room(obj) < NUM + 2 or rd32(obj + 0x08) ~= win) then return nil, 'its object is not where expected'; end
    local data, id = rd32(obj + DATA), rd16(obj + NUM);
    if (data == 0 or id == 0 or id == 65535) then return nil; end   -- no item in it
    local res = AshitaCore:GetResourceManager():GetItemById(id);
    if (res == nil) then return nil, ('it reads as item %d, which Ashita does not know'):format(id); end
    -- the game's data for it must not say another item
    if (M.room(data) >= P_NAME + 4) then
        local pid = rd32(data + P_ID);
        local other = (M.room(pid) >= 4) and rd32(pid) or id;
        if (other ~= id) then
            local name = text_at(rd32(data + P_NAME));
            local o = (other < 65535) and AshitaCore:GetResourceManager():GetItemById(other) or nil;
            if (o ~= nil and (same(name, o.Name and o.Name[1]) or same(name, o.LogNameSingular and o.LogNameSingular[1]))) then
                return nil, ('it reads as item %d and as item %d'):format(id, other);
            end
        end
    end
    return res;
end
function M.read()
    local ok, res, why = pcall(read);
    if (not ok) then return nil, 'reading it failed'; end
    return res, why;
end

local GOLD = { 0.85, 0.75, 0.45, 1 };
local MARK = { 0.55, 0.75, 1, 1 };
local SLOT = { [0x0001] = 'Main', [0x0002] = 'Sub', [0x0004] = 'Range', [0x0008] = 'Ammo', [0x0010] = 'Head', [0x0020] = 'Body',
    [0x0040] = 'Hands', [0x0080] = 'Legs', [0x0100] = 'Feet', [0x0200] = 'Neck', [0x0400] = 'Waist', [0x0800] = 'Ear',
    [0x2000] = 'Ring', [0x8000] = 'Back' };
local ALL_JOBS = 0x7FFFFE;   -- bits 1 (WAR) to 22 (RUN)

-- "Body   Lv.99 MNK DNC   Item level 119"; nil for an item that isn't worn
local lines = {};
local function gear_line(res)
    local id, slots = res.Id or 0, res.Slots or 0;
    if (slots == 0) then return nil; end
    if (lines[id] ~= nil) then return lines[id]; end
    local rm, jobs = AshitaCore:GetResourceManager(), res.Jobs or 0;
    local s, j = {}, {};
    for b = 0, 15 do
        local n = SLOT[bit.lshift(1, b)];
        if (n ~= nil and bit.band(slots, bit.lshift(1, b)) ~= 0) then s[#s + 1] = n; end
    end
    if (bit.band(jobs, ALL_JOBS) == ALL_JOBS) then j[1] = 'All jobs';
    else
        for n = 1, 22 do
            if (bit.band(jobs, bit.lshift(1, n)) ~= 0) then j[#j + 1] = rm:GetString('jobs.names_abbr', n) or '?'; end
        end
    end
    local t = { table.concat(s, '/') };
    t[#t + 1] = ('Lv.%d %s'):format(res.Level or 0, table.concat(j, ' '));   -- spaces: a long list wraps between jobs
    -- two bytes (Ashita SDK: uint16): the level is the low one, some newer gear has more in the high one (dev 12-26: a
    -- 119 body read 375, 256 + 119)
    local il = bit.band(res.ItemLevel or 0, 0xFF);
    if (il > 0) then t[#t + 1] = ('Item level %d'):format(il); end
    lines[id] = table.concat(t, '   ');
    return lines[id];
end

M.gear_line = gear_line;
-- the same line drawn, for the other windows that show a piece's text (meeb Items, Equipment, Bags, Commands' item menu);
-- nothing for an item that isn't worn
function M.jobs_line(res)
    if (res == nil) then return; end
    local ok, g = pcall(gear_line, res);
    if (ok and g ~= nil) then ML.soft(g); end
end

-- the item's icon, name, Rare / Ex, who can wear it and its description, wrapped at w, at the cursor
function M.body(res, w)
    local x0 = imgui.GetCursorPosX();
    ML.icon(nil, res);
    imgui.TextColored(GOLD, (res.Name and res.Name[1]) or '?');
    local f = res.Flags or 0;
    local rare, ex = bit.band(f, 0x8000) ~= 0, bit.band(f, 0x4000) ~= 0;
    if (rare or ex) then
        imgui.SameLine(0, theme.px(8));
        imgui.TextColored(MARK, (rare and ex) and 'Rare Ex' or (rare and 'Rare' or 'Ex'));
    end
    imgui.PushTextWrapPos(x0 + w);
    local g = gear_line(res);
    if (g ~= nil) then ML.soft(g); end
    local okd, ew = pcall(require, 'modules/equipwin');
    local okt, t = false, nil;
    if (okd and type(ew.desc) == 'function') then okt, t = pcall(ew.desc, res); end
    -- (the game breaks its text for its own box; a break before a small letter is mid-sentence, as in itemwin.lua)
    if (okt and t ~= nil and t ~= '') then imgui.Text((t:gsub('\n(%l)', ' %1'))); end
    imgui.PopTextWrapPos();
end

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);
local P_OPEN = { true };
local out, ids = {}, {};
local mine = false;          -- the game's box is put away by this file now
local at = nil;              -- where the game had it when it opened: { x, bottom, height } as shares of the screen
local back, stuck = 0, false; -- frames in a row the game's box was on screen again; stuck: left to the game until it closes
local moved = false;
local h0 = 0;                -- this box's height last frame
local BACK_MAX = 10;
local why_t, told = nil, {};   -- a box that can't be read for half a second is named in chat, once per reason

local function in_event()
    local ok, st = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        return mm:GetEntity():GetStatus(mm:GetParty():GetMemberTargetIndex(0));
    end);
    return ok and st == 4;
end

-- The box with nothing but the HUD and chat windows open (dev 12-26: an NPC who reforges gear left its box up after the
-- event ended, player status 0, so in_event() kept the game's look; infoprobe: item read right, both switches on). Every
-- other window that shows this box (Items, trade, shop, pool, check, equipment, a question) is open beside it then, so
-- it still needs the event, and OTHERS above still gives it back to them.
local HUD = {};
for _, id in ipairs({ 'inline', 'logwindo', 'logwin2', 'fulllog', 'buff', 'partywin', 'netstat', 'helpwind', 'titlewin', 'cnttime',
    'gaugewin', 'targetwi', 'fep', 'rem4line', 'rem4li2', 'iteminfo' }) do
    HUD[(id .. '        '):sub(1, 8)] = true;
end
local function alone(ids)
    local n = 0;
    for id in pairs(ids) do
        if (not HUD[id]) then return false; end
        n = n + 1;
    end
    return n > 0 and ids[ID] == true;
end

-- keep: another meeb window has the box put away now, so it isn't brought back
local function give_back(keep)
    if (mine and not keep) then
        pcall(MW.unmove_id, ID);
        pcall(U.game_windows_vis, WANT, 1);
    end
    mine, at, back, h0 = false, nil, 0, 0;
end

-- over the bottom edge the game's box had, clear of meebChat's windows (their full size): above one, else right of it
local function place(d, w)
    local x, b = math.floor(at[1] * d.x), math.floor(at[2] * d.y);
    local h = (h0 > 0) and h0 or at[3] * d.y;   -- (the first frame: the game's box's height)
    local gc = package.loaded['modules/goomchat'];
    local okr, rects = false, nil;
    if (gc ~= nil and type(gc.rects) == 'function') then okr, rects = pcall(gc.rects); end
    if (okr and rects ~= nil) then
        local gap = theme.px(6);
        for _ = 1, 3 do
            local hit = nil;
            for _, r in ipairs(rects) do
                if (x < r[1] + r[3] and r[1] < x + w and b - h < r[2] + r[4] and r[2] < b) then hit = r; break; end
            end
            if (hit == nil) then break; end
            if (hit[2] - gap - h >= 0) then b = hit[2] - gap;
            elseif (hit[1] + hit[3] + gap + w <= d.x) then x = hit[1] + hit[3] + gap;
            else break; end
        end
    end
    return math.max(0, math.min(x, d.x - w)), math.max(0, math.min(b, d.y) - h);
end

local function draw(res)
    local d = imgui.GetIO().DisplaySize;
    local w = theme.px(340);
    local x, y = tonumber(cfg.npcitem_x), tonumber(cfg.npcitem_y);
    if (x == nil or y == nil) then
        if (at ~= nil) then x, y = place(d, w + theme.px(16));
        else   -- Move windows' sample
            x, y = math.floor(d.x * 0.01), math.floor(d.y * 0.45);
            if (snap.sample_spot ~= nil) then x, y = snap.sample_spot('npcitem', x, y, w, theme.px(90), { 'choice', 'yesno' }); end
        end
    end
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    snap.raise('npcitem');
    snap.pre('npcitem', true);
    local fp = theme.font_push((tonumber(cfg.choice_fs) or 100) / 100);
    if (imgui.Begin('##meebui_npcitem', P_OPEN, FLAGS)) then
        snap.post('npcitem', snap.all);
        snap.grab('npcitem');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('npcitem')) then
            if (wx ~= cfg.npcitem_x or wy ~= cfg.npcitem_y) then cfg.npcitem_x, cfg.npcitem_y, moved = wx, wy, true; end
        elseif (moved) then
            moved = false;
            pcall(settings.save, 'bar');
        end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        if (res ~= nil) then M.body(res, w);
        else ML.prompt('Item box', 'The item an NPC is talking about shows here.', w); end
        h0 = wh;
    end
    imgui.End();
    theme.font_pop(fp);
end

function M.render()
    if (cfg == nil) then return; end
    if (cfg.choice_replace ~= true) then give_back(); return; end
    local ok, n = pcall(U.game_windows, WANT, out, false, true);
    if (not ok or n < 1) then
        give_back();
        stuck = false;
        if (snap.all) then draw(nil); end   -- Move windows: a sample to place
        return;
    end
    for k in pairs(ids) do ids[k] = nil; end
    pcall(U.game_window_ids, ids);
    for id in pairs(ids) do
        if (OTHERS[id]) then
            local cw = package.loaded['modules/choicewin'];
            give_back(id == 'query   ' and cw ~= nil and cw.has_info == true);
            return;
        end
    end
    local res, why = nil, nil;
    if (not stuck and (in_event() or alone(ids))) then res, why = M.read(); end
    if (res == nil) then
        give_back();
        why_t = (why ~= nil) and (why_t or os.clock()) or nil;
        if (why ~= nil and not told[why] and os.clock() - why_t > 0.5) then
            told[why] = true;
            print(('[MeebUI] meeb Choices: the game\'s item box stays, MeebUI can\'t read it (%s). Tell the dev.'):format(why));
        end
        return;
    end
    why_t = nil;
    local plug = U.native_hide_on ~= nil and U.native_hide_on() == true;
    if (mine and not plug) then
        -- the game placing its box on screen again every frame would leave two boxes: then the game's stays alone
        back = (out[2] < 1) and back + 1 or 0;
        if (back >= BACK_MAX) then
            give_back();
            stuck = true;
            if (not told.back) then
                told.back = true;
                print('[MeebUI] meeb Choices: the game keeps putting its item box back, so it stays. The meebhide plugin hides it.');
            end
            return;
        end
    end
    if (at == nil) then
        local fx = out[2];
        if (fx >= 1 and MW.moved_at ~= nil) then local okm, mx = pcall(MW.moved_at, ID); fx = okm and mx or 0; end
        at = { fx, out[5], out[5] - out[3] };
    end
    mine = true;
    pcall(U.game_windows_vis, WANT, 0);
    if (not plug) then pcall(MW.move_one, ID, out[2], out[3]); end   -- (the visibility bytes alone don't hide it: checkwin.lua)
    draw(res);
end

function M.restore() give_back(); end

-- meeb Choices' reset puts this back too
function M.reset() if (cfg ~= nil) then cfg.npcitem_x, cfg.npcitem_y = nil, nil; pcall(snap.detach, 'npcitem'); end end

return M;
