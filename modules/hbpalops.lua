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
-- The layers of a bar, the one on top first: { { layer, title, count, what switches it, by itself?, the
-- same in short }, ... }. pal: the
-- palette's number; b: the bar (b.wpal: Palette follows weapon); pet: the pet that is out (nil: left out).
function Z.layers(S, b, job, sub, pal, pet)
    local js = Z.store(S, job, b.id) or {}
    local p = Z.pals(S, job, b.id)[pal]
    local out = {}
    local pv = pet and type(js.pets) == 'table' and js.pets[pet]
    if type(pv) == 'table' and Z.count(pv.slots) > 0 then
        out[#out + 1] = { 'pet', 'Pet ' .. pet, Z.count(pv.slots), 'Comes on by itself while that pet is out.', true, 'by itself with the pet' }
    end
    out[#out + 1] = { 'pal', 'Palette "' .. tostring(p and p.name or 'Base') .. '"', Z.count(p and p.slots),
        b.wpal and 'Switches by itself with your main weapon, or when you switch it. Not with your subjob.'
            or 'Only you switch it. A subjob change doesn\'t.', b.wpal == true,
        b.wpal and 'by itself with your main weapon, not with the subjob' or 'only you switch it' }
    if sub ~= nil then
        local ss = Z.store(S, sub, b.id)
        out[#out + 1] = { 'sub', 'Sub job ' .. sub, Z.count(ss and ss.slots), 'Switches by itself when you change subjob.', true, 'by itself with the subjob' }
    end
    out[#out + 1] = { 'job', 'Main job ' .. job, Z.count(js.slots), 'Stays on, whatever your subjob is.', false, 'on every subjob' }
    local all = Z.store(S, 'ALL', b.id)
    out[#out + 1] = { 'all', 'All jobs', Z.count(all and all.slots), 'Stays on, whatever your job is.', false, 'on every job' }
    return out
end
Z.TIP = 'For an action you want on one subjob only, save it to Sub job. In Main job it shows on every subjob.'
-- sentences under that list, only those that matter on this bar
function Z.notes(S, b, job, sub, pal)
    local out = {}
    local p = Z.pals(S, job, b.id)[pal]
    local nm = p and Z.job_in(p.name, job)
    if nm ~= nil then
        out[#out + 1] = ('"%s" is only a name: %s in it doesn\'t make the palette follow the %s subjob.'):format(p.name, nm, nm)
    end
    local ss = sub and Z.store(S, sub, b.id)
    local hid = 0
    for k in pairs(type(ss) == 'table' and type(ss.slots) == 'table' and ss.slots or {}) do
        if p and type(p.slots) == 'table' and p.slots[k] ~= nil then hid = hid + 1 end
    end
    if hid > 0 then
        out[#out + 1] = ('This palette covers %d of the %s slots: those don\'t show while it is on.'):format(hid, sub)
    end
    local other = {}
    for _, x in ipairs(Z.subs(S, job, b.id)) do if x[1] ~= sub then other[#other + 1] = ('%s (%d)'):format(x[1], x[2]) end end
    if #other > 0 then out[#out + 1] = 'Other subjobs with slots of their own: ' .. table.concat(other, ', ') .. '.' end
    return out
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
