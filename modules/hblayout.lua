--[[
* MeebUI hotbars: copy the layout to every character, and saved job layouts (Hotbars page). Shares hotbar.lua's
* internals (H) as modules/hbui.lua does.
--]]

local chat     = require('chat');
local imgui    = require('imgui');
local settings = require('settings');

local mm = AshitaCore:GetMemoryManager();
local H = nil;
local L = {};   -- put on hotbar's M by init

-- to's bars where from's of the same id are (Copy settings > Window positions)
local function places(to, from)
    local by = { };
    for _, b in ipairs(type(from.bars) == 'table' and from.bars or { }) do by[b.id] = b; end
    for _, b in ipairs(type(to.bars) == 'table' and to.bars or { }) do
        local o = by[b.id];
        if (o ~= nil) then b.x, b.y = o.x, o.y; end
    end
end
-- Copy hotbar layout to all characters: this file's bars and look over every other <Name>_<id> folder's hotbar.lua;
-- each keeps its own binds and macros. Logged-in boxes reload it on their 2 s disk check.
-- targets: folder -> true (modules/boxpick.lua), nil = all; actions: theirs replaced too; spots: 'only' the bars' places
-- go along, 'keep' everything but them
function L.layout_apply_all(targets, actions, spots)
    H.save();
    local S = H.store();
    local path = settings.settings_path();
    local root, src = path:match('^(.*\\)([^\\]+)\\$');
    if (root == nil or not src:match('^%a+_%d+$')) then
        print(chat.header(addon.name):append(chat.error('Log in first: nothing to copy from.')));
        return;
    end
    local n = 0;
    for _, dir in ipairs(ashita.fs.get_directory(root) or { }) do
        if (dir ~= src and dir:match('^%a+_%d+$') and (targets == nil or targets[dir])) then
            local fp = ('%s%s\\hotbar.lua'):fmt(root, dir);
            local txt = H.read_text(fp);
            local theirs = H.parse_text(txt);
            if (theirs == nil and txt ~= nil and txt ~= '') then
                -- their file is there but does not read (being written, cut short, a bad edit): never wipe their binds
                print(chat.header(addon.name):append(chat.error(('Hotbar layout not copied to %s: its hotbar.lua does not read.'):fmt(dir))));
                goto next_dir;
            end
            if (theirs == nil and spots == 'only') then goto next_dir; end
            theirs = theirs or { };
            local t = H.deep_copy(S);   -- (was parse_text(ser_text(S)): no "return", so it read nil and the copy failed)
            if (not actions) then   -- (with actions: this character's binds and macros, as S has them)
                t.binds, t.macros = theirs.binds or { }, theirs.macros or { };
                t.next_macro = theirs.next_macro or 1;
            end
            t.next_id = math.max(S.next_id or 2, theirs.next_id or 2);
            if (spots == 'keep') then places(t, theirs); elseif (spots == 'only') then t = theirs; places(t, S); end
            local out = { '-- MeebUI hotbars (written by MeebUI; edit in game: /meebui > Hotbars)\nreturn ' };
            H.ser(t, '', out);
            out[#out + 1] = ';\n';
            local f = io.open(fp, 'w');
            if (f ~= nil) then f:write(table.concat(out)); f:close(); n = n + 1; end
        end
        ::next_dir::
    end
    if (spots == 'only') then return; end
    print(chat.header(addon.name):append(chat.message(((actions and 'Hotbars, actions and macros' or 'Hotbar layout')
        .. ' copied from %s to %d character(s).'):fmt(src, n))));
end

-- The other way (Look > Copy settings > From, dev 12-20): that character's bars and look over this one's hotbar.lua;
-- this character keeps its own binds and macros. Read back by the 2 s disk check (H's M.render). Returns ok, why.
function L.layout_from(dir, spots)
    H.save();
    local S = H.store();
    local path = settings.settings_path();
    local root = path:match('^(.*\\)[^\\]+\\$');
    if (root == nil) then return false, 'log in first'; end
    local txt = H.read_text(('%s%s\\hotbar.lua'):fmt(root, dir));
    local theirs = (txt ~= nil and txt ~= '') and H.parse_text(txt) or nil;
    if (theirs == nil) then return false, 'its hotbar.lua is missing or does not read'; end
    if (spots == 'only') then
        places(S, theirs);
        H.save();
        for _, b in ipairs(S.bars) do b.force = true; end
        return true;
    end
    if (spots == 'keep') then places(theirs, S); end
    return L.layout_put(theirs);
end
-- the bars' places changed by move(list of { bar, 'x', 'y', w, h }): they move as one (modules/spots.lua, another screen)
function L.refit(move)
    local l = { };
    for _, b in ipairs(H.store().bars) do l[#l + 1] = { b, 'x', 'y', 400, 50 }; end
    move(l);
    H.save();
    for _, b in ipairs(H.store().bars) do b.force = true; end
end
-- A layout (another character's hotbar.lua, or a pasted settings text's) over this character's: its bars and look,
-- this character's binds and macros kept. Returns ok, why.
function L.layout_put(theirs)
    if (type(theirs) ~= 'table') then return false, 'no hotbar layout'; end
    H.save();
    local S = H.store();
    local t = H.deep_copy(theirs);
    t.binds, t.macros, t.next_macro = H.deep_copy(S.binds or { }), H.deep_copy(S.macros or { }), S.next_macro or 1;
    t.next_id = math.max(S.next_id or 2, tonumber(theirs.next_id) or 2);
    local out = { '-- MeebUI hotbars (written by MeebUI; edit in game: /meebui > Hotbars)\nreturn ' };
    H.ser(t, '', out);
    out[#out + 1] = ';\n';
    local f = io.open(settings.settings_path() .. 'hotbar.lua', 'w');
    if (f == nil) then return false, 'hotbar.lua could not be written'; end
    f:write(table.concat(out));
    f:close();
    return true;
end
-- This character's layout for a settings text: hotbar.lua's store without its binds and macros.
function L.layout_get()
    H.save();
    local t = H.deep_copy(H.store());
    t.binds, t.macros, t.next_macro = nil, nil, nil;
    return t;
end

-- Saved job layouts: one shared file per main job (config/addons/meebui/hotbar_jobs/<JOB>.lua) with that job's
-- actions on each bar (palettes, pet layers, its sub job layers in subs[SUB]) and the macros they use. Save writes this
-- character's; Load puts the file's in this character's bars of the same id (else the same name), macros as new ones.
local function jobs_dir()
    local root = settings.settings_path():match('^(.*\\)[^\\]+\\$') or settings.settings_path()
    return root .. 'hotbar_jobs\\'
end
local function job_file(ctx) return jobs_dir() .. ctx:gsub('[^%w]', '_') .. '.lua' end
local function walk_macros(t, fn) -- every macro reference in a job's slots
    if (type(t) ~= 'table') then return; end
    if (t.macro ~= nil) then fn(t); end
    for _, v in pairs(t) do if (type(v) == 'table') then walk_macros(v, fn); end end
end
local function say_hb(msg, bad)
    print(chat.header(addon.name):append(bad and chat.error(msg) or chat.message(msg)))
end
-- the page asks every frame: the file is read again after 2 s, a job change or a save
local saved = { ctx = nil, t = nil, at = 0 }
function L.job_saved(ctx)
    ctx = ctx or H.ctx_key()
    local now = os.clock()
    if (saved.ctx ~= ctx or now - saved.at > 2) then
        saved.ctx, saved.t, saved.at = ctx, H.parse_text(H.read_text(job_file(ctx))), now
    end
    return saved.t
end
function L.job_save()
    local S = H.store()
    local ctx = H.ctx_key()
    local out = { ctx = ctx, by = (mm:GetParty() and mm:GetParty():GetMemberName(0)) or '?', at = os.time(),
        bars = {}, names = {}, macros = {} }
    local function take(js) walk_macros(js, function (v)
        local m = S.macros[tostring(v.macro)]
        if (m ~= nil) then out.macros[tostring(v.macro)] = H.deep_copy(m) end
    end) end
    for _, b in ipairs(S.bars) do
        local id = tostring(b.id)
        local js = S.binds[ctx] and S.binds[ctx][id]
        if (js ~= nil) then
            out.bars[id] = H.deep_copy(js)
            out.names[id] = b.name
            take(js)
        end
        for k, bs in pairs(S.binds) do   -- its sub job layers
            local sub = type(k) == 'string' and k:match('^' .. ctx .. '/(.+)$')
            if (sub ~= nil and type(bs) == 'table' and bs[id] ~= nil) then
                out.subs = out.subs or {}
                out.subs[sub] = out.subs[sub] or {}
                out.subs[sub][id] = H.deep_copy(bs[id])
                out.names[id] = b.name
                take(bs[id])
            end
        end
    end
    if (next(out.bars) == nil) then say_hb('Nothing to save: no actions on ' .. ctx .. ' yet.', true); return end
    local mk = ashita.fs.create_dir or ashita.fs.create_directory
    if (mk ~= nil and not ashita.fs.exists(jobs_dir())) then pcall(mk, jobs_dir()) end
    local body = { '-- MeebUI saved job layout (written by MeebUI: /meebui > Hotbars > Job layouts)\nreturn ' }
    H.ser(out, '', body)
    body[#body + 1] = ';\n'
    local f = io.open(job_file(ctx), 'w')
    if (f == nil) then say_hb('Could not write ' .. job_file(ctx), true); return end
    f:write(table.concat(body)); f:close()
    saved.ctx = nil   -- read again
    say_hb(('Saved %s layout: any character loads it from Hotbars > Job layouts.'):fmt(ctx))
end
function L.job_load()
    local S = H.store()
    local ctx = H.ctx_key()
    local t = L.job_saved(ctx)
    if (t == nil or type(t.bars) ~= 'table') then say_hb('No saved ' .. ctx .. ' layout yet.', true); return end
    -- the file's macros as new ones here
    local remap = {}
    for old, m in pairs(t.macros or {}) do
        local id = S.next_macro or 1
        S.next_macro = id + 1
        local nm = H.deep_copy(m); nm.id = id
        S.macros[tostring(id)] = nm
        remap[tostring(old)] = id
    end
    local function bar_of(id)
        for _, b in ipairs(S.bars) do if (tostring(b.id) == id) then return b; end end
        for _, b in ipairs(S.bars) do if (b.name == (t.names or {})[id]) then return b; end end
        return nil
    end
    local function put(key, id, js)
        local bar = bar_of(id)
        if (bar == nil) then return false end
        local c = H.deep_copy(js)
        walk_macros(c, function (v) v.macro = remap[tostring(v.macro)] or v.macro end)
        S.binds[key] = S.binds[key] or {}
        S.binds[key][tostring(bar.id)] = c
        return true
    end
    local n, miss = 0, {}
    for id, js in pairs(t.bars) do
        if (put(ctx, id, js)) then n = n + 1; else miss[#miss + 1] = tostring((t.names or {})[id] or id) end
    end
    for sub, bs in pairs(type(t.subs) == 'table' and t.subs or {}) do
        for id, ss in pairs(bs) do put(ctx .. '/' .. sub, id, ss) end
    end
    H.save()
    pcall(H.rebind)
    say_hb(('Loaded %s layout onto %d bar(s)%s. Undo puts back what was here.'):fmt(ctx, n,
        (#miss > 0) and (' (no bar here for: ' .. table.concat(miss, ', ') .. ')') or ''))
end

-- Share with friends (modules/hbshare.lua): a text to paste, or a .txt in config/addons/meebui/hotbar_share/.
-- Clipboard: imgui.Get/SetClipboardText (Ashita v4 annotations, IGuiManager.lua 'Clipboard Utilities').
local share = require('modules/hbshare')
local rm = AshitaCore:GetResourceManager()
local function share_dir()
    local root = settings.settings_path():match('^(.*\\)[^\\]+\\$') or settings.settings_path()
    return root .. 'hotbar_share\\'
end
L.share_dir = share_dir
local function me() return (mm:GetParty() and mm:GetParty():GetMemberName(0)) or nil end
local function share_env()
    local pl = mm:GetPlayer()
    local sub = H.sub_key()
    return {
        spell = function (i) return rm:GetSpellById(i) end,
        ability = function (i) return rm:GetAbilityById(i) end,
        item = function (i) return rm:GetItemById(i) end,
        learned = pl and function (i) return pl:HasSpell(i) == true end or nil,
        has_ability = pl and function (i) return pl:HasAbility(i) == true end or nil,
        job_id = function (ab) for j = 1, 22 do if (H.abbr(j) == ab) then return j end end return nil end,
        main = H.ctx_key(), sub = sub and sub:match('/(.+)$') or nil,
    }
end
-- what this job can share: { { label, opts } }, read again after 1 s or a job change
local sh_list = { ctx = nil, at = 0, t = nil }
function L.share_choices()
    local ctx, now = H.ctx_key(), os.clock()
    if (sh_list.ctx ~= ctx or now - sh_list.at > 1) then
        sh_list.ctx, sh_list.at, sh_list.t = ctx, now, share.choices(H.store(), ctx)
    end
    return sh_list.t
end
-- c: a choice; to_file: write a .txt (else the clipboard). Returns the line to show.
function L.share_out(c, to_file)
    local P, why = share.pack(H.store(), c[2], me())
    if (P == nil) then return why end
    local text = share.encode(P)
    if (not to_file) then
        imgui.SetClipboardText(text)
        return ('Copied (%d letters): paste it to a friend; they paste it in /meebui > Hotbars > Share with friends, or MeebSwap\'s app.'):fmt(#text)
    end
    local mk = ashita.fs.create_dir or ashita.fs.create_directory
    if (mk ~= nil and not ashita.fs.exists(share_dir())) then pcall(mk, share_dir()) end
    local name = share.file_name(P, (P.by and (P.by .. ' ') or '') .. c[1])
    local f = io.open(share_dir() .. name, 'w')
    if (f == nil) then return 'Could not write ' .. share_dir() .. name end
    f:write(text, '\n'); f:close()
    return 'Saved config/addons/meebui/hotbar_share/' .. name .. ': send the file; they put it in the same folder.'
end
-- the share in text (a paste or a file's text): P, the line to show, and the plan (R: what the preview lists)
function L.share_read(text)
    local P, why = share.decode(text)
    if (P == nil) then return nil, why end
    local R = share.plan(H.store(), P, share_env())
    for _, g in ipairs(R.groups) do table.sort(g.names) end
    table.sort(R.cmdList)
    return P, share.describe(P) .. '. ' .. share.report(R, false, false), R
end
function L.share_describe(P) return share.describe(P) end
function L.share_files()
    local out = {}
    for _, f in ipairs(ashita.fs.get_directory(share_dir(), '.*\\.txt') or {}) do out[#out + 1] = f end
    table.sort(out)
    return out
end
function L.share_file_text(name) return H.read_text(share_dir() .. name) end
-- puts P in (one undo step); drop: leave out what this character can't use
function L.share_in(P, drop)
    local S = H.store()
    local R = share.plan(S, P, share_env())
    local n = share.apply(S, R, drop)
    if (n > 0) then H.save(); pcall(H.rebind) end
    sh_list.ctx = nil
    local msg = share.describe(P) .. ': ' .. share.report(R, drop, true) .. ((n > 0) and ' Undo puts back what was here.' or '')
    say_hb(msg, n == 0)
    return msg
end

return { init = function (h, m) H = h; for k, v in pairs(L) do m[k] = v; end end };
