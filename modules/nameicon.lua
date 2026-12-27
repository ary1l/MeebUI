--[[
* MeebUI: the game's own small icons for names: the linkshell pearl and the bazaar bag, read from the client's files on this computer
* (nothing of the game's is shipped).
*   where ..... ROM\119\51.DAT, the client's English interface pictures, image chunk 'menu    ustatshd': 8 x 8 cells, the pearl at column 0 row 2, the
*               bag at column 1 row 3 (looked at 12-27 in the stock file and in XiView's, which draws its own there, and matched to the pearl and bag
*               over names in the dev's shot). An XIPivot overlay's file goes first, as it does for the game.
*   pearl ..... grey, times the linkshell's colour, 128 being 1 (matches the shot: a shell of 58 72 70 gives the game's dark green pearl)
*   size ...... each size is averaged down from the picture itself, with a thin dark edge, so it stays sharp at 12 px
--]]

local ffi  = require('ffi');
local bit  = require('bit');
local M = {};
local floor, max, min, band, rshift = math.floor, math.max, math.min, bit.band, bit.rshift;

local CELL = { pearl = { 0, 2 }, bag = { 1, 3 } };
local NAME = 'menu    ustatshd';
local src = nil;           -- nil: not read yet; false: can't be; else { pearl = { w, h, px }, bag = the same }
local why = 'not read yet';
local made, count = {}, 0; -- key -> { tex, ptr, w, h, at }

local function file()
    local path = '';
    for _, id in ipairs({ 5312, 5313, 5320, 53295, 53300, 1, 10, 100 }) do
        path = (AshitaCore:GetResourceManager():GetFilePath(id) or ''):match('^[^%z]*');
        path = path:match('^(.*[\\/])[Rr][Oo][Mm]%d*[\\/]%d+[\\/]%d+%.[Dd][Aa][Tt]$') or '';
        if (path ~= '') then break; end
    end
    if (path == '') then return nil; end
    path = path .. 'ROM\\119\\51.DAT';
    return require('modules/minimap').pivot_path(path) or path;
end

-- the image chunk alone, not the whole 4 MB
local function chunk(path)
    local f = io.open(path, 'rb');
    if (f == nil) then return nil; end
    local at, found = 0, nil;
    for _ = 1, 20000 do
        f:seek('set', at);
        local h = f:read(33);
        if (h == nil or #h < 33) then break; end
        local a, b, c, d = h:byte(5, 8);
        local meta = a + b * 0x100 + c * 0x10000 + d * 0x1000000;
        local len = band(rshift(meta, 7), 0xFFFFF) * 16;
        if (len < 16) then break; end
        if (band(meta, 0x7F) == 0x20 and h:sub(18, 33) == NAME) then f:seek('set', at); found = f:read(len); break; end
        at = at + len;
    end
    f:close();
    return found;
end

-- a cell cut to what is drawn in it: floats r g b (times alpha) a, 0..1
local function cut(px, w, c)
    local n = w / 8;
    local x0, y0 = c[1] * n, c[2] * n;
    local function argb(x, y) return tonumber(px[(y0 + y) * w + x0 + x]); end
    local l, t, r, b = n, n, -1, -1;
    for y = 0, n - 1 do for x = 0, n - 1 do
        if (floor(argb(x, y) / 0x1000000) > 70) then l, r, t, b = min(l, x), max(r, x), min(t, y), max(b, y); end
    end end
    if (r < l) then return nil; end
    local o = { w = r - l + 1, h = b - t + 1, px = {} };
    for y = t, b do for x = l, r do
        local v = argb(x, y);
        local a = floor(v / 0x1000000) / 255;
        local k = #o.px;
        o.px[k + 1], o.px[k + 2], o.px[k + 3], o.px[k + 4] = floor(v / 0x10000) % 256 / 255 * a, floor(v / 0x100) % 256 / 255 * a, v % 256 / 255 * a, a;
    end end
    return o;
end

local function read()
    local mapdat = require('modules/mapdat');
    local path = file();
    if (path == nil) then why = 'no path from Ashita'; return false; end
    local s = chunk(path);
    if (s == nil) then why = 'no such picture in ' .. path; return false; end
    local info, bad = mapdat.parse(s);
    if (info == nil or info.w < 64 or info.w % 32 ~= 0) then why = (bad or 'odd size') .. ' in ' .. path; return false; end
    local n = info.w / 8;
    local px = ffi.new('uint32_t[?]', info.w * n * 4);
    mapdat.decode(s, info, px, info.w, 0, n * 4);
    local o = { pearl = cut(px, info.w, CELL.pearl), bag = cut(px, info.w, CELL.bag) };
    if (o.pearl == nil or o.bag == nil) then why = 'empty picture in ' .. path; return false; end
    why = path;
    return o;
end

-- c averaged to w x h, one px of dark edge round it: a string of w+2 x h+2 BGRA
local function bake(c, w, h, cr, cg, cb)
    local W, H = w + 2, h + 2;
    local P = {};   -- r g b (times a) a for each
    for y = 0, H - 1 do for x = 0, W - 1 do
        local r, g, b, a = 0, 0, 0, 0;
        if (x >= 1 and x <= w and y >= 1 and y <= h) then
            local x1, x2, y1, y2 = (x - 1) * c.w / w, x * c.w / w, (y - 1) * c.h / h, y * c.h / h;
            for sy = floor(y1), min(c.h, math.ceil(y2)) - 1 do for sx = floor(x1), min(c.w, math.ceil(x2)) - 1 do
                local f = (min(x2, sx + 1) - max(x1, sx)) * (min(y2, sy + 1) - max(y1, sy));
                local k = (sy * c.w + sx) * 4;
                r, g, b, a = r + c.px[k + 1] * f, g + c.px[k + 2] * f, b + c.px[k + 3] * f, a + c.px[k + 4] * f;
            end end
            local area = (x2 - x1) * (y2 - y1);
            r, g, b, a = r / area, g / area, b / area, a / area;
        end
        P[y * W + x] = { min(a, r * cr), min(a, g * cg), min(a, b * cb), a };
    end end
    local out = {};
    for y = 0, H - 1 do for x = 0, W - 1 do
        local p, e = P[y * W + x], 0;
        for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
            local q = (x + d[1] >= 0 and x + d[1] < W) and P[(y + d[2]) * W + x + d[1]] or nil;
            if (q ~= nil) then e = max(e, q[4]); end
        end
        local a = p[4] + (1 - p[4]) * e * 0.85;   -- (black under it)
        local d = (a > 0) and 255 / a or 0;
        out[#out + 1] = string.char(min(255, floor(p[3] * d + 0.5)), min(255, floor(p[2] * d + 0.5)), min(255, floor(p[1] * d + 0.5)), min(255, floor(a * 255 + 0.5)));
    end end
    return table.concat(out), W, H;
end

local function texture(s, w, h)
    local d3d8 = require('d3d8');
    local dev = d3d8.get_device();
    if (dev == nil) then return nil; end
    local res, tex = dev:CreateTexture(w, h, 1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED);
    if (res ~= ffi.C.S_OK or tex == nil) then return nil; end
    tex = d3d8.gc_safe_release(tex);
    local hr, lr = tex:LockRect(0, nil, 0);
    if (hr ~= ffi.C.S_OK or lr == nil) then return nil; end
    local pitch, dst = tonumber(lr.Pitch) or 0, ffi.cast('uint8_t*', lr.pBits);
    local p = ffi.cast('const uint8_t*', s);
    if (pitch >= w * 4) then for y = 0, h - 1 do ffi.copy(dst + y * pitch, p + y * w * 4, w * 4); end end
    tex:UnlockRect(0);
    return tex;
end

-- kind: 'pearl' or 'bag'; h: px high without the edge; rgb: the linkshell's colour (0xRRGGBB). { ptr, w, h } with the edge, or nil.
-- Kept until unused for a minute, at most about 60 at a time.
-- One size is made a call of M.left (the caller sets it anew each frame; nil: no limit), and the bigger ones only in steps: making one takes up to
-- a millisecond, and a name's size goes with its distance
M.left = nil;
local STEPS = { 21, 24, 28, 33, 40, 50, 64 };
function M.ready()
    if (src ~= nil) then return; end
    local ok, r = pcall(read);
    if (not ok) then why = tostring(r); r = false; end
    src = r;
end
function M.get(kind, h, rgb)
    M.ready();
    if (not src) then return nil; end
    h = max(6, min(64, floor(h + 0.5)));
    if (h > 18) then for k = 1, #STEPS do if (h <= STEPS[k] + 1 or k == #STEPS) then h = STEPS[k]; break; end end end
    local r, g, b = 128, 128, 128;
    if (kind == 'pearl') then r, g, b = floor(rgb / 0x10000), floor(rgb / 0x100) % 256, rgb % 256; else rgb = 0; end
    local key = ((kind == 'pearl') and 0x40 or 0) * 0x1000000 + h * 0x1000000 + rgb;
    local e, now = made[key], os.clock();
    if (e ~= nil) then e.at = now; return e.ptr and e or nil; end
    if (count >= 60) then
        for k, v in pairs(made) do if (now - v.at > 60 or now < v.at) then made[k] = nil; count = count - 1; end end
        if (count >= 60) then return nil; end
    end
    if (M.left ~= nil) then if (M.left < 1) then return nil; end M.left = M.left - 1; end
    local c = src[kind];
    local s, w, hh = bake(c, max(4, floor(h * c.w / c.h + 0.5)), h, r / 128, g / 128, b / 128);
    local ok, tex = pcall(texture, s, w, hh);
    e = { at = now, w = w, h = hh };
    if (ok and tex ~= nil) then e.tex, e.ptr = tex, tonumber(ffi.cast('uint32_t', tex)); else why = 'no texture: ' .. tostring(tex); end
    made[key] = e; count = count + 1;
    return e.ptr and e or nil;
end
function M.info() return why; end

return M;
