-- meebChat's sounds: the built-in ones (sounds\\*.wav, made for MeebUI), your own .wav files and a volume.
-- Played with ashita.misc.play_sound (PlaySoundA, SND_FILENAME | SND_ASYNC; Ashita annotations misc.lua, addons/chatmon),
-- which has no volume: under 100% a quieter copy of the file is written once (config\\addons\\<addon>\\soundcache\\) and
-- played instead. PlaySound plays Windows' own ding for a file it can't play, so a file is read and checked here first: one
-- that is missing, too big or not a plain PCM .wav plays nothing.
-- Your own files: config\\addons\\<addon>\\sounds\\ (outside addons\\, where updates write). Only .wav: nothing else there is listed or opened.
local ffi = require('ffi');
local M = { };

M.BUILT = { { 'tell', 'Chime' }, { 'word', 'Soft' }, { 'bell', 'Bell' }, { 'wood', 'Wood' }, { 'drop', 'Drop' },
    { 'triple', 'Triple' }, { 'harp', 'Harp' } };
M.VOLUMES = { { 25, '25%' }, { 50, '50%' }, { 75, '75%' }, { 100, '100%' } };
M.MAX = 2 * 1024 * 1024;   -- bytes: a PC sound of about 10 s; longer ones are songs
local OWN = 'my:';         -- an own file's key: 'my:<file name>'

local function conf(sub) return ('%sconfig\\addons\\%s\\%s\\'):format(AshitaCore:GetInstallPath(), addon.name, sub); end
function M.dir() return conf('sounds'); end

local function read(path)
    local f = io.open(path, 'rb');
    if (f == nil) then return nil, 'missing'; end
    local n = f:seek('end') or 0;
    if (n > M.MAX) then f:close(); return nil, 'big'; end
    f:seek('set', 0);
    local d = f:read('*a');
    f:close();
    return d;
