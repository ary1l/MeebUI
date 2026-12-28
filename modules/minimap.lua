--[[
    MeebUI: meebMinimap. A north-up map around your character: the client's own map image for the zone and floor, or
    the XIPivot overlay of it (Remapster), with party, alliance, pet, target, other player, NPC and mob dots and the
    map's grid edge. Zoom is kept per zone, per character (config/addons/meebui/<Name>_<id>/minimap.lua).

    Sources (checked 2026-12):
      map table .... XIUI+ src/runtime/modules/minimap/minimap_source.cpp (GPL-3.0-or-later): FFXiMain.dll pattern
                     8A0D????????5333C05684C95774??8A5424188B7424148B7C2410B9, u32 at +28 = the client's map table:
                     14-byte rows until scale 0: i16 zone, i8 floor, u8 map number, u8 flags, i8 scale, i8 texture,
                     i8 ?, u16 resource, i16 offset x, i16 offset y. Maps: scale ~= 0 and texture > 0.
      map file ..... file id = (flags bit 0 and 53295 or 5312) + resource (XIUI+ MinimapNativeFile), its path from
                     IResourceManager:GetFilePath (Ashita v4 SDK); with XIPivot, the first overlay holding that ROM
                     path, as the game reads it (pivot_path below: Remapster).
      image ........ modules/mapdat.lua. Remapster's 8-bit maps: 2048 ones cleaned (mapdat.clean: specks and dither
                     out, lines kept), 1024 ones smoothed 2x2. Then copies at half size down to LEVEL_MIN for zoomed
                     out views. Those 8-bit maps come in full colour from assets/minimap instead (art_for below:
                     Remapster's own art, CC BY-SA 4.0). Maps under UP_W wide (the game's own, 512) are enlarged to it
                     first (mapdat.upscale, cubic). PNG / JPG override: config/addons/meebui/maps/<zone>_<floor>
                     .png (.jpg), the naming of Remapster's minimaps/ffxidb set (XIUI+ NOTICES: native zone and floor
                     ids).
      Sheol ........ Odyssey's Sheol A / B / C floors (zones 298 / 279: no client map): sheolhelper's floor pictures,
                     placed on the zone (modules/sheolmap.lua); elsewhere in those zones the drawn map.
      position ..... u = (x * |scale| / 5 - offset x) / 512, v = (-y * |scale| / 5 - offset y) / 512 (XIUI+
                     MinimapUV; Ashita x east, y north). Remapster's DATs draw over the same 512 frame (their 0x31
                     chunk holds -312 / -248 for West Ronfaure, the table's offsets).
      floor ........ the client's own lookup, int __thiscall f(terrain, x, height, y) (XIUI+: call
                     8B0D????????565057E8????????, function 8B542408568D4424108BF18B4C2410508B44240C, the call's
                     target checked to be that function, terrain = u32 at the call's +2). Zones with several maps:
                     the map of that floor; off, they show no map (XIUI+ never guesses a floor either). A zone with
                     one map: that map, unless the lookup names another floor (pick below).
      grid ......... 15 x 15 squares of 32 inside a 16 border of the 512 frame (XIUI+); the map images print their
                     A-O / 1-15 labels in that border. Edge 'map' (default): that border pinned to the
                     view's sides (XIUI+), as thick as the font's height (EDGE_MAX px at least): past that, each label square keeps its own
                     proportions and the plain parts of the square stretch to the zoomed square's width.
      dots ......... XIUI+ IsMinimapNpc / IsMinimapEnemy: spawn flags 0x102 NPC, 0x10 mob, 0x1800 none; render
                     flags 0x200 set, 0x4000 clear; mobs above 0 HP; within 120 of you. Claim: low 16 bits of the
                     claim id against your party / alliance; colours as the game's names (yellow, red, purple).
                     Other players: spawn flag 0x01, the same render flags, an actor (XIUI+ chat bubbles'
                     SpeakerAvailable), not in your party / alliance; slots 1024-1791 (XiPackets 0x000E ranges).
      heading ...... IEntity:GetHeading; on screen (cos h, sin h) (XIUI+).
      zoom ......... map width = view width x zoom, 1-8, wheel step 0.25 (XIUI+).
--]]

require('common');
local ffi      = require('ffi');
local bit      = require('bit');
local imgui    = require('imgui');
local settings = require('settings');
local theme    = require('modules/theme');
local hilite = require('modules/hilite'); -- settings hover preview
local snap = require('modules/snap'); -- windows snap together while dragged; Move windows unlocks them all
local DL = theme.DL;
local ui       = require('modules/ui');
local textload = require('modules/textload');
local crumb    = require('modules/crumb');
local clock    = require('modules/clock'); -- now(): the load budget's clock (os.clock counts whole ms in the game)
local mapdat   = require('modules/mapdat');
local buffer   = require('modules/gcpace').buffer;
local zonemesh = require('modules/zonemesh'); -- drawn maps where the client has none
local sheolmap = require('modules/sheolmap'); -- Odyssey's Sheol floors: sheolhelper's pictures
local d3d8     = require('d3d8');

local band = bit.band;
local floor, min, max, abs = math.floor, math.min, math.max, math.abs;

local M = {};
M.view = { x = 0, y = 0, w = 0, t = -1 };   -- where the map was last drawn (window pos, size) and when (os.clock): the meeb clock docks under it

M.defaults = T{
    enabled  = true,
    x = 40, y = 60,
    size     = 220,      -- view width and height, px (UI scale applies)
    zoom     = 4,        -- zoom in zones with none saved yet
    zooms    = T{},      -- zone id (string) -> zoom
    compass  = true,     -- N, E, S and W at the view's sides, inside the grid edge (the map is north-up)
    edges    = 'map',    -- grid edge: 'map' (the map's own border pinned to the view, XIUI+ style), 'off'
    bright   = 0.40,     -- map image brightness, times WARM per channel: 0.40 is about how dark and warm the game's own
                         -- map window draws it (fitted on in-game screenshots of Port and Lower Jeuno with Remapster,
                         -- 2026-12: the minimap at 0.58 grey showed 161,136,81 where the game's map showed 109,90,47)
    floors   = true,     -- ask the client which floor you are on (calls a game function): several maps, or off one
    drawn    = true,     -- no client map here: draw the floor from the zone's collision mesh (modules/zonemesh.lua)
    art      = true,     -- Remapster's full colour art (shipped in assets\minimap) for the maps its DATs keep at 8 bits
    sheol    = true,     -- Odyssey's Sheol A / B / C: sheolhelper's floor pictures (assets\sheol, modules/sheolmap.lua)
    party = true, alliance = true, pet = true, target = true, npcs = true, mobs = true,
    pcs      = true,     -- other players (not your party / alliance)
    dot      = 4,        -- dot radius, px
    opacity  = 1.0,      -- map image opacity
    lock     = false,    -- no dragging
};
local cfg = M.defaults;

local BAND = 16 / 512;   -- the grid border of the 512 frame
local CELL = 32 / 512;   -- a grid square
local EDGE_MAX = 10;     -- Map edge's thickness at least (when the map's own border is that thick), px (UI scale applies)
local WARM = { 1.0, 0.95, 0.85 }; -- map image tint per channel (R, G, B) at brightness 1: the game's map is warmer
local TINT = { br = nil, u = 0xFFFFFFFF };   -- last brightness tint
local CAP, MID = 0.15, 0.5; -- of a label square: each end, and the middle with the label, kept in proportion

------------------------------------------------------------
-- The client's map table and floor lookup (found once, a scan per frame)
------------------------------------------------------------
local SIG_MAPS  = '8A0D????????5333C05684C95774??8A5424188B7424148B7C2410B9';
local SIG_CALL  = '8B0D????????565057E8????????';
local SIG_FLOOR = '8B542408568D4424108BF18B4C2410508B44240C';

local nat = { step = 0, maps = 0, call = 0, fn = 0, byzone = nil, count = 0, floor_fn = nil, terrain = 0, why = nil };

-- First match, or 0 when none or there are two (Ashita FindPattern count 1 = the second match).
local function find_unique(sig)
    local a = ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0) or 0;
    if (a == 0) then return 0; end
    local b = ashita.memory.find('FFXiMain.dll', 0, sig, 0, 1) or 0;
    if (b ~= 0 and b ~= a) then return 0; end
    return a;
end

local function read_table(base, size)
    local R = ashita.memory;
    local tbl = R.read_uint32(nat.maps + 28);
    local function inside(a, n) return a >= base and a + n <= base + size; end
    if (tbl == nil or not inside(tbl, 14)) then return nil, 'map table pointer outside FFXiMain.dll'; end
    local byzone, count = {}, 0;
    for i = 0, 2047 do
        local a = tbl + i * 14;
        if (not inside(a, 14)) then return nil, 'map table runs past FFXiMain.dll'; end
        local scale = R.read_int8(a + 5);
        if (scale == 0) then return byzone, count; end
        local zone = R.read_int16(a);
        if (zone <= -1024 or zone >= 1024 or abs(scale) > 64) then return nil, ('map table row %d unreadable'):fmt(i); end
        local texture = R.read_int8(a + 6);
        if (zone > 0 and texture > 0) then
            local list = byzone[zone];
            if (list == nil) then list = {}; byzone[zone] = list; end
            list[#list + 1] = { zone = zone, floor = R.read_int8(a + 2), number = R.read_uint8(a + 3),
                flags = R.read_uint8(a + 4), scale = scale, resource = R.read_uint16(a + 8),
                ox = R.read_int16(a + 10), oy = R.read_int16(a + 12) };
            count = count + 1;
        end
    end
    return nil, 'map table has no end in 2048 rows';
end

pcall(ffi.cdef, 'typedef int32_t (__thiscall *meebui_map_floor_f)(void*, float, float, float);');

-- One step per call (pattern scans of FFXiMain.dll are slow); true once done.
local function warm()
    if (nat.step >= 6) then return true; end
    nat.step = nat.step + 1;
    local s = nat.step;
    if (s == 1) then
        nat.maps = find_unique(SIG_MAPS);
    elseif (s == 2) then
        if (nat.maps == 0) then nat.why = 'map table pattern not found'; nat.step = 6; return true; end
        local base, size = ashita.memory.get_base('FFXiMain.dll'), ashita.memory.get_size('FFXiMain.dll');
        nat.byzone, nat.why = read_table(base, size);
        if (nat.byzone ~= nil) then
            nat.count = 0;
            for _, l in pairs(nat.byzone) do nat.count = nat.count + #l; end
        end
    elseif (s == 3) then
        nat.call = find_unique(SIG_CALL);
    elseif (s == 4) then
        nat.fn = find_unique(SIG_FLOOR);
    elseif (s == 5) then
        if (nat.call ~= 0 and nat.fn ~= 0) then
            local base, size = ashita.memory.get_base('FFXiMain.dll'), ashita.memory.get_size('FFXiMain.dll');
            local rel = ashita.memory.read_int32(nat.call + 10);
            local ptr = ashita.memory.read_uint32(nat.call + 2);
            if (rel ~= nil and nat.call + 14 + rel == nat.fn and ptr ~= nil and ptr >= base and ptr + 4 <= base + size) then
                nat.terrain = ptr;
                nat.floor_fn = ffi.cast('meebui_map_floor_f', nat.fn);
            end
        end
    end
    return nat.step >= 6;
