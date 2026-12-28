--[[
* MeebUI: lift the game's menus above meebChat (alpha builds only, off by default, /meebui lift).
*
* The game stacks its menus and prompts (NPC choices, shop prompts, spell lists...) just above its own chat log. With
* meebChat in the log's place, a menu in the bottom half of the screen that reaches into meebChat's window (in the
* same columns) is moved up to just above it; menus resting on one another move together (one lift for all). Each
* goes back where the game had it when it closes, when meebChat goes away, when this is switched off, or on unload.
* Keys, pad and clicks stay the game's: only the place changes.
* The chat mode menu (Say, Tell, Party...: Commands > Chat) goes above meebChat with this off too: it is what meebChat's
* typing bar follows, and it opens right where the log was, so meebChat always covered it (dev's shot 12-28).
*
* Sources:
*   idea .......... XIUI+ "Keep menus above chat" (Team-XIUI/XIUIplus, GPL-3.0: src/host/native_menu_controller.cpp
*                   UpdateChatShifts; docs/reference/game-hud.md). This is a simpler one-lift version.
*   moving ........ modules/ui.lua game_window_move: the game's own move function, as XIUI+ calls it.
*   left alone .... the HUD and chat windows (XIUI+'s list in native_menu_controller.cpp Excluded), the Equipment and
*                   Inspect windows (their 10 numbers keep their own coordinates: XIUI+ moves them by hand, MeebUI
*                   doesn't yet) and the main menu (the meeb main menu's move test has it).
*   meebChat ...... modules/goomchat.lua M.rect(): its lowest window, in screen pixels.
* Untested in game. meebChat's stacked windows: all of them in the bottom half that share columns (M.rects).
--]]

require('common');
local imgui = require('imgui');
local settings = require('settings');
local U = require('modules/ui');

local M = {};

local SKIP = {
    ['logwindo'] = true, ['logwin2 '] = true, ['log1win '] = true, ['log2win '] = true, ['inline  '] = true,
    ['fulllog '] = true, ['gaugewin'] = true, ['partywin'] = true, ['targetwi'] = true, ['casttime'] = true,
    ['buff    '] = true, ['netstat '] = true, ['titlewin'] = true, ['helpwind'] = true,
    ['equip   '] = true, ['inspect '] = true, ['menuwind'] = true, ['socialme'] = true,
};

local ALWAYS = { ['chatctrl'] = true };   -- moved with the option off too

local cfg = nil;
local chat = nil;         -- modules/goomchat, set by meebui.lua (M.set_chat)
local moved = {};         -- moved[win] = { x, y (the game's place), ay (where we put it) }
local seen, open = {}, {};
local last = 0;

-- Puts every window we moved back where the game had it (only while it is still a node of the game's list).
local function restore_all()
    for win, m in pairs(moved) do pcall(U.game_window_move, win, m.x, m.y); end
    moved = {};
end

function M.render()
    if (cfg == nil) then return; end
    local now = os.clock();
    if (now - last < 0.05 and now >= last) then return; end
    last = now;
    local all = cfg.lift_menus == true;
    local okc, cx, cy, cw, ch = false, nil, nil, nil, nil;
    if (chat ~= nil and chat.rect ~= nil) then okc, cx, cy, cw, ch = pcall(chat.rect); end
    local okr, rw, rh = pcall(U.game_ref);
    local d = imgui.GetIO().DisplaySize;
    if (not okc or cx == nil or not okr or rw == nil or rw <= 0 or rh <= 0 or d.x <= 0 or d.y <= 0) then
        if (next(moved) ~= nil) then restore_all(); end
        return;
    end
    local sx, sy = rw / d.x, rh / d.y;
    local cl, cr, ct = cx * sx, (cx + cw) * sx, cy * sy;
    if ((cy + ch) * sy <= rh * 0.5) then   -- meebChat in the top half: nothing to lift
        if (next(moved) ~= nil) then restore_all(); end
        return;
    end
    -- meebChat's other windows stacked on the lowest one (a tester 12-17: two chats stacked; a menu lifted above the
    -- lowest landed behind the one above it): their columns and tops count too, while they reach the bottom half
    if (chat.rects ~= nil) then
        local okr2, rs = pcall(chat.rects);
        if (okr2 and type(rs) == 'table') then
            for _, r in ipairs(rs) do
                local l2, r2, t2, b2 = r[1] * sx, (r[1] + r[3]) * sx, r[2] * sy, (r[2] + r[4]) * sy;
                if (b2 > rh * 0.5 and r2 > cl and l2 < cr) then
                    cl, cr, ct = math.min(cl, l2), math.max(cr, r2), math.min(ct, t2);
                end
            end
        end
    end

    -- the open windows, each with its frame where the game had it (undoing our own lift)
    for k in pairs(seen) do seen[k] = nil; end
    for k in pairs(open) do open[k] = nil; end
    local lift, keep = 0, {};
    U.each_window(function (win, id, closed)
        seen[win] = true;
        if (closed or SKIP[id] or not (all or ALWAYS[id])) then return; end
        local okf, ok2, l, t, r, b = pcall(U.game_window_frame, win);
        local okp, px, py = pcall(U.game_window_pos, win);
        if (not okf or not ok2 or r <= l or b <= t or not okp or px == nil) then return; end
        local m = moved[win];
        if (m ~= nil and py ~= m.ay) then   -- the game put it somewhere new: that's its place now
            m.x, m.y = px, py;
            if (m.at == nil or now - m.at > 1) then m.at, m.n = now, 0; end
            m.n = m.n + 1;
            if (m.n > 5) then m.stop = true; end   -- (it puts it back every time: left there, or it would flicker)
        end
        if (m ~= nil and m.stop) then m.ay = py; keep[win] = true; return; end
        local dy = (m ~= nil) and (m.y - py) or 0;
        t, b = t + dy, b + dy;
        if (b <= rh * 0.5 or r <= cl or l >= cr) then return; end
        open[#open + 1] = { win = win, x = (m ~= nil) and m.x or px, y = (m ~= nil) and m.y or py, top = t };
        if (b + 2 - ct > lift) then lift = b + 2 - ct; end
    end);

    -- gone from the list: never touched again (it may be freed); closed or no longer in meebChat's way: put back
    for win, m in pairs(moved) do
        if (not seen[win]) then moved[win] = nil; end
    end
    if (lift > 0) then
        for _, w in ipairs(open) do
            local shift = math.min(math.ceil(lift), math.max(0, w.top));   -- never above the screen's top
            if (shift > 0) then
                keep[w.win] = true;
                local m = moved[w.win];
                local ay = w.y - shift;
                if (m == nil or m.ay ~= ay) then
                    local okm, did = pcall(U.game_window_move, w.win, w.x, ay);
                    if (okm and did) then moved[w.win] = { x = w.x, y = w.y, ay = ay }; end
                end
            end
        end
    end
    for win, m in pairs(moved) do
        if (not keep[win]) then pcall(U.game_window_move, win, m.x, m.y); moved[win] = nil; end
    end
end

function M.restore() restore_all(); end
function M.set_cfg(t) cfg = t; end
function M.set_chat(c) chat = c; end

function M.command(arg)
    if (cfg == nil) then return nil; end
    cfg.lift_menus = (cfg.lift_menus ~= true);
    if (not cfg.lift_menus) then restore_all(); end   -- (the chat mode menu goes up again at the next look)
    pcall(settings.save, 'bar');
    return 'Game menus above meebChat ' .. (cfg.lift_menus and 'on: the game\'s menus that meebChat covers move up above it.' or 'off.');
end

return M;
