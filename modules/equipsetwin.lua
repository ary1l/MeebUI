--[[
* MeebUI: meeb Equipment Sets, the game's own equipment sets (Macros > Edit Equip.Set) by name with what is in each. dev
* 12-25: 1.0 should run on meeb menus. Beside the game's set list while that is open (part of the meeb main menu's switch),
* or /mui equipsets. A click wears a set with the game's own /equipset command; the mouse over a set shows its pieces.
* Editing stays the game's (its options menu is modules/optmenus.lua). The game's files are only read, never written.
*
* Sources:
*   the files ..... USER\<your character's id in hex>\es0.dat .. es9.dat beside FFXiMain.dll, 20 sets each: a 0x18 byte
*                   header, then 80 bytes a set: name (16), then 16 slots Main .. Back of 4 bytes: state in bits 0-1 (1 an
*                   item, 2 take the piece off, 0 leave as it is), its bag in bits 2-7, its place there, item id u16.
*                   GordianXI docs/ui/retail-user-files.md (checked on retail files), NaturalGhast/xihq gearsets.lua and
*                   lenonk/vana-client docs/modlog/menus.md agree. The slot layout: atom0s XiPackets equipsetitem.
*                   The dev's /mui listprobe 12-25 (mcresed) shows the same 80 byte records in memory. No code of these is used.
*   /equipset N ... the game's command, 1 to 20 when it came (Square Enix forum, dev1223), 200 now (the projects above).
*   the game writes a file when its list closes or turns a page, so a change shows then.
* Untested in game.
--]]

require('common');
local bit   = require('bit');
local ffi   = require('ffi');
local imgui = require('imgui');
local settings = require('settings');
local theme = require('modules/theme');
local snap  = require('modules/snap');
local ML    = require('modules/menulook');
local U     = require('modules/ui');

local M = {};
local cfg = nil;
function M.set_cfg(t) cfg = t; end

local HEAD, REC, PER = 0x18, 80, 20;
local SLOTS = { 'Main', 'Sub', 'Range', 'Ammo', 'Head', 'Body', 'Hands', 'Legs', 'Feet', 'Neck', 'Waist', 'Ear', 'Ear', 'Ring', 'Ring', 'Back' };

pcall(ffi.cdef, 'void* GetModuleHandleA(const char* name);');
pcall(ffi.cdef, 'uint32_t GetModuleFileNameA(void* module, char* out, uint32_t size);');
local dir = nil;
local function game_dir()
    if (dir == nil) then
        local ok, d = pcall(function ()
            local h = ffi.C.GetModuleHandleA('FFXiMain.dll');
            if (h == nil) then return nil; end
            local b = ffi.new('char[1024]');
            local n = ffi.C.GetModuleFileNameA(h, b, 1024);
            return (n > 0 and n < 1024) and ffi.string(b, n):match('^(.*[\\/])') or nil;
        end);
        dir = (ok and d) or false;
    end
    return dir or nil;
end
M.game_dir = game_dir;

local ITEMS = {};
local function item(id)
    local r = ITEMS[id];
    if (r == nil) then r = AshitaCore:GetResourceManager():GetItemById(id) or false; ITEMS[id] = r; end
    return r or nil;
end

-- One file's sets that hold anything, added to t; false when it isn't a set file. A set with an item in a slot it can't go
-- in doesn't read as we know it, so it is left out.
function M.parse(d, first, t)
    if (d == nil or #d ~= HEAD + REC * PER) then return false; end
    local got, odd = {}, false;
    for k = 0, PER - 1 do
        local o = HEAD + k * REC;
        local s = { n = first + k, name = d:sub(o + 1, o + 16):gsub('%z.*$', ''), slots = {}, count = 0 };
        local any, good, off = false, s.name:find('[%z\1-\31]') == nil, 0;
        for i = 1, 16 do
            local p = o + 16 + (i - 1) * 4;
            local st, id = bit.band(d:byte(p + 1), 3), d:byte(p + 3) + d:byte(p + 4) * 256;
            if (st == 1 and id ~= 0) then
                local r = item(id);
                if (r ~= nil and bit.band(r.Slots or 0, bit.lshift(1, i - 1)) == 0) then good = false; end
                s.slots[i], s.count, any = id, s.count + 1, true;
            elseif (st == 2) then s.slots[i], off, any = 0, off + 1, true; end
        end
        s.off = off;
        if (any and good) then got[#got + 1] = s; elseif (any) then odd = true; end
    end
    for _, s in ipairs(got) do t[#t + 1] = s; end
    return got[1] ~= nil or not odd;
end

function M.read()
    local g = game_dir();
    local ok, id = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0); end);
    if (g == nil or not ok or id == nil or id == 0) then return nil; end
    local t, found = {}, false;
    for f = 0, 9 do
        local fh = io.open(('%sUSER\\%x\\es%d.dat'):format(g, id, f), 'rb');
        if (fh ~= nil) then
            local d = fh:read('*a');
            fh:close();
            if (M.parse(d, f * PER + 1, t)) then found = true; end
        end
    end
    return found and t or nil;
end

local P_OPEN = { true };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoBackground);
local BORDER = ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true;
local WANT, out = { ['mcres20 '] = true }, {};
local by_cmd, moved, last = false, false, nil;
local cache = { at = -10 };