end

-- The client's floor number at a position, or nil; then what the call returned (nil: not called).
local function floor_at(x, h, y)
    if (nat.floor_fn == nil or not cfg.floors) then return nil; end
    local terrain = ashita.memory.read_uint32(nat.terrain);
    if (terrain == nil or terrain == 0) then return nil; end
    crumb.sub('minimap: floor lookup');
    local f = nat.floor_fn(ffi.cast('void*', terrain), x, h, y);
    crumb.back();
    if (f < 0 or f >= 128) then return nil, f; end
    return f, f;
end
-- The game's own function (__thiscall) is called interpreted, as before MeebUI turned the compiler on.
if (jit ~= nil and jit.off ~= nil) then jit.off(floor_at); end

-- The record for floor fl (nil: not known). A zone's one map, unless the lookup names another floor: a place that
-- map leaves out, where the game shows (?-?) (Reisenjima's Domain Invasion area: floor 0, the map's floor 1; in game,
-- 2026-12). Several maps: only the exact floor.
local function pick(list, fl)
    if (#list == 1 and (fl == nil or fl == list[1].floor)) then return list[1]; end
    if (fl == nil) then return nil; end
    for _, r in ipairs(list) do if (r.floor == fl) then return r; end end
    return nil;
end

-- Dynamis [D] (Divergence): no client map for these four (Remapster's list of the game's map DATs has none, and
-- meebMinimap drew Dynamis - Jeuno [D] from its mesh: in game, 2026-12). Each is its original city's zone:
-- LandSandBoat's collision meshes for the two are one file, its navmeshes (built from each zone's DAT) 5-8 bytes apart,
-- and Remapster's pictures of the two (minimaps/ffxidb 185_0 / 294_0 ...) differ only in a few markers (0.04% of
-- pixels). So the original's map fits, on the same frame. Used only when the client has no records of its own.
local SAME_MAP = { [294] = 185, [295] = 186, [296] = 187, [297] = 188 };
local same_maps = {}; -- zone -> the original's records, copied with this zone's id (own texture key, own picture name)

-- The zone's map records: the client's, else (Dynamis [D]) its original city's; nil when none.
local function maps_for(zone)
    local list = nat.byzone and nat.byzone[zone];
    if (list ~= nil) then return list; end
    local src = SAME_MAP[zone] and nat.byzone and nat.byzone[SAME_MAP[zone]];
    if (src == nil) then return nil; end
    list = same_maps[zone];
    if (list == nil) then
        list = {};
        for i, r in ipairs(src) do
            list[i] = { zone = zone, floor = r.floor, number = r.number, flags = r.flags, scale = r.scale,
                resource = r.resource, ox = r.ox, oy = r.oy, of = r.zone };
        end
        same_maps[zone] = list;
    end
    return list;
end

local function to_uv(r, x, y)
    local s = abs(r.scale) / 5;
    return (x * s - r.ox) / 512, (-y * s - r.oy) / 512;
end
M.to_uv = to_uv;
-- the client's floor number at a position (nil: not known); modules/sortie.lua reads the sector's from it
function M.floor_at(x, h, y) local f, raw = floor_at(x, h, y); return f, raw; end

------------------------------------------------------------
-- Map images (decoded a few rows per frame, then one texture)
------------------------------------------------------------
local tex_cache = {};   -- key -> { lv = { { tex, id, w }, ... } (the texture, then its smaller copies), id, w, used, src }
local job = nil;        -- the image being made: { key, s, info, buf, row, w, h, lv, src, ... }
local failed = {};      -- key -> reason (not retried until /meebui map reload)
local art_bad = {};     -- key -> why the shipped full colour art could not be read (the DAT is used)
local DECODE_BUDGET = 0.004;
local MAX_TEX = 3;
-- Smaller copies of a map for zoomed out views, each half the one before (2x2 average), down to LEVEL_MIN wide. The
-- view draws the largest copy that comes out at LEVEL_PX screen px per texel or more: a texture drawn much smaller
-- than it is skips texels, which thins lines and breaks them up.
local LEVEL_MIN, LEVEL_PX = 512, 0.6;
-- Maps narrower than this (the game's own, 512) are enlarged to it with a cubic filter (mapdat.upscale).
local UP_W = 2048;

local function release(e)
    for _, l in ipairs(e.lv) do
        if (l.tex ~= nil) then ffi.gc(l.tex, nil); l.tex:Release(); l.tex, l.id = nil, nil; end
    end
    e.id = nil;
end

local function level(tex, w) return { tex = tex, id = tonumber(ffi.cast('uint32_t', tex)), w = w }; end

local function file_id(r) return ((band(r.flags, 1) ~= 0) and 53295 or 5312) + r.resource; end
M.file_id = file_id;

local function read_file(path)
    local f = io.open(path, 'rb');
    if (f == nil) then return nil; end
    local s = f:read('*a');
    f:close();
    return s;
end

-- <zone>_<floor>.png / .jpg in config\addons\meebui\maps, or nil. Remapster's minimaps/ffxidb set uses the client's
-- floor numbers (184_15, 184_1 ...; 291_1) and names a zone it holds one map for <zone>_0 (scripts/ffxidb.ps1), so
-- for a zone with one map _0 is tried too. A Dynamis [D] zone's own picture first (Remapster's 294_0 ... carry its
-- markers), then its original city's.
local function override_path(r)
    local dir = ('%s\\config\\addons\\meebui\\maps\\'):fmt(AshitaCore:GetInstallPath());
    local list = nat.byzone and nat.byzone[r.zone];
    local floors = { r.floor };
    if (r.floor ~= 0 and list ~= nil and #list == 1) then floors[2] = 0; end
    for _, z in ipairs({ r.zone, r.of }) do
        for _, fl in ipairs(floors) do
            for _, ext in ipairs({ 'png', 'jpg' }) do
                local p = ('%s%d_%d.%s'):fmt(dir, z, fl, ext);
                if (ashita.fs.exists(p)) then return p; end
            end
        end
    end
    return nil;
end

-- Remapster's full colour art for the maps its DATs keep at 8 bits (256 colours, dithered), shipped in assets\minimap
-- (CC BY-SA 4.0: NOTICES.txt there; built by scripts/build_minimap_art.py): <zone>_<floor>.jpgs, 2048 wide, moved
-- onto the frame of Remapster's own 2048 DATs (the image the game's map window draws), and a picture's torn paper edge
-- in a .msk alpha mask. index.lua: the DAT the game names for a map (ROM\17\65.DAT) -> { picture, mask or nil }.
local art_index = nil; -- nil not read yet, false none
local art_masks = {};  -- mask name -> { w, h, n, sp (y, x, length per span), a (alpha bytes) }, or false

local function art_dir() return ('%s\\assets\\minimap\\'):fmt(addon.path); end

-- The picture's path and mask name for a map's DAT path, or nil.
local function art_for(path)
    if (art_index == nil) then
        local f = textload.file(art_dir() .. 'index.lua'); -- data only (a table of pictures)
        local ok, t = false, nil;
        if (f ~= nil) then ok, t = pcall(f); end
        art_index = (ok and type(t) == 'table') and t or false;
    end
    if (not art_index) then return nil; end
    local rel = (path:upper():gsub('/', '\\')):match('\\(ROM%d*\\%d+\\%d+%.DAT)$');
    local e = rel and art_index[rel];
    if (e == nil) then return nil; end
    return art_dir() .. e[1] .. '.jpgs', e[2];
end

