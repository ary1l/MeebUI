-- the plate's hover box beside the party list's, in the dev's colours (dark navy, dark teal border)
local NAMES = { [10] = 'stun', [130] = 'choke', [2] = 'sleep', [15] = 'doom', [44] = 'mighty strikes', [144] = 'Max HP down' };
AshitaCore.GetResourceManager = function () return { GetString = function (_, _, id) return NAMES[id] or ('status ' .. id); end, GetFilePath = function () return ''; end }; end; ashita = ashita or {}; ashita.time = { get_tick64 = function () return NOW * 1000; end };
dofile('pull.lua'); local th = require('modules/theme'); th.set_ui_scale(1.25); BASE, FONT = 17, 17; th.menu_border = th.u32(16, 44, 62, 255); th.panel_border_w = 2; th.panel_round = 6;
package.preload['modules/menulook'] = function () return { bg = function () return th.u32(20, 20, 44, 215); end }; end
require('modules/clock').now = function () return NOW; end; local ui = require('modules/ui'); imgui.IsAnyMouseDown = function () return false; end; imgui.GetForegroundDrawList = imgui.GetBackgroundDrawList;
pull(6); TARGET = 0; DEB[E[SELF].sid] = { { 10, 130, 144 }, { 6, 60, 60 } }; DEB[E[403].sid] = { { 2, 44 }, { 47, 30 } }; step(120);
local HB = require('modules/hoverbox');
local function at(id) REC, CMDS = true, {}; step(1); REC = false; for _, c in ipairs(CMDS) do if (c[1] == 'I' and c[6] == id) then return c; end end end
local function pic(id, tag) ui.mouse_x, ui.mouse_y = 5, 5; step(60); local c = at(id); ui.mouse_x, ui.mouse_y = (c[2] + c[4]) / 2, (c[3] + c[5]) / 2; NOW = NOW + 0.01; step(3); shot(tag); end
pic(10, 'own'); pic(2, 'mob');
local pr = plates.render; plates.render = function (r) pr(r); HB.tick(); HB.set({ gdi = nil, font = '', px = function (s) return s; end }); HB.start(1.25, false); HB.line(); HB.left('Stun', 10, 0xFFFFFFFF); HB.left(' (#10)', 10, 0xFFA0A0B0); HB.line(); HB.left('0:06 left', 10, 0xFFFFB050);
    HB.show({ nHit = 0, nBuf = 1, BX = { 700 }, BY = { 300 }, BS = { 20 }, BM = { 1 }, HX = {}, HY = {}, HW = {}, HH = {}, rows = setmetatable({}, { __index = function () return nil; end }) }, nil, 1, 'x'); end
ui.mouse_x, ui.mouse_y = 5, 5; step(60); shot('party');
