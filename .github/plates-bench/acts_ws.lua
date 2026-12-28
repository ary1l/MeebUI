-- weapon skill names at their start: luajit acts_ws.lua <repo>
package.path = arg[1] .. '/?.lua;' .. package.path; local P;
package.preload['modules/action'] = function () return function () return P; end; end; package.preload['modules/dupes'] = function () return { repeated = function () return false; end }; end
local AB = { [169] = 'Black Halo', [168] = 'Hexa Strike', [67 + 512] = 'High Jump', [67] = 'Avalanche Axe' };
AshitaCore = { GetResourceManager = function () return { GetAbilityById = function (_, i) return AB[i] and { Name = { [1] = AB[i] } }; end, GetSpellById = function () end, GetItemById = function () end, GetString = function () return 'Mob Move'; end }; end, GetMemoryManager = function () return { GetParty = function () return { GetMemberServerId = function () return 5; end }; end }; end };
local M = require('modules/acts'); local bad = 0; local function is(v, w) if (not v) then bad = bad + 1; print('FAIL ' .. w); end end
local function pk(c, p, v, m, who) P = { actor = who or 9, category = c, param = p, targets = { { id = 77, results = { { value = v, message = m, miss = 0 } } } } }; M.packet_in({ id = 0x28 }); return M.list[who or 9]; end
local CA = 0x6163;
is(pk(7, CA, 169, 43).name == 'Black Halo', 'named at the start'); local e = pk(3, 169, 22735, 185); is(e.name == 'Black Halo' and e.state == 'ok', 'finish');
is(pk(7, CA, 169, 0).name == 'Weapon skill', 'another message: not guessed'); pk(3, 169, 1, 185);
is(pk(3, 67, 307, 110).name == 'High Jump', 'a jump is a jump');
is(pk(7, CA, 300, 43, 0x1000005).name == 'Mob Move', 'an enemy as before');
for _ = 1, 2 do pk(7, CA, 169, 43); pk(3, 168, 1, 185); end is(pk(7, CA, 169, 43).name == 'Weapon skill', 'wrong twice: no longer trusted'); print(bad == 0 and 'weapon skill names: all right' or bad .. ' wrong');