-- .msk: 'GMSK', u16 width, u16 height, u32 spans; spans x (u16 y, u16 x, u16 length); then every span's alpha bytes.
-- Pixels outside the spans are opaque.
local function art_mask(name)
    local m = art_masks[name];
    if (m ~= nil) then return m or nil; end
    art_masks[name] = false;
    local s = read_file(art_dir() .. name .. '.msk');
    if (s == nil or #s < 12 or s:sub(1, 4) ~= 'GMSK') then return nil; end
    local p = ffi.cast('const uint8_t*', s);
    local w, h = p[4] + p[5] * 256, p[6] + p[7] * 256;
    local n = p[8] + p[9] * 256 + p[10] * 65536 + p[11] * 16777216;
    if (#s < 12 + 6 * n) then return nil; end
    local sp = ffi.new('uint16_t[?]', 3 * n + 1);
    ffi.copy(sp, p + 12, 6 * n);
    local total = 0;
    for i = 0, n - 1 do
        if (sp[3 * i] >= h or sp[3 * i + 1] + sp[3 * i + 2] > w) then return nil; end
        total = total + sp[3 * i + 2];
    end
    if (#s ~= 12 + 6 * n + total) then return nil; end
    local a = ffi.new('uint8_t[?]', total + 1);
    ffi.copy(a, p + 12 + 6 * n, total);
    m = { w = w, h = h, n = n, sp = sp, a = a };
    art_masks[name] = m;
    return m;
end

-- Mask m into the alpha bytes of A8R8G8B8 pixels at bits, rows pitch bytes apart.
local function apply_mask(m, bits, pitch)
    local sp, a, k = m.sp, m.a, 0;
    for i = 0, m.n - 1 do
        local len = sp[3 * i + 2];
        local d = bits + sp[3 * i] * pitch + sp[3 * i + 1] * 4 + 3;
        for j = 0, len - 1 do d[j * 4] = a[k + j]; end
        k = k + len;
    end
end

-- XIPivot (shirk/xipivot, Ashita v4 POL plugin 'pivot'): the game reads a DAT from the first overlay holding it,
-- <root_path>\<overlay>\ROM*\<dir>\<file>.DAT, overlays in [overlays] 0, 1, ... order (XIPivot.Core
-- Redirector::scanOverlayPath keeps the first). Its redirect_fopens hook covers Ashita's own fopen_s reads, not Lua's
-- io.open (LuaJIT calls fopen), so the overlay is looked up here: XIPivot's loaded settings (config alias 'pivot'),
-- else config\pivot\pivot.ini (its default file). pivot: nil not read yet, false none, { root, list } overlays.
local pivot = nil;

local function pivot_ini()
    local f = io.open(AshitaCore:GetInstallPath() .. '\\config\\pivot\\pivot.ini', 'r');
    if (f == nil) then return nil, {}; end
    local sec, root, list = '', nil, {};
    for line in f:lines() do
        local s = line:match('^%s*%[(.-)%]');
        if (s ~= nil) then
            sec = s:lower();
        else
            local k, v = line:match('^%s*([^=;#]-)%s*=%s*(.-)%s*$');
            if (k ~= nil) then
                if (sec == 'settings' and k:lower() == 'root_path') then root = v; end
                if (sec == 'overlays' and tonumber(k) ~= nil and v ~= '') then list[#list + 1] = { tonumber(k), v }; end
            end
        end
    end
    f:close();
    table.sort(list, function (a, b) return a[1] < b[1]; end);
    for i, e in ipairs(list) do list[i] = e[2]; end
    return root, list;
end

local function pivot_loaded()
    local cm = AshitaCore:GetConfigurationManager();
    local root = cm and cm:GetString('pivot', 'settings', 'root_path') or nil;
    if (root == nil or root == '') then return nil, {}; end
    local list = {};
    for i = 0, 255 do
        local o = cm:GetString('pivot', 'overlays', tostring(i));
        if (o == nil) then break; end
        if (o ~= '') then list[#list + 1] = o; end
    end
    return root, list;
end

local function pivot_read()
    local ok, root, list = pcall(pivot_loaded);
    if (not ok or root == nil) then ok, root, list = pcall(pivot_ini); end
    if (not ok or root == nil or root == '' or #list == 0) then return false; end
    return { root = root:gsub('[\\/]+$', ''), list = list };
end

-- The overlay copy of a ROM path and its overlay's name, or nil. pivot_seen[path]: what the lookup found, for map info.
local pivot_seen = {};
local function pivot_path(path)
    if (pivot == nil) then pivot = pivot_read(); end
    if (not pivot) then return nil; end
    path = path:match('^[^%z]*');
    local at = path:lower():find('[\\/]rom%d*[\\/]%d+[\\/]%d+%.dat$');
    if (at == nil) then pivot_seen[path] = 'not a ROM path'; return nil; end
    local rel = path:sub(at + 1):gsub('/', '\\');
    for _, o in ipairs(pivot.list) do
        local p = ('%s\\%s\\%s'):fmt(pivot.root, o, rel);
        if (ashita.fs.exists(p)) then pivot_seen[path] = ('%s has %s'):fmt(o, rel); return p, o; end
    end
    pivot_seen[path] = ('no overlay has %s'):fmt(rel);
    return nil;
end
M.pivot_path = pivot_path;   -- (nameicon.lua too)

local function store(key, lv, src)
    local n, oldest = 0, nil;
    for k, e in pairs(tex_cache) do
        n = n + 1;
        if (oldest == nil or e.used < tex_cache[oldest].used) then oldest = k; end
    end
    if (n >= MAX_TEX and oldest ~= nil) then release(tex_cache[oldest]); tex_cache[oldest] = nil; end
    local e = { lv = lv, id = lv[1].id, w = lv[1].w, used = os.clock(), src = src };
    tex_cache[key] = e;
    return e;
end

-- One work buffer for the map being made (a 2048 map's pixels: 16 MB), kept from map to map: a new one each time
-- (allocated and zeroed) made the map's first frame a long one.
local work = { buf = nil, n = 0 };
local function work_buf(n)
    if (work.n < n) then work.buf, work.n = nil, 0; work.buf, work.n = buffer('uint32_t[?]', n), n; end
    return work.buf;
end

-- .jpgs: 'GJPS', u16 width, u16 height, u16 strips, u16 strip height; strips x u32 length; then the strips, each a
-- JPEG file of the full width, top to bottom. A job for image(): D3DX reads a strip or two per frame into the rows of
-- the map's texture (D3DXLoadSurfaceFromFileInMemory, exported by Ashita's addons plugin), so a 2048 map takes a few
-- short frames, not one long one. Or nil and why.
local function art_job(key, path, mname)
    local s = read_file(path);
    if (s == nil or #s < 12 or s:sub(1, 4) ~= 'GJPS') then return nil, 'cannot read ' .. path; end
    local p = ffi.cast('const uint8_t*', s);
    local w, h, n, sh = p[4] + p[5] * 256, p[6] + p[7] * 256, p[8] + p[9] * 256, p[10] + p[11] * 256;
    local at, strips = 12 + 4 * n, {};
    for i = 0, n - 1 do
        local o = 12 + 4 * i;
        local len = p[o] + p[o + 1] * 256 + p[o + 2] * 65536 + p[o + 3] * 16777216;
        strips[i + 1] = { at, len };
        at = at + len;
    end
    if (n == 0 or at ~= #s or sh * n < h or w < 2 * LEVEL_MIN or w % 2 ~= 0 or h % 2 ~= 0) then
        return nil, 'not a MeebUI map file: ' .. path;
    end
    local dev = d3d8.get_device();
    if (dev == nil) then return nil, 'no Direct3D device'; end
    crumb.sub('minimap: map texture');
    local res, tex = dev:CreateTexture(w, h, 1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED);
    crumb.back();
    if (res ~= ffi.C.S_OK or tex == nil) then return nil, 'CreateTexture failed'; end
    return { key = key, s = s, strips = strips, sh = sh, next = 0, tex = d3d8.gc_safe_release(tex), w = w, h = h,
             hrow = 0, lv = {}, mname = mname, ms = 0, path = path };
end

-- The next strips of an art job into its texture: at least one, more while the frame's budget lasts. Then, on a frame
-- of its own, the edge mask and the pixels for the smaller copies, in one lock. False and why when D3DX fails.
local function art_step(j, t_end)
    local n = #j.strips;
    j.frames = (j.frames or 0) + 1;
    if (j.next < n) then
        local res, surf = j.tex:GetSurfaceLevel(0);
        if (res ~= ffi.C.S_OK or surf == nil) then return false, 'GetSurfaceLevel failed'; end
        local rect = ffi.new('RECT');
        repeat
            local i = j.next;
            local at, len = j.strips[i + 1][1], j.strips[i + 1][2];
            rect.left, rect.top, rect.right, rect.bottom = 0, i * j.sh, j.w, min(j.h, (i + 1) * j.sh);
            local t0 = clock.now();
            crumb.sub('minimap: full colour art');
            local hr = ffi.C.D3DXLoadSurfaceFromFileInMemory(surf, nil, rect, ffi.cast('const uint8_t*', j.s) + at, len,
                nil, 1, 0, nil); -- 1: D3DX_FILTER_NONE (the strip is the rectangle's size)
            crumb.back();
            j.ms = j.ms + (clock.now() - t0) * 1000;
            if (hr ~= ffi.C.S_OK) then surf:Release(); return false, ('D3DX could not read strip %d'):fmt(i + 1); end
            j.next = i + 1;
        until (j.next >= n or clock.now() >= t_end);
        surf:Release();
        return true;
    end
    local m = (j.mname ~= nil) and art_mask(j.mname) or nil;
    if (m ~= nil and (m.w ~= j.w or m.h ~= j.h)) then m = nil; end
    crumb.sub('minimap: full colour art pixels');
    local hr, lr = j.tex:LockRect(0, nil, (m ~= nil) and 0 or 0x10); -- 0x10 D3DLOCK_READONLY
    if (hr ~= ffi.C.S_OK or lr == nil) then crumb.back(); return false, 'LockRect failed'; end
    local pitch, bits = tonumber(lr.Pitch) or 0, ffi.cast('uint8_t*', lr.pBits);
    if (pitch < j.w * 4) then j.tex:UnlockRect(0); crumb.back(); return false, 'texture pitch too small'; end
    if (m ~= nil) then apply_mask(m, bits, pitch); end
    j.buf = work_buf(j.w * j.h);
    local dst = ffi.cast('uint8_t*', j.buf);
    for y = 0, j.h - 1 do ffi.copy(dst + y * j.w * 4, bits + y * pitch, j.w * 4); end
    j.tex:UnlockRect(0);
    crumb.back();
    j.lv = { level(j.tex, j.w) };
    j.src = ('full colour art %s (%dx%d, %d strips read in %d ms over %d frames%s)'):fmt(j.path, j.w, j.h, n,
        floor(j.ms + 0.5), j.frames,
        j.mname and (', edge mask ' .. j.mname .. (m and '' or ' not read')) or '');
    j.strips, j.s, j.tex = nil, nil, nil;
    return true;
end

-- PNG / JPG through D3DX (as the party list loads its icons), in one go. A job for image() holding the texture and,
-- when it is big enough for smaller copies, its pixels (the copies are made from them); or nil and why.
local function load_override(key, path)
    local s = read_file(path);
    local dev = d3d8.get_device();
    if (s == nil or dev == nil) then return nil, 'cannot read ' .. path; end
    local tp = ffi.new('IDirect3DTexture8*[1]');
    local t0 = clock.now();
    crumb.sub('minimap: image file');
    local hr = ffi.C.D3DXCreateTextureFromFileInMemoryEx(dev, ffi.cast('const uint8_t*', s), #s, 0xFFFFFFFF, 0xFFFFFFFF,
        1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED, ffi.C.D3DX_DEFAULT, ffi.C.D3DX_DEFAULT, 0, nil, nil, tp);
    crumb.back();
    if (hr ~= ffi.C.S_OK) then return nil, 'D3DX could not load ' .. path; end
    local ms = floor((clock.now() - t0) * 1000 + 0.5);
    local tex = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', tp[0]));
    local res, desc = tex:GetLevelDesc(0);
    local w, h, fmt = 0, 0, nil;
    if (res == ffi.C.S_OK and desc ~= nil) then w, h, fmt = tonumber(desc.Width), tonumber(desc.Height), desc.Format; end
    local j = { key = key, w = w, h = h, hrow = 0, lv = { level(tex, w) },
                src = ('file %s (%dx%d, read in %d ms)'):fmt(path, w, h, ms) };
    if (w >= 2 * LEVEL_MIN and fmt == ffi.C.D3DFMT_A8R8G8B8) then
        crumb.sub('minimap: image file pixels');
        local hr2, lr = tex:LockRect(0, nil, 0x10); -- D3DLOCK_READONLY
        if (hr2 == ffi.C.S_OK and lr ~= nil) then
            local pitch = tonumber(lr.Pitch) or 0;
            if (pitch >= w * 4) then
                j.buf = buffer('uint32_t[?]', w * h);
                local dst, src = ffi.cast('uint8_t*', j.buf), ffi.cast('uint8_t*', lr.pBits);
                for y = 0, h - 1 do ffi.copy(dst + y * w * 4, src + y * pitch, w * 4); end
            end
            tex:UnlockRect(0);
        end
        crumb.back();
    end
    return j;
end

-- ARGB buffer (rows w pixels apart) -> texture, or nil and why.
local function make_tex(buf, w, h)
    local dev = d3d8.get_device();
    if (dev == nil) then return nil, 'no Direct3D device'; end
    crumb.sub('minimap: map texture');
    local res, tex = dev:CreateTexture(w, h, 1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED);
    if (res ~= ffi.C.S_OK or tex == nil) then crumb.back(); return nil, 'CreateTexture failed'; end
    local hr, lr = tex:LockRect(0, nil, 0);
    if (hr ~= ffi.C.S_OK or lr == nil) then tex:Release(); crumb.back(); return nil, 'LockRect failed'; end
    local pitch = tonumber(lr.Pitch) or 0;
    if (pitch < w * 4) then tex:UnlockRect(0); tex:Release(); crumb.back(); return nil, 'texture pitch too small'; end
    local dst, src = ffi.cast('uint8_t*', lr.pBits), ffi.cast('uint8_t*', buf);
    for y = 0, h - 1 do ffi.copy(dst + y * pitch, src + y * w * 4, w * 4); end
    tex:UnlockRect(0);
    crumb.back();
    return d3d8.gc_safe_release(tex);
end

-- An empty texture for a map level (made on a frame of its own), then its rows from buf a slice per frame (fill_rows):
-- the whole 16 MB copy of a 2048 map in one frame was a long one.
local function new_tex(w, h)
    local dev = d3d8.get_device();
    if (dev == nil) then return nil, 'no Direct3D device'; end
    crumb.sub('minimap: map texture');
    local res, tex = dev:CreateTexture(w, h, 1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED);
    crumb.back();
    if (res ~= ffi.C.S_OK or tex == nil) then return nil, 'CreateTexture failed'; end
    return d3d8.gc_safe_release(tex);
end

-- Checked before each slice (dev 12-17 / 12-18: two crashes in Rabao "during: minimap: map texture rows", cause not
-- found by reading): the texture's own size (GetLevelDesc) holds the rows, and the source buffer (ffi.sizeof) holds
-- them too; else the slice is refused with the numbers, not written. The crash line carries the same numbers.
local fill_rect = ffi.new('RECT');
local function fill_rows(tex, buf, w, y0, y1)
    fill_rect.left, fill_rect.top, fill_rect.right, fill_rect.bottom = 0, y0, w, y1;
    local bsz = tonumber(ffi.sizeof(buf)) or 0;
    local rd, desc = tex:GetLevelDesc(0);
    local tw, th = 0, 0;
    if (rd == ffi.C.S_OK and desc ~= nil) then tw, th = tonumber(desc.Width) or 0, tonumber(desc.Height) or 0; end
    local info = ('w %d rows %d-%d, texture %dx%d, buffer %d bytes'):fmt(w, y0, y1, tw, th, bsz);
    if (tw < w or th < y1) then return false, 'texture smaller than the map: ' .. info; end
    if (bsz < y1 * w * 4) then return false, 'buffer smaller than the map: ' .. info; end
    crumb.sub('minimap: map texture rows (' .. info .. ')');
    local hr, lr = tex:LockRect(0, fill_rect, 0);
    if (hr ~= ffi.C.S_OK or lr == nil) then crumb.back(); return false, 'LockRect failed'; end
    local pitch = tonumber(lr.Pitch) or 0;
    if (pitch < w * 4) then tex:UnlockRect(0); crumb.back(); return false, 'texture pitch too small'; end
    local dst, src = ffi.cast('uint8_t*', lr.pBits), ffi.cast('uint8_t*', buf) + y0 * w * 4;
    for y = 0, y1 - y0 - 1 do ffi.copy(dst + y * pitch, src + y * w * 4, w * 4); end
    tex:UnlockRect(0);
    crumb.back();
    return true;
end

-- Drawn map buffer (modules/zonemesh.lua) -> texture entry, replacing the zone's last one.
local function upload_drawn(key, w, h, buf)
    if (tex_cache[key] ~= nil) then release(tex_cache[key]); tex_cache[key] = nil; end
    local tex = make_tex(buf, w, h);
    if (tex == nil) then return nil; end
    return store(key, { level(tex, w) }, 'drawn from the zone DAT');
end

-- The texture for map record r: entry, or nil and a state ('loading' / reason).
local function image(r)
    local key = r.key or ('%d:%d:%d'):fmt(r.zone, r.floor, r.resource);
    local e = tex_cache[key];
    if (e ~= nil) then e.used = os.clock(); return e; end
    if (failed[key]) then return nil, failed[key]; end
    if (job ~= nil and job.key ~= key) then job = nil; end -- moved on: drop the old one
    if (job == nil) then
        local ov = r.pic or override_path(r); -- Sheol's records name their picture
        if (ov ~= nil) then
            local j, why = load_override(key, ov);
            if (j == nil) then failed[key] = why; return nil, why; end
            if (j.buf == nil) then return store(key, j.lv, j.src); end -- no copies to make
            job = j;
            return nil, 'loading'; -- the copies from the next frame: the file took this one
        end
        -- cut at the first NUL: the path can come back padded (map info then lost what followed it)
        local path = (AshitaCore:GetResourceManager():GetFilePath(file_id(r)) or ''):match('^[^%z]*');
        if (path == '') then failed[key] = ('no file for id %d'):fmt(file_id(r)); return nil, failed[key]; end
        if (cfg.art ~= false and art_bad[key] == nil) then
            local pic, mn = art_for(path);
            if (pic ~= nil and ashita.fs.exists(pic)) then
                local j, why = art_job(key, pic, mn);
                if (j ~= nil) then job = j; return nil, 'loading'; end -- the strips from the next frame
                art_bad[key] = why; -- the DAT instead
            end
        end
        path = pivot_path(path) or path;
        local s = read_file(path);
        if (s == nil) then failed[key] = 'cannot read ' .. path; return nil, failed[key]; end
        local info, why = mapdat.parse(s);
        if (info == nil) then failed[key] = why .. ' in ' .. path; return nil, failed[key]; end
        -- a map under UP_W wide (the game's own: 512) is decoded into a buffer of its own, then enlarged into the work
        -- buffer (mapdat.upscale)
        local up = (info.w == info.h and info.w >= 128 and info.w < UP_W and UP_W % info.w == 0) and (UP_W / info.w) or nil;
        job = { key = key, s = s, info = info, buf = up and buffer('uint32_t[?]', info.w * info.h) or work_buf(info.w * info.h),
                up_s = up, row = 0, frow = 0, hrow = 0, w = info.w, h = info.h, lv = {},
                src = ('%s (%dx%d %s)%s'):fmt(path, info.w, info.h, info.kind,
                art_bad[key] and ('; full colour art not read: ' .. art_bad[key]) or '') };
        return nil, 'loading'; -- decoded from the next frame: reading the file took this one
    end
    -- each step on a time budget per frame, resumed on the next
    local t0 = clock.now();
    local t_end = t0 + DECODE_BUDGET;
    if (job.strips ~= nil) then -- the shipped art
        local ok, why = art_step(job, t_end);
        if (not ok) then art_bad[key], job = why, nil; end -- the DAT from the next frame
        return nil, 'loading';
    end
    local w, h = job.w, job.h;
    if (job.info ~= nil) then -- a DAT (an image file came decoded)
        w, h = job.info.w, job.info.h;
        while (job.row < h and clock.now() < t_end) do -- DXT in whole 4-row blocks; 16 rows a step keeps the
            local last = min(h, job.row + 16);         -- frame near its budget
            mapdat.decode(job.s, job.info, job.buf, w, job.row, last);
            job.row = last;
        end
        if (job.row < h) then return nil, 'loading'; end
        job.s = nil;
    end
    local kind = job.info and job.info.kind;
    if (kind == 'p8' and w >= 2048 and not job.cleaned) then
        -- Remapster's 2048 8-bit maps: specks and dither out, lines kept (mapdat.clean; averaging smeared the specks
        -- into smudges: Lower Jeuno, in game, 2026-12)
        job.cl = job.cl or mapdat.cleaner(job.buf, w, h);
        if (not mapdat.clean(job.cl, t_end)) then return nil, 'loading'; end
        job.src = ('%s, %d speck pixels filled'):fmt(job.src, job.cl.specks);
        job.cl, job.cleaned = nil, true;
    elseif (kind == 'p8' and w >= 1024 and w < 2048) then
        -- Remapster's 1024 8-bit maps: the dither evened out (mapdat.smooth)
        while (job.frow < h and clock.now() < t_end) do
            local last = min(h, job.frow + 64);
            mapdat.smooth(job.buf, w, h, w, job.frow, last);
            job.frow = last;
        end
        if (job.frow < h) then return nil, 'loading'; end
    end
    if (job.up_s ~= nil) then -- enlarged to UP_W (cubic): zoomed in, it stays sharp where bilinear blurs
        job.up = job.up or mapdat.upscaler(job.buf, w, h, job.up_s, work_buf(w * job.up_s * h * job.up_s));
        if (not mapdat.upscale(job.up, t_end)) then return nil, 'loading'; end
        job.buf, job.w, job.h = job.up.dst, w * job.up_s, h * job.up_s;
        job.up, job.up_s = nil, nil;
        job.src = ('%s; enlarged to %dx%d (cubic)'):fmt(job.src, job.w, job.h);
    end
    -- the texture, then its smaller copies (halved in place): each texture made on a frame of its own (as the frame's
    -- first step), then filled a slice of rows per frame
    while (true) do
        local lw, lh = job.w, job.h;
        local n = #job.lv;
        if (n == 0 or job.lv[n].w ~= lw) then
            local why = nil;
            if (job.ltex == nil) then
                if (clock.now() > t0 + 0.0005) then return nil, 'loading'; end -- as the frame's first step
                job.ltex, why = new_tex(lw, lh);
                job.trow = 0;
                if (job.ltex ~= nil) then return nil, 'loading'; end
            end
            while (job.ltex ~= nil and job.trow < lh and clock.now() < t_end) do
                local last = min(lh, job.trow + 256);
                local ok, w2 = fill_rows(job.ltex, job.buf, lw, job.trow, last);
                if (not ok) then job.ltex, why = nil, w2; break; end
                job.trow = last;
            end
            if (job.ltex == nil) then
                if (n == 0) then failed[key] = why; job = nil; return nil, why; end
                break; -- keep the copies made so far
            end
            if (job.trow < lh) then return nil, 'loading'; end
            job.lv[n + 1] = level(job.ltex, lw);
            job.ltex = nil;
        end
        if (lw < 2 * LEVEL_MIN or lw % 2 ~= 0 or lh % 2 ~= 0) then break; end
        local hh = lh / 2;
        while (job.hrow < hh and clock.now() < t_end) do
            local last = min(hh, job.hrow + 32);
            mapdat.halve(job.buf, lw, job.hrow, last);
            job.hrow = last;
        end
        if (job.hrow < hh) then return nil, 'loading'; end
        job.w, job.h, job.hrow = lw / 2, hh, 0;
    end
    local j = job;
    job = nil;
    local ws = {};
    for i = 2, #j.lv do ws[#ws + 1] = tostring(j.lv[i].w); end
    if (#ws > 0) then j.src = ('%s; copies %s wide for zoomed out views'):fmt(j.src, table.concat(ws, ', ')); end
    return store(key, j.lv, j.src);
end

------------------------------------------------------------
-- Colours
------------------------------------------------------------
local COL = {
    plate   = theme.u32(12, 14, 22, 215),
    rim     = theme.u32(0, 0, 0, 140),     -- a soft 1 px line round the view
    strip   = theme.u32(10, 12, 18, 225),
    dim     = theme.u32(160, 166, 178),
    outline = theme.u32(0, 0, 0, 230),
    me      = theme.u32(255, 255, 255),
    party   = theme.u32(154, 230, 218),
    ally    = theme.u32(158, 189, 241),
    pet     = theme.u32(240, 200, 132),
    npc     = theme.u32(85, 221, 119),
    pc      = theme.u32(214, 220, 232),   -- other players: the game's white names, a shade dimmer
    mob     = theme.u32(247, 237, 140),   -- unclaimed: the game's yellow name
    claim   = theme.u32(255, 77, 77),     -- your party / alliance's
    other   = theme.u32(255, 130, 255),   -- someone else's
    ring    = theme.u32(255, 255, 255, 235),
    north   = theme.u32(255, 96, 80),     -- the compass letters: N red, the rest white
};
M.COL = COL;

------------------------------------------------------------
-- Paint: everything drawn, from plain numbers (no game reads), so it can be previewed
------------------------------------------------------------
-- st: x, y, w (view, px); tex (imgui texture id or nil); u, v (you on the map, 0-1); heading; zoom;
-- edges; dot; opacity; msg (shown instead of a map); markers: n, mu[], mv[], mc[], mk[] ('target' = ring)
local P1, P2, P3, UV0, UV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 };

local function rect(dl, x1, y1, x2, y2, col, r)
    P1[1], P1[2], P2[1], P2[2] = x1, y1, x2, y2;
    DL.AddRectFilled(dl, P1, P2, col, r or 0);
end

local function img(dl, id, x1, y1, x2, y2, u0, v0, u1, v1, col)
    if (x2 <= x1 or y2 <= y1) then return; end
    P1[1], P1[2], P2[1], P2[2] = x1, y1, x2, y2;
    UV0[1], UV0[2], UV1[1], UV1[2] = u0, v0, u1, v1;
    DL.AddImage(dl, id, P1, P2, UV0, UV1, col);
end

local function text_w(s) return (imgui.CalcTextSize(s)) or 0; end

local function alpha(c, a) -- imgui U32 (AABBGGRR) times a
    local ca = floor(band(bit.rshift(c, 24), 0xFF) * a + 0.5);
    return bit.bor(band(c, 0x00FFFFFF), bit.lshift(ca, 24));
end

-- Dots stay where the entities are. Dots stacked on each other are nudged apart, each at most NUDGE of its radius
-- from its own spot, so a pack of mobs reads as a tight clump where it stands. Worked out once per dot scan or zoom
-- change (pairs of dots near the view, a few relaxation passes).
local NUDGE = 0.9;
local fan = { stamp = nil, size = 0, r = 0 };
local FX, FY, FOX, FOY, FR = {}, {}, {}, {}, {}; -- spot (px from you, at the scan), nudge (px), radius (px)
local NEAR = {}; -- the dots near the view (declutter: reused)

-- Radius of a dot of this kind: other players, mobs and NPCs smaller, the target larger.
local function dot_r(kind, r)
    if (kind == 'mob' or kind == 'npc' or kind == 'pc') then return r * 0.75; end
    if (kind == 'target') then return r * 1.25; end
    return r;
end

local function declutter(m, size, r, u, v, reach)
    local n = m.n;
    local near, k = NEAR, 0;
    for i = 1, n do
        FX[i], FY[i] = (m.mu[i] - u) * size, (m.mv[i] - v) * size;
        FOX[i], FOY[i], FR[i] = 0, 0, dot_r(m.mk[i], r);
        if (abs(FX[i]) < reach and abs(FY[i]) < reach) then k = k + 1; near[k] = i; end
    end
    if (k < 2 or k > 160) then return; end
    for _ = 1, 4 do
        for a = 1, k - 1 do
            local i = near[a];
            for b = a + 1, k do
                local j = near[b];
                local dx = (FX[j] + FOX[j]) - (FX[i] + FOX[i]);
                local dy = (FY[j] + FOY[j]) - (FY[i] + FOY[i]);
                local want = (FR[i] + FR[j]) * 0.8;
                local d2 = dx * dx + dy * dy;
                if (d2 < want * want) then
                    local d = math.sqrt(d2);
                    if (d < 0.01) then -- same spot: split along a fixed direction per pair
                        local t = (i * 7 + j * 13) % 16 * (math.pi / 8);
                        dx, dy, d = math.cos(t), math.sin(t), 1;
                    end
                    local push = (want - d) * 0.5 / d;
                    FOX[i], FOY[i] = FOX[i] - dx * push, FOY[i] - dy * push;
                    FOX[j], FOY[j] = FOX[j] + dx * push, FOY[j] + dy * push;
                end
            end
        end
        for a = 1, k do -- each at most NUDGE of its radius from its own spot
            local i = near[a];
            local cap = FR[i] * NUDGE;
            local o = math.sqrt(FOX[i] * FOX[i] + FOY[i] * FOY[i]);
            if (o > cap) then FOX[i], FOY[i] = FOX[i] * cap / o, FOY[i] * cap / o; end
        end
    end
end

-- Image piece: screen [a0, a1] along the edge shows texture [t0, t1] along it; across, screen [b0, b1] shows [s0, s1].
-- Clipped to [lo, hi] along. horiz: along = x (top / bottom edge), else along = y.
local function piece(dl, id, horiz, a0, a1, t0, t1, b0, b1, s0, s1, lo, hi, col)
    if (a1 <= a0 or a1 <= lo or a0 >= hi) then return; end
    local c0, c1 = max(a0, lo), min(a1, hi);
    local k = (t1 - t0) / (a1 - a0);
    local u0, u1 = t0 + (c0 - a0) * k, t0 + (c1 - a0) * k;
    if (horiz) then img(dl, id, c0, b0, c1, b1, u0, s0, u1, s1, col);
    else img(dl, id, b0, c0, b1, c1, s0, u0, s1, u1, col); end
end

-- One edge: the map's labelled border from m0 (the frame's start on screen, along) at map size `size`, drawn across
-- [b0, b1] (thickness e) from texture [s0, s1] across. At its own thickness (e = size * BAND) it is the image as is;
-- thinner, each label square keeps its proportions (2e wide) and its plain parts stretch to the square's width.
local function edge(dl, id, horiz, m0, size, e, b0, b1, s0, s1, lo, hi, col)
    local sq = CELL * size;
    if (e >= size * BAND - 0.5) then
        piece(dl, id, horiz, m0, m0 + size, 0, 1, b0, b1, s0, s1, lo, hi, col);
        return;
    end
    local cw = 2 * e;
    local cap, mid = cw * CAP, cw * MID;
    local tc, tm = CELL * CAP, CELL * MID;
    -- the frame's own corner squares at the ends of the row of labels
    piece(dl, id, horiz, m0 + BAND * size - e, m0 + BAND * size, 0, BAND, b0, b1, s0, s1, lo, hi, col);
    piece(dl, id, horiz, m0 + (1 - BAND) * size, m0 + (1 - BAND) * size + e, 1 - BAND, 1, b0, b1, s0, s1, lo, hi, col);
    for i = 0, 14 do
        local a0 = m0 + (BAND + i * CELL) * size;
        local a1 = a0 + sq;
        if (a1 > lo and a0 < hi) then
            local t0 = BAND + i * CELL;
            local t1 = t0 + CELL;
            local ac, tmid = (a0 + a1) / 2, t0 + CELL / 2;
            piece(dl, id, horiz, a0, a0 + cap, t0, t0 + tc, b0, b1, s0, s1, lo, hi, col);
            piece(dl, id, horiz, a0 + cap, ac - mid / 2, t0 + tc, tmid - tm / 2, b0, b1, s0, s1, lo, hi, col);
            piece(dl, id, horiz, ac - mid / 2, ac + mid / 2, tmid - tm / 2, tmid + tm / 2, b0, b1, s0, s1, lo, hi, col);
            piece(dl, id, horiz, ac + mid / 2, a1 - cap, tmid + tm / 2, t1 - tc, b0, b1, s0, s1, lo, hi, col);
            piece(dl, id, horiz, a1 - cap, a1, t1 - tc, t1, b0, b1, s0, s1, lo, hi, col);
        end
    end
end

function M.paint(dl, st)
    local x, y, w = st.x, st.y, st.w;
    local x2, y2 = x + w, y + w;
    local cx, cy = x + w / 2, y + w / 2;
    rect(dl, x - 1, y - 1, x2 + 1, y2 + 1, COL.rim, 3);
    rect(dl, x, y, x2, y2, COL.plate, 2);

    if (st.tex == nil) then
        local s = st.msg or 'No map';
        local fs = imgui.GetFontSize();
        theme.text_outlined(dl, cx - text_w(s) / 2, cy - fs / 2, COL.dim, s);
        return;
    end

    local size = w * st.zoom;
    local mx, my = cx - st.u * size, cy - st.v * size;   -- the 512 frame's top-left on screen
    local mode = st.edges or 'off';
    local on = (mode == 'map');
    local e = 0; -- edge thickness, px
    if (mode == 'map') then -- about as thick as the font's height, so the map's own labels read; never
        -- thicker than the map's own border at this zoom, nor a 6th of the view
        e = floor(min(size * BAND, max(theme.px(EDGE_MAX), imgui.GetFontSize() + theme.px(3)), w / 6) + 0.5);
    end
    -- content (inside the edges) and the artwork (the frame less its own border when the edges replace it)
    local c1x, c1y, c2x, c2y = x + e, y + e, x2 - e, y2 - e;
    local ax1, ay1, ax2, ay2 = mx, my, mx + size, my + size;
    if (on) then
        local b = size * BAND;
        ax1, ay1, ax2, ay2 = ax1 + b, ay1 + b, ax2 - b, ay2 - b;
    end
    local dx1, dy1, dx2, dy2 = max(c1x, ax1), max(c1y, ay1), min(c2x, ax2), min(c2y, ay2);
    local br = max(0.1, min(1, st.bright or 1));
    local tint = 0xFFFFFFFF;
    if (br < 1) then   -- (made again only when the brightness changes: theme.u32 builds a table)
        if (TINT.br ~= br) then
            TINT.br, TINT.u = br, theme.u32(floor(255 * br * WARM[1] + 0.5), floor(255 * br * WARM[2] + 0.5), floor(255 * br * WARM[3] + 0.5));
        end
        tint = TINT.u;
    end
    tint = alpha(tint, st.opacity or 1);
    img(dl, st.tex, dx1, dy1, dx2, dy2, (dx1 - mx) / size, (dy1 - my) / size, (dx2 - mx) / size, (dy2 - my) / size, tint);

    -- dots where the entities are (stacks nudged into a clump): other players first, then mobs and NPCs, the party,
    -- the target last (its ring on top)
    local r = st.dot;
    local ar = r * 2.2;
    local m = st.markers;
    local n = m and m.n or 0;
    if (n > 0 and (m.stamp == nil or m.stamp ~= fan.stamp or size ~= fan.size or r ~= fan.r)) then
        fan.stamp, fan.size, fan.r = m.stamp, size, r;
        declutter(m, size, r, st.u, st.v, w);
    end
    for pass = 1, 4 do
        for i = 1, n do
            local kind = m.mk[i];
            local p = (kind == 'target') and 4 or (kind == 'pc') and 1 or (kind == 'mob' or kind == 'npc') and 2 or 3;
            if (p == pass) then
                local px, py = mx + m.mu[i] * size + (FOX[i] or 0), my + m.mv[i] * size + (FOY[i] or 0);
                local rr = FR[i] or r;
                if (px - rr >= c1x and px + rr <= c2x and py - rr >= c1y and py + rr <= c2y) then
                    P1[1], P1[2] = px, py;
                    DL.AddCircleFilled(dl, P1, rr, COL.outline, 12);
                    DL.AddCircleFilled(dl, P1, rr - 1, m.mc[i], 12);
                    if (pass == 4) then DL.AddCircle(dl, P1, rr + 2.5, COL.ring, 16, 1.5); end
                end
            end
        end
    end

    -- you: a white arrow (XIUI+'s shape: tip 1, base 0.6 back and 0.6 to each side), outlined
    local h = st.heading or -math.pi / 2;
    local hx, hy = math.cos(h), math.sin(h);
    local k = ar * 0.6;
    if (st.full and st.me_u ~= nil) then cx, cy = mx + st.me_u * size, my + st.me_v * size; end
    P1[1], P1[2] = cx + hx * ar, cy + hy * ar;
    P2[1], P2[2] = cx - (hx + hy) * k, cy - (hy - hx) * k;
    P3[1], P3[2] = cx - (hx - hy) * k, cy - (hy + hx) * k;
    DL.AddTriangleFilled(dl, P1, P2, P3, COL.me);
    DL.AddTriangle(dl, P1, P2, P3, COL.outline, 1.5);

    -- the grid edge at the view's sides: the map's own border (its corner squares in the corners)
    if (on) then
        rect(dl, x, y, x2, y + e, COL.strip); rect(dl, x, y2 - e, x2, y2, COL.strip);
        rect(dl, x, y + e, x + e, y2 - e, COL.strip); rect(dl, x2 - e, y + e, x2, y2 - e, COL.strip);
        edge(dl, st.tex, true, mx, size, e, y, y + e, 0, BAND, c1x, c2x, tint);
        edge(dl, st.tex, true, mx, size, e, y2 - e, y2, 1 - BAND, 1, c1x, c2x, tint);
        edge(dl, st.tex, false, my, size, e, x, x + e, 0, BAND, c1y, c2y, tint);
        edge(dl, st.tex, false, my, size, e, x2 - e, x2, 1 - BAND, 1, c1y, c2y, tint);
        img(dl, st.tex, x, y, x + e, y + e, 0, 0, BAND, BAND, tint);
        img(dl, st.tex, x2 - e, y, x2, y + e, 1 - BAND, 0, 1, BAND, tint);
        img(dl, st.tex, x, y2 - e, x + e, y2, 0, 1 - BAND, BAND, 1, tint);
        img(dl, st.tex, x2 - e, y2 - e, x2, y2, 1 - BAND, 1 - BAND, 1, 1, tint);
    end

    -- compass letters at the middle of each side, inside the grid edge (north-up: N is always at the top)
    if (st.compass) then
        local fs, p = imgui.GetFontSize(), theme.px(3);
        theme.text_outlined(dl, cx - text_w('N') / 2, c1y + p, COL.north, 'N');
        theme.text_outlined(dl, cx - text_w('S') / 2, c2y - fs - p, COL.me, 'S');
        theme.text_outlined(dl, c1x + p, cy - fs / 2, COL.me, 'W');
        theme.text_outlined(dl, c2x - text_w('E') - p, cy - fs / 2, COL.me, 'E');
    end
end

------------------------------------------------------------
-- Game state -> paint state
------------------------------------------------------------
local mk = { n = 0, mu = {}, mv = {}, mc = {}, mk = {} };
local st = { markers = mk };
local cur = { zone = -1, rec = nil, floor = nil, floor_at = 0, scan_at = 0, zoom = 4,
              dirty_at = nil, zone_name = '' };
local jobcol = {};
local grp = {};
local mates = {}; -- target index -> scan stamp: in your party / alliance and in this zone at that scan
-- Entity slots holding something, swept about once a second, a part each scan (scans then check only those): static NPCs and mobs 1-1023,
-- player slots 1024-1791 (only with other players' dots on) and spawned entities from 1792 (XiPackets 0x000E index
-- ranges).
local slots = { n = 0, zone = -1 };
local sweep = { i = 1, n = 0, list = {} }; -- the sweep under way (slots it has found so far)
local SWEEP_STEP = 600;
-- Floor per entity while it stays put: index -> { x, h, y, floor }.
local fcache = {};

local function job_colour(id)
    local c = jobcol[id];
    if (c == nil) then
        local abbr = AshitaCore:GetResourceManager():GetString('jobs.names_abbr', id) or '';
        local f4 = theme.JOB_F4[abbr];
        c = f4 and imgui.GetColorU32(f4) or COL.party;
        jobcol[id] = c;
    end
    return c;
end

local function add(r, u, v, c, kind)
    local n = mk.n + 1;
    mk.n, mk.mu[n], mk.mv[n], mk.mc[n], mk.mk[n] = n, u, v, c, kind;
end

-- Dots: party / alliance (job colours / light blue), pet, target, other players, NPCs, mobs. Same floor only.
local function scan(zone, self_idx, px, py, rec, multi)
    local mm = AshitaCore:GetMemoryManager();
    local ent, party = mm:GetEntity(), mm:GetParty();
    mk.n, mk.stamp = 0, (mk.stamp or 0) + 1;
    local function same_floor(i)
        if (not multi) then return true; end
        local x, h, y = ent:GetLocalPositionX(i), ent:GetLocalPositionZ(i), ent:GetLocalPositionY(i);
        local c = fcache[i];
        if (c == nil) then c = {}; fcache[i] = c; end
        if (c[1] ~= x or c[2] ~= h or c[3] ~= y) then c[1], c[2], c[3], c[4] = x, h, y, floor_at(x, h, y) or -1; end
        return c[4] == rec.floor;
    end
    local stamp = mk.stamp;
    for i = 0, 17 do
        local on = (party:GetMemberIsActive(i) ~= 0);
        grp[i] = on and band(party:GetMemberServerId(i), 0xFFFF) or -1;
        if (on and party:GetMemberZone(i) == zone) then mates[party:GetMemberTargetIndex(i)] = stamp; end
    end
    local pet = ent:GetPetTargetIndex(self_idx) or 0;
    local tgt = mm:GetTarget();
    local t_idx = tgt and ((tgt:GetIsSubTargetActive() ~= 0) and tgt:GetTargetIndex(1) or tgt:GetTargetIndex(0)) or 0;
    if (not cfg.target) then t_idx = 0; end
    local t_done = false;
    -- one dot per entity: your target's own dot gets the ring
    local function put(i, c, kind)
        if (i == t_idx) then
            if (t_done) then return; end
            kind, t_done = 'target', true;
        end
        if (not same_floor(i)) then return; end
        local u, v = to_uv(rec, ent:GetLocalPositionX(i), ent:GetLocalPositionY(i));
        add(rec, u, v, c, kind);
    end

    if (cfg.npcs or cfg.mobs or cfg.pcs) then
        local n_npc, n_mob, n_pc = 0, 0, 0;
        -- the sweep: a new zone at once; else SWEEP_STEP slots a scan (5 a second), the list swapped in when done,
        -- so no frame pays for all ~2300 slots (a 5 ms spike once a second before)
        local lim = min(ent:GetEntityMapSize() or 0, 4096);
        local full = (slots.zone ~= zone);
        if (full) then
            table.clear(fcache);
            slots.zone, sweep.i, sweep.n = zone, 1, 0;
        end
        local stop = full and lim or min(lim, sweep.i + SWEEP_STEP);
        local i, n, list = sweep.i, sweep.n, sweep.list;
        while (i < stop) do
            if (i == 1024 and not cfg.pcs) then i = 1792; -- other players' slots: only with their dots on
            else
                if (ent:GetServerId(i) ~= 0) then n = n + 1; list[n] = i; end
                i = i + 1;
            end
        end
        if (i >= lim) then -- done: the new list in, the next sweep starts
            for k = 1, n do slots[k] = list[k]; end
            slots.n, i, n = n, 1, 0;
        end
        sweep.i, sweep.n = i, n;
        for si = 1, slots.n do
            local i = slots[si];
            if (i ~= self_idx and i ~= pet and ent:GetServerId(i) ~= 0) then
                local rf = ent:GetRenderFlags0(i) or 0;
                local sf = ent:GetSpawnFlags(i) or 0;
                if (band(rf, 0x200) ~= 0 and band(rf, 0x4000) == 0 and (band(sf, 0x01) ~= 0 or band(sf, 0x1800) == 0)) then
                    local dx, dy = ent:GetLocalPositionX(i) - px, ent:GetLocalPositionY(i) - py;
                    if (dx * dx + dy * dy <= 14400) then
                        if (band(sf, 0x01) ~= 0) then
                            if (cfg.pcs and n_pc < 128 and mates[i] ~= stamp and (ent:GetActorPointer(i) or 0) ~= 0) then
                                n_pc = n_pc + 1;
                                put(i, COL.pc, 'pc');
                            end
                        elseif (band(sf, 0x102) ~= 0) then
                            if (cfg.npcs and n_npc < 128) then n_npc = n_npc + 1; put(i, COL.npc, 'npc'); end
                        elseif (band(sf, 0x10) ~= 0 and cfg.mobs and n_mob < 256 and (ent:GetHPPercent(i) or 0) > 0) then
                            local cl = band(ent:GetClaimStatus(i) or 0, 0xFFFF);
                            local c = COL.mob;
                            if (cl ~= 0) then
                                c = COL.other;
                                for g = 0, 17 do if (grp[g] == cl) then c = COL.claim; break; end end
                            end
                            n_mob = n_mob + 1;
                            put(i, c, 'mob');
                        end
                    end
                end
            end
        end
    end
    for m = 1, 17 do
        local on = cfg.alliance;
        if (m < 6) then on = cfg.party; end -- not `and / or`: party off fell through to the alliance switch
        if (on and party:GetMemberIsActive(m) ~= 0 and party:GetMemberZone(m) == zone) then
            local i = party:GetMemberTargetIndex(m);
            if (i ~= 0 and ent:GetServerId(i) == party:GetMemberServerId(m) and (ent:GetActorPointer(i) or 0) ~= 0) then
                put(i, (m < 6) and job_colour(party:GetMemberMainJob(m)) or COL.ally, (m < 6) and 'party' or 'ally');
            end
        end
    end
    if (cfg.pet and pet ~= 0 and (ent:GetActorPointer(pet) or 0) ~= 0) then put(pet, COL.pet, 'pet'); end
    if (t_idx ~= 0 and not t_done and t_idx ~= self_idx and ent:GetServerId(t_idx) ~= 0) then
        local sf = ent:GetSpawnFlags(t_idx) or 0;
        local c = (band(sf, 0x01) ~= 0) and ((mates[t_idx] == stamp) and COL.party or COL.pc)
            or ((band(sf, 0x102) ~= 0) and COL.npc or COL.mob);
        if (band(sf, 0x10) ~= 0) then
            local cl = band(ent:GetClaimStatus(t_idx) or 0, 0xFFFF);
            if (cl ~= 0) then
                c = COL.other;
                for g = 0, 17 do if (grp[g] == cl) then c = COL.claim; break; end end
            end
        end
        put(t_idx, c, 'target');
    end
end

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoScrollWithMouse, ImGuiWindowFlags_NoSavedSettings);
local p_open = { true };
local placed, moved = false, false;
local V2, V3, ZERO = { 0, 0 }, { 0, 0 }, { 0, 0 };

-- Zoom is kept per zone; Sheol's pictures apart from the zone's drawn map (2 yalms a texel against its half yalm).
local function zoom_key(zone, pic) return pic and (tostring(zone) .. ':sheol') or tostring(zone); end

-- The current zone's map into st (the texture, where you are, the dots): the zone, or nil when there is nothing to
-- draw. w: the view's size in px. Shared by the minimap and meeb Map (M.full).
local function prepare(w)
    local mm = AshitaCore:GetMemoryManager();
    local player, party, ent = mm:GetPlayer(), mm:GetParty(), mm:GetEntity();
    if (player == nil or party == nil or ent == nil or player:GetIsZoning() ~= 0 or player:GetMainJob() == 0) then return; end
    local self_idx = party:GetMemberTargetIndex(0);
    if (self_idx == 0 or ent:GetServerId(self_idx) ~= party:GetMemberServerId(0)) then return; end
    if (not warm()) then return; end
    if (nat.byzone == nil) then return; end

    local zone = party:GetMemberZone(0);
    local list = maps_for(zone);
    local sheol = (cfg.sheol ~= false) and sheolmap.has(zone);
    if (list == nil and cfg.drawn == false and not sheol) then return; end -- no map in this zone (boats, Mog House ...)
    local now = os.clock();
    local px, py, ph = ent:GetLocalPositionX(self_idx), ent:GetLocalPositionY(self_idx), ent:GetLocalPositionZ(self_idx);
    if (px ~= px or py ~= py or ph ~= ph) then return; end

    if (zone ~= cur.zone) then
        cur.zone, cur.rec, cur.floor, cur.floor_at, cur.scan_at, cur.zkey = zone, nil, nil, 0, 0, nil;
        cur.zone_name = AshitaCore:GetResourceManager():GetString('zones.names', zone) or ('Zone ' .. zone);
    end
    local multi = (list ~= nil and #list > 1);
    -- the floor, in zones with one map too (pick); a failed lookup keeps the last floor
    if (list ~= nil and now >= cur.floor_at) then
        cur.floor_at = now + 0.1;
        cur.floor = floor_at(px, ph, py) or cur.floor;
    end
    local rec = list and pick(list, cur.floor) or nil;
    -- Sheol A / B / C: sheolhelper's picture of the floor you stand on (modules/sheolmap.lua); the drawn map when the
    -- picture could not be read
    local pic = nil;
    if (rec == nil and sheol) then
        pic = sheolmap.find(zone, px, py);
        if (pic ~= nil and failed[pic.key] == nil) then rec = pic; else pic = nil; end
    end
    -- No client map here (zone or floor): the drawn one. Its build failed in a zone with no map: no window.
    local drawn, dwhy = nil, nil;
    if (rec == nil and cfg.drawn ~= false) then
        crumb.sub('minimap: drawn map');
        drawn, dwhy = zonemesh.get(zone, px, py, ph, upload_drawn);
        crumb.back();
        if (drawn ~= nil) then rec = dwhy; elseif (list == nil and dwhy ~= 'building') then return; end
    end
    if (rec == nil and list == nil and dwhy ~= 'building') then return; end -- Sheol, off its floors, drawn maps off
    if (rec ~= cur.rec) then cur.rec, cur.scan_at = rec, 0; end
    local zk = zoom_key(zone, pic ~= nil);
    if (zk ~= cur.zkey) then -- a picture's first zoom: twice the zone's, the same yalms across
        cur.zkey = zk;
        local z = tonumber(cfg.zooms[zk]);
        if (z == nil and pic ~= nil) then z = min(8, 2 * (tonumber(cfg.zooms[zoom_key(zone)]) or cfg.zoom)); end
        cur.zoom = z or cfg.zoom;
    end

    -- drawn maps and Sheol's pictures: no grid (not the game's map frame), their own brightness
    local own = (drawn ~= nil or pic ~= nil);
    st.w, st.zoom, st.edges, st.dot, st.opacity = w, cur.zoom, own and 'off' or cfg.edges, theme.px(cfg.dot or 4), cfg.opacity;
    st.compass = cfg.compass ~= false;
    st.bright = own and 1 or tonumber(cfg.bright) or 1;
    st.tex, st.msg = nil, nil;
    if (rec == nil) then
        st.msg = (dwhy == 'building') and 'Drawing map...'
            or (nat.floor_fn == nil or not cfg.floors) and 'Several maps here: floor lookup off'
            or (cur.floor ~= nil) and ('No map here (floor %d)'):fmt(cur.floor) or 'Floor unknown';
    else
        local e, why = drawn, nil;
        if (e == nil) then e, why = image(rec); end
        if (e == nil) then
            st.msg = (why == 'loading') and 'Loading map...' or 'Map unavailable (/meebui map info)';
        else
            -- zoomed out: the largest copy drawn at LEVEL_PX px per texel or more (else the smallest)
            local id, lw = e.id, e.w;
            for i = 1, #e.lv do
                id, lw = e.lv[i].id, e.lv[i].w;
                if (w * cur.zoom >= LEVEL_PX * lw) then break; end
            end
            st.tex, cur.lw = id, lw;
            st.u, st.v = to_uv(rec, px, py);
            st.me_u, st.me_v = st.u, st.v;
            st.heading = ent:GetHeading(self_idx);
            if (now >= cur.scan_at) then
                cur.scan_at = now + 0.2;
                scan(zone, self_idx, px, py, rec, multi and drawn == nil);
            end
        end
    end
    return zone;
end

function M.render()
    if (not cfg.enabled) then placed = false; return; end
    if (ui.hidden()) then return; end
    local w = theme.px(tonumber(cfg.size) or 220);
    st.full = nil;
    local zone = prepare(w);
    if (zone == nil) then return; end
    local now = os.clock();
    -- window: the view and its 1 px rim
    if (not placed) then
        V2[1], V2[2] = cfg.x, cfg.y;
        imgui.SetNextWindowPos(V2, ImGuiCond_Always);
        placed = true;
    end
    V2[1], V2[2] = w + 2, w + 2;
    imgui.SetNextWindowSize(V2, ImGuiCond_Always);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, ZERO);
    p_open[1] = true;
    local lock = (cfg.lock or snap.held()) and not snap.all;   -- (Lock all on Home: locked too)
    local flags = lock and bit.bor(FLAGS, ImGuiWindowFlags_NoMove) or FLAGS;
    snap.pre('map', true);   -- while dragged: where it snaps; attached: on that edge
    if (imgui.Begin('##meebui_minimap', p_open, flags)) then
        if (hilite.want('map')) then hilite.add_window(); end
        snap.post('map', not lock);
        local wx, wy = imgui.GetWindowPos();
        st.x, st.y = wx + 1, wy + 1;
        M.view.x, M.view.y, M.view.w, M.view.t = wx, wy, w + 2, os.clock();
        local ok, err = pcall(M.paint, imgui.GetWindowDrawList(), st);
        -- Look > Panels > Apply to > Minimap: the panels' border round the map (square: the map is)
        if (theme.panel_fx.minimap and theme.panel_border ~= nil) then
            local h = theme.panel_border_w / 2;
            V2[1], V2[2], V3[1], V3[2] = wx + h, wy + h, wx + w + 2 - h, wy + w + 2 - h;
            DL.AddRect(imgui.GetWindowDrawList(), V2, V3, theme.panel_border, 0, 0, theme.panel_border_w);
        end
        if (imgui.IsWindowHovered()) then
            local wheel = imgui.GetIO().MouseWheel or 0;
            if (wheel ~= 0) then
                cur.zoom = max(1, min(8, floor((cur.zoom + wheel * 0.25) * 4 + 0.5) / 4));
                cfg.zooms[cur.zkey or zoom_key(zone)] = cur.zoom;
                cur.dirty_at = now;
            end
        end
        local nx, ny = floor(wx + 0.5), floor(wy + 0.5);
        if (not snap.lowered('map') and (nx ~= cfg.x or ny ~= cfg.y)) then cfg.x, cfg.y, moved = nx, ny, true; end
        if (moved and imgui.IsMouseReleased(0)) then moved = false; pcall(settings.save, 'minimap'); end
        if (not ok) then imgui.End(); imgui.PopStyleVar(1); error(err, 0); end
    end
    imgui.End();
    imgui.PopStyleVar(1);
    if (cur.dirty_at ~= nil and now - cur.dirty_at > 1.0) then cur.dirty_at = nil; pcall(settings.save, 'minimap'); end
end

------------------------------------------------------------
-- Settings, commands
------------------------------------------------------------
-- meeb Map: the whole of the current map (zone and floor) in a w x w square at x, y on dl, you and the dots on it.
-- Works with the minimap off. Returns the zone's name, or nil and why there is no map.
function M.full(dl, x, y, w)
    if (cfg == nil) then return nil, 'Map not ready'; end
    st.full = true;
    local zone = prepare(w);
    if (zone == nil) then st.full = nil; return nil, 'No map here'; end
    -- the frame filling the square: zoom 1 looking at its middle; the map's own border kept (no grid edge)
    st.x, st.y, st.w, st.zoom, st.u, st.v, st.edges, st.compass = x, y, w, 1, 0.5, 0.5, 'off', false;
    if (st.tex ~= nil) then   -- the largest copy (prepare picked one for the minimap's zoom)
        local e = nil;
        if (cur.rec ~= nil and cur.rec.resource ~= nil) then e = image(cur.rec); end   -- (a client map, not a drawn one)
        if (e ~= nil and e.lv ~= nil and e.lv[1] ~= nil) then st.tex = e.lv[1].id; end
    end
    local ok, err = pcall(M.paint, dl, st);
    st.full = nil;
    if (not ok) then error(err, 0); end
    if (st.tex == nil) then return nil, st.msg; end   -- (its message drawn in the square)
    return cur.zone_name;
end

function M.set_cfg(t)
    cfg = t;
    if (type(cfg.zooms) ~= 'table') then cfg.zooms = T{}; end
    -- Letters ('labels', MeebUI's own grid letters) is gone: Map edge in its place
    if (cfg.edges ~= 'map' and cfg.edges ~= 'off') then cfg.edges = 'map'; end
    -- 0.58 grey was the first brightness default: moved once to today's default (the fitted warm 0.40)
    if (cfg.bright_v == nil) then
        if (cfg.bright == 0.58) then cfg.bright = M.defaults.bright; end
        cfg.bright_v = 1;
    end
    placed, cur.zone = false, -1;
end

function M.unload()
    job = nil;
    work.buf, work.n = nil, 0;
    for k, e in pairs(tex_cache) do release(e); tex_cache[k] = nil; end
end

-- Lines for /meebui map info.
function M.info()
    local out = {};
    local function say(s) out[#out + 1] = s; end
    if (nat.step < 6) then say('Still looking up the client\'s map data; try again in a moment.'); return out; end
    say(('Map table: %s'):fmt(nat.byzone and ('%d maps'):fmt(nat.count) or ('not read: ' .. tostring(nat.why))));
    say(('Floor lookup: %s'):fmt(nat.floor_fn and (cfg.floors and 'on' or 'found, turned off') or 'not found'));
    if (jit ~= nil) then
        say(('Lua: %s, compiler %s (%s when MeebUI loaded)'):fmt(jit.version or '?', jit.status() and 'on' or 'off',
            (M.jit_at_load == nil) and '?' or (M.jit_at_load and 'on' or 'off')));
    end
    local party = AshitaCore:GetMemoryManager():GetParty();
    local zone = party:GetMemberZone(0);
    local list = maps_for(zone);
    say(('Zone %d %s: %d map(s), floor %s'):fmt(zone, cur.zone_name or '', list and #list or 0, tostring(cur.floor)));
    if (list ~= nil and list[1].of ~= nil) then
        local of = list[1].of;
        say(('  No client map for this zone: the map of %s (zone %d), the same zone model.'):fmt(
            AshitaCore:GetResourceManager():GetString('zones.names', of) or '?', of));
    end
    -- where you are, as the client's floor lookup and the shown map see it (also in zones with one map, where the
    -- view itself never asks: the game shows (?-?) in places such as Reisenjima's Domain Invasion area)
    local ent, idx = AshitaCore:GetMemoryManager():GetEntity(), party:GetMemberTargetIndex(0);
    if (ent ~= nil and idx ~= 0) then
        local x, y, h = ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx), ent:GetLocalPositionZ(idx);
        local _, raw = floor_at(x, h, y);
        local line = ('You at x %.1f y %.1f height %.1f; floor lookup here: %s'):fmt(x, y, h,
            raw ~= nil and tostring(raw) or 'not asked (off, not found or no terrain)');
        if (cur.rec ~= nil and cur.rec.scale ~= nil) then
            local u, v = to_uv(cur.rec, x, y);
            line = line .. ('; on the shown map at %.3f, %.3f (0-1)'):fmt(u, v);
        end
        say(line);
    end
    for _, r in ipairs(list or {}) do
        local key = ('%d:%d:%d'):fmt(r.zone, r.floor, r.resource);
        local e = tex_cache[key];
        say(('  floor %d map %d scale %d offset %d,%d file %d%s: %s'):fmt(r.floor, r.number, r.scale, r.ox, r.oy, file_id(r),
            (r == cur.rec) and ' (shown)' or '', e and e.src or (failed[key] or 'not loaded')));
        if (e ~= nil and r == cur.rec and cur.lw ~= nil and #e.lv > 1) then
            say(('    drawn from the %d wide copy at zoom x%.2f'):fmt(cur.lw, cur.zoom));
        end
        local raw = AshitaCore:GetResourceManager():GetFilePath(file_id(r)) or '';
        local rp = raw:match('^[^%z]*');
        say(('    XIPivot: %s; path from Ashita %d bytes, %d after the first NUL'):fmt(pivot_seen[rp] or 'not looked up',
            #rp, #raw - #rp));
        local pic, mn = art_for(rp);
        local art = 'none for this map';
        if (pic ~= nil) then
            art = pic:match('[^\\]+$') .. (mn and (' + ' .. mn .. '.msk') or '');
            if (not ashita.fs.exists(pic)) then art = art .. ' (file missing)'; end
            if (cfg.art == false) then art = art .. ' (turned off)'; end
        end
        say(('    full colour art: %s; your own picture: %s'):fmt(art, override_path(r)
            or ('none (config\\addons\\meebui\\maps\\%d_%d.png or .jpg)'):fmt(r.zone, r.floor)));
    end
    say(('XIPivot overlays: %s'):fmt((pivot == nil) and 'not read yet'
        or (pivot and ('%s in %s'):fmt(table.concat(pivot.list, ', '), pivot.root) or 'none found')));
    if (sheolmap.has(zone)) then
        local r = (cur.rec ~= nil and cur.rec.sheol ~= nil) and cur.rec or nil;
        if (r ~= nil) then
            local e = tex_cache[r.key];
            say(('Sheol floor %s: sheolhelper\'s picture, %.2f yalms a pixel, fit overlap %.2f: %s'):fmt(r.sheol,
                5 / r.scale, r.fit or 0, e and e.src or (failed[r.key] or 'not loaded')));
        else
            say(('Sheol floor pictures: %s'):fmt((cfg.sheol == false) and 'turned off'
                or 'none here (a floor\'s area only; else the drawn map)'));
        end
    end
    say(('Zoom x%.2f (saved for this %s: %s); spot %d,%d; saved in %sminimap.lua'):fmt(cur.zoom,
        (cur.rec ~= nil and cur.rec.sheol ~= nil) and 'zone\'s Sheol pictures' or 'zone',
        tostring(cfg.zooms[cur.zkey or zoom_key(zone)] ~= nil), cfg.x or 0, cfg.y or 0, settings.settings_path()));
    if (cfg.drawn ~= false) then for _, l in ipairs(zonemesh.info()) do say(l); end end
    return out;
end

-- /meebui map [on|off|zoom <1-8>|size <px>|edges map|off|floors on|off|drawn on|off|art on|off|sheol on|off|lock|
-- reload|info]
function M.command(args)
    local a = args[3] and args[3]:lower() or nil;
    local b = args[4] and args[4]:lower() or nil;
    local function save() pcall(settings.save, 'minimap'); end
    if (a == nil or a == 'on' or a == 'off') then
        if (a == nil) then cfg.enabled = not cfg.enabled; else cfg.enabled = (a == 'on'); end
        save();
        return { 'Minimap ' .. (cfg.enabled and 'on.' or 'off.') };
    elseif (a == 'info') then
        return M.info();
    elseif (a == 'zoom' and tonumber(b) ~= nil) then
        cur.zoom = max(1, min(8, tonumber(b)));
        if (cur.zone > 0) then cfg.zooms[cur.zkey or zoom_key(cur.zone)] = cur.zoom; end
        save();
        return { ('Minimap zoom x%.2f for this zone.'):fmt(cur.zoom) };
    elseif (a == 'size' and tonumber(b) ~= nil) then
        cfg.size = max(120, min(600, floor(tonumber(b))));
        save();
        return { ('Minimap size %d px.'):fmt(cfg.size) };
    elseif (a == 'edges' and (b == 'map' or b == 'off')) then
        cfg.edges = b;
        save();
        return { 'Minimap grid edge: ' .. b .. '.' };
    elseif (a == 'floors' and (b == 'on' or b == 'off')) then
        cfg.floors = (b == 'on');
        cur.floor, cur.floor_at = nil, 0;
        save();
        return { 'Minimap floor lookup ' .. b .. '.' };
    elseif (a == 'drawn' and (b == 'on' or b == 'off')) then
        cfg.drawn = (b == 'on');
        zonemesh.reset();
        save();
        return { 'Minimap drawn maps (zones and floors without a client map) ' .. b .. '.' };
    elseif (a == 'art' and (b == 'on' or b == 'off')) then
        cfg.art = (b == 'on');
        M.unload();
        failed, art_bad = {}, {};
        save();
        return { 'Minimap full colour art for the 8-bit maps (Remapster, shipped with MeebUI) ' .. b .. '.' };
    elseif (a == 'sheol' and (b == 'on' or b == 'off')) then
        cfg.sheol = (b == 'on');
        save();
        return { 'Minimap Sheol floor pictures (Odyssey, sheolhelper\'s, shipped with MeebUI) ' .. b .. '.' };
    elseif (a == 'lock') then
        cfg.lock = not cfg.lock;
        save();
        return { 'Minimap ' .. (cfg.lock and 'locked.' or 'unlocked: drag it.') };
    elseif (a == 'reload') then
        M.unload();
        failed = {};
        pivot = nil;
        art_index, art_masks, art_bad = nil, {}, {};
        zonemesh.reset();
        sheolmap.reset();
        return { 'Minimap images reloaded.' };
    end
    return { '/meebui map [on|off] | zoom <1-8> | size <120-600> | edges map|off | floors on|off | drawn on|off | art on|off | sheol on|off | lock | reload | info' };
end

return M;
