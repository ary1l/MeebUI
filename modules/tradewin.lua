--[[
* MeebUI: meeb Trade frame (off by default (dev 12-16), /meebui tradeframe). A meeb frame and title round the
* game's own trade windows while they are open; keys, clicks and every trade step stay the game's (draw only: no packet,
* nothing written to the game).
*
* Sources:
*   windows ...... 'handover' (Item Handover: trade to an NPC), 'trade   ' (Trade: with a player) and its 'gift    '
*                  (the other player's offer, under it; dev's 12-17 probe), labels from
*                  Team-XIUI/XIUIplus native_menu_windows.hpp (GPL-3.0, docs/native-window-ids.md). Both have 8 item
*                  slots, two larger cells and a gil box (ROM/119/51.DAT menu layout, docs/native-window-ids.md).
*   gil box ...... 'money   ' (Gil), open beside the trade window (dev's 12-16 probe: handover 16,48 to 198,142,
*                  money 16,240 to 128,296 at 2560x1080).
*   position ..... U.game_windows: each window's frame as fractions of the screen.
*   partner ...... the current target's name (the game trades with the target).
* Untested in game.
--]]

local imgui = require('imgui');
local settings = require('settings');
local theme = require('modules/theme');
local U     = require('modules/ui');
local DL    = theme.DL;

local M = {};
local cfg = nil;
function M.set_cfg(t) cfg = t; end

local WANT = { ['handover'] = true, ['trade   '] = true, ['gift    '] = true, ['money   '] = true };
-- the game's own lists meeb leaves to the game (keys stay the game's; statwin OTHER, mainwin Trust Ascension 6362e99):
-- the same frame and tab so they don't look plain (dev 12-16: "ended up w that blue native game menu").
-- Labels: XIUI+ native_menu_windows.hpp (docs/native-window-ids.md); fe_main from the dev's 12-15 probe.
-- Probed by dev 12-17 (2560x1080): arealist Search > Area's list (16,690 to 382,778); scresult Search results;
-- comgenre Edit Comment's categories (top right); prty2 member, prty7 alliance: Party's first list
-- (prty1 solo and prty3 leader are meeb lists); levelsyn Party > Level Sync's member pick; miss00 the missions page; quest00 Quests and quest01 its pages;
-- flistmai Friend List, emote the Emote list. Synthesis tskill2 (grid) and cmbhlst (History) by XIUI+'s ids, not probed.
local NATIVE = { ['fe_main '] = 'Trust Ascension', ['fp_cat  '] = 'Alter Ego Points', ['fp_cat2 '] = 'Alter Ego Points',
    ['meritcat'] = 'Merit Points', ['jbpcat  '] = 'Job Points', ['ut_menu '] = 'Unity', ['link6   '] = 'Linkshell',
    ['arealist'] = 'Search Area', ['scresult'] = 'Search Results', ['comgenre'] = 'Comment',
    ['prty2   '] = 'Party', ['prty7   '] = 'Party',   -- prty1 / prty3 / prty8: meeb lists in mainwin since 67b7bed
    ['levelsyn'] = 'Level Sync', ['miss00  '] = 'Missions', ['tskill2 '] = 'Synthesis', ['cmbhlst '] = 'Synthesis History',
    ['quest00 '] = 'Quests', ['quest01 '] = 'Quests', ['flistmai'] = 'Friend List', ['emote   '] = 'Emotes',
    -- by XIUI+'s ids and names alone, not probed (12-17 overnight): the first window of each flow gets the tab
    ['beseige1'] = 'Besieged', ['campsan '] = 'Campaign', ['coloresu'] = 'Colonization', ['blkmain '] = 'Blacklist',
    ['guide00 '] = 'Tutorial', ['faqmain '] = 'Help', ['bankmenu'] = 'Storage', ['post1   '] = 'Delivery',
    ['jobcsel '] = 'Job Selection', ['rmlo1   '] = 'Mog House Layout', ['plnt1   '] = 'Gardening', ['roomlist'] = 'Room List',
    ['auc1    '] = 'Auction', ['guildsho'] = 'Guild Shop', ['automato'] = 'Automaton',
    -- the count box when moving a stack (dev's probe 12-18/20: itemctrl, under meeb's bag lists, game look; dev 12-20)
    ['itemctrl'] = 'Count' };
