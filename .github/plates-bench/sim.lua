-- plates bench: modules/plates.lua run outside the game. luajit sim.lua <repo> <scene.lua> <out.txt>
local repo, scene, out = arg[1], arg[2], arg[3];
package.path = repo .. '/?.lua;' .. package.path;
W, H = 1417, 990;
NOW = 100;
local realclock = os.clock;
os.clock = function () return NOW; end
table.unpack = unpack;
T = function (t) return t; end
package.preload['common'] = function () return true; end
-- glyph widths per px size, from metrics.lua (made by render.py)
local MET = dofile((arg[0]:match('^(.*)/') or '.') .. '/metrics.lua');
FONT, STACK, BASE = 15, {}, 15;
CMDS, REC, CALLS = {}, false, {};
local function cmd(k, ...) CALLS[k] = (CALLS[k] or 0) + 1; if (REC) then CMDS[#CMDS + 1] = { k, ... }; end end
local bgdl = {
    AddRectFilled = function (dl, a, b, c, r) cmd('RF', a[1], a[2], b[1], b[2], c, r or 0); end,
    AddRect = function (dl, a, b, c, r, f, th) cmd('R', a[1], a[2], b[1], b[2], c, r or 0, th or 1); end,
    AddText = function (dl, p, c, s) cmd('T', p[1], p[2], c, FONT, s); end,
    AddImage = function (dl, ptr, a, b) cmd('I', a[1], a[2], b[1], b[2], ptr); end,
    AddTriangleFilled = function (dl, a, b, c, col) cmd('TR', a[1], a[2], b[1], b[2], c[1], c[2], col); end,
    AddCircleFilled = function (dl, a, r, col) cmd('C', a[1], a[2], r, col); end,
    PathClear = function () PTH = {}; cmd('PQ'); end, PathLineTo = function (dl, a) PTH[#PTH + 1] = a[1]; PTH[#PTH + 1] = a[2]; cmd('PQ'); end, PathFillConvex = function (dl, c) cmd('P', c, unpack(PTH)); end,
    AddLine = function () cmd('L'); end,
    PushClipRect = function (dl, a, b) cmd('PC', a[1], a[2], b[1], b[2]); end, PopClipRect = function () cmd('QC'); end,
};
imgui = {
    CalcTextSize = function (s) local w = 0; for i = 1, #s do w = w + (MET[s:byte(i)] or 0.6); end return w * FONT, FONT; end,
    GetFontSize = function () return FONT; end,
    GetStyle = function () return { FontSizeBase = BASE }; end,
    GetFont = function () return 1; end,
    PushFont = function (f, s) STACK[#STACK + 1] = FONT; FONT = s; cmd('PF'); end,
    PopFont = function () FONT = table.remove(STACK); end,
    GetIO = function () return { DisplaySize = { x = W, y = H } }; end,
    ColorConvertFloat4ToU32 = function (c) local f = function (v) return math.floor(v * 255 + 0.5); end return f(c[1]) + f(c[2]) * 256 + f(c[3]) * 65536 + f(c[4] or 1) * 16777216; end,
    GetFrameCount = function () return FRAME; end,
    GetBackgroundDrawList = function () return bgdl; end, GetForegroundDrawList = function () return bgdl; end,
};
imgui.GetColorU32 = imgui.ColorConvertFloat4ToU32;
package.preload['imgui'] = function () return setmetatable(imgui, { __index = function (_, k) return function () end; end }); end
package.preload['settings'] = function () return { save = function () end }; end
local quiet = setmetatable({}, { __index = function () return function () end; end });
package.preload['modules/crumb'] = function () return quiet; end
package.preload['modules/clock'] = function () return { now = realclock }; end
package.preload['modules/widgets'] = function () return quiet; end
GW = {};   -- game windows, screen fractions { id, l, t, r, b }
package.preload['modules/ui'] = function () return { event = function () return false; end, game_windows = function (_, o)
    for k, w in ipairs(GW) do for j = 1, 5 do o[(k - 1) * 5 + j] = w[j]; end end return #GW; end }; end
package.preload['modules/snap'] = function () return { cuts = function (o) for k, w in ipairs(MW) do for j = 1, 4 do o[(k - 1) * 4 + j] = w[j]; end end return #MW; end }; end
MW = {};   -- MeebUI windows, fractions { x, y, w, h }
OURS = {};
DEB = {};  -- sid -> ids, times
package.preload['modules/mobdebuff'] = function () return { others = {}, follow = false, IS_SLEEP = { [2] = true, [19] = true, [193] = true }, ours = function (sid) return OURS[sid] == true; end, GetActiveDebuffs = function (sid) local d = DEB[sid]; if (d) then return d[1], d[2], d[3] or {}; end end }; end
package.preload['modules/party'] = function () return { raw_buffs = function (sid) local d = DEB[sid]; return d and d[1] or {}; end }; end
MYSECS = nil;
package.preload['modules/bufftimers'] = function () return { readSelf = function (ids, secs) local d = DEB[E[SELF] and E[SELF].sid]; local n = 0; if (d and d[1]) then for k, v in ipairs(d[1]) do n = n + 1; ids[k], secs[k] = v, d[2] and d[2][k] or -1; end end for i = #ids, n + 1, -1 do ids[i], secs[i] = nil, nil; end return n; end }; end
package.preload['modules/statusicon'] = function () return { have = function () return true; end, get = function (id) return { ptr = id }; end }; end
package.preload['modules/action'] = function () return function () end; end
package.preload['modules/dupes'] = function () return { repeated = function () return false; end }; end

-- world: E[i] = { name, kind, x, z, hp, sid, tall, own (pet index), claim }
E, TARGET, JOB = {}, 0, 19;
CAM = { x = 0, y = 6, z = -14, yaw = 0, pitch = 0.32, f = 1.25 };
local function proj(x, y, z)
    local dx, dy, dz = x - CAM.x, y - CAM.y, z - CAM.z;
    local cy, sy = math.cos(CAM.yaw), math.sin(CAM.yaw);
    local rx, rz = dx * cy - dz * sy, dx * sy + dz * cy;
    local cp, sp = math.cos(CAM.pitch), math.sin(CAM.pitch);
    local ry, d = dy * cp + rz * sp, rz * cp - dy * sp;
    if (d < 0.5) then return nil; end
    return W / 2 + rx / d * CAM.f * H / 2 * 1, H / 2 - ry / d * CAM.f * H / 2, d, CAM.f * H / 2 / d;
end
PROJ = proj;
local flags2 = {}; FLAGS2 = flags2;
local ent = {};
local function g(k, d) return function (_, i) local e = E[i]; if (e == nil) then return d; end local v = e[k]; if (v == nil) then return d; end return v; end; end
ent.GetRenderFlags0 = function (_, i) return (E[i] and not E[i].gone) and 0x200 or 0; end
BAZ, LSH, NCALL = {}, {}, 0;
ent.GetRenderFlags2 = function (_, i) return (flags2[i] or 0) + (BAZ[i] and 0x200 or 0); end
ent.GetRenderFlags1 = function (_, i) return LSH[i] and 0x8000800 or 0x800; end
ent.GetLinkshellColor = function (_, i) return LSH[i] or 0; end
ent.SetRenderFlags2 = function (_, i, v) flags2[i] = bit.band(v, 0xFFFFFDFF); assert(not BAZ[i] or bit.band(v, 0x200) ~= 0, 'the bazaar bit is the game\'s'); end
ent.GetSpawnFlags = function (_, i) local e = E[i]; return e and ((e.kind == 'pc') and 1 or ((e.kind == 'mob') and 0x10 or 2)) or 0; end
ent.GetServerId = g('sid', 0); ent.GetHPPercent = g('hp', 0); ent.GetName = g('name', '');
ent.GetPetTargetIndex = g('pet', 0); ent.GetFellowTargetIndex = g('fel', 0); ent.GetTrustOwnerTargetIndex = g('owner', 0);
ent.GetClaimStatus = g('claim', 0); ent.GetStatus = g('status', 0); ent.GetType = g('type', 0);
ent.GetDistance = function (_, i) local e, m = E[i], E[SELF]; if (e == nil) then return 9999; end return (e.x - m.x) ^ 2 + (e.z - m.z) ^ 2; end
ZONE = 289;
local party = { GetMemberZone = function () return ZONE; end, GetMemberTargetIndex = function (_, m) return PARTY[m + 1] or 0; end, GetMemberIsActive = function (_, m) return PARTY[m + 1] and 1 or 0; end,
    GetMemberServerId = function (_, m) local i = PARTY[m + 1]; return i and E[i] and E[i].sid or 0; end };
local mm = { GetEntity = function () return ent; end, GetParty = function () return party; end,
    GetPlayer = function () return { GetIsZoning = function () return 0; end, GetMainJob = function () return JOB; end }; end,
    GetTarget = function () return { GetIsSubTargetActive = function () return SUB and 1 or 0; end, GetSubTargetFlags = function () return 0; end, GetTargetIndex = function (_, n) return (SUB and n == 0) and SUB or TARGET; end }; end };
AshitaCore = { GetMemoryManager = function () return mm; end, GetInstallPath = function () return ''; end,
    GetPluginManager = function () return { IsLoaded = function () return true; end }; end,
    GetResourceManager = function () return { GetFilePath = function () return (FFXI or 'ffxi') .. '\\ROM\\1\\1.DAT\0junk'; end }; end };
-- pictures made in Lua: d3d8 textures kept as bytes, one file each in out/tex<id>.raw
local ffi = require('ffi');
ffi.cdef[[enum { D3DFMT_A8R8G8B8 = 21, D3DPOOL_MANAGED = 1, S_OK = 0 };]]
TEXN, TEXS = 0, {};
local dev = { CreateTexture = function (_, w, h) TEXN = TEXN + 1; local t = { id = 100000 + TEXN, w = w, h = h, buf = ffi.new('uint8_t[?]', w * h * 4) };
    t.LockRect = function () return 0, { Pitch = w * 4, pBits = t.buf }; end; t.UnlockRect = function () local f = io.open('out/tex' .. t.id .. '.raw', 'wb'); f:write(ffi.string(ffi.new('uint32_t[2]', w, h), 8), ffi.string(t.buf, w * h * 4)); f:close(); end
    TEXS[t.id] = t; return 0, t; end };
package.preload['d3d8'] = function () return { get_device = function () return dev; end, gc_safe_release = function (t) return t; end }; end
local cast = ffi.cast; ffi.cast = function (t, v) if (type(v) == 'table') then return v.id; end return cast(t, v); end
local iopen = io.open; io.open = function (p, m) return iopen((p:gsub('\\', '/')), m); end
package.preload['modules/minimap'] = function () return { pivot_path = function () end }; end
CURC, CURS = { 76, 156, 255 }, { 180, 156, 255 }; HID = {};
RING = { cursor_rgb = function (sub) return sub and CURS or CURC; end, cursor_hide = function (i, w) HID[w] = { i, NOW }; end, ui_blocks = function () return false; end, head_begin = function () return W, H; end, cursor_h = function () return 0; end, cursor_room = function (i, px) CURSOR = i and { i, px } or nil; end,
    size_of = function (_, i) local e = E[i]; return e.tall or 1.9, e.wide or 1, e.tall or 1.9, e.tall or 1.9; end,
    head_at = function (_, i, grown, seat) local e = E[i]; if (e == nil) then return nil; end if (e.name_h) then return proj(e.x, e.name_h * (grown or 1) + (seat or 0), e.z); end return proj(e.x, (e.tall or 1.9) + 0.25 + (seat or 0), e.z); end,
    person = function (_, i) local e = E[i]; if (e.head_h) then return e.size or 1, e.head_h * (e.size or 1), e.seat or 0, nil; end return nil; end,
    body_at = function (_, i, t) local e = E[i]; if (e == nil) then return nil; end local a, b = proj(e.x, 0, e.z); local c, d = proj(e.x, t, e.z); return a, b, c, d; end,
    top_at = function (_, i, t) local e = E[i]; local _, y = proj(e.x, t, e.z); return y; end };
package.preload['modules/ring'] = function () return RING; end
-- the target cursor's own code out of modules/ring.lua (its shapes and cursor_ui), run on the bench's draw list
CURCFG = { cursor = true, cursor_color = 'mp', cursor_sub = 'tp_rdy', cursor_size = 1, cursor_style = 'gem', cursor_spin = true };
do
    local f = io.open(repo .. '/modules/ring.lua', 'r'); local all = f:read('*a'); f:close();
    local a, b = all:find('M.CURSOR_COLORS = {', 1, true), all:find('local function draw_cursor(index, key, raise)', 1, true);
    if (all:find('function M.cursor_ui', 1, true)) then
        local head = [[local M, cfg, theme, C = {}, CURCFG, require('modules/theme'), {}; local ffi = require('ffi'); local tr = { count = 0 }; local VB = ffi.new('float[8000]'); local VF = VB; local VU = ffi.cast('uint32_t *', VB);
            local TWO_PI = math.pi * 2; local COLOR_MOB, COLOR_PC, COLOR_NPC = 0xFFFF0000, 0xFF0000FF, 0xFF00FF00; local function faction_color() return COLOR_MOB; end local function room() end
            local function vert(x, y, z, rhw, color) local i = tr.count * 5; VF[i], VF[i + 1] = x, y; VU[i + 4] = color; tr.count = tr.count + 1; end ]];
        local R = assert(loadstring(head .. all:sub(a, b - 1) .. ' return M;', '=cursor'))();
        RING.cursor_size, RING.cursor_ui = R.cursor_size, function (dl, cx, foot, w, e, i) CURUI = { cx, foot, w, i, NOW }; R.cursor_ui(dl, cx, foot, w, e, i); RING.cursor_hide(i, w); end;
    end
end
plates = require('modules/plates');
acts = require('modules/acts');
cfg = {}; for k, v in pairs(plates.defaults) do cfg[k] = v; end
cfg.on, cfg.dist = true, true;
if (cfg.party ~= nil) then cfg.party = PARTY or "always"; end cfg.rev = 4;
plates.set_cfg(cfg);
FRAME = 0;
function step(n, dt, f)
    for k = 1, n do FRAME, NOW = FRAME + 1, NOW + (dt or 1 / 60); if (f) then f(k); end plates.scene(); plates.render(RING); end
end
function shot(tag)
    REC, CMDS = true, {}; step(1); REC = false;
    local h = io.open(out .. '.' .. tag .. '.txt', 'w');
    for i, e in pairs(E) do   -- stand-in bodies
        if (not e.gone) then
            local x, y, d, k = proj(e.x, 0, e.z); local _, y2 = proj(e.x, e.tall or 1.9, e.z);
            if (x) then h:write(('B\t%.1f\t%.1f\t%.1f\t%.1f\t%s\n'):format(x - (e.wide or 0.8) * k * 0.35, y2, x + (e.wide or 0.8) * k * 0.35, y, e.kind)); end
        end
    end
    if (cfg.name == false) then   -- stand-ins for the game's names (22 px letters, 0.48 of that a letter, as plates.lua reckons)
        for i, e in pairs(E) do local x, y, d, k = PROJ(e.x, (e.tall or 1.9) + 0.25, e.z); if (x) then local lk = math.max(0.15, math.min(1, 12 / d)); local px = 22 * lk;
            local b = (e.kind == 'pc') and (y + 0.22 * k + px * 0.45) or (y + 5.5 * H / 1080 + px); local w = #e.name * px * 0.48;
            for _, o in ipairs({ { -1, 0 }, { 1, 0 }, { 0, 1 }, { 0, -1 }, { 0, 0 } }) do h:write(('T\t%.1f\t%.1f\t%d\t%.1f\t%s\n'):format(x - w / 2 + o[1], b - px * 1.05 + o[2], (o[1] == 0 and o[2] == 0) and ((e.kind == 'pc') and 0xFFFFFFC8 or 0xFF5050FF) or 0xFF000000, px, e.name)); end end end
    end
    for _, c in ipairs(CMDS) do for j = 1, #c do c[j] = tostring(c[j]); end h:write(table.concat(c, '\t') .. '\n'); end
    h:close();
end
REAL = realclock;
function group(list) PARTY = list; SELF = list[1]; end
dofile(scene);
