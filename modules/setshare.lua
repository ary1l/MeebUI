--[[
* MeebUI settings as a text to paste: all of MeebUI's settings, or one module's, for another character or a friend.
* Text: 'MEEBSET1:' .. base64 of a plain table literal { v = 1, s = { [alias] = settings table } }. Read by the small
* reader below (the same as modules/hbshare.lua's), never run as Lua, so a pasted text cannot run code.
* Paste: each alias in the text that MeebUI has loaded gets the text's values (a value whose type differs from the
* one it replaces is skipped), is saved, then reloaded through Ashita's settings library, so each module takes it
* the way it takes a character switch (its settings.register callback).
--]]

local settings = require('settings');

local Z = {}
local TAG = 'MEEBSET1:'
local OLD_TAG = 'GOOMSET1:' -- goomui's shares (before MeebUI) read too
local MAX = 1048576   -- longest text read

------------------------------------------------------------
-- text: a plain table literal (sorted keys: the same text for the same table)
------------------------------------------------------------
local function ser(v, out)
    local t = type(v)
    if t == 'table' then
        out[#out + 1] = '{'
        local keys = {}
        for k in pairs(v) do if type(k) == 'string' or type(k) == 'number' then keys[#keys + 1] = k end end
        table.sort(keys, function(a, b)
            local ta, tb = type(a), type(b)
            if ta ~= tb then return ta < tb end
            return a < b
        end)
        for _, k in ipairs(keys) do
            if type(k) == 'number' then out[#out + 1] = '[' .. string.format('%d', k) .. ']='
            elseif k:match('^[%a_][%w_]*$') then out[#out + 1] = k .. '='
            else out[#out + 1] = '[' .. string.format('%q', k) .. ']=' end
            ser(v[k], out)
            out[#out + 1] = ','
        end
        out[#out + 1] = '}'
    elseif t == 'string' then out[#out + 1] = string.format('%q', v)
    elseif t == 'number' then out[#out + 1] = (v == math.floor(v)) and string.format('%d', v) or tostring(v)
    elseif t == 'boolean' then out[#out + 1] = tostring(v)
    else out[#out + 1] = 'nil' end
end

local ESC = { n = '\n', t = '\t', r = '\r', a = '\a', b = '\b', f = '\f', v = '\v', ['\\'] = '\\', ['"'] = '"',
    ["'"] = "'", ['\n'] = '\n' }
-- the reader: tables, strings, numbers, true / false / nil; nothing else (error on anything else)
local function read(s)
    local pos = 1
    local function ws() pos = s:find('[^%s]', pos) or (#s + 1) end
    local function str()
        local q = s:sub(pos, pos)
        pos = pos + 1
        local buf = {}
        while true do
            local c = s:sub(pos, pos)
            if c == '' then error('bad text') end
            if c == q then pos = pos + 1; break end
            if c == '\\' then
                local d = s:match('^%d%d?%d?', pos + 1)
                if d ~= nil then
                    if tonumber(d) > 255 then error('bad text') end
                    buf[#buf + 1] = string.char(tonumber(d))
                    pos = pos + 1 + #d
                else
                    local m = ESC[s:sub(pos + 1, pos + 1)]
                    if m == nil then error('bad text') end
                    buf[#buf + 1] = m
                    pos = pos + 2
                end
            else
                buf[#buf + 1] = c
                pos = pos + 1
            end
        end
        return table.concat(buf)
    end
    local val
    local function tbl(depth)
        if depth > 12 then error('bad text') end
        pos = pos + 1
        local t, n = {}, 0
        while true do
            ws()
            local c = s:sub(pos, pos)
            if c == '}' then pos = pos + 1; return t end
            local k, v
            if c == '[' then
                pos = pos + 1
                k = val(depth)
                ws()
                if s:sub(pos, pos) ~= ']' then error('bad text') end
                pos = pos + 1
                ws()
                if s:sub(pos, pos) ~= '=' then error('bad text') end
                pos = pos + 1
                v = val(depth)
            else
                local id = s:match('^[%a_][%w_]*', pos)
                local after = id and s:match('^%s*=', pos + #id)
                if id ~= nil and after ~= nil and id ~= 'true' and id ~= 'false' and id ~= 'nil' then
                    k = id
                    pos = pos + #id + #after
                    v = val(depth)
                else
                    n = n + 1
                    k, v = n, val(depth)
                end
            end
            if type(k) ~= 'string' and (type(k) ~= 'number' or k ~= k) then error('bad text') end
            t[k] = v
            ws()
            c = s:sub(pos, pos)
            if c == ',' or c == ';' then pos = pos + 1
            elseif c ~= '}' then error('bad text') end
        end
    end
    val = function(depth)
        ws()
        local c = s:sub(pos, pos)
        if c == '{' then return tbl(depth + 1) end
        if c == '"' or c == "'" then return str() end
        local num = s:match('^-?%d[%w%.%+%-]*', pos)
        if num ~= nil then
            local v = tonumber(num)
            if v == nil then error('bad text') end
            pos = pos + #num
            return v
        end
        for w, v in pairs({ ['true'] = true, ['false'] = false }) do
            if s:sub(pos, pos + #w - 1) == w then pos = pos + #w; return v end
        end
        if s:sub(pos, pos + 2) == 'nil' then pos = pos + 3; return nil end
        error('bad text')
    end
    local v = val(0)
    ws()
    if pos <= #s then error('bad text') end
    return v
end

local B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
local D64 = {}
for i = 1, 64 do D64[B64:byte(i)] = i - 1 end
local function b64e(s)
    local out = {}
    for i = 1, #s, 3 do
        local a, b, c = s:byte(i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        local c1, c2, c3, c4 = math.floor(n / 262144) % 64, math.floor(n / 4096) % 64, math.floor(n / 64) % 64, n % 64
        out[#out + 1] = B64:sub(c1 + 1, c1 + 1) .. B64:sub(c2 + 1, c2 + 1) .. (b and B64:sub(c3 + 1, c3 + 1) or '=')
            .. (c and B64:sub(c4 + 1, c4 + 1) or '=')
    end
    return table.concat(out)
end
local function b64d(s)
    if #s % 4 ~= 0 then return nil end
    local out = {}
    for i = 1, #s, 4 do
        local a, b, c, d = s:byte(i, i + 3)
        local x, y, z, w = D64[a], D64[b], D64[c], D64[d]
        if x == nil or y == nil then return nil end
        local n = x * 262144 + y * 4096 + (z or 0) * 64 + (w or 0)
        out[#out + 1] = string.char(math.floor(n / 65536) % 256)
        if c ~= 61 then
            if z == nil then return nil end
            out[#out + 1] = string.char(math.floor(n / 256) % 256)
        end
        if d ~= 61 then
            if w == nil or c == 61 then return nil end
            out[#out + 1] = string.char(n % 256)
        end
    end
    return table.concat(out)
end

------------------------------------------------------------
-- MeebUI's settings blocks (Ashita settings aliases), in the order shown
------------------------------------------------------------
Z.ALIASES = {
    { 'bar', 'MeebUI (Home, Look, target bar, timers, hotbars and more)' }, { 'settings', 'Party list' },
    { 'goomchat', 'meebChat' }, { 'aaev', 'AAEV' }, { 'minimap', 'Minimap' }, { 'ring', 'Rings' }, { 'plates', 'Nameplates' },
    { 'combatsnd', 'Combat sounds' },
    { 'zonelines', 'ZoneLines' }, { 'roe', 'RoE' }, { 'vanish', 'Vanish' }, { 'autojoin', 'AutoJoin' },
    { 'tourist', 'Tourist' }, { 'hivemind', 'Hivemind' }, { 'hotbar', 'Hotbar layout' },
    { 'chatlog', 'Battle log (filters and colours)' },
}
-- blocks that aren't settings aliases (dev 12-20: the text had no hotbars): get() a table, put(t) ok, why. Set by
-- meebui.lua. hotbar: the bars, crossbar, places and look (modules/hblayout.lua); the paster keeps its own actions.
-- An entry with dst() instead of put: its live tables { [part] = table }, merged as a settings block is, then save().
-- chatlog: the battle log's settings, filters and colours (modules/chatlog.lua M.data / M.save; dev 12-21: the text
-- had none). Pasted values are data only, merged into the tables, which chatlog writes itself: never a pasted file.
Z.EXTRA = {}
local NAME = {}
for _, a in ipairs(Z.ALIASES) do NAME[a[1]] = a[2] end
function Z.name(alias) return NAME[alias] or alias end

-- plain data only (the settings tables are T{} with methods on the metatable: not copied)
local function plain(v, depth)
    local t = type(v)
    if t == 'table' then
        if depth > 12 then return nil end
        local o = {}
        for k, x in pairs(v) do
            if type(k) == 'string' or type(k) == 'number' then o[k] = plain(x, depth + 1) end
        end
        return o
    elseif t == 'string' or t == 'number' or t == 'boolean' then return v end
    return nil
end

-- the text for these aliases (nil: all loaded ones); nil, why when none is loaded
function Z.export(aliases)
    local P = { v = 1, s = {} }
    local n = 0
    for _, a in ipairs(aliases or Z.ALIASES) do
        local alias = (type(a) == 'table') and a[1] or a
        local x = Z.EXTRA[alias]
        local s
        if x ~= nil then local ok, v = pcall(x.get); s = ok and v or nil else s = settings.get(alias) end
        if s ~= nil then P.s[alias] = plain(s, 0); n = n + 1 end
    end
    if n == 0 then return nil, 'Nothing to copy.' end
    local out = {}
    ser(P, out)
    return TAG .. b64e(table.concat(out))
end

-- a settings text from any text holding one; nil, why
function Z.decode(text)
    if type(text) ~= 'string' or text == '' then return nil, 'Your clipboard is empty.' end
    if #text > MAX then return nil, 'Too long to be MeebUI settings.' end
    local at, tag = text:find(TAG, 1, true), TAG
    if at == nil then at, tag = text:find(OLD_TAG, 1, true), OLD_TAG end -- (made before MeebUI was goomui)
    if at == nil then return nil, 'Your clipboard has no MeebUI settings (they start ' .. TAG .. ').' end
    local body = (text:sub(at + #tag):match('^[%w%+/=%s]*') or ''):gsub('%s', '')
    local raw = b64d(body)
    if raw == nil then return nil, 'The settings text is cut or changed: copy it again.' end
    local ok, P = pcall(read, raw)
    if not ok or type(P) ~= 'table' or type(P.s) ~= 'table' then return nil, 'The settings text does not read: copy it again.' end
    if P.v ~= 1 then return nil, 'Made by a newer MeebUI: update first.' end
    return P
end

-- names of the blocks in a text, for the message
function Z.describe(P, only)
    local n = {}
    for _, a in ipairs(Z.ALIASES) do
        if P.s[a[1]] ~= nil and (only == nil or only == a[1]) then n[#n + 1] = a[2] end
    end
    return table.concat(n, ', ')
end

-- tables keyed by window, zone, id... (absent = none): replaced whole, so the paster's own entries don't stay
-- (dev 12-20: Shay's layout pasted kept this character's snap_links.goomchat2, so meebChat 2 stayed attached)
local MAPS = { snap_links = true, solo_pos = true, sortie_idx = true, zooms = true, marks_off = true,
    glyph_col = true, line_col = true, hide = true, filters = true, zoneline_overrides = true, profiles = true, owners = true }
local function has_num_key(t)
    for k in pairs(t) do if type(k) == 'number' then return true end end
    return false
end

-- dst takes src's values; a value of another type than the one there is skipped (tables go in key by key)
local function merge(dst, src)
    for k, v in pairs(src) do
        local cur = dst[k]
        if type(v) == 'table' then
            if type(cur) == 'table' then
                -- a list (tabs, channels) or a map: replaced whole, so no stale entries are left
                if #v > 0 or #cur > 0 or MAPS[k] or has_num_key(v) or has_num_key(cur) then dst[k] = T(v)
                else merge(cur, v) end
            elseif cur == nil then dst[k] = T(v) end
        elseif cur == nil or type(cur) == type(v) then
            dst[k] = v
        end
    end
end

-- applies P (only: that alias alone); the count of blocks set
function Z.apply(P, only)
    local n = 0
    for _, a in ipairs(Z.ALIASES) do
        local alias = a[1]
        local src = P.s[alias]
        local x = Z.EXTRA[alias]
        local dst = (x == nil) and settings.get(alias) or nil
        if x ~= nil and x.dst ~= nil and type(src) == 'table' and (only == nil or only == alias) then
            local okd, d = pcall(x.dst)
            if okd and type(d) == 'table' then
                for part, t in pairs(d) do
                    if type(src[part]) == 'table' and type(t) == 'table' then merge(t, src[part]) end
                end
                if pcall(x.save) then n = n + 1 end
            end
        elseif x ~= nil and type(src) == 'table' and (only == nil or only == alias) then
            local ok, done = pcall(x.put, src)
            if ok and done then n = n + 1 end
        elseif type(src) == 'table' and dst ~= nil and (only == nil or only == alias) then
            merge(dst, src)
            settings.save(alias)
            settings.reload(alias)
            n = n + 1
        end
    end
    return n
end

-- Copy / Paste buttons for all of MeebUI (only nil, with a pick of one module) or one module's block (only: alias)
local msg = {}
local pick = { 'all' }
function Z.ui(id, only)
    local imgui = require('imgui')
    local W = require('modules/widgets')
    local cur = only
    if only == nil then
        local items = { { 'all', 'All of MeebUI' } }
        for _, a in ipairs(Z.ALIASES) do items[#items + 1] = { a[1], a[2] } end
        local shown = 'All of MeebUI'
        for _, it in ipairs(items) do if it[1] == pick[1] then shown = it[2] end end
        imgui.PushItemWidth(imgui.GetFontSize() * 16)
        if imgui.BeginCombo('##' .. id .. '_pick', shown) then
            for _, it in ipairs(items) do
                if imgui.Selectable(it[2] .. '##' .. id .. it[1], it[1] == pick[1]) then pick[1] = it[1] end
            end
            imgui.EndCombo()
        end
        imgui.PopItemWidth()
        imgui.SameLine()
        cur = (pick[1] ~= 'all') and pick[1] or nil
    end
    if imgui.Button('Copy settings##' .. id .. '_c') then
        local txt, why = Z.export(cur and { cur } or nil)
        if txt ~= nil then
            imgui.SetClipboardText(txt)
            msg[id] = (cur and Z.name(cur) or 'All MeebUI') .. ' settings copied: paste them on another character or to a friend.'
        else msg[id] = why end
    end
    W.hover('As a text on your clipboard (it starts ' .. TAG .. '). Window places and sizes go too.')
    imgui.SameLine()
    if W.confirm('Paste settings', id .. '_p') then
        local P, why = Z.decode(imgui.GetClipboardText())
        if P == nil then msg[id] = why
        elseif cur ~= nil and P.s[cur] == nil then msg[id] = 'The text on your clipboard has no ' .. Z.name(cur) .. ' settings.'
        else
            local names = Z.describe(P, cur)
            local n = Z.apply(P, cur)
            msg[id] = (n > 0) and ('Set and saved for this character: ' .. names .. '.') or 'Nothing in it that MeebUI has loaded.'
        end
    end
    W.hover('Replaces ' .. (cur and Z.name(cur) or 'MeebUI') .. '\'s settings on this character with the ones on your '
        .. 'clipboard (click twice). Settings the text doesn\'t have stay as they are.')
    if msg[id] ~= nil then imgui.TextDisabled(msg[id]) end
end

return Z
