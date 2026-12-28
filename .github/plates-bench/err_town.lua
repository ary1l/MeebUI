ZONE = 230;
-- random frames with every setting: nothing may error
dofile('crowd.lua'); math.randomseed(tonumber(os.getenv('SEED') or 1)); local R = math.random; local function one(...) local t = { ... }; return t[R(#t)]; end; package.loaded['modules/ui'].mouse_x = 1; local ui = require('modules/ui'); imgui.IsAnyMouseDown = function () return false; end; ashita = ashita or {}; ashita.time = { get_tick64 = function () return NOW * 1000; end }; AshitaCore.GetResourceManager = function () return { GetString = function (_, _, id) return 'Status ' .. id; end, GetFilePath = function () return ''; end }; end; require('modules/bufftimers').info = function () return 1, 'same'; end
local n = 0;
for round = 1, 130 do
  for i in pairs(E) do E[i] = nil; end DEB = {}; SUB = nil; TARGET = 0; if (R() < 0.5) then NOW = NOW + 20; end SCENES[one('spot', 'diag', 'loose', 'pack')]();
  cfg.party = one("always", "hurt", "hurt", "target", "off"); cfg.look, cfg.icons, cfg.name, cfg.apart, cfg.npcs, cfg.players, cfg.pals = one('small', 'game'), one('beside', 'beside', 'above', 'under'), R() < 0.85, R() < 0.9, one('target', 'all', 'off'), one('group', 'all', 'target', 'off'), one('group', 'all', 'off'); cfg.you, cfg.debuffs, cfg.dist, cfg.pct, cfg.show = R() < 0.9, R() < 0.9, R() < 0.8, R() < 0.8, one('all', 'engaged', 'target'); cfg.max, cfg.mob_bar, cfg.pc_bar = R(20), one('all', 'engaged', 'off', 'target'), one('always', 'hurt', 'target', 'off'); CURCFG.cursor_style, CURCFG.cursor = one('gem', 'flat', 'hollow', 'crystal'), R() < 0.9;
  require('modules/theme').set_panel(one('tinted', 'dark', 'clear', 'framed'), 1);
  for k = 1, R(16) do E[400 + k] = { name = one('Apollyon Eft', 'Aw', ''), kind = one('mob', 'mob', 'mob', 'npc', 'pal'), x = R() * 8 - 4, z = R() * 8 - 1, hp = R(100), sid = 0x1000000 + 400 + k, type = one(0, 1, 2), tall = R() * 5 + 0.3, wide = R() * 4, claim = one(0, 2024, 77) }; end
  for f = 1, 60 do
    if (R() < 0.1) then TARGET = one(0, 401, 402, 1024, 1025, 1027, 1029); end if (R() < 0.05) then SUB = one(403, 1026, 401, 1024); elseif (R() < 0.1) then SUB = nil; end
    for i, e in pairs(E) do if (R() < 0.05) then e.x, e.z = e.x + R() - 0.5, e.z + R() - 0.5; end if (R() < 0.01) then e.hp = R(0, 100); end if (R() < 0.005) then e.gone = not e.gone; end if (R() < 0.03) then DEB[e.sid] = { { one(2, 4, 15, 33), one(13, 40, 128) }, { one(-1, 5, 90), 30 } }; end if (R() < 0.01) then acts.list[e.sid] = { kind = one('ma', 'ws', 'ja', 'item'), name = 'Fire IV', state = one('go', 'ok', 'stop'), t0 = NOW, len = 2, t_end = NOW }; end end
    ui.mouse_x, ui.mouse_y = R(300, 1100), R(200, 700); CAM.yaw, CAM.z = R() * 0.3, -R(4, 25); step(1, one(1 / 60, 1 / 10, 1)); n = n + 1;
  end
end print(n .. ' random frames, no error');
