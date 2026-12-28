--[[
* MeebUI: a recorder of what a frame costs (/mui perf on, /mui perf off). Off until asked for.
* On: every one of MeebUI's event handlers is timed (ashita.events.register is wrapped at load, before the modules), and the steps of the
* nameplates in theirs: milliseconds, KB of memory made, and in which one Lua freed memory. Off, or after 10 minutes: a text file with all of it,
* config\addons\meebui\perf\perf-<date>.txt. No names of players or settings are in it.
* Nothing is made while it runs (tables and arrays are there from the start), so it doesn't change what it measures.
--]]

local clock = require('modules/clock');
local M = { on = false, told = nil };
local now, count = clock.now, collectgarbage;
local MAXN, SLOW, LIMIT = 220, 10, 600;

local names, ids, n = {}, {}, 0;                      -- label <-> number
local sum, top, made, freed, calls = {}, {}, {}, {}, {};   -- since the start: ms, longest in a frame, KB, times memory was freed in it, frames with it
local cms, ckb, cfr, sub = {}, {}, {}, {};            -- this frame; sub: part of another one, not added to the total
local long, wait = {}, {};                            -- single calls over STALL ms, since the start and this frame
local STALL = 5;
local rec = { };                                      -- the run
local worst, plate = {}, {};                          -- the slowest frames of all, and of the nameplates
local function id(name, part)
    local i = ids[name];
    if (i == nil) then
        if (n >= MAXN) then return MAXN; end
        n = n + 1; i = n; ids[name], names[i], sub[i] = i, name, part == true;
        sum[i], top[i], made[i], freed[i], calls[i], cms[i], ckb[i], cfr[i], long[i], wait[i] = 0, 0, 0, 0, 0, 0, 0, 0, 0, 0;
    end
    return i;
end
local function add(i, ms, kb)
    cms[i] = cms[i] + ms;
    if (ms > STALL) then wait[i] = wait[i] + 1; end
    if (kb < 0) then cfr[i] = cfr[i] - kb; else ckb[i] = ckb[i] + kb; end
end

-- a step inside a handler: from here on it counts as that (nil: over)
local step, step_t, step_kb = nil, 0, 0;
function M.step(name)
    local t, kb = now(), count('count');
    if (step ~= nil) then add(step, (t - step_t) * 1000, kb - step_kb); end
    step, step_t, step_kb = name and id(name, true) or nil, t, kb;
end

local reg = nil;
function M.wrap()
    if (M.wrapped) then return; end
    M.wrapped, reg = true, ashita.events.register;
    ashita.events.register = function (event, name, fn)
        if (type(fn) ~= 'function' or event == 'load' or event == 'unload') then return reg(event, name, fn); end
        local i = id(event .. ' ' .. tostring(name));
        return reg(event, name, function (e)
            if (not M.on) then return fn(e); end
            local t, kb = now(), count('count');
            fn(e);
            add(i, (now() - t) * 1000, count('count') - kb);
        end);
    end
end

local function keep(list, v)   -- into the ten slowest, the arrays used again
    local at = nil;
    for k = 1, SLOW do if (list[k].v < 0) then at = k; break; end if (at == nil or list[k].v < list[at].v) then at = k; end end
    local w = list[at];
    if (w.v >= v) then return; end
    w.v, w.at, w.gap, w.total, w.ev, w.fl, w.shown, w.small, w.fold, w.heap = v, rec.frames, rec.gap, rec.total, rec.ev, rec.fl, rec.shown, rec.small, rec.fold, count('count');
    for i = 1, n do w.ms[i], w.kb[i], w.fr[i] = cms[i], ckb[i], cfr[i]; end
end

-- how fast the frames were: up to 0.25, 0.5 ... ms
local HIST = { 0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4, 6, 8, 12, 1e9 };
local function bucket(h, v) for k = 1, #HIST do if (v <= HIST[k]) then h[k] = h[k] + 1; return; end end end

