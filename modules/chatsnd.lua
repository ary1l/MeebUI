-- meebChat's sounds: the built-in ones (sounds\\*.wav, made for MeebUI), your own .mp3 or .wav files and a volume.
-- Played with ashita.misc.play_sound (PlaySoundA, SND_FILENAME | SND_ASYNC; Ashita annotations misc.lua, addons/chatmon),
-- which plays .wav only and has no volume. So an .mp3, a longer file, an unusual .wav or anything under 100% is written once as a
-- plain .wav (config\\addons\\<addon>\\soundcache\\) and that is played: later it is only looked up, never decoded again.
-- .mp3: Windows' own decoder through its Audio Compression Manager (msacm32.dll; l3codeca.acm, "decode only", comes with
-- Windows), one frame a call as NAudio does it (MPEGLAYER3WAVEFORMAT: Microsoft's mmreg.h page). Nothing to install.
-- What a file is goes by what is in it, not by its name. The first M.SECS seconds are used, whatever its length.
-- PlaySound plays Windows' own ding for a file it can't play, so nothing it can't play is handed to it.
-- Your own files: config\\addons\\<addon>\\sounds\\ (outside addons\\, where updates write).
local ffi = require('ffi');
local M = { };

M.BUILT = { { 'tell', 'Chime' }, { 'word', 'Soft' }, { 'bell', 'Bell' }, { 'wood', 'Wood' }, { 'drop', 'Drop' },
    { 'triple', 'Triple' }, { 'harp', 'Harp' } };
M.VOLUMES = { { 25, '25%' }, { 50, '50%' }, { 75, '75%' }, { 100, '100%' } };
M.SECS = 10;               -- seconds of a file that are used
local FADE = 0.15;         -- the last of them, fading out, when the file is longer
local OWN = 'my:';         -- an own file's key: 'my:<file name>'

local function conf(sub) return ('%sconfig\\addons\\%s\\%s\\'):format(AshitaCore:GetInstallPath(), addon.name, sub); end
function M.dir() return conf('sounds'); end

local function u16(s, i) local a, b = s:byte(i, i + 1); return a + b * 256; end
local function u32(s, i) local a, b, c, d = s:byte(i, i + 3); return a + b * 256 + c * 65536 + d * 16777216; end
local function le(n, k) local o = { }; for i = 1, k do o[i] = string.char(n % 256); n = math.floor(n / 256); end return table.concat(o); end

-- the start of a file, enough for M.SECS: past an .mp3's tag (cover pictures), 512 KB of it, 4 MB of anything else
local function read(path)
    local f = io.open(path, 'rb');
    if (f == nil) then return nil, 'missing'; end
    local size = f:seek('end') or 0;
    f:seek('set', 0);
    local h = f:read(12) or '';
    local at, want = 0, 4 * 1024 * 1024;
    if (h:sub(1, 3) == 'ID3' and #h >= 10) then
        local a, b, c, d = h:byte(7, 10);
        at = 10 + (a % 128) * 2097152 + (b % 128) * 16384 + (c % 128) * 128 + d % 128;
    end
    if (h:sub(1, 4) ~= 'RIFF') then want = 512 * 1024; end
    f:seek('set', at);
    local d = f:read(want);
    f:close();
    if (d == nil or #d == 0) then return nil, 'bad'; end
    return d, size;
end

-- a .wav's parts: { tag, ch, rate, bits, at (first data byte, 1-based), n (bytes there), all (bytes the file says), fmt (its format bytes) }
function M.parse(s)
    if (type(s) ~= 'string' or #s < 44 or s:sub(1, 4) ~= 'RIFF' or s:sub(9, 12) ~= 'WAVE') then return nil; end
    local i, r = 13, nil;
    while (i + 7 <= #s) do
        local id, n = s:sub(i, i + 3), u32(s, i + 4);
        if (id == 'fmt ') then
            if (n < 16 or i + 7 + n > #s) then return nil; end
            r = { tag = u16(s, i + 8), ch = u16(s, i + 10), rate = u32(s, i + 12), bits = u16(s, i + 22), fmt = s:sub(i + 8, i + 7 + n) };
            if (r.tag == 0xFFFE and n >= 40) then r.tag = u16(s, i + 32); end   -- extensible: the real format is in its GUID
            if (r.ch < 1 or r.ch > 8 or r.rate < 1000 or r.rate > 400000) then return nil; end
        elseif (id == 'data') then
            if (r == nil) then return nil; end
            r.at, r.n, r.all = i + 8, math.min(n, #s - i - 7), n;
            return (r.n > 0) and r or nil;
        end
        i = i + 8 + n + (n % 2);
    end
    return nil;
end

-- an .mp3's frames: { rate, ch, spf (samples a frame), br (first frame's bits a second), len (its bytes), f = { first byte, bytes, ... } }
local BR1 = { 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320 };
local BR2 = { 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160 };
local HZ = { [0] = 44100, 48000, 32000 };
local function frame(s, i)
    local a, b, c, d = s:byte(i, i + 3);
    if (d == nil or a ~= 0xFF or b < 0xE0) then return nil; end
    local ver, layer = math.floor(b / 8) % 4, math.floor(b / 2) % 4;   -- 3: MPEG 1, 2: MPEG 2, 0: 2.5; layer 1: III
    local bi, hi = math.floor(c / 16), math.floor(c / 4) % 4;
    if (ver == 1 or layer ~= 1 or bi == 0 or bi == 15 or hi == 3) then return nil; end
    local hz = HZ[hi] / ((ver == 3) and 1 or ((ver == 2) and 2 or 4));
    local br = ((ver == 3) and BR1 or BR2)[bi] * 1000;
    return math.floor(((ver == 3) and 144 or 72) * br / hz) + math.floor(c / 2) % 2, hz, (d >= 192) and 1 or 2, br, (ver == 3) and 1152 or 576;
end
function M.frames(s)
    local i, r = 1, nil;
    while (true) do   -- the first frame: two more like it right behind it (or the file's end)
        i = s:find('\255', i, true);
        if (i == nil or i > 65536) then return nil; end
        local n, hz, ch, br, spf = frame(s, i);
        if (n ~= nil) then
            local n2, hz2 = frame(s, i + n);
            local n3, hz3 = nil, nil;
            if (n2 ~= nil) then n3, hz3 = frame(s, i + n + n2); end
            if ((hz2 == hz and (hz3 == hz or i + n + n2 + 3 > #s)) or (i > 0 and i == 1 and i + n - 1 == #s)) then
                r = { rate = hz, ch = ch, spf = spf, br = br, len = n, f = { } };
                break;
            end
        end
        i = i + 1;
    end
    local info = s:sub(i, i + 47);   -- (a header some encoders write first: no sound in it)
    if (info:find('Xing', 1, true) or info:find('Info', 1, true) or info:find('VBRI', 1, true)) then i = i + r.len; end
    local most = math.ceil((M.SECS + 0.5) * r.rate / r.spf);
    while (#r.f / 2 < most) do
        local n, hz = frame(s, i);
        if (n == nil or hz ~= r.rate or i + n - 1 > #s) then break; end
        r.f[#r.f + 1], r.f[#r.f + 2] = i, n;
        i = i + n;
    end
    return (#r.f > 0) and r or nil;
end

-- Windows' decoder: bytes in the format fmt (WAVEFORMATEX and what follows it) -> 16-bit samples. parts: { first byte, bytes, ... }
local acm = nil;
local function lib()
    if (acm == nil) then
        local ok = pcall(ffi.cdef, [[
            typedef struct { unsigned int cb; unsigned int st; void* user; const unsigned char* src; unsigned int nsrc; unsigned int used;
                void* suser; unsigned char* dst; unsigned int ndst; unsigned int got; void* duser; unsigned int res[20]; } meeb_acmhdr;
            int __stdcall acmStreamOpen(void** has, void* had, const void* src, const void* dst, void* filter, uintptr_t cb, uintptr_t inst, unsigned int flags);
            int __stdcall acmStreamPrepareHeader(void* has, meeb_acmhdr* h, unsigned int flags);
            int __stdcall acmStreamConvert(void* has, meeb_acmhdr* h, unsigned int flags);
            int __stdcall acmStreamUnprepareHeader(void* has, meeb_acmhdr* h, unsigned int flags);
            int __stdcall acmStreamClose(void* has, unsigned int flags);
        ]]);
        local okl, l = pcall(ffi.load, 'msacm32');
        acm = (ok and okl) and l or false;
    end
    return acm;
end
local function acm_decode(s, fmt, rate, ch, parts)
    local L = lib();
    if (not L) then return nil; end
    local has = ffi.new('void*[1]');
    local pcm = le(1, 2) .. le(ch, 2) .. le(rate, 4) .. le(rate * ch * 2, 4) .. le(ch * 2, 2) .. le(16, 2) .. le(0, 2);
    if (L.acmStreamOpen(has, nil, fmt, pcm, nil, 0, 0, 0) ~= 0) then return nil; end
    local big = 0;
    for k = 2, #parts, 2 do big = math.max(big, parts[k]); end
    local cap = 65536;
    local src, dst = ffi.new('unsigned char[?]', big + 16), ffi.new('unsigned char[?]', cap);
    local h = ffi.new('meeb_acmhdr');
    local size = (ffi.sizeof('void*') == 4) and 84 or 124;   -- sizeof(ACMSTREAMHEADER)
    h.cb, h.src, h.nsrc, h.dst, h.ndst = size, src, big, dst, cap;
    local out, got, most = { }, 0, (M.SECS + 0.5) * rate * ch * 2;
    if (L.acmStreamPrepareHeader(has[0], h, 0) == 0) then
        for k = 1, #parts, 2 do
            local at, left, first = parts[k] - 1, parts[k + 1], k == 1;
            local p = ffi.cast('const unsigned char*', s);
            while (left > 0) do
                ffi.copy(src, p + at, left);
                h.nsrc, h.used, h.got = left, 0, 0;
                if (L.acmStreamConvert(has[0], h, first and 0x14 or 0x04) ~= 0) then left = 0; break; end   -- START | BLOCKALIGN
                first = false;
                if (h.got > 0) then out[#out + 1] = ffi.string(dst, h.got); got = got + h.got; end
                if (h.used == 0) then break; end
                at, left = at + h.used, left - h.used;
                if (got > most) then break; end
            end
            if (got > most) then break; end
        end
        h.nsrc, h.used, h.got = 0, 0, 0;   -- what the decoder still holds
        if (L.acmStreamConvert(has[0], h, 0x24) == 0 and h.got > 0) then out[#out + 1] = ffi.string(dst, h.got); end
        h.nsrc, h.ndst = big, cap;   -- (as they were prepared)
        L.acmStreamUnprepareHeader(has[0], h, 0);
    end
    L.acmStreamClose(has[0], 0);
    out = table.concat(out);
    return (#out >= ch * 2) and out or nil;
end

-- any file's samples: a buffer of int16_t, how many, rate, channels, and whether it was cut; nil, why
local function samples(s)
    local w = M.parse(s);
    local rate, ch, raw, bytes, get = nil, nil, nil, nil, nil;
    if (w ~= nil and ((w.tag == 1 and (w.bits == 8 or w.bits == 16 or w.bits == 24 or w.bits == 32)) or (w.tag == 3 and (w.bits == 32 or w.bits == 64)))) then
        rate, ch, bytes = w.rate, w.ch, w.bits / 8;
        local p = ffi.cast('const unsigned char*', s) + (w.at - 1);
        raw = w.n;
        local v32, v64, b = ffi.new('float[1]'), ffi.new('double[1]'), nil;
        if (w.tag == 3) then
            b = (bytes == 4) and v32 or v64;
            get = function (i) ffi.copy(b, p + i, bytes); return b[0] * 32767; end
        elseif (bytes == 1) then get = function (i) return (p[i] - 128) * 256; end
        else   -- the two top bytes
            get = function (i) local v = p[i + bytes - 2] + p[i + bytes - 1] * 256; return (v >= 32768) and (v - 65536) or v; end
        end
    else
        local fmt, parts, why = nil, nil, 'bad';
        if (w ~= nil) then
            rate, ch, fmt = w.rate, w.ch, w.fmt;
            if (#fmt < 18) then fmt = fmt .. le(0, 2); end
            local step = math.max(1, u16(fmt, 13));
            step = step * math.max(1, math.floor(16384 / step));   -- (whole blocks a call)
            parts = { };
            for i = 0, w.n - 1, step do parts[#parts + 1], parts[#parts + 2] = w.at + i, math.min(step, w.n - i); end
        else
            local m = M.frames(s);
            if (m == nil) then return nil, 'bad'; end
            rate, ch, parts, why = m.rate, m.ch, m.f, 'mp3';
            fmt = le(0x55, 2) .. le(ch, 2) .. le(rate, 4) .. le(m.br / 8, 4) .. le(1, 2) .. le(0, 2) .. le(12, 2)
                .. le(1, 2) .. le(0, 4) .. le(m.len, 2) .. le(1, 2) .. le(0, 2);
        end
        local ok, d = pcall(acm_decode, s, fmt, rate, ch, parts);
        if (not ok or d == nil) then return nil, why; end
        s, raw, bytes = d, #d, 2;
        local p = ffi.cast('const int16_t*', d);
        get = function (i) return p[i / 2]; end
    end
    local n = math.floor(raw / bytes / ch) * ch;
    local top = math.floor(M.SECS * rate) * ch;
    local cut = n > top or (w ~= nil and w.all > w.n + 8);
    n = math.min(n, top);
    if (n < 1) then return nil, 'bad'; end
    return get, n, rate, ch, cut, bytes, s;   -- (s: kept while get reads it)
end
-- the same sound as a plain 16-bit .wav at vol percent, its first M.SECS seconds; nil, why
function M.plain(s, vol)
    local get, n, rate, ch, cut, bytes, keep = samples(s);
    if (get == nil) then return nil, n; end
    local b = ffi.new('int16_t[?]', n);
    local k, fade = vol / 100, cut and math.min(n, math.floor(FADE * rate) * ch) or 0;
    for i = 0, n - 1 do
        local v = get(i * bytes) * k;
        if (i >= n - fade) then v = v * (n - i) / fade; end
        v = (v >= 0) and math.floor(v + 0.5) or math.ceil(v - 0.5);
        b[i] = (v > 32767) and 32767 or ((v < -32768) and -32768 or v);
    end
    local d = ffi.string(b, n * 2);
    if (keep == nil) then return nil, 'bad'; end
    return 'RIFF' .. le(36 + #d, 4) .. 'WAVEfmt ' .. le(16, 4) .. le(1, 2) .. le(ch, 2) .. le(rate, 4) .. le(rate * ch * 2, 4)
        .. le(ch * 2, 2) .. le(16, 2) .. 'data' .. le(#d, 4) .. d, n / ch / rate;
end

local function own(key) return (type(key) == 'string' and key:sub(1, #OWN) == OWN) and key:sub(#OWN + 1) or nil; end
local function exists(p) return ashita.fs.exists(p) == true; end
local ready = { };   -- key .. volume -> { the file to play, its seconds }, or false (can't be played)
local why_of = { };  -- key -> why, for the settings
-- the file to play and its seconds; false, why. Reads the file; decodes it only when there is no copy of it yet, or fresh
local function find(key, vol, fresh)
    local mine = own(key);
    if (mine ~= nil and (mine == '' or mine:find('[\\/:]'))) then return false, 'bad'; end
    local src = (mine ~= nil) and (M.dir() .. mine) or (addon.path .. '\\sounds\\' .. tostring(key) .. '.wav');
    local s, size = read(src);
    if (s == nil) then return false, size; end
    local w = M.parse(s);
    local secs = w ~= nil and w.bits > 0 and w.all / (w.rate * w.ch * w.bits / 8) or nil;
    local as_is = w ~= nil and w.tag == 1 and (w.bits == 8 or w.bits == 16 or w.bits == 24) and secs <= M.SECS and src:lower():find('%.wav$') ~= nil;
    if (vol >= 100 and as_is) then return src, secs; end
    local sum, mark = 0, size % 1000003;   -- (two names that read alike once cleaned stay two files; mark: another file under the same name)
    for i = 1, #key do sum = (sum * 31 + key:byte(i)) % 1000003; end
    for i = 1, #s, math.max(1, math.floor(#s / 2000)) do mark = (mark * 31 + s:byte(i)) % 1000003; end
    local pre = ('%s-%d-'):format(key:gsub('[^%w]+', '_'), sum);
    local dir = conf('soundcache');
    local dst = ('%s%s%d-%d.wav'):format(dir, pre, mark, vol);
    if (not fresh and exists(dst)) then
        local f = io.open(dst, 'rb');
        local h = f ~= nil and f:read(44) or '';
        local n = f ~= nil and f:seek('end') or 0;
        if (f ~= nil) then f:close(); end
        if (#h == 44 and n == u32(h, 41) + 44) then return dst, u32(h, 41) / u32(h, 29); end
    end
    local q, len = M.plain(s, vol);
    if (q == nil) then return false, len; end
    ashita.fs.create_directory(dir);
    local f = io.open(dst, 'wb');
    if (f == nil) then   -- (can't write there: at full volume rather than not at all)
        if (as_is) then return src, secs; end
        return false, 'write';
    end
    f:write(q);
    f:close();
    -- copies of what was under this name before
    local ok, got = pcall(ashita.fs.get_directory, dir, '.*');
    for _, x in pairs((ok and type(got) == 'table') and got or { }) do
        local file = tostring(x):match('([^\\/]+)$') or '';
        if (file:sub(1, #pre) == pre and file:find('^%d+%-%d+%.wav$', #pre + 1) ~= nil and file:sub(#pre + 1, #pre + #tostring(mark) + 1) ~= mark .. '-') then
            os.remove(dir .. file);
        end
    end
    return dst, len;
end
local function vol_of(vol) return math.max(5, math.min(100, math.floor(tonumber(vol) or 100))); end
-- gets a sound ready to play, so nothing is read or decoded when it has to play. fresh: look at the file again (it was just
-- picked). Its seconds; false, why ('missing' | 'bad' | 'mp3' | 'write')
function M.ready(key, vol, fresh)
    vol = vol_of(vol);
    local k = tostring(key) .. '\n' .. vol;
    if (fresh or ready[k] == nil) then
        local ok, p, x = pcall(find, key, vol, fresh);
        ready[k] = (ok and p) and { p, tonumber(x) or 1 } or false;
        why_of[key or ''] = (not ready[k]) and (ok and x or 'bad') or nil;
    end
    if (not ready[k]) then return false, why_of[key or ''] or 'bad'; end
    return ready[k][2];
end
-- plays it: its seconds; false, why when nothing plays
function M.play(key, vol, fresh)
    vol = vol_of(vol);
    local k = tostring(key) .. '\n' .. vol;
    if (ready[k] and not exists(ready[k][1])) then ready[k] = nil; end   -- (deleted since)
    local len, why = M.ready(key, vol, fresh);
    if (not len) then return false, why; end
    pcall(ashita.misc.play_sound, ready[k][1]);
    return len;
end
M.WHY = {
    missing = 'That file is gone from your sounds folder: pick another sound.',
    bad = 'That file can\'t be played: use an .mp3 or a .wav.',
    mp3 = 'Windows can\'t read this .mp3 on this PC: save it as a .wav in any sound editor.',
    write = 'MeebUI could not write its copy of that sound (config\\addons\\' .. tostring(addon.name) .. '\\soundcache).',
};

-- your folder, looked at again every 2 s while asked (now: at once): the files that can play, and the sound files that can't
local list, odd, list_at = nil, { }, 0;
local ODD = { };
for x in ('ogg oga opus m4a aac mp4 flac wma aif aiff mid midi webm amr zip rar 7z'):gmatch('%S+') do ODD[x] = true; end
local function look(now)
    if (list ~= nil and not now and os.clock() - list_at < 2) then return; end
    list, odd, list_at = { }, { }, os.clock();
    for _, b in ipairs(M.BUILT) do list[#list + 1] = { b[1], b[2] }; end
    local ok, got = pcall(ashita.fs.get_directory, M.dir(), '.*');
    local mine, seen = { }, { };
    for _, f in pairs((ok and type(got) == 'table') and got or { }) do
        local file = tostring(f):match('([^\\/]+)$');
        local ext = file ~= nil and (file:match('%.(%w+)$') or ''):lower() or '';
        if (ext == 'wav' or ext == 'mp3') then mine[#mine + 1] = file; elseif (ODD[ext]) then odd[#odd + 1] = file; end
    end
    local function by(a, b) return a:lower() < b:lower(); end
    table.sort(mine, by);
    table.sort(odd, by);
    for _, file in ipairs(mine) do
        local name = file:gsub('%.%w+$', '');
        if (seen[name:lower()]) then name = file; end   -- (moo.mp3 and moo.wav)
        seen[name:lower()] = true;
        list[#list + 1] = { OWN .. file, name };
    end
end
-- every sound to pick: { key, name }; your own after the built-in ones
function M.list(now) look(now); return list; end
-- the names of sound files in your folder that can't play
function M.odd() look(); return odd; end
function M.is_own(key) return own(key) ~= nil; end
-- a sound's name, also when its file is gone
function M.name(key)
    for _, it in ipairs(M.list()) do if (it[1] == key) then return it[2]; end end
    local o = own(key);
    return o ~= nil and (o:gsub('%.%w+$', '')) or tostring(key);
end
-- your sounds folder in Explorer (made first)
function M.open_dir()
    pcall(ashita.fs.create_directory, M.dir());
    pcall(ffi.cdef, 'void* ShellExecuteA(void* w, const char* op, const char* file, const char* params, const char* dir, int show);');
    local ok, r = pcall(function () return ffi.load('shell32').ShellExecuteA(nil, 'open', M.dir(), nil, nil, 1); end);
    return ok and (tonumber(ffi.cast('intptr_t', r)) or 0) > 32;
end
return M;