end
local function u16(s, i) local a, b = s:byte(i, i + 1); return a + b * 256; end
local function u32(s, i) local a, b, c, d = s:byte(i, i + 3); return a + b * 256 + c * 65536 + d * 16777216; end
-- the samples' place in a plain PCM .wav: first byte (1-based), length, bytes per sample; nil for anything else
function M.parse(s)
    if (type(s) ~= 'string' or #s < 44 or s:sub(1, 4) ~= 'RIFF' or s:sub(9, 12) ~= 'WAVE') then return nil; end
    local i, bits = 13, nil;
    while (i + 7 <= #s) do
        local id, n = s:sub(i, i + 3), u32(s, i + 4);
        if (id == 'fmt ') then
            if (n < 16 or i + 7 + n > #s) then return nil; end
            local tag = u16(s, i + 8);
            if (tag == 0xFFFE and n >= 40) then tag = u16(s, i + 32); end   -- extensible: the real format is in its GUID
            bits = u16(s, i + 22);
            if (tag ~= 1 or (bits ~= 8 and bits ~= 16 and bits ~= 24)) then return nil; end
        elseif (id == 'data') then
            n = math.min(n, #s - i - 7);
            if (bits == nil or n < 1) then return nil; end
            return i + 8, n, bits / 8;
        end
        i = i + 8 + n + (n % 2);
    end
    return nil;
end
-- how long it plays, seconds (its bytes by the header's bytes a second); 1 when the header doesn't say
local function secs(s)
    local _, n = M.parse(s);
    local f = s:find('fmt ', 13, true);
    local rate = (f ~= nil and f + 19 <= #s) and u32(s, f + 16) or 0;
    return (n ~= nil and rate > 0) and math.min(n / rate, 30) or 1;
end
-- the same .wav at vol percent
function M.quieter(s, vol)
    local at, n, w = M.parse(s);
    if (at == nil) then return nil; end
    local b = ffi.new('uint8_t[?]', #s);
    ffi.copy(b, s, #s);
    local k, o = vol / 100, at - 1;
    for i = o, o + n - w, w do
        if (w == 1) then
            b[i] = 128 + (b[i] - 128) * k;
        else
            local v = b[i] + b[i + 1] * 256 + ((w == 3) and b[i + 2] * 65536 or 0);
            local top = (w == 3) and 16777216 or 65536;
            if (v >= top / 2) then v = v - top; end
            v = math.floor(v * k);
            if (v < 0) then v = v + top; end
            b[i], b[i + 1] = v % 256, math.floor(v / 256) % 256;
            if (w == 3) then b[i + 2] = math.floor(v / 65536); end
        end
    end
    return ffi.string(b, #s);
end

local function own(key) return (type(key) == 'string' and key:sub(1, #OWN) == OWN) and key:sub(#OWN + 1) or nil; end
local len = { };     -- key -> seconds
local ready = { };   -- key .. volume -> the file to play, or false (can't be played)
local function find(key, vol)
    local mine = own(key);
    if (mine ~= nil and (mine == '' or mine:find('[\\/:]') or M.other(key))) then return false, 'bad'; end
    local src = (mine ~= nil) and (M.dir() .. mine) or (addon.path .. '\\sounds\\' .. tostring(key) .. '.wav');
    local s, why = read(src);
    if (s == nil) then return false, why; end
    if (M.parse(s) == nil) then return false, 'bad'; end
    len[key] = secs(s);
    if (vol >= 100) then return src; end
    local sum = 0;   -- (two names that read alike once cleaned stay two files)
    for i = 1, #key do sum = (sum * 31 + key:byte(i)) % 1000003; end
    local dst = ('%s%s-%d-%d.wav'):format(conf('soundcache'), key:gsub('[^%w]+', '_'), sum, vol);
    local q = M.quieter(s, vol);
    if (read(dst) == q) then return dst; end
    ashita.fs.create_directory(conf('soundcache'));
    local f = io.open(dst, 'wb');
    if (f == nil) then return src; end   -- (can't write there: at full volume rather than not at all)
    f:write(q);
    f:close();
    return dst;
end
-- fresh: look at the file again (it was just picked). false, why ('missing' | 'big' | 'bad') when nothing plays. ready: the
-- same without playing it, so the file is read before the line that needs it comes
function M.ready(key, vol, fresh)
    vol = math.max(5, math.min(100, math.floor(tonumber(vol) or 100)));
    local k, why = tostring(key) .. '\n' .. vol, nil;
    if (fresh or ready[k] == nil or (ready[k] and not ashita.fs.exists(ready[k]))) then
        local ok, p, w = pcall(find, key, vol);
        ready[k], why = ok and p or false, ok and w or 'bad';
    end
    if (not ready[k]) then return false, why or 'bad'; end
    return true, nil, ready[k];
end
M.n, M.at, M.till = 0, -9, -9;   -- how many sounds so far, when the last one began and ends (combatsnd.lua waits for a chat alert)
function M.play(key, vol, fresh)
    local ok, why, path = M.ready(key, vol, fresh);
    if (not ok) then return false, why; end
    M.n, M.at, M.till = M.n + 1, os.clock(), os.clock() + (len[key] or 1);
    pcall(ashita.misc.play_sound, path);
    return true;
end
M.WHY = {
    missing = 'That file is gone from your sounds folder: pick another sound.',
    big = 'That file is over 2 MB: use a shorter sound.',
    bad = 'That file can\'t be played: it needs to be a plain .wav (PCM). Save it as one in any sound editor.',
};

-- every sound to pick: { key, name }; your own after the built-in ones, looked for again every 2 s while asked
local list, list_at = nil, 0;
function M.list()
    if (list ~= nil and os.clock() - list_at < 2) then return list; end
    list, list_at = { }, os.clock();
    for _, b in ipairs(M.BUILT) do list[#list + 1] = { b[1], b[2] }; end
    local ok, got = pcall(ashita.fs.get_directory, M.dir(), '.*\\.[Ww][Aa][Vv]');
    local mine = { };
    for _, f in pairs((ok and type(got) == 'table') and got or { }) do
        local file = tostring(f):match('([^\\/]+)$');
        if (file ~= nil) then mine[#mine + 1] = file; end
    end
    table.sort(mine, function (a, b) return a:lower() < b:lower(); end);
    for _, file in ipairs(mine) do list[#list + 1] = { OWN .. file, (file:gsub('%.[Ww][Aa][Vv]$', '')) }; end
    return list;
end
-- a sound's name, also when its file is gone
function M.name(key)
    for _, it in ipairs(M.list()) do if (it[1] == key) then return it[2]; end end
    local o = own(key);
    return o ~= nil and (o:gsub('%.%w+$', '')) or tostring(key);
end
-- an own file that isn't a .wav: never opened (dev 12-28: the game crashed after an .mp3 was added)
function M.other(key) local o = own(key); return o ~= nil and o:lower():sub(-4) ~= '.wav'; end
-- your sounds folder, made first. MeebUI doesn't open it (dev 12-28: MeebUI stopped after it did): the settings show the
-- path with a Copy button
function M.make_dir()
    pcall(ashita.fs.create_directory, M.dir());
    return M.dir();
end
return M;