local function draw(sets)
    local d = imgui.GetIO().DisplaySize;
    imgui.SetNextWindowPos({ tonumber(cfg.equipsetw_x) or math.floor(d.x * 0.3), tonumber(cfg.equipsetw_y) or math.floor(d.y * 0.15) }, ImGuiCond_Always);
    snap.pre('equipsetw', true);
    local fp = theme.font_push((tonumber(cfg.main_fs) or 100) / 100);
    if (imgui.Begin('##meebui_equipsets', P_OPEN, FLAGS)) then
        snap.post('equipsetw', snap.all);
        snap.grab('equipsetw');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('equipsetw')) then cfg.equipsetw_x, cfg.equipsetw_y, moved = wx, wy, true;
        elseif (moved) then moved = false; pcall(settings.save, 'bar'); end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        ML.title('Equipment Sets');
        local w = theme.px(360);
        if (sets[1] == nil) then ML.soft('No set has anything in it yet.'); end
        if (sets[1] ~= nil) then
            ML.child_push();
            imgui.BeginChild('##meebui_eqs_rows', { w, imgui.GetTextLineHeightWithSpacing() * (math.min(#sets, 12) + 1) }, BORDER);
            ML.child_pop();
            local x0, cw = imgui.GetCursorPosX(), imgui.GetContentRegionAvail();
            local nw = (imgui.CalcTextSize('200') or 0) + theme.px(10);
            local lit = last;   -- the set whose pieces show below
            local has = false;
            for _, s in ipairs(sets) do if (s.n == lit) then has = true; end end
            if (not has) then lit = sets[1].n; end
            for i, s in ipairs(sets) do
                local side = (s.count == 0) and ('takes off ' .. s.off) or (s.count .. ((s.count == 1) and ' piece' or ' pieces'));
                local sw = (imgui.CalcTextSize(side) or 0) + theme.px(6);
                ML.soft(tostring(s.n)); imgui.SameLine(x0 + nw);
                ML.sel_push();
                ML.lit(lit == s.n, false, cw - nw);
                local hit = ML.selectable(((s.name ~= '') and s.name or ('Set ' .. s.n)) .. '##eqs' .. s.n, lit == s.n, 0, { cw - nw - sw, 0 });
                ML.sel_pop();
                if (imgui.IsItemHovered()) then last = s.n; end
                if (hit and not snap.all) then AshitaCore:GetChatManager():QueueCommand(1, '/equipset ' .. s.n); end
                imgui.SameLine(x0 + cw - sw + theme.px(6)); imgui.TextColored(ML.ink(ML.SOFT), side);
            end
            imgui.EndChild();
            local cur = nil;
            for _, s in ipairs(sets) do if (s.n == last) then cur = s; end end
            cur = cur or sets[1];
            -- its pieces, two columns of eight; an empty slot keeps its line, so the window keeps its size
            imgui.TextColored(ML.accent(), (cur.name ~= '') and cur.name or ('Set ' .. cur.n));
            local y0, bx = imgui.GetCursorPosY(), imgui.GetCursorPosX();
            local lw = (imgui.CalcTextSize('Range') or 0) + theme.px(8);
            local names, col = {}, 0;
            for i = 1, 16 do
                local v = cur.slots[i];
                names[i] = (v == nil) and '-' or (v == 0) and '(taken off)' or ((item(v) ~= nil and item(v).Name[1]) or ('#' .. v));
                if (i <= 8) then col = math.max(col, imgui.CalcTextSize(names[i]) or 0); end
            end
            col = math.max(math.floor(w / 2), lw + col + theme.px(16));
            for i = 1, 8 do
                for c = 0, 1 do
                    local k = i + c * 8;
                    if (c == 1) then imgui.SameLine(bx + col); end
                    ML.soft(SLOTS[k]); imgui.SameLine(bx + c * col + lw);
                    if (cur.slots[k] == nil) then imgui.TextDisabled(names[k]); else imgui.TextColored(ML.text(), names[k]); end
                end
            end
            ML.soft('Click a set to wear it.');
        end
        if (by_cmd and ML.close('##meebui_eqs_x')) then by_cmd = false; end
        local okf, f = pcall(U.focus_id);
        if (okf and WANT[f]) then ML.back(f); end   -- right click: back, as Escape
    end
    imgui.End();
    theme.font_pop(fp);
end

function M.render()
    if (cfg == nil) then return; end
    local show = by_cmd;
    if (not show and cfg.main_replace == true) then
        local ok, n = pcall(U.game_windows, WANT, out, false, true);
        show = ok and (n or 0) > 0;
    end
    if (not show) then cache.at = -10; return; end
    local now = os.clock();
    if (now - cache.at > 2) then cache.at, cache.t = now, M.read(); end
    if (cache.t ~= nil) then draw(cache.t); end
end

function M.command(arg)
    if (cfg == nil) then return nil; end
    if (arg == 'reset') then
        cfg.equipsetw_x, cfg.equipsetw_y = nil, nil;
        pcall(snap.detach, 'equipsetw'); pcall(settings.save, 'bar');
        return 'meeb Equipment Sets: back where it opens.';
    end
    by_cmd = not by_cmd;
    cache.at = -10;
    if (by_cmd and M.read() == nil) then
        by_cmd = false;
        return 'meeb Equipment Sets: no saved sets found for this character. Make one in Menu > Macros > Edit Equip.Set.';
    end
    return nil;
end

return M;
