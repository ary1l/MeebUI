--[[
* MeebUI hotbars: what the palette lists do and say, in game (modules/hbpalwin.lua) and in MeebSwap's app
* (companion/src/hotbars.lua). The same file is in both: keep the two the same.
*
* A deleted palette is first copied to hotbar_deleted.lua beside hotbar.lua (newest KEEP kept), so it can be put back
* after a relog, a reload or an app restart, when Undo has nothing left (dev 12-24: a main palette lost to a wrong
* delete). No copy written: nothing is deleted. The file is read as a table with no functions to call.
*
* S = hotbar.lua's table; job = the main job ('BRD'); sub = 'BRD/DNC' or nil; id = the bar's id.
--]]

local Z = {}
Z.KEEP = 30
Z.FILE = 'hotbar_deleted.lua'
local HEAD = '-- MeebUI: deleted hotbar palettes, newest last (Palettes > Deleted palettes puts one back)\nreturn '

local function copy(v)
    if type(v) ~= 'table' then return v end
    local o = {}
    for k, x in pairs(v) do o[k] = copy(x) end
    return o
end
local function ser(v, out)
    local t = type(v)
    if t == 'table' then
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b)
            local ta, tb = type(a), type(b)
            if ta ~= tb then return ta < tb end
            return a < b
        end)
        out[#out + 1] = '{'
        for _, k in ipairs(keys) do
            out[#out + 1] = (type(k) == 'number') and ('[' .. k .. ']=') or ('[' .. string.format('%q', k) .. ']=')
            ser(v[k], out)
            out[#out + 1] = ',\n'
        end
        out[#out + 1] = '}'
    elseif t == 'string' then out[#out + 1] = string.format('%q', v)
    elseif t == 'number' or t == 'boolean' then out[#out + 1] = tostring(v)
    else out[#out + 1] = 'nil' end
end
local function text_of(v) local out = {}; ser(v, out); return table.concat(out) end

-- == reading S ==
function Z.store(S, job, id)
    local bs = type(S.binds) == 'table' and S.binds[job]
    local js = type(bs) == 'table' and bs[tostring(id)]
    return type(js) == 'table' and js or nil
end
function Z.pals(S, job, id)
    local js = Z.store(S, job, id)
    return js and type(js.pals) == 'table' and js.pals or {}
end
function Z.count(slots)
    local n = 0
    for _ in pairs(type(slots) == 'table' and slots or {}) do n = n + 1 end
    return n
end
function Z.slots_word(n) return (n == 0) and 'empty' or (n == 1) and '1 slot' or (n .. ' slots') end
-- the actions in a slots table, in slot order, at most max (then '+n more')
function Z.names(S, slots, max)
    local keys, out = {}, {}
    for k in pairs(type(slots) == 'table' and slots or {}) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return (tonumber(a) or 0) < (tonumber(b) or 0) end)
    for i, k in ipairs(keys) do
        if i > max then out[#out + 1] = '+' .. (#keys - max) .. ' more'; break end
        local v = slots[k]
        if type(v) == 'table' and v.macro ~= nil then v = (S.macros or {})[tostring(v.macro)] end
        v = type(v) == 'table' and v or {}
        out[#out + 1] = tostring((v.label ~= nil and v.label ~= '') and v.label or v.name or '?')
    end
    return table.concat(out, ', ')
end

-- == what shows on a bar, and what changes by itself ==
local JOBS = {}
for j in ('WAR MNK WHM BLM RDM THF PLD DRK BST BRD RNG SAM NIN DRG SMN BLU COR PUP DNC SCH GEO RUN'):gmatch('%a+') do JOBS[j] = true end
-- a job in a palette's name ('Base (DNC)' -> 'DNC'), other than the main job
function Z.job_in(name, job)
    for w in tostring(name):upper():gmatch('%a+') do if JOBS[w] and w ~= job then return w end end
    return nil
end
-- the subjobs with slots of their own on this bar: { { 'BRD/DNC', 8 }, ... } by name
function Z.subs(S, job, id)
    local out = {}
    for k, bs in pairs(type(S.binds) == 'table' and S.binds or {}) do
        if type(k) == 'string' and k:match('^([^/]+)/') == job and type(bs) == 'table' then
            local ss = bs[tostring(id)]
            local n = Z.count(type(ss) == 'table' and ss.slots or nil)
            if n > 0 then out[#out + 1] = { k, n } end
        end
    end
    table.sort(out, function(a, b) return a[1] < b[1] end)
    return out
end
-- what each place an action can be is called on screen: said as where it shows (dev 12-24: 'Sub job slots' meant
-- nothing to them). job 'BRD', sub 'BRD/DNC' or nil
function Z.where(layer, job, sub, pal)
    if layer == 'job' then return job .. ', any subjob' end
    if layer == 'sub' then return (sub or job .. '/?') .. ' only' end
    if layer == 'pal' then return pal and ('palette "' .. tostring(pal) .. '"') or 'this palette' end
    return 'every job'
end
local ORDER = { 'pal', 'sub', 'job', 'all' }   -- the first with something on the slot shows (hotbar.lua slot_raw; pets apart)
-- the slots table of a layer (nil: none yet; make: made)
function Z.slots(S, id, job, layer, pal, sub, make)
    if layer == 'sub' and sub == nil then return nil end
    local key = (layer == 'all') and 'ALL' or (layer == 'sub') and sub or job
    id = tostring(id)
    if make then
        S.binds[key] = S.binds[key] or {}
        S.binds[key][id] = S.binds[key][id] or { slots = {} }
    end
    local t = Z.store(S, key, id)
    if t ~= nil and layer == 'pal' then t = type(t.pals) == 'table' and t.pals[pal] or nil end
    if t == nil then return nil end
    if make and type(t.slots) ~= 'table' then t.slots = {} end
    return type(t.slots) == 'table' and t.slots or nil
end
local function name_of(S, v)
    if type(v) == 'table' and v.macro ~= nil then v = (S.macros or {})[tostring(v.macro)] end
    v = type(v) == 'table' and v or {}
    return tostring((v.label ~= nil and v.label ~= '') and v.label or v.name or '?')
end
-- what slot n shows with that subjob: its name and layer
function Z.shows(S, id, job, sub, pal, n)
    for _, l in ipairs(ORDER) do
        local t = Z.slots(S, id, job, l, pal, sub)
        if t ~= nil and t[tostring(n)] ~= nil then return name_of(S, t[tostring(n)]), l end
    end
    return nil, nil
end
local function some(t)   -- at most 8 names
    if #t <= 8 then return table.concat(t, ', ') end
    return table.concat(t, ', ', 1, 8) .. ', +' .. (#t - 8) .. ' more'
end
-- What a subjob change does to bar b, told with its own actions: { { kind, text }, ... }, kind 'head', 'go' (leaves
-- with the subjob), 'stay', 'get' (another subjob's own), 'note'.
function Z.story(S, b, job, sub, pal)
    local out, go, stay, hid = {}, {}, {}, {}
    local function add(k, t) out[#out + 1] = { k, t } end
    local own = sub and Z.slots(S, b.id, job, 'sub', pal, sub) or {}
    for n = 1, (tonumber(b.rows) or 1) * (tonumber(b.cols) or 10) do
        local nm, l = Z.shows(S, b.id, job, sub, pal, n)
        if l == 'sub' then
            local after = Z.shows(S, b.id, job, nil, pal, n)
            go[#go + 1] = after and (nm .. ' (' .. after .. ' takes its place)') or nm
        elseif nm ~= nil then
            stay[#stay + 1] = nm
            if own[tostring(n)] ~= nil then hid[#hid + 1] = name_of(S, own[tostring(n)]) end
        end
    end
    if sub ~= nil then
        add('head', ('On %s, if you change subjob:'):format(sub))
        if #go > 0 then add('go', ('Goes away: %s.'):format(some(go)))
        else add('stay', 'Nothing on this bar goes away.') end
    else
        add('head', ('On %s with no subjob, if you put one on:'):format(job))
    end
    if #stay > 0 then add('stay', ('Stays: %s.'):format(some(stay))) end
    for _, x in ipairs(Z.subs(S, job, b.id)) do
        if x[1] ~= sub then
            local get = {}
            for n = 1, (tonumber(b.rows) or 1) * (tonumber(b.cols) or 10) do
                local nm, l = Z.shows(S, b.id, job, x[1], pal, n)
                if l == 'sub' then get[#get + 1] = nm end
            end
            if #get > 0 then add('get', ('On %s you get: %s.'):format(x[1], some(get))) end
        end
    end
    local p = Z.pals(S, job, b.id)[pal]
    local pn = tostring(p and p.name or 'Base')
    local jn = Z.job_in(pn, job)
    add('stay', ('The palette stays on "%s"%s. Only you%s switch it.'):format(pn,
        jn and (', even without ' .. jn .. ': that is only its name') or '', b.wpal and ' or your main weapon' or ''))
    if #hid > 0 then
        add('note', ('Hidden now: %s. Palette "%s" has something else on the same slot.'):format(some(hid), pn))
    end
    return out
end
-- the way to do it, said once; sub: the subjob now (nil: an example)
function Z.how(job, sub)
    return ('To have an action on one subjob only: right-click it > Show only on > %s.'):format(sub or (job .. '/DNC'))
end
-- where slot n's action can go from layer `from`: { { layer, sub, label }, ... }, the subjob now first
function Z.moves(S, b, job, sub, pal, n, from)
    if from ~= 'pal' and from ~= 'job' and from ~= 'sub' then return {} end
    local out, seen = {}, {}
    local function add(layer, sk, label)
        local t = Z.slots(S, b.id, job, layer, pal, sk)
        local old = t and t[tostring(n)]
        out[#out + 1] = { layer, sk, label .. (old ~= nil and (' (replaces ' .. name_of(S, old) .. ')') or '') }
    end
    if from == 'sub' then add('job', nil, 'Show on any subjob'); seen[sub or ''] = true end
    if sub ~= nil and from ~= 'sub' then add('sub', sub, sub); seen[sub] = true end
    for j in ('WAR MNK WHM BLM RDM THF PLD DRK BST BRD RNG SAM NIN DRG SMN BLU COR PUP DNC SCH GEO RUN'):gmatch('%a+') do
        if j ~= job and not seen[job .. '/' .. j] then add('sub', job .. '/' .. j, job .. '/' .. j) end
    end
    return out
end
-- does it: out of `from`, into to = one of those. False: nothing there
function Z.move(S, b, job, sub, pal, n, from, to)
    local src, k = Z.slots(S, b.id, job, from, pal, sub), tostring(n)
    if src == nil or src[k] == nil then return false end
    local dst = Z.slots(S, b.id, job, to[1], pal, to[2], true)
    if dst == nil or dst == src then return false end
    dst[k], src[k] = copy(src[k]), nil
    return true
end

-- == names ==
-- a name no palette of this bar has: 'Base copy', 'Base copy 2' (31 letters at most: the rename box's)
function Z.free_name(pals, want, but)
    want = tostring(want):sub(1, 31)
    local function used(n)
        for i, p in ipairs(pals) do if i ~= but and tostring(p.name):lower() == n:lower() then return true end end
        return false
    end
    local nm, i = want, 2
    while used(nm) do
        nm = want:sub(1, 31 - #tostring(i) - 1) .. ' ' .. i
        i = i + 1
    end
    return nm
end

-- == the deleted ones ==
-- the file's text -> { entries, oldest first }; nil: there, but it does not read (never written over)
function Z.read(text)
    if text == nil or text == '' then return {} end
    if text:find('\27', 1, true) then return nil end   -- (no bytecode)
    local fn = loadstring(text, '=' .. Z.FILE)
    if fn == nil then return nil end
    setfenv(fn, {})
    local ok, t = pcall(fn)
    if not ok or type(t) ~= 'table' then return nil end
    local out = {}
    for _, e in ipairs(t) do
        if type(e) == 'table' and type(e.pal) == 'table' and type(e.pal.slots) == 'table' and e.job ~= nil and e.bar ~= nil then
            out[#out + 1] = e
        end
    end
    return out
end
function Z.write(list)
    local out = { HEAD }
    ser(list, out)
    out[#out + 1] = ';\n'
    return table.concat(out)
end
-- palette i as an entry for that file, with the shared macros its slots use
function Z.entry(S, b, job, i, at)
    local p = Z.pals(S, job, b.id)[i]
    if p == nil then return nil end
    local e = { job = job, bar = tostring(b.id), bar_name = tostring(b.name or b.id), pos = i, at = at, pal = copy(p), macros = {} }
    e.pal.name = tostring(p.name or ('Palette ' .. i))
    e.pal.slots = type(e.pal.slots) == 'table' and e.pal.slots or {}
    for _, v in pairs(e.pal.slots) do
        if type(v) == 'table' and v.macro ~= nil then e.macros[tostring(v.macro)] = copy((S.macros or {})[tostring(v.macro)]) end
    end
    return e
end
-- the file's text with e added; nil: the file does not read
function Z.keep(text, e)
    local list = Z.read(text)
    if list == nil then return nil end
    list[#list + 1] = e
    while #list > Z.KEEP do table.remove(list, 1) end
    return Z.write(list)
end
-- takes palette i out of js (a bar keeps at least one). The one that is on stays on; when it was the one deleted, the
-- first is. False: not deleted.
function Z.remove(js, i)
    if js == nil or type(js.pals) ~= 'table' or js.pals[i] == nil or #js.pals < 2 then return false end
    table.remove(js.pals, i)
    local function moved(n)
        n = tonumber(n)
        if n == nil or n == i then return nil end
        return (n > i) and (n - 1) or n
    end
    js.pal, js.last = moved(js.pal) or 1, moved(js.last)
    return true
end
-- is that palette on its bar now (put back already, or its delete undone)? ('Nuke 2': put back beside a new Nuke)
function Z.is_back(S, e)
    local want = text_of(e.pal.slots)
    for i, p in ipairs(Z.pals(S, e.job, e.bar)) do
        local n = tostring(p.name)
        if (n == e.pal.name or n:gsub(' %d+$', '') == e.pal.name) and text_of(p.slots or {}) == want then return i end
    end
    return nil
end
-- the ones to offer on a bar, newest first (a palette deleted twice: once)
function Z.gone(S, list, job, id)
    local out, seen = {}, {}
    for i = #(list or {}), 1, -1 do
        local e = list[i]
        if e.job == job and tostring(e.bar) == tostring(id) then
            local k = e.pal.name .. '\0' .. text_of(e.pal.slots)
            if not seen[k] and Z.is_back(S, e) == nil then out[#out + 1] = e end
            seen[k] = true
        end
    end
    return out
end
-- puts e back where it was in js.pals; the palette that is on stays on. Returns its number. A shared macro deleted
-- since: its slots keep the macro's commands as their own (as MeebUI's macro_delete leaves them).
function Z.put_back(S, js, e)
    local p = copy(e.pal)
    p.name = Z.free_name(js.pals, p.name)
    for k, v in pairs(p.slots) do
        if type(v) == 'table' and v.macro ~= nil and (S.macros or {})[tostring(v.macro)] == nil then
            local m = (type(e.macros) == 'table') and e.macros[tostring(v.macro)] or nil
            p.slots[k] = m and { kind = 'cmd', name = m.name, lines = copy(m.lines or {}), label = m.label or m.name, icon = m.icon } or nil
        end
    end
    local at = math.max(1, math.min(tonumber(e.pos) or 1, #js.pals + 1))
    table.insert(js.pals, at, p)
    if (tonumber(js.pal) or 1) >= at then js.pal = (tonumber(js.pal) or 1) + 1 end
    if tonumber(js.last) ~= nil and js.last >= at then js.last = js.last + 1 end
    return at
end

return Z
