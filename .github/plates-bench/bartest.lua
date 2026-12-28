-- bar.lua's M.render with everything it reads stubbed: the panel steps back while plates.shows, the skillchain window stays
package.path = arg[1] .. '/?.lua;' .. package.path;
local function auto(t) return setmetatable(t or {}, { __index = function (s, k) local f = function () return 0 end; rawset(s, k, f); return f; end }); end
table.clear = function (t) for k in pairs(t) do t[k] = nil; end end
T = function (t) return t; end string.fmt = string.format;
setmetatable(_G, { __index = function (_, k) if (type(k) == 'string' and k:match('^ImGui')) then return 0; end end });
local OPEN = {};
package.loaded.common = true; package.loaded.settings = auto{ save = function () end, load = function (d) return d; end };
local dl = setmetatable({}, { __index = function () return function () end; end });
package.loaded.imgui = auto{ Begin = function (n) OPEN[#OPEN + 1] = n; return true; end, GetWindowDrawList = function () return dl; end, GetBackgroundDrawList = function () return dl; end, GetForegroundDrawList = function () return dl; end,
  GetIO = function () return { DisplaySize = { x = 1920, y = 1080 }, MouseWheel = 0 }; end, GetStyle = function () return { WindowPadding = { x = 4, y = 4 }, ItemSpacing = { x = 4, y = 4 }, FramePadding = { x = 4, y = 4 }, FontSizeBase = 15 }; end,
  CalcTextSize = function (s) return #tostring(s) * 7, 15; end, GetFontSize = function () return 15; end, GetWindowPos = function () return 100, 100; end, GetWindowSize = function () return 300, 40; end, GetCursorScreenPos = function () return 100, 100; end, GetMousePos = function () return 0, 0; end,
  IsMouseDown = function () return false; end, IsWindowHovered = function () return false; end, IsMouseClicked = function () return false; end, IsKeyDown = function () return false; end, IsItemHovered = function () return false; end, InvisibleButton = function () return false; end };
local SHOWS, PROP = false, nil;
package.loaded['modules/plates'] = { shows = function () return SHOWS; end, on = function () return true; end, away = function () return true; end, mark_box = function () end };
package.loaded['modules/mobmarks'] = auto{ sc = function () if (PROP) then return PROP, 2, 5; end end, ELEMENTS = {}, WINDOW = 8, th = function () end };
ashita = { memory = auto(), events = auto(), interface_version = 4.3, time = auto(), fs = auto(), bits = auto() }; addon = { path = '/tmp/' };
local ent = auto{ GetName = function () return 'Apollyon Slime'; end, GetHPPercent = function () return 80; end, GetServerId = function () return 0x1000001; end, GetSpawnFlags = function () return 0x10; end, GetDistance = function () return 9; end, GetRawEntity = function () return 1; end, GetRenderFlags0 = function () return 0x200; end };
local TI = 300;
local mm = auto{ GetEntity = function () return ent; end, GetTarget = function () return auto{ GetTargetIndex = function (_, n) return n == 0 and TI or 0; end }; end, GetParty = function () return auto(); end, GetPlayer = function () return auto{ GetLoginStatus = function () return 2; end, GetBuffs = function () return {}; end }; end, GetRecast = function () return auto(); end, GetInventory = function () return auto(); end, GetCastBar = function () return auto(); end };
AshitaCore = auto{ GetMemoryManager = function () return mm; end, GetResourceManager = function () return auto{ GetString = function () return ''; end, GetSpellById = function () end, GetAbilityById = function () end }; end, GetInstallPath = function () return '/tmp/'; end, GetChatManager = function () return auto(); end };
local req = require;
local soft = {}; for _, m in ipairs({ 'crumb', 'snap', 'ui', 'party', 'timers', 'mobdebuff', 'statusicon', 'absorb', 'sheol', 'fontpick', 'acts', 'actbar', 'hotbar', 'gui', 'widgets', 'chatlog', 'report', 'confirm', 'mobpick', 'textload', 'buffinfo', 'level', 'moblevel', 'focus', 'menulook' }) do soft['modules/' .. m] = true; end
require = function (m) if (package.loaded[m] == nil and (soft[m] or not pcall(req, m))) then package.loaded[m] = auto{ dragging = function () return false; end, pin = function () end, all = false }; end return package.loaded[m]; end
local bar = req('modules/bar');
package.loaded['modules/timers'] = auto{ self_buffs = function () end, self_debuffs = function () end, self_recasts = function () end };
print('loaded');
local d = bar.defaults or {}; d.show_sheol = false; d.show_absorb = false; d.timers_on = false; d.self_debuffs = false; local ok, err = pcall(bar.set_cfg, d); print('set_cfg', ok, err);
pcall(bar.init);
local clk = os.clock; local off = 0; os.clock = function () return clk() + off; end
local function go(what) off = off + 1; OPEN = {}; local ok, err = pcall(bar.render, false, false); print(what, ok, err or '', table.concat(OPEN, ' ')); end
for k = 1, 3 do go('plain'); end
d.bar_offplate = true; go('option on, no plate in view'); SHOWS = true; go('plate in view'); PROP = 'Fusion'; go('plate in view, skillchain'); d.stack = 'down'; go('the same, stacked down'); SHOWS = false; go('plate gone');
