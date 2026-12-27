-- meebChat's log files (Settings > meebChat > Window > Chat logs; off until ticked). One plain text file a day for each
-- character: config\\addons\\<addon>\\<Name>_<id>\\chatlogs\\<Name> <YYYY-MM-DD>.txt, UTF-8, "[HH:MM:SS] [Channel] text".
-- They stay on this PC: nothing in MeebUI or the app reads or sends them, and updates write to addons\\ only.
--   writing ...... lines wait in memory and are added to the file in one go: every FLUSH_S s, at FLUSH_N lines, at a zone
--                  change, on another character, when switched off and on unload (Ashita's own logs addon opens the file
--                  once a line).
--   old files .... 'keep' (the default: never touched), 'zip' or 'delete', after so many days. Only files in that folder
--                  with this character's name and a date in theirs that start with HEAD's words (a .zip: MARK as its
--                  comment); today's never. One file at a time, a little each frame.
--   zip .......... a real .zip Windows opens by itself, packed here (deflate, RFC 1951; PKWARE APPNOTE for the container).
--                  It is read back from the disk, unpacked again and compared before the .txt goes.
local ffi, bit = require('ffi'), require('bit');
local band, bor, bxor, shl, shr = bit.band, bit.bor, bit.bxor, bit.lshift, bit.rshift;
local M = { };

local FLUSH_S, FLUSH_N, HOLD = 5, 200, 5000;
local MARK = 'meebChat log';
local BOM = '\239\187\191';
M.SLICE = 0.0015;            -- s of work a frame while packing
M.MAX = 16 * 1024 * 1024;    -- a bigger .txt stays as it is

----------------------------------------------------------------------------------------------------
-- deflate / inflate / zip
----------------------------------------------------------------------------------------------------
local LBASE = { 3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258 };
local LEXTRA = { 0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0 };
local DBASE = { 1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577 };
local DEXTRA = { 0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13 };
local ORDER = { 16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15 };
local LCODE, CRC = { }, nil;
for i = 1, #LBASE do for l = LBASE[i], (LBASE[i + 1] or 259) - 1 do LCODE[l] = i; end end
LCODE[258] = 29;
local function dcode(d)
    local lo, hi = 1, 30;
    while (lo < hi) do local m = shr(lo + hi + 1, 1); if (DBASE[m] <= d) then lo = m; else hi = m - 1; end end
    return lo;
end
local function nothing() end
function M.crc(s, rest)
    if (CRC == nil) then
        CRC = ffi.new('uint32_t[256]');
        for i = 0, 255 do
            local c = i;
            for _ = 1, 8 do c = (band(c, 1) ~= 0) and bxor(0xEDB88320, shr(c, 1)) or shr(c, 1); end
            CRC[i] = c;
        end
    end
    local p, c = ffi.cast('const uint8_t*', s), bit.bnot(0);
    for i = 0, #s - 1 do
        c = bxor(bit.tobit(CRC[band(bxor(c, p[i]), 255)]), shr(c, 8));
        if (band(i, 16383) == 0) then rest(); end
    end
    return bit.bnot(c) % 4294967296;