local function frame()
    if (not M.on) then return; end
    local t = now();
    local pid = ids['d3d_present meebui_plates_draw'];
    if (rec.last ~= nil) then
        local total, kb = 0, 0;
        for i = 1, n do if (not sub[i]) then total, kb = total + cms[i], kb + ckb[i]; end end
        rec.frames, rec.gap, rec.total = rec.frames + 1, (t - rec.last) * 1000, total;
        rec.sum, rec.kb = rec.sum + total, rec.kb + kb;
        local heap = count('count');
        rec.low, rec.high = math.min(rec.low, heap), math.max(rec.high, heap);
        if (rec.stats ~= nil) then rec.shown, rec.small, rec.fold = rec.stats(); end
        rec.ev, rec.fl = rec.jev - rec.ev0, rec.jfl - rec.fl0;
        if (rec.frames > 60) then   -- (not the first second)
            bucket(rec.hall, total);
            keep(worst, total);
            if (pid ~= nil and cms[pid] > 0) then
                keep(plate, cms[pid]); bucket(rec.hpl, cms[pid]);
                rec.pn, rec.psum, rec.pshown = rec.pn + 1, rec.psum + cms[pid], rec.pshown + (rec.shown or 0);
                if ((rec.shown or 0) >= 12) then rec.bn, rec.bsum = rec.bn + 1, rec.bsum + cms[pid]; end
            end
            for i = 1, n do
                if (cms[i] > 0) then
                    sum[i], made[i], freed[i], calls[i] = sum[i] + cms[i], made[i] + ckb[i], freed[i] + ((cfr[i] > 0) and 1 or 0), calls[i] + 1;
                    long[i] = long[i] + wait[i];
                    if (cms[i] > top[i]) then top[i] = cms[i]; end
                end
            end
        end
    end
    for i = 1, n do cms[i], ckb[i], cfr[i], wait[i] = 0, 0, 0, 0; end
    rec.last, rec.ev0, rec.fl0 = t, rec.jev, rec.jfl;
    if (t - rec.t0 > LIMIT) then M.told = M.stop(); end
end
function M.start_events()   -- (first of all handlers: a frame starts with it)
    reg('d3d_present', 'meeb_perf_frame', function () if (M.on) then frame(); elseif (M.told ~= nil) then print('[MeebUI] ' .. M.told); M.told = nil; end end);
end

local function jit_seen(what)
    rec.jev = rec.jev + 1;
    if (what == 'flush') then rec.jfl = rec.jfl + 1; elseif (what == 'stop') then rec.jmade = rec.jmade + 1; elseif (what == 'abort') then rec.jab = rec.jab + 1; end
end

-- What one call into the game costs here, in microseconds: as the code has it, and with the function kept
local function each(f, k)   -- microseconds, bytes of memory
    k = k or 1000; count('stop'); local kb, t = count('count'), now(); for _ = 1, k do f(); end
    t = (now() - t) * 1e6 / k; kb = (count('count') - kb) * 1024 / k; count('restart');
    return t, kb;