-- a native list's second window, opening over or under the one with the tab: thinner frame, no tab (it would cover it).
-- link5 the linkshell list and link12 a shell's members (under link6); sccompar / sccomite / sccomls Edit Comment's
-- second lists (over comgenre); Party's second lists prty4 / prty5 (and prty5us/fr/de, Languages)
-- and alarm (Alarm Type); cmbhwin Synthesis History's Options box (XIUI+, not probed); abisortw the Emote list's sort box.
local NATIVE_SUB = { ['link5   '] = true, ['link12  '] = true, ['sccompar'] = true, ['sccomite'] = true, ['sccomls '] = true,
    ['prty4   '] = true, ['prty5   '] = true, ['prty5us '] = true, ['prty5fr '] = true,
    ['prty5de '] = true, ['alarm   '] = true, ['cmbhwin '] = true, ['abisortw'] = true, ['scoption'] = true,   -- scoption: Search results' options box
    -- by XIUI+'s ids alone, not probed (12-17 overnight): the windows that open from the tabbed ones above
    ['merit2  '] = true, ['merit3  '] = true, ['levmerit'] = true, ['merit2ca'] = true, ['levmeri2'] = true,
    ['link1   '] = true, ['link2   '] = true, ['link3   '] = true, ['link4   '] = true, ['link7   '] = true,
    ['link8   '] = true, ['link9   '] = true, ['link10  '] = true, ['link11  '] = true, ['link13  '] = true,
    ['lscswin '] = true, ['beseige2'] = true, ['camparea'] = true, ['friend  '] = true, ['flmes   '] = true,
    ['olstat  '] = true, ['oplev   '] = true, ['msgline '] = true, ['msglist '] = true, ['mes1rcv '] = true,
    ['mes2frnd'] = true, ['blklist '] = true, ['guide01 '] = true, ['evitem01'] = true,
    ['mcr1pall'] = true, ['mcr2pall'] = true, ['mcr1edit'] = true, ['mcr2edit'] = true, ['mcrbedit'] = true,
    ['mcrledit'] = true, ['mcres20 '] = true, ['mcresmn '] = true, ['mcresed '] = true, ['mcrmogc '] = true,
    ['storage '] = true, ['delivery'] = true, ['post2   '] = true, ['rmpost  '] = true, ['mogdoor '] = true,
    ['rmlo2   '] = true, ['rmlo4   '] = true, ['plnt2   '] = true, ['plnt3   '] = true, ['plnt4   '] = true,
    ['plnt5   '] = true, ['plnt6   '] = true, ['auc2    '] = true, ['aucweapo'] = true, ['aucammo '] = true,
    ['aucarmor'] = true, ['aucmagic'] = true, ['aucmater'] = true, ['aucfood '] = true, ['aucmeals'] = true,
    ['aucitem '] = true, ['auclist '] = true, ['auchisto'] = true, ['auc3    '] = true, ['auc4    '] = true,
    ['wepsort '] = true, ['armsort '] = true, ['pupequip'] = true, ['statpup '] = true, ['pupsibor'] = true,
    ['trddummy'] = true };
for k in pairs(NATIVE) do WANT[k] = true; end
for k in pairs(NATIVE_SUB) do WANT[k] = true; end
local out = {};
local V1, V2, V3, V4 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 };
local UV0, UV1 = { 0, 0 }, { 1, 1 };
local TITLE = { ['handover'] = 'Trade', ['trade   '] = 'Trade' };

local function on() return cfg ~= nil and cfg.trade_frame == true; end
local function on_native() return cfg ~= nil and cfg.native_frame == true; end

local function partner()
    local ok, nm = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        local tg = mm:GetTarget();
        local idx = tg:GetTargetIndex(tg:GetIsSubTargetActive());
        if ((idx or 0) == 0) then return nil; end
        return mm:GetEntity():GetName(idx);
    end);
    return (ok and nm ~= nil and nm ~= '') and nm or nil;
end

local function frame(dl, l, t, r, b, col, w)
    local p = theme.px(3);
    V1[1], V1[2], V2[1], V2[2] = l - p, t - p, r + p, b + p;
    DL.AddRect(dl, V1, V2, col, theme.px(5), 0, w);
end

-- the title tab's size: width, height, font size, mascot texture (or nil) and its size, text width, padding
local function tab_size(text)
    local fs = imgui.GetFontSize();
    local tw = imgui.CalcTextSize(text);
    local ih, iw, id = 0, 0, nil;
    local G = package.loaded['modules/gui'];
    if (cfg.menu_mascot ~= false and G ~= nil and G.mascot_tex ~= nil) then
        local okm, a, pw, ph = pcall(G.mascot_tex);
        if (okm and a ~= nil and ph ~= nil and ph > 0) then
            id, ih = a, math.floor(fs * 1.2 + 0.5);
            iw = math.floor(ih * pw / ph + 0.5);
        end
    end
    local pad = theme.px(5);
    local h = math.max(fs, ih) + theme.px(4);
    local w = pad * 2 + tw + ((id ~= nil) and (iw + theme.px(4)) or 0);
    return w, h, fs, id, ih, iw, pad;