end
-- Huffman code lengths (at most lim) from counts f[0 .. n-1]
local function lengths(f, n, lim)
    local len, live = { }, { };
    for i = 0, n - 1 do len[i] = 0; if ((f[i] or 0) > 0) then live[#live + 1] = i; end end
    if (#live == 0) then len[0], len[1] = 1, 1; return len; end
    if (#live == 1) then len[live[1]] = 1; len[(live[1] == 0) and 1 or 0] = 1; return len; end
    local cut = 0;
    while (true) do   -- (too deep: flatter counts, again)
        local q = { };
        for k, i in ipairs(live) do q[k] = { w = math.max(1, shr(f[i], cut)), i = i }; end
        table.sort(q, function (a, b) if (a.w ~= b.w) then return a.w < b.w; end return a.i < b.i; end);
        local made, qa, ma = { }, 1, 1;
        local function least()
            local a, b = q[qa], made[ma];
            if (b == nil or (a ~= nil and a.w <= b.w)) then qa = qa + 1; return a; end
            ma = ma + 1;
            return b;
        end
        for _ = 1, #q - 1 do local a, b = least(), least(); made[#made + 1] = { w = a.w + b.w, a = a, b = b }; end
        local deep = 0;
        local function walk(t, d)
            if (t.i ~= nil) then len[t.i] = d; deep = math.max(deep, d); return; end
            walk(t.a, d + 1); walk(t.b, d + 1);
        end
        walk(made[#made], 0);
        if (deep <= lim) then return len; end
        cut = cut + 1;
    end
end
-- the codes for lengths, bits already in the order they are written
local function codes(len, n)
    local count, nxt, out, c = { }, { }, { }, 0;
    for i = 0, n - 1 do count[len[i]] = (count[len[i]] or 0) + 1; end
    count[0] = 0;
    for b = 1, 15 do c = shl(c + (count[b - 1] or 0), 1); nxt[b] = c; end
    for i = 0, n - 1 do
        local l = len[i];
        if (l > 0) then
            local v, r = nxt[l], 0;
            nxt[l] = v + 1;
            for _ = 1, l do r = bor(shl(r, 1), band(v, 1)); v = shr(v, 1); end
            out[i] = r;
        end
    end
    return out;
end
function M.deflate(s, rest)
    rest = rest or nothing;
    local n, src = #s, ffi.cast('const uint8_t*', s);
    local cap = n + shr(n, 3) + 1024;
    local out, op, acc, nb = ffi.new('uint8_t[?]', cap), 0, 0, 0;
    local function put(v, b)
        acc = bor(acc, shl(v, nb));
        nb = nb + b;
        while (nb >= 8) do
            if (op >= cap) then error('no gain', 0); end
            out[op], op, acc, nb = band(acc, 255), op + 1, shr(acc, 8), nb - 8;
        end
    end
    local head, prev = ffi.new('int32_t[32768]'), ffi.new('int32_t[32768]');
    ffi.fill(head, 32768 * 4, 0xFF);
    local BLOCK = 16384;
    local tl, td = ffi.new('uint16_t[?]', BLOCK + 1), ffi.new('uint16_t[?]', BLOCK + 1);   -- literal (td 0) or length, distance
    local function hash(i) return band(bxor(shl(src[i], 10), shl(src[i + 1], 5), src[i + 2]), 32767); end
    local i = 0;
    repeat
        local nt, fl, fd = 0, { [256] = 1 }, { };
        while (i < n and nt < BLOCK) do
            local best, at = 0, 0;
            if (i + 2 < n) then
                local h = hash(i);
                local c, tries, room = head[h], 24, math.min(258, n - i);
                while (c >= 0 and i - c <= 32768 and tries > 0) do
                    if (best == 0 or src[c + best] == src[i + best]) then
                        local k = 0;
                        while (k < room and src[c + k] == src[i + k]) do k = k + 1; end
                        if (k > best) then best, at = k, i - c; if (k == room) then break; end end
                    end
                    local p = prev[band(c, 32767)];
                    if (p >= c) then break; end
                    c, tries = p, tries - 1;
                end
            end
            local step = 1;
            if (best >= 3) then
                tl[nt], td[nt], step = best, at, best;
                local a, b = 256 + LCODE[best], dcode(at) - 1;
                fl[a], fd[b] = (fl[a] or 0) + 1, (fd[b] or 0) + 1;
            else
                tl[nt], td[nt] = src[i], 0;
                fl[src[i]] = (fl[src[i]] or 0) + 1;
            end
            nt = nt + 1;
            for j = i, math.min(i + step - 1, n - 3) do
                local h = hash(j);
                prev[band(j, 32767)], head[h] = head[h], j;
            end
            i = i + step;
            if (band(nt, 255) == 0) then rest(); end
        end
        -- one block with its own codes
        local ll, dl = lengths(fl, 286, 15), lengths(fd, 30, 15);
        local nl, nd = 286, 30;
        while (nl > 257 and ll[nl - 1] == 0) do nl = nl - 1; end
        while (nd > 1 and dl[nd - 1] == 0) do nd = nd - 1; end
        local seq, k = { }, 0;
        for a = 0, nl - 1 do seq[#seq + 1] = ll[a]; end
        for a = 0, nd - 1 do seq[#seq + 1] = dl[a]; end
        local rl, fc = { }, { };
        local function sym(v, x, xb) rl[#rl + 1] = { v, x, xb }; fc[v] = (fc[v] or 0) + 1; end
        k = 1;
        while (k <= #seq) do
            local v, r = seq[k], 1;
            while (seq[k + r] == v) do r = r + 1; end
            k = k + r;
            if (v == 0) then
                while (r >= 11) do local t = math.min(r, 138); sym(18, t - 11, 7); r = r - t; end
                if (r >= 3) then sym(17, r - 3, 3); r = 0; end
            else
                sym(v); r = r - 1;
                while (r >= 3) do local t = math.min(r, 6); sym(16, t - 3, 2); r = r - t; end
            end
            for _ = 1, r do sym(v); end
        end
        local cl = lengths(fc, 19, 7);
        local cc, lc, dc = codes(cl, 19), codes(ll, 286), codes(dl, 30);
        local nc = 19;
        while (nc > 4 and cl[ORDER[nc]] == 0) do nc = nc - 1; end
        put((i >= n) and 1 or 0, 1); put(2, 2);
        put(nl - 257, 5); put(nd - 1, 5); put(nc - 4, 4);
        for a = 1, nc do put(cl[ORDER[a]], 3); end
        for _, r in ipairs(rl) do put(cc[r[1]], cl[r[1]]); if (r[3] ~= nil) then put(r[2], r[3]); end end
        for t = 0, nt - 1 do
            if (td[t] == 0) then put(lc[tl[t]], ll[tl[t]]);
            else
                local a, b = LCODE[tl[t]], dcode(td[t]);
                put(lc[256 + a], ll[256 + a]);
                if (LEXTRA[a] > 0) then put(tl[t] - LBASE[a], LEXTRA[a]); end
                put(dc[b - 1], dl[b - 1]);
                if (DEXTRA[b] > 0) then put(td[t] - DBASE[b], DEXTRA[b]); end
            end
            if (band(t, 1023) == 0) then rest(); end
        end
        put(lc[256], ll[256]);
    until (i >= n);
    if (nb > 0) then put(0, 8 - nb); end
    return ffi.string(out, op);
end
-- unpacks what deflate above wrote (blocks with their own codes only); size: how long it must come out
function M.inflate(s, size, rest)
    rest = rest or nothing;
    local src, n, ip, acc, nb = ffi.cast('const uint8_t*', s), #s, 0, 0, 0;
    local out, op = ffi.new('uint8_t[?]', size + 1), 0;
    local function bits(b)
        while (nb < b) do
            if (ip >= n) then error('short', 0); end
            acc, ip, nb = bor(acc, shl(src[ip], nb)), ip + 1, nb + 8;
        end
        local v = band(acc, shl(1, b) - 1);
        acc, nb = shr(acc, b), nb - b;
        return v;
    end
    local function tree(len, m) local c, t = codes(len, m), { }; for a = 0, m - 1 do if (c[a]) then t[len[a] * 65536 + c[a]] = a; end end return t; end
    local function read(t)
        local v = 0;
        for l = 1, 15 do v = bor(v, shl(bits(1), l - 1)); local a = t[l * 65536 + v]; if (a) then return a; end end
        error('code', 0);
    end
    local final, steps = 0, 0;
    repeat
        final = bits(1);
        if (bits(2) ~= 2) then error('block', 0); end
        local nl, nd, nc = bits(5) + 257, bits(5) + 1, bits(4) + 4;
        local cl = { };
        for a = 0, 18 do cl[a] = 0; end
        for a = 1, nc do cl[ORDER[a]] = bits(3); end
        local ct, len, k = tree(cl, 19), { }, 0;
        while (k < nl + nd) do
            local v = read(ct);
            if (v < 16) then len[k], k = v, k + 1;
            else
                local x = (v == 16) and len[k - 1] or 0;
                for _ = 1, (v == 16) and (3 + bits(2)) or ((v == 17) and (3 + bits(3)) or (11 + bits(7))) do len[k], k = x, k + 1; end
            end
        end
        local dl = { };
        for a = 0, nd - 1 do dl[a] = len[nl + a]; end
        local lt, dt = tree(len, nl), tree(dl, nd);
        while (true) do
            local v = read(lt);
            if (v == 256) then break; end
            if (v < 256) then
                if (op >= size) then error('long', 0); end
                out[op], op = v, op + 1;
            else
                local a = v - 256;
                local l = LBASE[a] + ((LEXTRA[a] > 0) and bits(LEXTRA[a]) or 0);
                local b = read(dt) + 1;
                local d = DBASE[b] + ((DEXTRA[b] > 0) and bits(DEXTRA[b]) or 0);
                if (d > op or op + l > size) then error('place', 0); end
                for _ = 1, l do out[op], op = out[op - d], op + 1; end
            end
            steps = steps + 1;
            if (band(steps, 255) == 0) then rest(); end
        end
    until (final == 1);
    return ffi.string(out, op);
end
local function le(v, b) local t = { }; for a = 1, b do t[a] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
-- a .zip with one file in it, and where its packed part starts and ends
function M.zip(name, s, day, rest)
    local y, m, d = day:match('^(%d+)%-(%d+)%-(%d+)$');
    local date = (tonumber(y) - 1980) * 512 + tonumber(m) * 32 + tonumber(d);
    local c, z = M.crc(s, rest or nothing), M.deflate(s, rest);
    local same = le(20, 2) .. le(0, 2) .. le(8, 2) .. le(0, 2) .. le(date, 2) .. le(c, 4) .. le(#z, 4) .. le(#s, 4) .. le(#name, 2) .. le(0, 2);
    local front = 'PK\3\4' .. same .. name;
    local dir = 'PK\1\2' .. le(20, 2) .. same .. le(0, 2) .. le(0, 2) .. le(1, 2) .. le(32, 4) .. le(0, 4) .. name;
    local tail = 'PK\5\6' .. le(0, 4) .. le(1, 2) .. le(1, 2) .. le(#dir, 4) .. le(#front + #z, 4) .. le(#MARK, 2) .. MARK;
    return front .. z .. dir .. tail, #front + 1, #front + #z;
end

----------------------------------------------------------------------------------------------------
-- writing
----------------------------------------------------------------------------------------------------
local cfg = nil;
local wait, nwait, flushed = { }, 0, 0;     -- { who, day, text }
local bad = false;                          -- (it can't be written: M.notice, said once by goomchat.lua)
function M.set_cfg(c) cfg = c; end
function M.on() return cfg ~= nil and cfg.log_on == true; end
-- this character: { name, dir }; nil when not logged in
function M.who()
    local ok, nm, id = pcall(function ()
        local p = AshitaCore:GetMemoryManager():GetParty();
        return p:GetMemberName(0), p:GetMemberServerId(0);
    end);
    if (not ok or type(nm) ~= 'string' or not nm:match('^%a+$') or (tonumber(id) or 0) == 0) then return nil; end
    return { name = nm, dir = ('%sconfig\\addons\\%s\\%s_%u\\chatlogs\\'):format(AshitaCore:GetInstallPath(), addon.name, nm, id) };
end
function M.flush()
    flushed = os.clock();
    if (nwait == 0) then return; end
    local now = M.who();
    local files, order, kept = { }, { }, { };
    for i = 1, nwait do
        local w = wait[i];
        w[1] = w[1] or now;   -- (lines from before the name was known)
        if (w[1] == nil) then kept[#kept + 1] = w;
        else
            local path = w[1].dir .. w[1].name .. ' ' .. w[2] .. '.txt';
            local f = files[path];
            if (f == nil) then f = { w = w, rows = { } }; files[path] = f; order[#order + 1] = path; end
            f.rows[#f.rows + 1] = w;
        end
    end
    for _, path in ipairs(order) do
        local f = files[path];
        local who, day = f.w[1], f.w[2];
        local h = io.open(path, 'ab');
        if (h == nil) then pcall(ashita.fs.create_directory, who.dir); h = io.open(path, 'ab'); end
        local ok = false;
        if (h ~= nil) then
            local t = { };
            if ((h:seek('end') or 0) == 0) then t[1] = ('%s%s, %s, %s\r\n'):format(BOM, MARK, who.name, day); end
            for _, w in ipairs(f.rows) do t[#t + 1] = w[3]; end
            ok = h:write(table.concat(t)) ~= nil;
            h:close();
        end
        if (ok) then bad = false;
        else
            for _, w in ipairs(f.rows) do kept[#kept + 1] = w; end
            if (not bad) then bad = true; M.notice = 'The chat log can\'t be written: ' .. path; end
        end
    end
    wait, nwait = kept, #kept;
    if (nwait > HOLD) then wait, nwait = { }, 0; end
end
-- a line: when (os.time), its channel's name, its text (UTF-8)
function M.add(t, channel, text)
    if (not M.on()) then return; end
    text = text:gsub('^%s*%[%d%d?:%d%d:?%d?%d?%]%s*', ''):gsub('[%c]', ' ');
    nwait = nwait + 1;
    wait[nwait] = { M.who() or false, os.date('%Y-%m-%d', t), ('[%s] [%s] %s\r\n'):format(os.date('%H:%M:%S', t), channel, text) };
    if (wait[nwait][1] == false) then wait[nwait][1] = nil; end
    if (nwait % FLUSH_N == 0 or os.clock() - flushed > FLUSH_S) then M.flush(); end
end

----------------------------------------------------------------------------------------------------
-- old files
----------------------------------------------------------------------------------------------------
local work, tidy_at = nil, nil;   -- the running clean-up (a coroutine); when the next one starts
local function read(path) local f = io.open(path, 'rb'); if (f == nil) then return nil; end local s = f:read('*a'); f:close(); return s; end
-- made by M.flush / M.zip, and nobody else's
function M.ours(path)
    local f = io.open(path, 'rb');
    if (f == nil) then return false; end
    local ok;
    if (path:sub(-4) == '.zip') then
        f:seek('end', -#MARK);
        ok = f:read(#MARK) == MARK;
    else ok = f:read(#BOM + #MARK) == BOM .. MARK; end
    f:close();
    return ok;
end
local function tidy(who, how, days)
    local slice = os.clock();
    local function rest() if (os.clock() - slice > M.SLICE) then coroutine.yield(); slice = os.clock(); end end
    local cut = os.date('%Y-%m-%d', os.time() - days * 86400);
    local list = ashita.fs.get_directory(who.dir, '.*') or { };
    for _, f in pairs(list) do
        f = tostring(f):match('([^\\/]+)$') or '';
        local nm, day, ext = f:match('^(%a+) (%d%d%d%d%-%d%d%-%d%d)%.(%a+)$');
        if (nm == who.name and day < cut and (ext == 'txt' or (ext == 'zip' and how == 'delete')) and M.ours(who.dir .. f)) then
            if (how == 'delete') then os.remove(who.dir .. f);
            else
                local s, to = read(who.dir .. f), who.dir .. nm .. ' ' .. day .. '.zip';
                if (s ~= nil and #s <= M.MAX and read(to) == nil) then
                    rest();
                    local ok, z, a, b = pcall(M.zip, f, s, day, rest);
                    local h = ok and io.open(to, 'wb') or nil;
                    if (h ~= nil) then
                        h:write(z); h:close();
                        local back = read(to);
                        local okb, again = pcall(function () return back == z and M.inflate(back:sub(a, b), #s, rest); end);
                        if (okb and again == s and read(who.dir .. f) == s) then os.remove(who.dir .. f);
                        else os.remove(to); end
                    end
                end
            end
        end
        coroutine.yield();
        slice = os.clock();
    end
end
-- the settings changed (or a new login): look at the old files again in a moment
function M.look_again(s) work, tidy_at = nil, os.clock() + (s or 10); end
-- each frame
function M.tick()
    if (not M.on()) then work = nil; return; end
    local now = os.clock();
    if (nwait > 0 and now - flushed > FLUSH_S) then M.flush(); end
    local how, days = cfg.log_old, math.floor(tonumber(cfg.log_days) or 30);
    if ((how ~= 'zip' and how ~= 'delete') or days < 1) then work = nil; return; end
    if (work ~= nil) then
        local ok = coroutine.resume(work);
        if (not ok or coroutine.status(work) == 'dead') then work = nil; end
    elseif (now >= (tidy_at or 0)) then
        local who = M.who();
        tidy_at = now + ((who ~= nil) and 3600 or 30);
        if (who ~= nil) then work = coroutine.create(function () tidy(who, how, days); end); end
    end
end
-- the folder in Explorer (made first)
function M.open_dir()
    local who = M.who();
    if (who == nil) then return false; end
    M.flush();
    pcall(ashita.fs.create_directory, who.dir);
    pcall(ffi.cdef, 'void* ShellExecuteA(void* w, const char* op, const char* file, const char* params, const char* dir, int show);');
    local ok, r = pcall(function () return ffi.load('shell32').ShellExecuteA(nil, 'open', who.dir, nil, nil, 1); end);
    return ok and (tonumber(ffi.cast('intptr_t', r)) or 0) > 32;
end
return M;