end
local function prices(out)
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local i = AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0) or 0;
    local get, a, rf, ru = ent.GetRenderFlags0, ent:GetActorPointer(i) or 0, ashita.memory.read_float, ashita.memory.read_uint32;
    local none = each(function () end);
    local function say(what, f) local t, b = each(f); out[#out + 1] = ('  %-44s %.2f us  %3.0f bytes'):format(what, t - none, b); end
    say('a look at an entity (GetRenderFlags0)', function () return ent:GetRenderFlags0(i); end);
    say('the same with the function kept', function () return get(ent, i); end);
    say('an empty place in the table', function () return get(ent, 0x8FE); end);
    say('an entity\'s name (GetName)', function () return ent:GetName(i); end);
    say('AshitaCore:GetMemoryManager()', function () return AshitaCore:GetMemoryManager(); end);
    say('GetMemoryManager():GetEntity()', function () return AshitaCore:GetMemoryManager():GetEntity(); end);
    if (a ~= 0) then say('a memory read (read_float)', function () return rf(a + 4); end); say('a memory read (read_uint32)', function () return ru(a + 4); end); end
    say('AshitaCore:GetResourceManager()', function () return AshitaCore:GetResourceManager(); end); say('imgui.GetIO()', function () return require('imgui').GetIO(); end);
    say('the clock', now); say('the memory count', function () return count('count'); end);
end

-- the biggest tables and strings and where they hang: module and variable names only, the keys of big tables as *
local function heap(out)
    local seen, big, kinds, sb = {}, {}, {}, 0;
    local so, sp, m = { package.loaded, _G }, { 'loaded', '_G' }, 2;
    local function push(o, p) local ty = type(o); if (o ~= nil and ty ~= 'number' and ty ~= 'boolean' and not seen[o]) then m = m + 1; so[m], sp[m] = o, p; end end
    while (m > 0) do
        local o, p = so[m], sp[m]; so[m], sp[m] = nil, nil; m = m - 1;
        if (not seen[o]) then
            seen[o] = true;
            local ty = type(o);
            kinds[ty] = (kinds[ty] or 0) + 1;
            if (ty == 'string') then sb = sb + #o; if (#o > 50000) then big[#big + 1] = { #o / 16, ('%8.0f KB   string  %s'):format(#o / 1024, p) }; end
            elseif (ty == 'table') then
                local c = 0;
                for _ in next, o do c = c + 1; end
                if (c > 500) then big[#big + 1] = { c, ('%8d     entries %s'):format(c, p) }; end
                for k, v in next, o do
                    push(v, p .. '.' .. (((c <= 60 or p == 'loaded') and type(k) == 'string' and #p < 90) and (p == 'loaded' or k:match('^[a-z_]+%d*$') ~= nil) and k or '*'));
                    if (type(k) ~= 'string') then push(k, p .. '.key'); elseif (not seen[k]) then seen[k] = true; kinds.string = (kinds.string or 0) + 1; sb = sb + #k; end
                end
                push(debug.getmetatable(o), p .. '.mt');
            elseif (ty == 'function') then
                for k = 1, 255 do local nm, v = debug.getupvalue(o, k); if (nm == nil) then break; end push(v, p:sub(1, 100) .. '^' .. nm); end
            end
        end
    end
    table.sort(big, function (x, y) return x[1] > y[1]; end);
    out[#out + 1] = ('  tables %d, functions %d, strings %d (%.1f MB), userdata %d, cdata %d'):format(kinds.table or 0, kinds['function'] or 0, kinds.string or 0, sb / 1048576, kinds.userdata or 0, kinds.cdata or 0);
    for k = 1, math.min(25, #big) do out[#out + 1] = big[k][2]; end
end

function M.start(stats)
    if (M.on) then return 'The recorder is on already. /mui perf off writes the file.'; end
    if (not M.wrapped) then return 'The recorder can\'t run here.'; end
    for k in pairs(rec) do rec[k] = nil; end
    for i = 1, n do sum[i], top[i], made[i], freed[i], calls[i], cms[i], ckb[i], cfr[i], long[i], wait[i] = 0, 0, 0, 0, 0, 0, 0, 0, 0, 0; end
    for k = 1, SLOW do worst[k] = worst[k] or { ms = {}, kb = {}, fr = {} }; plate[k] = plate[k] or { ms = {}, kb = {}, fr = {} }; worst[k].v, plate[k].v = -1, -1; end
    rec.t0, rec.frames, rec.sum, rec.kb, rec.low, rec.high, rec.stats = now(), 0, 0, 0, 1e12, 0, stats;
    rec.jev, rec.jfl, rec.jmade, rec.jab, rec.ev0, rec.fl0 = 0, 0, 0, 0, 0, 0;
    rec.pn, rec.psum, rec.pshown, rec.bn, rec.bsum, rec.hall, rec.hpl = 0, 0, 0, 0, 0, {}, {};
    for k = 1, #HIST do rec.hall[k], rec.hpl[k] = 0, 0; end
    rec.jit = pcall(function () jit.attach(jit_seen, 'trace'); end);
    M.on = true;
    return 'Recording. Play as usual, a few pulls is plenty, then type /mui perf off. It stops by itself after 10 minutes.';
end

local function slowest(out, list, what)
    table.sort(list, function (a, b) return a.v > b.v; end);
    for k = 1, SLOW do
        local w = list[k];
        if (w.v < 0) then break; end
        out[#out + 1] = ('%2d. %.2f ms%s, frame %d (%.1f ms after the one before), %d plates, %d small names, %d folded, memory %.1f MB, compiler steps %d%s'):format(k, w.v,
            (what == 'plates') and (' of %.2f'):format(w.total) or '', w.at, w.gap, w.shown or 0, w.small or 0, w.fold or 0, w.heap / 1024, w.ev, (w.fl > 0) and ', ALL CODE THROWN AWAY' or '');
        local o = {};
        for i = 1, n do if (w.ms[i] ~= nil and w.ms[i] >= 0.05) then o[#o + 1] = i; end end
        table.sort(o, function (a, b) return w.ms[a] > w.ms[b]; end);
        for j = 1, math.min(9, #o) do local i = o[j]; out[#out + 1] = ('      %6.2f ms  %5.1f KB%s  %s'):format(w.ms[i], w.kb[i], ((w.fr[i] or 0) > 0) and ('  %.0f KB freed'):format(w.fr[i]) or '', names[i]); end
    end
end
local function hist(h) local t = {}; for k = 1, #HIST do if (h[k] > 0) then t[#t + 1] = ((HIST[k] < 1e8) and ('up to %g: %d'):format(HIST[k], h[k]) or ('more: %d'):format(h[k])); end end return table.concat(t, ', '); end

-- stops and writes; returns what to say
function M.stop(quick)
    if (not M.on) then return 'The recorder is off. /mui perf on starts it.'; end
    M.on, step = false, nil;
    if (rec.jit) then pcall(jit.attach, jit_seen); end
    local out, secs, f = {}, now() - rec.t0, math.max(1, rec.frames - 60);
    out[#out + 1] = ('MeebUI %s, %s, %s'):format(tostring(addon and addon.version), os.date('%Y-%m-%d %H:%M'), (jit and jit.version) or '?');
    out[#out + 1] = ('%.0f seconds, %d frames, %.0f a second'):format(secs, rec.frames, rec.frames / math.max(0.1, secs));
    out[#out + 1] = ('MeebUI: %.2f ms a frame, %.1f KB of memory made a frame. Milliseconds a frame: %s'):format(rec.sum / math.max(1, rec.frames), rec.kb / math.max(1, rec.frames), hist(rec.hall));
    out[#out + 1] = ('Nameplates: %.2f ms a frame with %.1f plates; with 12 or more: %.2f (%d frames). Milliseconds a frame: %s'):format(rec.psum / math.max(1, rec.pn), rec.pshown / math.max(1, rec.pn),
        rec.bsum / math.max(1, rec.bn), rec.bn, hist(rec.hpl));
    out[#out + 1] = ('Memory: %.1f to %.1f MB while recording. Compiler (%s): %d pieces made, %d given up, all thrown away %d times'):format(rec.low / 1024, rec.high / 1024, rec.jit and 'watched' or 'could not be watched', rec.jmade, rec.jab, rec.jfl);
    out[#out + 1] = ''; out[#out + 1] = 'A frame by part (ms a frame, longest, KB a frame, times memory was freed in it)';
    local o = {};
    for i = 1, n do if (sum[i] > 0) then o[#o + 1] = i; end end
    table.sort(o, function (a, b) return sum[a] > sum[b]; end);
    for _, part in ipairs({ false, true }) do
        if (part) then out[#out + 1] = ''; out[#out + 1] = 'The nameplates by step'; end
        for _, i in ipairs(o) do if (sub[i] == part) then out[#out + 1] = ('%7.3f  %6.2f  %7.2f  %4d  %s'):format(sum[i] / f, top[i], made[i] / f, freed[i], names[i]); end end
    end
    local ls = {};
    for _, i in ipairs(o) do if (long[i] > 0 and not sub[i]) then ls[#ls + 1] = ('%s %d (longest %.1f)'):format(names[i], long[i], top[i]); end end
    out[#out + 1] = ''; out[#out + 1] = ('Single calls over %d ms: %s'):format(STALL, (#ls > 0) and table.concat(ls, ', ') or 'none');
    out[#out + 1] = ''; out[#out + 1] = 'Slowest nameplate frames'; slowest(out, plate, 'plates');
    out[#out + 1] = ''; out[#out + 1] = 'Slowest frames of all of MeebUI'; slowest(out, worst);
    if (not quick) then
        out[#out + 1] = ''; out[#out + 1] = 'Prices'; pcall(prices, out);
        -- one whole round of the collector in its smallest steps: how long, and the longest of them
        local a, tm, k, mx, m2, at, done = count('count'), 0, 0, 0, 0, 0, false;
        while (not done and k < 400000) do local t = now(); done = count('step', 0); t = (now() - t) * 1000; tm, k = tm + t, k + 1; if (t > mx) then mx, m2, at = t, mx, k; elseif (t > m2) then m2 = t; end end
        out[#out + 1] = ('  one round of tidying up memory: %.1f ms in %d steps, the longest %.2f ms (step %d), the next %.2f; %.1f MB before, %.1f after'):format(tm, k, mx, at, m2, a / 1024, count('count') / 1024);
        out[#out + 1] = ''; out[#out + 1] = 'What is in memory'; local okh, eh = pcall(heap, out); if (not okh) then out[#out + 1] = tostring(eh); end
    end
    local dir = AshitaCore:GetInstallPath() .. 'config\\addons\\meebui\\perf\\';
    local mk = ashita.fs.create_dir or ashita.fs.create_directory;
    if (mk ~= nil and not ashita.fs.exists(dir)) then pcall(mk, dir); end
    local nm = 'perf-' .. os.date('%m%d-%H%M%S') .. '.txt';
    local h = io.open(dir .. nm, 'w');
    if (h == nil) then return 'The recording could not be saved in ' .. dir; end
    h:write(table.concat(out, '\n'), '\n'); h:close();
    M.file, M.text = dir .. nm, out;
    return 'Recording saved: ' .. nm .. ' in your Ashita folder under config\\addons\\meebui\\perf.';
end

return M;