end

-- For mainwin's EDGE (placing a game list clear of meeb's menus): the display width of the tab drawn on native window
-- id, or nil when none is drawn.
function M.tab_width(id)
    if (cfg == nil or NATIVE[id] == nil or not on_native()) then return nil; end
    local ok, w = pcall(tab_size, NATIVE[id]);
    return ok and w or nil;
end

local function tab(dl, l, t, b, text, acc)
    local w, h, fs, id, ih, iw, pad = tab_size(text);
    local y0 = t - theme.px(3) - h;
    if (y0 < 0) then y0 = b + theme.px(4); end
    local sw = imgui.GetIO().DisplaySize.x;
    if (l + w > sw) then l = math.max(0, sw - w); end   -- a window at the right edge (comgenre)
    V3[1], V3[2], V4[1], V4[2] = l, y0, l + w, y0 + h;
    local okb, ML = pcall(require, 'modules/menulook');
    DL.AddRectFilled(dl, V3, V4, (okb and ML.bg) and ML.bg() or theme.u32(14, 12, 6, 160), theme.px(4));
    DL.AddRect(dl, V3, V4, acc, theme.px(4), 0, 1);
    local x = l + pad;
    if (id ~= nil) then
        V1[1], V1[2] = x, y0 + math.floor((h - ih) / 2);
        V2[1], V2[2] = x + iw, V1[2] + ih;
        DL.AddImage(dl, id, V1, V2, UV0, UV1, 0xFFFFFFFF);
        x = x + iw + theme.px(4);
    end
    V1[1], V1[2] = x, y0 + math.floor((h - fs) / 2);
    DL.AddText(dl, V1, acc, text);
end

function M.render()
    if (cfg == nil or (not on() and not on_native())) then return; end
    local ok, n = pcall(U.game_windows, WANT, out);
    if (not ok or n == 0) then return; end
    local d = imgui.GetIO().DisplaySize;
    local dl = imgui.GetBackgroundDrawList();
    local P = theme.P.tp_rdy;
    local acc = theme.u32(P[1], P[2], P[3], 220);
    local trade = false;
    for i = 0, n - 1 do
        local o = i * 5;
        local id = out[o + 1];
        local l, t = math.floor(out[o + 2] * d.x), math.floor(out[o + 3] * d.y);
        local r, b = math.ceil(out[o + 4] * d.x), math.ceil(out[o + 5] * d.y);
        if (TITLE[id] and on()) then
            trade = true;
            frame(dl, l, t, r, b, acc, theme.px(2));
            local who = partner();
            tab(dl, l, t, b, TITLE[id] .. ((who ~= nil) and ('  ' .. who) or ''), acc);
        elseif (id == 'gift    ' and on()) then
            -- a player trade's second window, under 'trade   ': the other player's offer (dev's 12-17 probe:
            -- trade 16,48 to 198,142, gift 16,144 to 198,238; XIUI+ label "Gift Items"), framed thinner
            -- no tab: above it sits the trade window's bottom row, below it the gil box
            frame(dl, l, t, r, b, theme.u32(P[1], P[2], P[3], 140), theme.px(1));
        elseif (NATIVE[id] and on_native()) then
            frame(dl, l, t, r, b, acc, theme.px(2));
            tab(dl, l, t, b, NATIVE[id], acc);
        elseif (NATIVE_SUB[id] and on_native()) then
            frame(dl, l, t, r, b, theme.u32(P[1], P[2], P[3], 140), theme.px(1));
        end
    end
    if (trade) then   -- the gil box, while a trade window is open
        for i = 0, n - 1 do
            local o = i * 5;
            if (out[o + 1] == 'money   ') then
                frame(dl, math.floor(out[o + 2] * d.x), math.floor(out[o + 3] * d.y), math.ceil(out[o + 4] * d.x),
                    math.ceil(out[o + 5] * d.y), theme.u32(P[1], P[2], P[3], 140), theme.px(1));
            end
        end
    end
end

function M.command(what)
    if (cfg == nil) then return nil; end
    if (what == 'native') then
        cfg.native_frame = not on_native();
        pcall(settings.save, 'bar');
        return 'meeb frame on the game\'s own lists ' .. (cfg.native_frame and 'on.' or 'off.');
    end
    cfg.trade_frame = not on();
    pcall(settings.save, 'bar');
    return 'meeb Trade frame ' .. (cfg.trade_frame and 'on.' or 'off.');
end

return M;
