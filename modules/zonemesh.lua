--[[
* MeebUI: drawn maps where the client has none (Odyssey, Sortie areas without a map ...). The zone's collision mesh is
* read from the client's own zone DAT and its floor drawn top-down: no picture, no calibration (world coordinates).
* Built a slice per frame after zoning in. Drawn as a WIN-yalm square round you (N px), redrawn when you change level
* or near its edge, so the scale is the same everywhere (map record scale 5: 512 frame px = WIN yalms).
*
* Format and method: FFXI Navmesh Builder (Xenonsmurf, GPL-3.0; collision extraction after Vulture's dat.cs),
* github.com/Xenonsmurf/FFxi-Navmesh-Builder, src/FFXI Navmesh Builder/Common/dat:
*   zone DAT ...... file id zone + 100 (zone < 256), else zone + 83635 (Types/d_ms.cs); path from
*                   IResourceManager:GetFilePath. Sub-models: RID entries (0x40 bytes from +0x40, count at +0x30) named
*                   'M...': file id at +0x2C, below 600 +100, else +83191 (Types/RID.cs).
*   chunks ........ 16-byte header: name[4], u32 info (type = info & 0x7F, size = 16 * ((info >> 7) & 0x7FFFF) - 16),
*                   then the data (ParseZoneModelDat.cs). 0x1C MZB, 0x36 RID (Types/ResourceType.cs).
*   MZB decode .... when byte 3 >= 0x1B: key = KeyTable[byte 7 ^ 0xFF]; from +8 to (u32 +0 & 0xFFFFFF), runs of
*                   ((key >> 4) & 7) + 16 bytes, XOR 0xFF when key is odd and the run ends before that length,
*                   key += ++count; then the first 16 bytes of each node (u32 +4 & 0xFFFFFF nodes, 0x64 apart from
*                   +0x20) XOR 0x55 (Types/MZB.cs DecodeMzb, KeyTables.cs).
*   collision ..... mesh table: first non-zero i32 from +8; grid: i32 at mesh table +0x10, (byte +0x0C * 10) x
*                   (byte +0x0D * 10) cells of i32 entry offsets; an entry: i32 list to 0: packed cell, then pairs
*                   (transform, geometry). Transform: 16 floats, world = (m0 x + m4 y + m8 z + m12, m1 x + m5 y + m9 z
*                   + m13, m2 x + m6 y + m10 z + m14). Geometry: i32 vertices, i32 normals, i32 triangles, i16 count;
*                   a triangle: 4 u16 (3 vertices, a normal; & 0x3FFF), order reversed when the transform's 3x3
*                   determinant is above 0 (Types/MZB.cs ParseMzb / ParseGridEntry / ParseGridMesh).
*   axes .......... DAT y is up/down: Ashita X = DAT x, Ashita Y = DAT z, Ashita Z (height) = DAT y (Ashita's
*                   position_t is X, Z, Y in memory, sdk/ffxi/entity.h). Checked on each build: the floor under you must
*                   sit at your height (/meebui map info). Which side of a floor is up: the floor under you.
--]]

local ffi = require('ffi');
local bit = require('bit');
local band, bxor, rshift = bit.band, bit.bxor, bit.rshift;
local floor, abs, sqrt, min, max = math.floor, math.abs, math.sqrt, math.min, math.max;

local M = {};

local KEY = {
    0xE2, 0xE5, 0x06, 0xA9, 0xED, 0x26, 0xF4, 0x42, 0x15, 0xF4, 0x81, 0x7F, 0xDE, 0x9A, 0xDE, 0xD0,
    0x1A, 0x98, 0x20, 0x91, 0x39, 0x49, 0x48, 0xA4, 0x0A, 0x9F, 0x40, 0x69, 0xEC, 0xBD, 0x81, 0x81,
    0x8D, 0xAD, 0x10, 0xB8, 0xC1, 0x88, 0x15, 0x05, 0x11, 0xB1, 0xAA, 0xF0, 0x0F, 0x1E, 0x34, 0xE6,
    0x81, 0xAA, 0xCD, 0xAC, 0x02, 0x84, 0x33, 0x0A, 0x19, 0x38, 0x9E, 0xE6, 0x73, 0x4A, 0x11, 0x5D,
    0xBF, 0x85, 0x77, 0x08, 0xCD, 0xD9, 0x96, 0x0D, 0x79, 0x78, 0xCC, 0x35, 0x06, 0x8E, 0xF9, 0xFE,
    0x66, 0xB9, 0x21, 0x03, 0x20, 0x29, 0x1E, 0x27, 0xCA, 0x86, 0x82, 0xE6, 0x45, 0x07, 0xDD, 0xA9,
    0xB6, 0xD5, 0xA2, 0x03, 0xEC, 0xAD, 0x62, 0x45, 0x2D, 0xCE, 0x79, 0xBD, 0x8F, 0x2D, 0x10, 0x18,
    0xE6, 0x0A, 0x6F, 0xAA, 0x6F, 0x46, 0x84, 0x32, 0x9F, 0x29, 0x2C, 0xC2, 0xF0, 0xEB, 0x18, 0x6F,
    0xF2, 0x3A, 0xDC, 0xEA, 0x7B, 0x0C, 0x81, 0x2D, 0xCC, 0xEB, 0xA1, 0x51, 0x77, 0x2C, 0xFB, 0x49,
    0xE8, 0x90, 0xF7, 0x90, 0xCE, 0x5C, 0x01, 0xF3, 0x5C, 0xF4, 0x41, 0xAB, 0x04, 0xE7, 0x16, 0xCC,
    0x3A, 0x05, 0x54, 0x55, 0xDC, 0xED, 0xA4, 0xD6, 0xBF, 0x3F, 0x9E, 0x08, 0x93, 0xB5, 0x63, 0x38,
    0x90, 0xF7, 0x5A, 0xF0, 0xA2, 0x5F, 0x56, 0xC8, 0x08, 0x70, 0xCB, 0x24, 0x16, 0xDD, 0xD2, 0x74,
    0x95, 0x3A, 0x1A, 0x2A, 0x74, 0xC4, 0x9D, 0xEB, 0xAF, 0x69, 0xAA, 0x51, 0x39, 0x65, 0x94, 0xA2,
    0x4B, 0x1F, 0x1A, 0x60, 0x52, 0x39, 0xE8, 0x23, 0xEE, 0x58, 0x39, 0x06, 0x3D, 0x22, 0x6A, 0x2D,
    0xD2, 0x91, 0x25, 0xA5, 0x2E, 0x71, 0x62, 0xA5, 0x0B, 0xC1, 0xE5, 0x6E, 0x43, 0x49, 0x7C, 0x58,
    0x46, 0x19, 0x9F, 0x45, 0x49, 0xC6, 0x40, 0x09, 0xA2, 0x99, 0x5B, 0x7B, 0x98, 0x7F, 0xA0, 0xD0,};

local buffer = require('modules/gcpace').buffer;
local N = 1024;          -- texture size
local WIN = 512;         -- yalms drawn (centred on you; 0.5 yalm per px)
local MOVE = 128;        -- redraw when this far from the centre
local BUDGET = 0.003;    -- s of work per frame
local NEAR, FAR = 4, 12; -- height bands (yalms): your level, levels shown faint
local SLOPE = 0.6;       -- floor: |normal y| above this

local P16, PU16, P32, PF = ffi.typeof('int16_t*'), ffi.typeof('uint16_t*'),
    ffi.typeof('int32_t*'), ffi.typeof('float*');

-- Floor triangles: 6 floats (Ashita x, y of each corner), height, side (+1 / -1).
local tri = { n = 0, cap = 0, xy = nil, h = nil, side = nil };
local function tri_reset()
    tri.n, tri.cap = 0, 65536;
    tri.xy, tri.h, tri.side = buffer('float[?]', tri.cap * 6), buffer('float[?]', tri.cap), buffer('int8_t[?]', tri.cap);
end
local function tri_add(ax, ay, bx, by, cx, cy, h, side)
    if (tri.n >= tri.cap) then
        local cap = tri.cap * 2;
        local xy, hh, sd = buffer('float[?]', cap * 6), buffer('float[?]', cap), buffer('int8_t[?]', cap);
        ffi.copy(xy, tri.xy, tri.n * 6 * 4); ffi.copy(hh, tri.h, tri.n * 4); ffi.copy(sd, tri.side, tri.n);
        tri.xy, tri.h, tri.side, tri.cap = xy, hh, sd, cap;
    end
    local i, o = tri.n, tri.n * 6;
    local xy = tri.xy;
    xy[o], xy[o + 1], xy[o + 2], xy[o + 3], xy[o + 4], xy[o + 5] = ax, ay, bx, by, cx, cy;
    tri.h[i], tri.side[i] = h, side;
    tri.n = i + 1;
end

local st = { zone = -1, co = nil, state = 'idle', why = nil, path = nil, files = 0, meshes = 0, tris = 0,
    x0 = 0, y0 = 0, span = 1, cx = 0, cy = 0, rec = nil, up = 0, fit = nil, baked_h = nil, bake = nil, tex = nil, took = 0 };
M.st = st;

local clock = require('modules/clock').now; -- os.clock counts whole milliseconds in the game
local t_slice = 0;
local function tick()
    if (clock() - t_slice > BUDGET) then coroutine.yield(); t_slice = clock(); end
end

-- A file into a byte buffer, 1 MB per slice (big zone DATs would stall a frame read at once): buffer and size, or nil.
local function read_file(path)
    local f = io.open(path, 'rb');
    if (f == nil) then return nil; end
    local n = f:seek('end') or 0;
    f:seek('set', 0);
    if (n <= 16) then f:close(); return nil; end
    local buf, off = buffer('uint8_t[?]', n), 0;
    while (off < n) do
        local s = f:read(min(1048576, n - off));
        if (s == nil or #s == 0) then break; end
        ffi.copy(buf + off, s, #s);
        off = off + #s;
        tick();
    end
    f:close();
    if (off < n) then return nil; end
    return buf, n;
end

local scratch = { cap = 0, x = nil, y = nil, z = nil };
local function verts(n)
    if (n > scratch.cap) then
        scratch.cap = max(n, scratch.cap * 2, 4096);
        scratch.x, scratch.y, scratch.z = ffi.new('float[?]', scratch.cap), ffi.new('float[?]', scratch.cap),
            ffi.new('float[?]', scratch.cap);
    end
    return scratch.x, scratch.y, scratch.z;
end

-- One MZB block: decode in place, add its floor triangles.
local function mzb(p, size)
    local function i32(o) return ffi.cast(P32, p + o)[0]; end
    if (size < 0x40) then return; end
    if (p[3] >= 0x1B) then
        local len = min(band(i32(0), 0xFFFFFF), size);
        local key, count, pos = KEY[bxor(p[7], 0xFF) + 1], 0, 8;
        while (pos < len) do
            local run = band(rshift(key, 4), 7) + 16;
            if (band(key, 1) == 1 and pos + run < len) then
                for i = pos, pos + run - 1 do p[i] = bxor(p[i], 0xFF); end
            end
            count = count + 1;
            key = key + count;
            pos = pos + run;
            if (band(count, 4095) == 0) then tick(); end
        end
        local nodes = band(i32(4), 0xFFFFFF);
        for i = 0, nodes - 1 do
            local o = 0x20 + i * 0x64;
            if (o + 16 > size) then break; end
            for j = o, o + 15 do p[j] = bxor(p[j], 0x55); end
        end
        tick();
    end
    local mo, mesh = 8, 0;
    while (mo < 0x40) do mesh = i32(mo); if (mesh ~= 0) then break; end mo = mo + 4; end
    if (mesh <= 0 or mesh + 0x14 > size) then return; end
    local grid = i32(mesh + 0x10);
    if (grid <= 0 or grid >= size) then return; end
    local gw, gh = p[0x0C] * 10, p[0x0D] * 10;
    local seen = {};
    for cy = 0, gh - 1 do
        tick();
        for cx = 0, gw - 1 do
            local co = grid + (cy * gw + cx) * 4;
            if (co + 4 > size) then break; end
            local e = i32(co);
            if (e > 0 and e + 4 <= size) then
                local o = e + 4; -- skip the packed cell
                while (o + 8 <= size) do
                    local vis, geo = i32(o), i32(o + 4);
                    if (vis <= 0 or geo <= 0 or vis + 64 > size or geo + 16 > size) then break; end
                    o = o + 8;
                    local k = vis * 4294967296 + geo;
                    if (not seen[k]) then
                        seen[k] = true;
                        st.meshes = st.meshes + 1;
                        local m = ffi.cast(PF, p + vis);
                        local vo, no, to = i32(geo), i32(geo + 4), i32(geo + 8);
                        local tc = ffi.cast(P16, p + geo + 0x0C)[0];
                        local nv = floor((no - vo) / 12);
                        if (vo > 0 and nv > 0 and tc > 0 and vo + nv * 12 <= size and to > 0 and to + tc * 8 <= size) then
                            local X, Y, Z = verts(nv);
                            local v = ffi.cast(PF, p + vo);
                            for i = 0, nv - 1 do
                                local x, y, z = v[i * 3], v[i * 3 + 1], v[i * 3 + 2];
                                X[i] = m[0] * x + m[4] * y + m[8] * z + m[12];
                                Y[i] = m[1] * x + m[5] * y + m[9] * z + m[13];
                                Z[i] = m[2] * x + m[6] * y + m[10] * z + m[14];
                            end
                            local det = m[0] * (m[5] * m[10] - m[6] * m[9]) - m[1] * (m[4] * m[10] - m[6] * m[8])
                                + m[2] * (m[4] * m[9] - m[5] * m[8]);
                            local t = ffi.cast(PU16, p + to);
                            for i = 0, tc - 1 do
                                local a, b, c = band(t[i * 4], 0x3FFF), band(t[i * 4 + 1], 0x3FFF), band(t[i * 4 + 2], 0x3FFF);
                                if (det > 0) then a, c = c, a; end
                                if (a < nv and b < nv and c < nv) then
                                    local e1x, e1y, e1z = X[b] - X[a], Y[b] - Y[a], Z[b] - Z[a];
                                    local e2x, e2y, e2z = X[c] - X[a], Y[c] - Y[a], Z[c] - Z[a];
                                    local nx, ny, nz = e1y * e2z - e1z * e2y, e1z * e2x - e1x * e2z, e1x * e2y - e1y * e2x;
                                    local l = sqrt(nx * nx + ny * ny + nz * nz);
                                    if (l > 1e-6 and abs(ny) > SLOPE * l) then
                                        tri_add(X[a], Z[a], X[b], Z[b], X[c], Z[c], (Y[a] + Y[b] + Y[c]) / 3, (ny > 0) and 1 or -1);
                                    end
                                end
                            end
                            st.tris = st.tris + tc;
                        end
                        tick();
                    end
                end
            end
        end
    end
end

-- Walk a DAT's chunks: MZB blocks parsed; RID 'M' entries' file ids returned.
local function walk(buf, n, subs)
    local pos = 0;
    while (pos + 16 <= n) do
        local info = ffi.cast(P32, buf + pos + 4)[0];
        local kind = band(info, 0x7F);
        local size = 16 * band(rshift(info, 7), 0x7FFFF) - 16;
        if (size < 0 or pos + 16 + size > n) then break; end
        local p = buf + pos + 16;
        if (kind == 0x1C) then
            mzb(p, size);
        elseif (kind == 0x36 and subs ~= nil and size >= 0x40) then
            local count = ffi.cast(P32, p + 0x30)[0];
            for i = 0, count - 1 do
                local e = 0x40 + i * 0x40;
                if (e + 0x30 > size) then break; end
                local c = p[e + 0x24];
                if (c == 77 or c == 109) then -- 'M' / 'm'
                    local id = ffi.cast(P32, p + e + 0x2C)[0];
                    if (id > 0) then subs[#subs + 1] = (id < 600) and (id + 100) or (id + 83191); end
                end
            end
        end
        pos = pos + 16 + size;
        tick();
    end
end

local function build(zone)
    t_slice = clock();
    local t0 = clock();
    tri_reset();
    local rm = AshitaCore:GetResourceManager();
    local id = (zone < 256) and (zone + 100) or (zone + 83635);
    local path = (rm:GetFilePath(id) or ''):match('^[^%z]*'); -- cut at the first NUL (the path can come back padded)
    st.path = path;
    if (path == nil or path == '') then st.state, st.why = 'failed', ('no file for id %d'):format(id); return; end
    local buf, n = read_file(path);
    if (buf == nil) then st.state, st.why = 'failed', 'cannot read ' .. path; return; end
    local subs, done = {}, { [id] = true };
    walk(buf, n, subs);
    st.files = 1;
    buf = nil;
    for _, sid in ipairs(subs) do
        if (not done[sid]) then
            done[sid] = true;
            local sp = (rm:GetFilePath(sid) or ''):match('^[^%z]*');
            local sb, sn = nil, 0;
            if (sp ~= nil and sp ~= '') then sb, sn = read_file(sp); end
            if (sb ~= nil) then walk(sb, sn, nil); st.files = st.files + 1; end
        end
    end
    if (tri.n == 0) then st.state, st.why = 'failed', 'no floor found in ' .. path; return; end
    local x0, y0, x1, y1 = 1e9, 1e9, -1e9, -1e9;
    local xy = tri.xy;
    for i = 0, tri.n * 6 - 1, 2 do
        local x, y = xy[i], xy[i + 1];
        if (x < x0) then x0 = x; end
        if (x > x1) then x1 = x; end
        if (y < y0) then y0 = y; end
        if (y > y1) then y1 = y; end
    end
    st.x0, st.y0, st.span = x0, y0, max(x1 - x0, y1 - y0);
    st.took = clock() - t0;
    st.state = 'ready';
end

-- Height of the floor triangle i at (x, y), or nil when (x, y) is outside it.
local function inside(i, x, y)
    local o = i * 6;
    local xy = tri.xy;
    local ax, ay, bx, by, cx, cy = xy[o], xy[o + 1], xy[o + 2], xy[o + 3], xy[o + 4], xy[o + 5];
    local d = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy);
    if (abs(d) < 1e-9) then return false; end
    local l1 = ((by - cy) * (x - cx) + (cx - bx) * (y - cy)) / d;
    local l2 = ((cy - ay) * (x - cx) + (ax - cx) * (y - cy)) / d;
    return l1 >= 0 and l2 >= 0 and l1 + l2 <= 1;
end

-- The floor under (x, y) nearest height h: its index and height difference.
local function under(x, y, h)
    local best, bd = nil, 1e9;
    for i = 0, tri.n - 1 do
        local d = abs(tri.h[i] - h);
        if (d < bd and inside(i, x, y)) then best, bd = i, d; end
    end
    return best, bd;
end

-- Draw the floor at your level (and faint levels near it) into a BGRA buffer.
local COL_BG, COL_FAR, COL_NEAR, COL_EDGE = 0x00000000, 0xA0263241, 0xF0455A70, 0xFFB4CCE2; -- 0xAARRGGBB

-- The map record for a window whose top-left is (x0, top) (meebMinimap's to_uv: u = (x - x0) / WIN, v = (top - y) / WIN).
local function window_rec(zone, x0, top)
    local s = 512 / WIN;
    return { zone = zone, floor = -1, number = 0, flags = 0, scale = 5 * s, resource = 0, ox = x0 * s, oy = -top * s,
        drawn = true };
end

local function bake(px, py, ph, cx, cy)
    t_slice = clock();
    if (st.up == 0) then
        local i, d = under(px, py, ph);
        st.fit = d;
        if (i ~= nil and d < 2.5) then st.up = tri.side[i]; end
    end
    tick();
    st.lv = st.lv or ffi.new('uint8_t[?]', N * N);
    st.px = st.px or buffer('uint32_t[?]', N * N);
    local lv = st.lv;
    ffi.fill(lv, N * N, 0);
    local k = N / WIN;
    local x0, top = cx - WIN / 2, cy + WIN / 2;
    local x1, bottom = x0 + WIN, top - WIN;
    local xy, hs, sd, up = tri.xy, tri.h, tri.side, st.up;
    for i = 0, tri.n - 1 do
        if (up == 0 or sd[i] == up) then
            local d = abs(hs[i] - ph);
            local l = (d <= NEAR) and 2 or (d <= FAR) and 1 or 0;
            local o = i * 6;
            if (l > 0 and max(xy[o], xy[o + 2], xy[o + 4]) >= x0 and min(xy[o], xy[o + 2], xy[o + 4]) <= x1
                and max(xy[o + 1], xy[o + 3], xy[o + 5]) >= bottom and min(xy[o + 1], xy[o + 3], xy[o + 5]) <= top) then
                local ax, ay = (xy[o] - x0) * k, (top - xy[o + 1]) * k;
                local bx, by = (xy[o + 2] - x0) * k, (top - xy[o + 3]) * k;
                local cx, cy = (xy[o + 4] - x0) * k, (top - xy[o + 5]) * k;
                local minx, maxx = max(0, floor(min(ax, bx, cx))), min(N - 1, floor(max(ax, bx, cx)));
                local miny, maxy = max(0, floor(min(ay, by, cy))), min(N - 1, floor(max(ay, by, cy)));
                local d0 = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy);
                if (abs(d0) > 1e-9) then
                    for yy = miny, maxy do
                        local fy = yy + 0.5;
                        for xx = minx, maxx do
                            local fx = xx + 0.5;
                            local l1 = ((by - cy) * (fx - cx) + (cx - bx) * (fy - cy)) / d0;
                            local l2 = ((cy - ay) * (fx - cx) + (ax - cx) * (fy - cy)) / d0;
                            if (l1 >= -0.02 and l2 >= -0.02 and l1 + l2 <= 1.02) then
                                local q = yy * N + xx;
                                if (lv[q] < l) then lv[q] = l; end
                            end
                        end
                    end
                    -- tiny triangles: at least their centre pixel
                    local q = floor((ay + by + cy) / 3) * N + floor((ax + bx + cx) / 3);
                    if (q >= 0 and q < N * N and lv[q] < l) then lv[q] = l; end
                end
            end
        end
        if (band(i, 1023) == 0) then tick(); end
    end
    -- specks (bits of props at your level): a pixel of your level with under 2 such neighbours goes faint
    for yy = 1, N - 2 do
        local r = yy * N;
        for xx = 1, N - 2 do
            local q = r + xx;
            if (lv[q] == 2) then
                local c = 0;
                if (lv[q - 1] == 2) then c = c + 1; end
                if (lv[q + 1] == 2) then c = c + 1; end
                if (lv[q - N] == 2) then c = c + 1; end
                if (lv[q + N] == 2) then c = c + 1; end
                if (c < 2) then lv[q] = 1; end
            end
        end
        if (band(yy, 127) == 0) then tick(); end
    end
    local buf = st.px;
    for yy = 0, N - 1 do
        local r = yy * N;
        for xx = 0, N - 1 do
            local q = r + xx;
            local l = lv[q];
            if (l == 2) then
                local edge = (xx == 0 or xx == N - 1 or yy == 0 or yy == N - 1)
                    or lv[q - 1] ~= 2 or lv[q + 1] ~= 2 or lv[q - N] ~= 2 or lv[q + N] ~= 2;
                buf[q] = edge and COL_EDGE or COL_NEAR;
            elseif (l == 1) then
                buf[q] = COL_FAR;
            else
                buf[q] = COL_BG;
            end
        end
        if (band(yy, 63) == 0) then tick(); end
    end
    return buf, window_rec(st.zone, x0, top);
end

-- Each frame: the drawn map for this zone at your height, or nil and a state ('building' / reason).
-- upload(key, w, h, buf) -> texture entry (meebMinimap's).
function M.get(zone, px, py, ph, upload)
    if (zone ~= st.zone) then
        st.zone, st.co, st.state, st.why, st.rec, st.up, st.fit, st.baked_h, st.bake, st.tex = zone, nil, 'idle', nil, nil, 0, nil, nil, nil, nil;
        st.meshes, st.tris, st.files = 0, 0, 0;
        tri.n = 0;
    end
    if (st.state == 'failed') then return nil, st.why; end
    if (st.state == 'idle') then
        st.state = 'building';
        st.co = coroutine.create(function () build(zone); end);
    end
    if (st.state == 'building') then
        local ok, err = coroutine.resume(st.co);
        if (not ok) then st.state, st.why = 'failed', tostring(err); return nil, st.why; end
        if (st.state == 'building') then return nil, 'building'; end
        st.co = nil;
    end
    -- ready: (re)draw when your level changed, or meebMinimap dropped the texture (its cache holds 3; release() clears
    -- an entry's id). The entry has no tex field: testing one (from before the cache kept smaller copies) dropped the
    -- map every frame after it was drawn, so it was drawn again and again (Dynamis - Jeuno [D], in game, 2026-12).
    if (st.tex ~= nil and st.tex.id == nil) then st.tex, st.baked_h = nil, nil; end
    if (st.bake == nil and (st.baked_h == nil or abs(ph - st.baked_h) > 2
        or abs(px - st.cx) > MOVE or abs(py - st.cy) > MOVE)) then
        local h, cx, cy = ph, floor(px / 32 + 0.5) * 32, floor(py / 32 + 0.5) * 32;
        st.bake = { h = h, cx = cx, cy = cy, co = coroutine.create(function () return bake(px, py, h, cx, cy); end) };
    end
    if (st.bake ~= nil) then
        local ok, buf, rec = coroutine.resume(st.bake.co);
        if (not ok) then st.state, st.why, st.bake = 'failed', tostring(buf), nil; return nil, st.why; end
        if (coroutine.status(st.bake.co) == 'dead') then
            local e = upload(('drawn:%d'):format(zone), N, N, buf);
            if (e ~= nil) then st.tex, st.rec = e, rec; end
            st.baked_h, st.cx, st.cy, st.bake = st.bake.h, st.bake.cx, st.bake.cy, nil;
        end
    end
    if (st.tex == nil) then return nil, 'building'; end
    st.tex.used = os.clock(); -- meebMinimap's cache compares os.clock() stamps (store, image)
    return st.tex, st.rec;
end

function M.info()
    local out = {};
    out[1] = ('Drawn map: %s%s'):format(st.state, st.why and (': ' .. st.why) or '');
    if (st.path) then out[#out + 1] = ('  zone DAT %s, %d file(s), %d meshes, %d triangles, %d floor'):format(st.path, st.files, st.meshes, st.tris, tri.n); end
    if (st.state == 'ready') then out[#out + 1] = ('  floors span x %.0f..%.0f, y %.0f..%.0f; read in %.2fs; drawn round %.0f, %.0f'):format(st.x0, st.x0 + st.span, st.y0, st.y0 + st.span, st.took, st.cx, st.cy); end
    out[#out + 1] = ('  floor under you: %s; up side %d'):format(st.fit and ('%.2f yalms from your height'):format(st.fit) or 'not found', st.up);
    return out;
end

function M.reset() st.zone = -1; end
M._tri, M._tri_reset, M._tri_add = tri, tri_reset, tri_add; -- tests

return M;
