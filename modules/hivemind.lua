--[[
* MeebUI Hivemind: relays tells and linkshell chat between your characters on this PC (the Hivemind addon,
* Copyright (c) 2026 Broguypal, BSD 3-Clause, github.com/Broguypal/Addons; Ashita v4 port by dev; its notice is at
* the end of this header), inside MeebUI. Off until turned on (Settings > Hivemind; key hivemind_on in bar.lua).
*
*   settings ..... config/addons/meebui/<Name>_<id>/hivemind.lua (alias 'hivemind'). The first time, the character's
*                  config/addons/hivemind/<Name>_<id>/settings.lua is brought over.
*   sharing ...... as the port: Win32 shared memory 'Local\HivemindV1_Shm' (128 slots) and mutex
*                  'Local\HivemindV1_Mtx', lines 'kind|from|arg|body'. Same names and format as the addon, so a
*                  character running the addon and one running this hear each other.
*   packets ...... (atom0s XiPackets) in 0x0017 GP_SERV_CHAT_STD: Kind 0x04 (tell 3, linkshell 5, linkshell 2 27),
*                  sName[15] 0x08, Mes 0x17. out 0x00B5 GP_CLI_CHAT_STD: Kind 0x04 (linkshell 5, linkshell 2 27),
*                  Str 0x06: your own linkshell lines, which the server does not send back.
*   one shell .... two characters in one linkshell both get a line. Each occurrence (sender, text, linkshell) shows once:
*                  occur(). A relayed line this character's own game is about to show waits HOLD seconds for it, and shows
*                  only if the game never does. Which shell a character wears goes round in its heartbeat ('hb', arg
*                  'id,id', 0 = not known): in 0x00E0 GP_SERV_GROUP_COMLINK (LinkshellNum 0x04, ItemIndex 0x05, Category
*                  0x06) and the item's extra data (id u32 at 0, as Windower's libs/extdata.lua decode.Linkshell).
*   colours ...... numbered as the battle log's (modules/chatlog.lua colour_text), picked on the Colours page's picker.
*   addon ........ while the standalone hivemind addon is loaded, this does nothing (/addon unload hivemind).
*
* BSD 3-Clause License
*
* Copyright (c) 2026 Broguypal
* All rights reserved.
*
* Redistribution and use in source and binary forms, with or without
* modification, are permitted provided that the following conditions are met:
*
* 1. Redistributions of source code must retain the above copyright notice, this
*    list of conditions and the following disclaimer.
*
* 2. Redistributions in binary form must reproduce the above copyright notice,
*    this list of conditions and the following disclaimer in the documentation
*    and/or other materials provided with the distribution.
*
* 3. Neither the name of Broguypal nor the names of its contributors may be used
*    to endorse or promote products derived from this software without specific
*    prior written permission.
*
* THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
* ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
* WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
* DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR
* ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
* (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
* LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
* ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
* (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
* SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
]]--

require('common');
local chat     = require('chat');
local ffi      = require('ffi');
local imgui    = require('imgui');
local settings = require('settings');
local W        = require('modules/widgets');
local dupes    = require('modules/dupes');

local H = { };

H.defaults = T{
    relay_tells     = true,
    relay_linkshell = true,
    relay_ls1       = true,    -- what this character passes on: its linkshell, its linkshell 2
    relay_ls2       = true,
    relay_own       = true,    -- linkshell lines you type yourself
    plain_output    = false,   -- as MeebUI messages, not as tell / linkshell lines
    online_timeout  = 20,      -- seconds without a heartbeat before a character counts as gone
    heartbeat       = 5,
    poll_interval   = 0.2,
    dedupe_window   = 6,       -- seconds two characters' copies of one linkshell line count as the same line
    in_mode   = T{ tell = 3, ls1 = 5, ls2 = 27 },   -- 0x0017 Kind
    send_mode = T{ ls1 = 5, ls2 = 27 },             -- 0x00B5 Kind
    out_mode  = T{ tell = 3, ls1 = 5, ls2 = 5 },    -- chat log type the relayed line is added as
    colour    = T{ tell = 0, ls1 = 0, ls2 = 0 },    -- battle log numbering; 0 = the line's own colour
    imported  = false,
};

local KINDS = { { 'tell', 'Tells' }, { 'ls1', 'Linkshell' }, { 'ls2', 'Linkshell 2' } };
local cfg, bar_cfg = nil, nil;
local on = false;
local addon_on, addon_at = false, -10;
local function say(m) print(chat.header('hivemind'):append(chat.message(m))); end
local function oops(m) print(chat.header('hivemind'):append(chat.error(m))); end

local function standalone()
    local now = os.clock();
    if (now - addon_at >= 1) then
        addon_at = now;
        local ok, r = pcall(function () return AddonManager:IsLoaded('hivemind'); end);
        addon_on = ok and r == true;
    end
    return addon_on;
end
function H.addon_loaded() return addon_on; end

----------------------------------------------------------------------------------------------------
-- shared memory (one declaration each: report.lua declares some of these too)
----------------------------------------------------------------------------------------------------
for _, d in ipairs({
    'void* CreateFileMappingA(void* f, void* attr, uint32_t protect, uint32_t hi, uint32_t lo, const char* name);',
    'void* MapViewOfFile(void* map, uint32_t access, uint32_t hi, uint32_t lo, size_t bytes);',
    'int UnmapViewOfFile(const void* base);',
    'void* CreateMutexA(void* attr, int owner, const char* name);',
    'uint32_t WaitForSingleObject(void* h, uint32_t ms);',
    'int ReleaseMutex(void* h);',
    'int CloseHandle(void* h);',
    'uint32_t GetLastError(void);',
    'typedef struct { uint32_t seq; uint32_t len; char data[504]; } meeb_hm_slot;',
    'typedef struct { uint32_t magic; uint32_t seq; meeb_hm_slot slots[128]; } meeb_hm_shm;',
}) do pcall(ffi.cdef, d); end

local C = ffi.C;
local SHM, MTX = 'Local\\HivemindV1_Shm', 'Local\\HivemindV1_Mtx';
local SLOTS, SLOT_MAX, MAGIC = 128, 503, 0x484D5631;
local ipc = { map = nil, view = nil, shm = nil, mtx = nil, last = 0, ok = false, err = nil };

local function ipc_close()
    if (ipc.view ~= nil) then C.UnmapViewOfFile(ipc.view); end
    if (ipc.map ~= nil) then C.CloseHandle(ipc.map); end
    if (ipc.mtx ~= nil) then C.CloseHandle(ipc.mtx); end
    ipc.view, ipc.map, ipc.mtx, ipc.shm, ipc.ok = nil, nil, nil, nil, false;
end
local function ipc_open()
    local size = ffi.sizeof('meeb_hm_shm');
    ipc.map = C.CreateFileMappingA(ffi.cast('void*', -1), nil, 0x04, 0, size, SHM);   -- PAGE_READWRITE
    if (ipc.map ~= nil) then ipc.view = C.MapViewOfFile(ipc.map, 0xF001F, 0, 0, size); end   -- FILE_MAP_ALL_ACCESS
    if (ipc.view ~= nil) then ipc.mtx = C.CreateMutexA(nil, 0, MTX); end
    if (ipc.mtx == nil) then
        ipc.err = tonumber(C.GetLastError());
        ipc_close();
        return false;
    end
    ipc.shm = ffi.cast('meeb_hm_shm*', ipc.view);
    if (ipc.shm.magic ~= MAGIC) then ipc.shm.magic, ipc.shm.seq = MAGIC, 0; end
    ipc.last, ipc.ok, ipc.err = ipc.shm.seq, true, nil;
    return true;
end
local function lock()
    local r = C.WaitForSingleObject(ipc.mtx, 200);
    return r == 0 or r == 0x80;   -- WAIT_OBJECT_0, WAIT_ABANDONED
end
local function ipc_write(s)
    if (not ipc.ok) then return; end
    if (#s > SLOT_MAX) then s = s:sub(1, SLOT_MAX); end
    if (not lock()) then return; end
    local seq = ipc.shm.seq + 1;
    ipc.shm.seq = seq;
    local slot = ipc.shm.slots[(seq - 1) % SLOTS];
    slot.len = #s;
    ffi.copy(slot.data, s, #s);
    slot.seq = seq;
    C.ReleaseMutex(ipc.mtx);
end
local rx = { };
local function ipc_read()
    if (not ipc.ok or ipc.shm.seq == ipc.last or not lock()) then return 0; end
    local head, last, n = ipc.shm.seq, ipc.last, 0;
    if (head < last) then last = 0; end
    if (head - last > SLOTS) then last = head - SLOTS; end
    for s = last + 1, head do
        local slot = ipc.shm.slots[(s - 1) % SLOTS];
        -- (len is another program's word: never past the slot)
        if (slot.seq == s and slot.len > 0) then n = n + 1; rx[n] = ffi.string(slot.data, math.min(slot.len, SLOT_MAX)); end
    end
    ipc.last = head;
    C.ReleaseMutex(ipc.mtx);
    return n;
end

----------------------------------------------------------------------------------------------------
-- relay
----------------------------------------------------------------------------------------------------
local st = { me = nil, me_l = nil, roster = { }, lines = { }, last_poll = 0, last_beat = 0 };
-- packet trace and counters (Advanced; not saved)
local diag = { on = false, p017 = 0, p0b5 = 0, imodes = { }, omodes = { }, cap = 0, own = 0, tx = 0, rx = 0,
    shown = 0, dedup = 0, again = 0 };

local function cstr(s)
    return (s:gsub('%z.*$', ''):gsub('^%s+', ''):gsub('%s+$', ''));
end
-- auto-translate decoded before colour codes are stripped (the other order eats a character after each phrase)
local function clean(s)
    local cm = AshitaCore:GetChatManager();
    local ok, p = pcall(cm.ParseAutoTranslate, cm, s, true);
    if (ok and type(p) == 'string' and p ~= '') then s = p; end
    s = s:gsub('[\30\31].', ''):gsub('[%z\1-\8\11\12\14-\29\127]', '');
    return (s:gsub('^%s+', ''):gsub('%s+$', ''));
end

local function add_line(kind, text)
    if (cfg.plain_output) then say(text); return; end
    -- meebChat on: straight into its window (Tell / Linkshell tabs), not through the game's log
    local okg, gc = pcall(require, 'modules/goomchat');
    if (okg and gc.running() and gc.add(kind, text)) then return; end
    local cl = require('modules/chatlog');
    AshitaCore:GetChatManager():AddChatMessage(cfg.out_mode[kind], false, cl.colour_text(cfg.colour[kind], text));
end

local ESC, UNESC = { ['\\'] = '\\\\', ['|'] = '\\p', ['\r'] = '', ['\n'] = '\\n' }, { ['\\'] = '\\', p = '|', n = '\n' };
local function esc(s) return (tostring(s or ''):gsub('[\\|\r\n]', ESC)); end
local function unesc(s) return (s:gsub('\\(.)', UNESC)); end
local function pack(kind, arg, body) return esc(kind) .. '|' .. esc(st.me) .. '|' .. esc(arg) .. '|' .. esc(body); end
local function send(kind, arg, body) if (st.me ~= nil) then ipc_write(pack(kind, arg, body)); end end

-- The linkshells worn. SH.at: slot 0 / 1 -> { bag, index } from 0x00E0 (false: none there), nil until one came (after
-- a reload: the server sends them at zone-in). SH.worn: [id] = true, every shell worn. SH.mine: { ls1 = id, ls2 = id },
-- nil where the slot isn't known. SH.of: the others', from their heartbeats. Flags 19: worn (as modules/itemwin.lua).
local SH = { at = { }, worn = { }, mine = { }, of = { } };
local function shell_id(inv, bag, i)
    local it = inv:GetContainerItem(bag, i);
    if (it == nil or it.Flags ~= 19 or type(it.Extra) ~= 'string' or #it.Extra < 9) then return nil; end
    local a, b, c, d = it.Extra:byte(1, 4);
    local id = a + b * 0x100 + c * 0x10000 + d * 0x1000000;
    return (id ~= 0) and id or nil;
end
function SH.read()
    local inv, m, worn, list = AshitaCore:GetMemoryManager():GetInventory(), { }, { }, { };
    local function wear(id) if (id ~= nil and not worn[id]) then worn[id] = true; list[#list + 1] = id; end end
    for n = 1, 2 do
        local w = SH.at[n - 1];
        if (w) then m[n] = shell_id(inv, w[1], w[2]); wear(m[n]); end
    end
    for _, bag in ipairs({ 0, 5, 6, 7 }) do   -- Inventory, Satchel, Sack, Case
        for i = 1, 80 do wear(shell_id(inv, bag, i)); end
    end
    if (#list == 1) then m[1], m[2] = list[1], list[1];   -- one worn: whichever slot a line comes in, it is that one
    elseif (#list == 2 and (m[1] == nil) ~= (m[2] == nil)) then
        local k = (m[1] ~= nil) and 1 or 2;
        m[3 - k] = (list[1] == m[k]) and list[2] or list[1];
    end
    SH.worn, SH.mine = worn, { ls1 = m[1], ls2 = m[2] };
end
-- does this character's own game show that linkshell's lines? nil: can't tell
function SH.shared(id)
    if (SH.at[0] == false and SH.at[1] == false) then return false; end   -- none worn
    if (id == 0 or next(SH.worn) == nil) then return nil; end
    return SH.worn[id] == true;
end

local function beat()
    st.last_beat = os.clock();
    pcall(SH.read);
    send('hb', ('%d,%d'):fmt(SH.mine.ls1 or 0, SH.mine.ls2 or 0), '');
end
local function set_me(n)
    if (st.me ~= nil) then send('bye', '', ''); end   -- character switch
    st.me, st.me_l = n, n:lower();
    beat();
end

-- One entry per time a line was said, with who got it (got: '' = this character's own game). A line from someone who
-- already has their copy of an entry is the next one: said twice, it shows twice. No slot in it: one linkshell can be
-- slot 1 on one character and slot 2 on another. The shell counts when both are known: the same words in two
-- linkshells are two lines. Returns the entry, and true when it is new.
local HOLD = 2;
local function occur(src, sender, body, id)
    local t, key, l = os.clock(), sender:lower() .. '|' .. body, st.lines;
    for i = #l, 1, -1 do
        if (l[i].held == nil and t - l[i].t > cfg.dedupe_window) then table.remove(l, i); end
    end
    for _, e in ipairs(l) do
        if (e.key == key and not e.got[src] and (e.id == 0 or id == 0 or e.id == id)) then
            e.got[src] = true;
            if (e.id == 0) then e.id = id; end
            return e, false;
        end
    end
    local e = { key = key, id = id, t = t, got = { [src] = true } };
    l[#l + 1] = e;
    return e, true;
end
-- a linkshell line this character's own game shows (heard, or typed here)
local function own_line(sender, body, kind)
    local e = occur('', sender, body, SH.mine[kind] or 0);
    if (e.held ~= nil) then e.held = nil; diag.dedup = diag.dedup + 1; end
end

local function handle(kind, from, arg, body)
    if (from == '' or from == st.me) then return; end
    if (kind == 'bye') then st.roster[from], SH.of[from] = nil, nil; return; end
    st.roster[from] = os.time();
    if (kind == 'hb') then
        local a, b = arg:match('^(%d+),(%d+)$');   -- (nothing there: the hivemind addon)
        SH.of[from] = (a ~= nil) and { ls1 = tonumber(a), ls2 = tonumber(b) } or nil;
    elseif (kind == 'tell') then
        diag.rx = diag.rx + 1;
        if (not cfg.relay_tells or arg:lower() == st.me_l) then return; end   -- (your own tell to that character)
        diag.shown = diag.shown + 1;
        add_line('tell', ('[%s] %s >> %s'):fmt(from, arg, body));
    elseif (kind == 'ls1' or kind == 'ls2') then
        diag.rx = diag.rx + 1;
        if (not cfg.relay_linkshell or arg:lower() == st.me_l) then return; end   -- (what you said, heard there)
        local id = SH.of[from] ~= nil and SH.of[from][kind] or 0;
        local e, new = occur(from, arg, body, id);
        if (not new) then
            diag.dedup = diag.dedup + 1;
            if (diag.on) then say(('rx %s from %s dropped (duplicate)'):fmt(kind, from)); end
            return;
        end
        e.held = { os.clock() + ((SH.shared(id) == false) and 0 or HOLD), kind,
            ('[%s][%s] %s: %s'):fmt(from, (kind == 'ls1') and 'LS1' or 'LS2', arg, body) };
    end
end
-- the lines whose wait is over
local function flush(t)
    for _, e in ipairs(st.lines) do
        local h = e.held;
        if (h ~= nil and t >= h[1]) then
            e.held = nil;
            diag.shown = diag.shown + 1;
            add_line(h[2], h[3]);
        end
    end
end

local function player_name()
    local mm = AshitaCore:GetMemoryManager();
    local p = mm:GetPlayer();
    if (p == nil or p:GetLoginStatus() ~= 2) then return nil; end
    local n = mm:GetParty():GetMemberName(0);
    return (n ~= nil and n ~= '') and n or nil;
end

local function tick()
    if (cfg == nil or not ipc.ok) then return; end
    local t = os.clock();
    if (t - st.last_poll < cfg.poll_interval) then return; end
    st.last_poll = t;
    if (standalone()) then ipc.last = ipc.shm.seq; return; end   -- the addon relays; skip what it has seen
    local n = player_name();
    if (n == nil) then return; end
    if (n ~= st.me) then set_me(n); end
    if (t - st.last_beat >= cfg.heartbeat) then beat(); end
    for i = 1, ipc_read() do
        local a, b, c, d = rx[i]:match('^([^|]*)|([^|]*)|([^|]*)|([^|]*)');
        rx[i] = nil;
        if (a ~= nil) then handle(unesc(a), unesc(b), unesc(c), unesc(d)); end
    end
    flush(os.clock());
end

local function packet_in(e)
    if (e.id ~= 0x0017) then return; end
    diag.p017 = diag.p017 + 1;
    if (e.injected or st.me == nil or e.size < 0x18 or standalone()) then return; end
    -- the server sends a packet again when the client was slow to answer: the same line, passed on once (dev 12-25: a relayed
    -- linkshell line twice in the same second)
    if (dupes.resent(e)) then diag.again = diag.again + 1; return; end
    local mode = e.data:byte(0x04 + 1);
    diag.imodes[mode] = (diag.imodes[mode] or 0) + 1;
    local im = cfg.in_mode;
    local kind = (mode == im.tell) and 'tell' or (mode == im.ls1) and 'ls1' or (mode == im.ls2) and 'ls2' or nil;
    if (kind == nil and not diag.on) then return; end
    local sender = cstr(e.data:sub(0x08 + 1, 0x08 + 15));
    local body = clean(cstr(e.data:sub(0x17 + 1)));
    if (diag.on) then say(('IN  mode=%d from=%s | %s'):fmt(mode, sender, body:sub(1, 50))); end
    if (kind == nil or sender == '' or body == '') then return; end
    diag.cap = diag.cap + 1;
    if (kind == 'tell') then
        if (not cfg.relay_tells or sender:lower() == st.me_l) then return; end
    elseif (not cfg.relay_linkshell) then return;
    else
        own_line(sender, body, kind);
        if (cfg['relay_' .. kind] == false) then return; end
    end
    diag.tx = diag.tx + 1;
    send(kind, sender, body);
end

local function packet_out(e)
    if (e.id ~= 0x00B5) then return; end
    diag.p0b5 = diag.p0b5 + 1;
    if (e.injected or st.me == nil or e.size < 0x08 or standalone()) then return; end
    local mode = e.data:byte(0x04 + 1);
    diag.omodes[mode] = (diag.omodes[mode] or 0) + 1;
    local sm = cfg.send_mode;
    local kind = (mode == sm.ls1) and 'ls1' or (mode == sm.ls2) and 'ls2' or nil;
    local relay = kind ~= nil and cfg.relay_own and cfg.relay_linkshell and cfg['relay_' .. kind] ~= false;
    if (not relay and not diag.on) then return; end
    local body = clean(cstr(e.data:sub(0x06 + 1)));
    if (diag.on) then say(('OUT mode=%d | %s'):fmt(mode, body:sub(1, 50))); end
    if (not relay or body == '') then return; end
    diag.own, diag.tx = diag.own + 1, diag.tx + 1;
    send(kind, st.me, body);
end

-- characters heard from (and you), sorted
function H.online()
    local l, t = { }, os.time();
    for c, seen in pairs(st.roster) do
        if (t - seen > cfg.online_timeout) then st.roster[c] = nil; else l[#l + 1] = c; end
    end
    if (st.me ~= nil) then l[#l + 1] = st.me; end
    table.sort(l);
    return l;
end

-- the characters online that wear a linkshell you wear, with the slot it is in there
function H.sharing()
    local l = { };
    for _, c in ipairs(H.online()) do
        for _, k in ipairs({ 'ls1', 'ls2' }) do
            local id = c ~= st.me and SH.of[c] ~= nil and SH.of[c][k] or 0;
            if (id ~= 0 and SH.shared(id) == true and not (k == 'ls2' and id == SH.of[c].ls1)) then
                l[#l + 1] = c .. ((SH.of[c].ls1 == SH.of[c].ls2) and '' or (' (%s)'):fmt(k:upper()));
            end
        end
    end
    return l;
end

----------------------------------------------------------------------------------------------------
-- the hivemind addon's settings, the first time per character (its colours were 0x1E n: here 254 + n)
----------------------------------------------------------------------------------------------------
local function import()
    if (cfg == nil or cfg.imported) then return; end
    local folder = settings.settings_path():match('([^\\]+)\\+$');
    if (folder == nil or folder == 'defaults') then return; end
    cfg.imported = true;
    local path = ('%sconfig\\addons\\hivemind\\%s\\settings.lua'):fmt(AshitaCore:GetInstallPath(), folder);
    local fn = ashita.fs.exists(path) and loadfile(path) or nil;
    local ok, old = false, nil;
    if (fn ~= nil) then ok, old = pcall(fn); end
    if (ok and type(old) == 'table') then
        for _, k in ipairs({ 'relay_tells', 'relay_linkshell', 'relay_own', 'plain_output' }) do
            if (type(old[k]) == 'boolean') then cfg[k] = old[k]; end
        end
        for _, k in ipairs({ 'online_timeout', 'heartbeat', 'poll_interval', 'dedupe_window' }) do
            if (type(old[k]) == 'number' and old[k] > 0) then cfg[k] = old[k]; end
        end
        for _, k in ipairs({ 'in_mode', 'send_mode', 'out_mode' }) do
            for kk in pairs(cfg[k]) do
                local v = type(old[k]) == 'table' and tonumber(old[k][kk]) or nil;
                if (v ~= nil and v >= 0 and v <= 255) then cfg[k][kk] = math.floor(v); end
            end
        end
        local lost = 0;
        for kk in pairs(cfg.colour) do
            local v = type(old.out_color) == 'table' and tonumber(old.out_color[kk]) or 0;
            if (v >= 2 and v <= 254 and v ~= 4) then cfg.colour[kk] = 254 + v;
            elseif (v ~= 0) then lost = lost + 1; end
        end
        say('Settings brought over from the hivemind addon.'
            .. ((lost > 0) and (' %d colour(s) could not be: pick them on the Hivemind page.'):fmt(lost) or ''));
    end
    settings.save('hivemind');
end

----------------------------------------------------------------------------------------------------
-- /hivemind (or /hm)
----------------------------------------------------------------------------------------------------
local function onoff(v, cur)
    v = (v or ''):lower();
    if (v == 'on') then return true; elseif (v == 'off') then return false; end
    return not cur;
end
local function seen_modes(t)
    local l = { };
    for m, n in pairs(t) do l[#l + 1] = { m, n }; end
    table.sort(l, function (a, b) return a[1] < b[1]; end);
    for i, v in ipairs(l) do l[i] = ('%d (x%d)'):fmt(v[1], v[2]); end
    return (#l > 0) and table.concat(l, ', ') or 'none yet';
end
local function status()
    if (not ipc.ok) then oops(('Shared memory could not be opened (error %d): nothing is relayed.'):fmt(ipc.err or 0)); end
    local l = H.online();
    say(('Online (%d): %s'):fmt(#l, table.concat(l, ', ')));
    local same = H.sharing();
    if (#same > 0) then say('In a linkshell with you: ' .. table.concat(same, ', ')); end
end
local TOGGLE = { tells = 'relay_tells', linkshell = 'relay_linkshell', ls1 = 'relay_ls1', ls2 = 'relay_ls2', own = 'relay_own', plain = 'plain_output' };
local function command(e)
    local a = e.command:args();
    if (#a == 0 or (a[1]:lower() ~= '/hivemind' and a[1]:lower() ~= '/hm')) then return; end
    e.blocked = true;
    if (cfg == nil) then return; end
    local sub = a[2] and a[2]:lower() or nil;
    if (sub == nil) then if (H.on_open ~= nil) then H.on_open(); end
    elseif (TOGGLE[sub] ~= nil) then
        cfg[TOGGLE[sub]] = onoff(a[3], cfg[TOGGLE[sub]]);
        settings.save('hivemind');
        say(('%s: %s.'):fmt(sub, cfg[TOGGLE[sub]] and 'on' or 'off'));
    elseif (sub == 'status') then status();
    elseif (sub == 'diag') then
        if (a[3] ~= nil) then diag.on = onoff(a[3], diag.on); say('Packet trace ' .. (diag.on and 'on.' or 'off.'));
        else
            say(('0x017=%d 0x0B5=%d  captured=%d own=%d sent=%d received=%d shown=%d duplicates=%d resent=%d'):fmt(diag.p017,
                diag.p0b5, diag.cap, diag.own, diag.tx, diag.rx, diag.shown, diag.dedup, diag.again));
            say('Incoming kinds: ' .. seen_modes(diag.imodes));
            say('Outgoing kinds: ' .. seen_modes(diag.omodes));
        end
    else
        say('/hivemind (or /hm): open the Hivemind page.  tells|linkshell|ls1|ls2|own|plain [on|off].  status: who is online.');
        say('diag [on|off]: counters, or a trace of every chat line in and out.');
    end
end

----------------------------------------------------------------------------------------------------
-- on / off, settings
----------------------------------------------------------------------------------------------------
function H.start()
    if (on) then return; end
    if (not ipc_open()) then oops(('Shared memory could not be opened (error %d): nothing is relayed.'):fmt(ipc.err or 0)); end
    on, addon_at = true, -10;
    import();
    if (standalone()) then say('The hivemind addon is loaded: /addon unload hivemind, and this takes over.'); end
end
function H.stop()
    if (not on) then return; end
    if (st.me ~= nil and ipc.ok and not standalone()) then send('bye', '', ''); end
    ipc_close();
    st.me, st.roster, st.lines, SH.of = nil, { }, { }, { };
    on = false;
end
function H.running() return on; end
function H.unload() H.stop(); end

local report = require('modules/report');
report.hook('d3d_present', 'goomui_hm_tick', 'Hivemind', tick, H.running);
report.hook('packet_in', 'goomui_hm_in', 'Hivemind packets', packet_in, H.running);
-- (kept while Hivemind is off too: the shells are only sent at zone-in and when one is put on or taken off)
report.hook('packet_in', 'meebui_hm_shell', 'Hivemind packets', function (e)
    if (e.id ~= 0x00E0 or e.size < 0x07) then return; end
    local n, i, bag = e.data:byte(5, 7);
    if (n > 1) then return; end
    SH.at[n] = (i ~= 0) and { bag, i } or false;
    st.last_beat = -100;   -- the others hear of it at once
end, function () return true; end);
report.hook('packet_out', 'goomui_hm_out', 'Hivemind packets', packet_out, H.running);
report.hook('command', 'goomui_hm_cmd', 'Hivemind command', command, H.running);

-- the hivemind settings table (load and character switch); bar: MeebUI's bar table (hivemind_on)
function H.set_cfg(s)
    cfg = s;
    if (on) then import(); end
end
function H.set_bar(b)
    bar_cfg = b;
    if (b ~= nil and b.hivemind_on) then H.start(); else H.stop(); end
end

----------------------------------------------------------------------------------------------------
-- Settings > Hivemind
----------------------------------------------------------------------------------------------------
local function check(label, key, tip)
    local v = { cfg[key] == true };
    if (imgui.Checkbox(label, v)) then cfg[key] = v[1]; settings.save('hivemind'); end
    W.hover(tip);
end
local function num(label, t, k, lo, hi, def, tip)
    local n = W.number(label, t[k], lo, hi, { int = true, def = def });
    W.hover(tip);
    if (n ~= nil) then t[k] = n; settings.save('hivemind'); end
end

function H.page()
    local fs = imgui.GetFontSize();
    W.section('Hivemind', 'Shows each of your characters the tells and linkshell lines your other characters get. '
        .. 'Each character on this PC needs it on (here or the hivemind addon).');
    local v = { bar_cfg ~= nil and bar_cfg.hivemind_on == true };
    if (imgui.Checkbox('Use Hivemind##hm_on', v) and bar_cfg ~= nil) then
        bar_cfg.hivemind_on = v[1];
        H.set_bar(bar_cfg);
        settings.save('bar');
    end
    W.hover('This character. Also /hivemind (or /hm); /hm help lists its commands. The first time, the hivemind '
        .. 'addon\'s settings for this character are brought over.');
    if (not on or cfg == nil) then return; end
    if (H.addon_loaded()) then
        W.warn('The hivemind addon is loaded: /addon unload hivemind');
        W.hover('While it is loaded this does nothing, so a line is never relayed twice.');
    elseif (not ipc.ok) then
        W.warn(('Could not open the shared memory (error %d): nothing is relayed.'):fmt(ipc.err or 0));
    else
        local l = H.online();
        W.warn(('Online: %s'):fmt(table.concat(l, ', ')), true);
        W.hover('Characters heard from in the last ' .. cfg.online_timeout .. ' seconds, and this one.');
        local same = H.sharing();
        if (#same > 0) then
            W.warn(('In a linkshell with you: %s'):fmt(table.concat(same, ', ')), true);
            W.hover('Their lines from it are the ones your own game shows, so they are not shown again.');
        end
    end

    W.section('Relay');
    check('Tells##hm_t', 'relay_tells', 'Tells to any of your characters show on the others.');
    check('Linkshell##hm_l', 'relay_linkshell', 'Linkshell and linkshell 2 lines show on your other characters. '
        .. 'A line two of them both hear shows once.');
    if (cfg.relay_linkshell) then
        imgui.Indent(fs);
        check('Pass on linkshell 1 from here##hm_l1', 'relay_ls1', 'Off: your other characters get nothing from the '
            .. 'linkshell this character wears. It still shows theirs.');
        check('Pass on linkshell 2 from here##hm_l2', 'relay_ls2', 'The same for its linkshell 2.');
        check('Your own lines##hm_o', 'relay_own', 'What this character says in a linkshell shows on the others too.');
        imgui.Unindent(fs);
    end
    check('As MeebUI messages##hm_p', 'plain_output', 'Relayed lines show as MeebUI messages, not as tells and '
        .. 'linkshell lines (so not in their chat windows or colours).');

    if (not cfg.plain_output) then
        W.section('Colours', 'Click a colour to change it. Show: a sample line in your chat log.');
        local cp = require('modules/chatpage');
        for _, k in ipairs(KINDS) do
            W.row_label(k[2], W.col());
            cp.colour_button('hm_' .. k[1], cfg.colour[k[1]], fs * 9, function (n)
                cfg.colour[k[1]] = n;
                settings.save('hivemind');
                add_line(k[1], ('[%s] Sample %s line in its new colour'):fmt(st.me or 'You', k[2]:lower()));
            end);
            imgui.SameLine();
            if (imgui.SmallButton('Show##hm_show_' .. k[1])) then
                add_line(k[1], ('[%s] Sample %s line'):fmt(st.me or 'You', k[2]:lower()));
            end
        end
    end

    if (W.advanced('hm')) then
        W.warn('Chat log type each relayed line is added as (where it shows and its filter):', true);
        for _, k in ipairs(KINDS) do
            num(k[2] .. '##hm_slot_' .. k[1], cfg.out_mode, k[1], 1, 255, H.defaults.out_mode[k[1]],
                'Show (above) adds a sample line with it.');
        end
        W.warn('Chat kinds read from the game (atom0s XiPackets 0x0017 and 0x00B5):', true);
        for _, k in ipairs(KINDS) do
            num(k[2] .. ' in##hm_in_' .. k[1], cfg.in_mode, k[1], 0, 255, H.defaults.in_mode[k[1]],
                'The kind of an incoming ' .. k[2]:lower() .. ' line.');
        end
        for _, k in ipairs({ KINDS[2], KINDS[3] }) do
            num(k[2] .. ' you say##hm_out_' .. k[1], cfg.send_mode, k[1], 0, 255, H.defaults.send_mode[k[1]],
                'The kind of a ' .. k[2]:lower() .. ' line you send.');
        end
        local d = { diag.on };
        if (imgui.Checkbox('Trace chat lines##hm_diag', d)) then diag.on = d[1]; end
        W.hover('Every chat line in and out, with its kind, in your chat log until turned off. Not saved.');
        imgui.TextDisabled(('Captured %d, yours %d, sent %d, received %d, shown %d, duplicates %d'):fmt(diag.cap,
            diag.own, diag.tx, diag.rx, diag.shown, diag.dedup));
        imgui.TextDisabled('Kinds seen in: ' .. seen_modes(diag.imodes));
        imgui.TextDisabled('Kinds seen out: ' .. seen_modes(diag.omodes));
        W.advanced_end();
    end
end

return H;
