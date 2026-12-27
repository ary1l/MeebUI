--[[
* MeebUI: meeb Commands menu, in place of the game's command menu (Game UI page, /meebui cmd).
*
* While the game's command menu is open (opened from the game as always: Enter / the menu key), it and the windows
* that open with it (the help strip at the top...) are hidden, and this menu is drawn where it was: the game's
* entries on the left, and a list for Magic, Abilities, Trust and Items on the right. A click sends the same text
* command the game's menu would use. The game's menu stays open underneath: Escape closes it, and this menu with it.
* Keys and gamepad (modules/menukeys.lua): arrows / numpad 8 2 4 6 move, Enter picks, Right / Left go between the
* entries and the list, Escape closes the list (then the game's menu); the pad's crossbar library buttons the same.
* /meebui cmd open shows it without the game's menu (and closes it again).
*
* Sources:
*   window names .. 'playermo' (the command menu) from onimitch/ffxi-ashita-minimapcontrol defines.lua
*                   (command = 'playermo'); found through GitHub code search 12-14. The windows that open with it
*                   are learnt as modules/equipwin.lua does (named once in chat) and hidden with it.
*   entries ....... dev's screenshots 12-14 / 12-16: engaged: Switch Target, Magic, Abilities, Trust, Items, Disengage,
*                   Treasure (pool not empty), Check; not engaged: Chat, Magic, Abilities, Trust, Items ...
*   commands ...... /attack <t> (Attack, everquest.allakhazam.com wiki "Attack (FFXI Command)": no subcommand toggles
*                   auto-attack on the selected target), /attackoff (wiki "Attackoff (FFXI Command)"), /check <t>,
*                   /ma "name" <target>, /ja, /ws, /item (as the hotbars, tHotBar bindinggui.lua). Switch Target is
*                   left to the game's menu: no text command for it was found.
*   lists ......... spells: IPlayer:HasSpell(index) and castable on the current jobs, trusts apart (the hotbar's
*                   action library checks, modules/hotbar.lua M.spell_on_job / M.is_trust); blue magic (skill 43) on
*                   BLU main or sub: only the spells set now, as the game's own list (set spells read as atom0s'
*                   blusets blu.lua get_spells: pattern C1E1032BC8B0018D????????????B9????????F3A55F5E5B +10 gives
*                   the offset into the 'inventory' pointer's object; +0x04 main BLU / +0xA0 sub BLU, 0x14 bytes,
*                   each spell id - 512, 0 = empty); abilities and weapon skills each their own list:
*                   IPlayer:HasAbility(id) (ids 1-0x1FF weapon skills, 0x200-0x600 job abilities, as
*                   modules/hbui.lua); items: inventory and temporary items whose resource has targets (Targets ~= 0,
*                   taken as usable: not checked against the game's own Items list yet).
*   magic kinds ... Magic opens its kinds first (White Magic, Black Magic, Songs, ...), as the game's own list; see
*                   KINDS below. A spell short of MP or on recast shows grey; the row under the cursor shows on the
*                   target bar with its MP and recast, as the game's list (bar.set_menu_hover).
*   target ........ target_of below: a pick (<st> for enemy-only / <stnpc> / <stpc> / <stal> / <stpt>) by the Targets flags; <me> for self-only spells.
*   engaged ....... entity status 1 (Ashita IEntity:GetStatus; 1 = engaged).
--]]

require('common');
local imgui = require('imgui');
local bit   = require('bit');
local settings = require('settings');
local theme = require('modules/theme');
local ML    = require('modules/menulook');   -- the meeb menus' shared look: panel opacity, title, row icons
local U     = require('modules/ui');
local snap  = require('modules/snap');
local MK    = require('modules/menukeys');
local DL = theme.DL;

local M = { free = false };

local WANT = { ['playermo'] = true };
local HIDE = { ['playermo'] = true };
-- The game's Chat menu (Say, Tell, Party...: 'chatctrl', opened from meeb's Chat row by Right) can stay drawn after its
-- keys go back to the command menu, and then showed through meeb's Items list (dev's shot 12-27). It is hidden while
-- meeb Commands has the keys and given back whenever the keys go to the game's Chat row or the menu closes.
local CHATW = { ['chatctrl'] = true };
local chat_hidden = false;
local function chat_back()
    if (chat_hidden) then pcall(U.game_windows_vis, CHATW, 1); pcall(U.game_windows_cursor, CHATW, 1); chat_hidden = false; end
end
-- never: the chat windows, and the Treasure row's own windows (dev's trace 12-17: the pool list 'loot    ', 10 rows,
-- was taken in and hidden under this menu; 'lootope ' its lot / pass actions, ids as modules/poolhide.lua)
local KEEP = { ['inline  '] = true, ['logwindo'] = true, ['logwin2 '] = true, ['fulllog '] = true,
    ['loot    '] = true, ['lootope '] = true,
    -- the target window: its +0x6A callback keeps the arrows over your target and a sub-target pick (XIUI+ docs/reference/game-hud.md,
    -- its Hide leaves that byte alone); it was taken in (the dev's probe 12-26)
    ['targetwi'] = true, ['casttime'] = true,
    -- content timers / gauges pop up on their own (dev's probe 12-18: Izzat's gaugewin was taken in when it opened
    -- with this menu): never this menu's
    ['gaugewin'] = true, ['cnttime '] = true, ['titlewin'] = true,
    -- the game's Network box (modules/poolhide.lua hides it): taken in, it was shown again here and flickered (dev 12-21)
    ['netstat '] = true, ['netbar  '] = true, ['netmeter'] = true };
local base, ids, told, out = {}, {}, {}, {};
local cfg = nil;
local cat = nil;          -- 'ma', 'ab', 'ja', 'ws', 'trust', 'item'
local filter = { '' };
local was_open = false;
local opened_at = 0;      -- os.clock() when the game's menu opened
local equip_ours = false; -- meeb equipment opened from this menu (it closes with the game's menu)
local moved = false;
local P_OPEN = { true };
-- keys / pad (modules/menukeys.lua): on once one was used while open; col 'left' entries, 'right' the list
-- find: the keys belong to the list's Find box (meeb's own state: set on the way in or on a click into it, cleared on
-- the way out, so Down / Enter / Escape always come back even if ImGui never took the focus; dev 12-14 got stuck);
-- to_find / from_find: go into it / out of it next frame; wait: asked ImGui for the focus, not given yet
local kb = { on = false, col = 'left', row = 1, lrow = 1, scroll = false, find = false, to_find = false, from_find = false,
    wait = false };

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);
-- while going into / in Find: without NoNav (SetKeyboardFocusHere moves the focus through ImGui's nav, which NoNav
-- turns off for the window: the likely cause of dev's stuck Find 12-14)
local FLAGS_FIND = bit.band(FLAGS, bit.bnot(ImGuiWindowFlags_NoNav));
local PANEL_BG = theme.u32(14, 12, 6, 200);
local GREY = { 0.55, 0.55, 0.55, 1 };   -- a spell you can't cast yet (as mainwin's unlevelled jobs)
local V1, V2, UV0, UV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };
local BORDER = ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true;

local mm = AshitaCore:GetMemoryManager();
local MP = require('modules/mobpick');   -- enemy-only: meeb picks the monster (the game's arrow can't be kept to them)
local CF = require('modules/confirm');   -- self-only: Enter again to cast, as the game's menu
local rm = AshitaCore:GetResourceManager();

local mob_only = { id = nil, name = nil, until_t = 0 };   -- an enemy-only spell sent from the Magic list
-- /mui cmd echo: each command meeb Commands sends is printed too (dev 12-18: which tag the game refused)
local echo = false;
local function send(cmd)
    if (echo) then print('meeb Commands sends: ' .. cmd); end
    MK.send(cmd);   -- after the Enter / confirm that picked it is let go (modules/menukeys.lua M.send)
end

local function rname(res)
    local nm = res and res.Name and res.Name[1];
    if (nm == nil or nm == '' or nm == '.') then return nil; end
    return nm;
end

-- Target tag: always a pick, as the game's own menus ask you to confirm the target (dev 12-17, even self-only spells
-- and with a monster targeted). Spell / ability Targets flags, Ashita sdk ffxi/enums.h TargetFlags: 0x01 Self,
-- 0x02 Player, 0x04 PartyMember, 0x08 AllianceMember, 0x10 Npc, 0x20 Enemy, 0x80 CorpseOnly. Tags (bg-wiki Macro):
-- <stnpc> non-players, <stpc> players, <stal> alliance, <stpt> party (your own row first).
local function target_of(res)
    -- tags as ffxiclopedia Macros/Placeholders lists them (aryl 12-18): <stpt> party members, <stal> alliance members,
    -- <stpc> player characters, <stnpc> NPCs, <st> any. Flags: Ashita sdk enums.h TargetFlags.
    local t = res and res.Targets or 0;
    if (bit.band(t, 0x80) ~= 0) then return '<stpc>'; end    -- Raise / Tractor: a player's corpse
    if (bit.band(t, 0x20) ~= 0 and bit.band(t, 0x1F) == 0) then return '<st>'; end   -- enemy only (meeb's own mob pick)
    if (bit.band(t, 0x08) ~= 0) then return '<stal>'; end    -- alliance members (Cure 63, Haste / Protect / Shell 29)
    if (bit.band(t, 0x04) ~= 0) then return '<stpt>'; end    -- party members (Erase, Regen, Refresh 5)
    if (bit.band(t, 0x02) ~= 0) then return '<stpc>'; end    -- player characters
    if (bit.band(t, 0x10) ~= 0) then return '<stnpc>'; end   -- NPCs
    if (bit.band(t, 0x20) ~= 0) then return '<st>'; end      -- enemy and more
    -- self only: <me>, meeb's own confirm step (modules/confirm.lua); <stpt> was refused for these (dev 12-17)
    return '<me>';
end

-- The <st..> pick: the target bar names the action while the game's arrow is up, as it does for the game's
-- own menus (dev 12-17). Same hand-off as hotbar macros: modules/bar.lua set_st_pending (flags = GetSubTargetFlags
-- while picking, modules/hotbar.lua ST); spells by Index, abilities / weapon skills by Id.
local ST_FLAGS = { ['<st>'] = false, ['<stpc>'] = 525, ['<stnpc>'] = 18, ['<stpt>'] = false, ['<stal>'] = false };   -- false: flags not read yet (bar.lua then goes by GetIsSubTargetActive)
local function st_note(kind, res, tag)
    if (ST_FLAGS[tag] == nil or res == nil) then return; end
    local okb, bar = pcall(require, 'modules/bar');
    if (not okb or type(bar) ~= 'table' or bar.set_st_pending == nil) then return; end
    pcall(bar.set_st_pending, kind, (kind == 'ma') and res.Index or res.Id, res.Name and res.Name[1], ST_FLAGS[tag] or nil);
end

local function tag_who(tag)
    return (tag == '<t>') and 'your target' or (tag == '<me>') and 'you (again to confirm)' or 'the target you pick';
end

local function hotbar() local ok, h = pcall(require, 'modules/hotbar'); return ok and h or nil; end

-- every spell / ability resource once, then filtered by what the player knows each time it is shown. Order: the
-- game's own (spell / ability index, as its Magic and Abilities lists; dev 12-18 "should be how default game does
-- it"), or A to Z with the cmd_az setting (Settings > meeb menus, /mui cmd az).
local all, all_az = {}, nil;
local function az() return cfg ~= nil and cfg.cmd_az == true; end
local function all_of(kind)
    if (all_az ~= az()) then all, all_az = {}, az(); end
    if (all[kind] ~= nil) then return all[kind]; end
    local list, seen = {}, {};
    local function add(res, id, k)
        local nm = rname(res);
        if (nm == nil or seen[nm]) then return; end
        seen[nm] = true;
        list[#list + 1] = { name = nm, low = nm:lower(), id = id, res = res, kind = k };
    end
    if (kind == 'ma') then
        for i = 1, 0x400 do add(rm:GetSpellById(i), i, 'ma'); end
    elseif (kind == 'ja') then
        for i = 0x200, 0x600 do add(rm:GetAbilityById(i), i, 'ja'); end
    else
        for i = 1, 0x1FF do add(rm:GetAbilityById(i), i, 'ws'); end
    end
    if (az()) then table.sort(list, function (a, b) return a.low < b.low; end); end   -- else index order, as added
    all[kind] = list;
    return list;
end

-- BLU spells set now (atom0s' blusets blu.lua get_spells; see the header): set[spell index] = true, or nil when neither
-- job is BLU or the memory can't be read (then blue magic is left to the job check alone)
local blu = { off = nil, set = {} };
local function blu_set(pl)
    local main = pl:GetMainJob() == 16;
    if (not main and pl:GetSubJob() ~= 16) then return nil; end
    if (blu.off == nil) then
        local p = ashita.memory.find(0, 0, 'C1E1032BC8B0018D????????????B9????????F3A55F5E5B', 10, 0) or 0;
        blu.off = (p ~= 0) and ashita.memory.read_uint32(p) or 0;
    end
    if (blu.off == 0) then return nil; end
    local ptr = ashita.memory.read_uint32(AshitaCore:GetPointerManager():Get('inventory'));
    if (ptr == 0) then return nil; end
    ptr = ashita.memory.read_uint32(ptr);
    if (ptr == 0) then return nil; end
    local arr = ashita.memory.read_array(ptr + blu.off + (main and 0x04 or 0xA0), 0x14);
    if (arr == nil) then return nil; end
    local set = blu.set;
    for k in pairs(set) do set[k] = nil; end
    for _, v in pairs(arr) do if (v ~= 0) then set[v + 512] = true; end end
    return set;
end

-- Magic in kinds, as the game's own Magic list (dev's screenshot 12-16: White Magic, Black Magic, Songs, Ninjutsu,
-- Summoning, Blue Magic, Geomancy). The number is the spell resource's Type (Windower ResourceExtractor
-- MagicType.cs: 1 White, 2 Black, 3 Summoner pact, 4 Ninjutsu, 5 Bard song, 6 Blue, 7 Geomancy, 8 Trust).
-- cat 'ma' is the kinds, 'ma1' .. 'ma7' one kind's spells, 'ma0' every spell you can cast now on this job and
-- support job: what Magic opens, as the game's menu (dev 12-17); Left on its first page goes to the kinds.
local KINDS = { { 1, 'White Magic' }, { 2, 'Black Magic' }, { 5, 'Songs' }, { 4, 'Ninjutsu' }, { 3, 'Summoning' },
    { 6, 'Blue Magic' }, { 7, 'Geomancy' } };
local function kind_of(c) return tonumber((c or ''):match('^ma(%d)$')); end
local function is_magic(c) return c == 'ma' or kind_of(c) ~= nil; end
-- Abilities opens its kinds first, as the game's (dev's screenshot 12-16: Job Abil., Weapon Ski., Ranged Atk., Mount,
-- Pet Command): 'ab' is that list, 'ja' / 'ws' / 'mount' / 'pet' its lists.
--   Mount ... a list like a magic kind (dev 12-16). Mount N is owned with key item 3072 + N (Windower Resources
--             mounts.lua ids 0-38 and key_items.lua 3072-3110: "♪Chocobo companion" ... "♪Bubble Crab companion",
--             Fenrir / Omega whistle, Levitus key, Byakko); used as /mount "name" (the mounts' prefix there).
--   Pet ..... only with a pet out (dev 12-16; IEntity:GetPetTargetIndex(own index), as modules/hotbar.lua): the
--             job abilities Windower Resources job_abilities.lua gives the /pet prefix, below 512 (the pet's own moves
--             at 512+ sit under Blood Pact / Ready in the game), used as /pet "name" <target>. Left out of Job Abilities.
local function is_ability(c) return c == 'ab' or c == 'ja' or c == 'ws' or c == 'mount' or c == 'pet'; end
-- A spell kind's or an ability kind's list: shown alone, without the Commands column and with no Find box; Left /
-- Right page through it (dev 12-17: as the game's own menu, which hides the command menu once a magic kind is open).
-- Trust and Items keep the column and Find.
local function solo_list(c) return kind_of(c) ~= nil or (is_ability(c) and c ~= 'ab'); end
local function has_find(c) return c == 'trust' or c == 'item'; end
local MOUNTS = { [0] = 'Chocobo', 'Raptor', 'Tiger', 'Crab', 'Red Crab', 'Bomb', 'Sheep', 'Morbol', 'Crawler', 'Fenrir',
    'Beetle', 'Moogle', 'Magic Pot', 'Tulfaire', 'Warmachine', 'Xzomit', 'Hippogryph', 'Spectral Chair', 'Spheroid',
    'Omega', 'Coeurl', 'Goobbue', 'Raaz', 'Levitus', 'Adamantoise', 'Dhalmel', 'Doll', 'Golden Bomb', 'Buffalo', 'Wivre',
    'Red Raptor', 'Iron Giant', 'Byakko', 'Noble Chocobo', 'Ixion', 'Phuabo', 'Craklaw', 'Alicorn', 'Bubble Crab' };
local PET_CMDS = { ["Fight"] = true, ["Heel"] = true, ["Leave"] = true, ["Sic"] = true, ["Stay"] = true, ["Dismiss"] = true,
    ["Assault"] = true, ["Retreat"] = true, ["Release"] = true, ["Blood Pact: Rage"] = true, ["Deploy"] = true,
    ["Deactivate"] = true, ["Retrieve"] = true, ["Fire Maneuver"] = true, ["Ice Maneuver"] = true, ["Wind Maneuver"] = true,
    ["Earth Maneuver"] = true, ["Thunder Maneuver"] = true, ["Water Maneuver"] = true, ["Light Maneuver"] = true,
    ["Dark Maneuver"] = true, ["Blood Pact: Ward"] = true, ["Snarl"] = true, ["Avatar's Favor"] = true, ["Ready"] = true,
    ["Spur"] = true, ["Run Wild"] = true, ["Steady Wing"] = true, ["Smiting Breath"] = true, ["Restoring Breath"] = true };
local AB_KINDS = { ja = 'Job Abilities', ws = 'Weapon Skills', mount = 'Mount', pet = 'Pet Command' };
local function pet_out()
    local ok, pi = pcall(function ()
        return mm:GetEntity():GetPetTargetIndex(mm:GetParty():GetMemberTargetIndex(0));
    end);
    return ok and (pi or 0) ~= 0;
end

-- Spells only an item makes castable (MeebSwap gcinclude.SpellItems: Dispelga, Impact, Honor March, Aria of Passion).
-- MeebSwap puts the item on as you cast, so they are listed while the item is carried (any equippable bag), not only
-- while it is worn (dev 12-16).
local GEAR_SPELLS = { ['Dispelga'] = { 'Daybreak' }, ['Impact'] = { 'Crepuscular Cloak', 'Twilight Cloak' },
    ['Honor March'] = { 'Marsyas' }, ['Aria of Passion'] = { 'Loughnashade' } };
local EQUIP_BAGS = { 0, 8, 10, 11, 12, 13, 14, 15, 16 };
local carried = { t = -10, ids = {} };
local function carries(names)
    local now = os.clock();
    if (now - carried.t > 2) then
        carried.t = now;
        local ids, inv = {}, mm:GetInventory();
        for _, b in ipairs(EQUIP_BAGS) do
            for sl = 1, (inv and inv:GetContainerCountMax(b) or 0) do
                local it = inv:GetContainerItem(b, sl);
                if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535) then ids[it.Id] = true; end
            end
        end
        carried.ids = ids;
    end
    for _, nm in ipairs(names) do
        local res = rm:GetItemByName(nm, 0);
        if (res ~= nil and carried.ids[res.Id]) then return true; end
    end
    return false;
end

-- castable now: enough MP and off recast (dev 12-17: grey rows in place of the old "Ready now" filter)
local function ready(res)
    local mp = 0;
    pcall(function () mp = mm:GetParty():GetMemberMP(0) or 0; end);
    if ((res.ManaCost or 0) > mp) then return false; end
    local okr, t = pcall(function () return mm:GetRecast():GetSpellTimer(res.Index); end);
    return not (okr and t ~= nil and t > 0);
end

local view = { key = nil, t = -10, list = {} };
local function build(c)
    local q = filter[1]:lower();
    local now = os.clock();
    local key = c .. '\0' .. q;
    if (key == view.key and now - view.t < 1) then return view.list; end
    view.key, view.t = key, now;
    local list, pl, h = {}, mm:GetPlayer(), hotbar();
    if (pl == nil) then view.list = list; return list; end
    if (c == 'mount') then
        for id = 0, #MOUNTS do
            local nm = MOUNTS[id];
            if (pl:HasKeyItem(3072 + id) and (q == '' or nm:lower():find(q, 1, true))) then
                list[#list + 1] = { name = nm, low = nm:lower(), kind = 'mount' };
            end
        end
        view.list = list;
        return list;
    end
    if (c == 'pet') then
        if (pet_out()) then
            for _, e in ipairs(all_of('ja')) do
                if (PET_CMDS[e.name] and pl:HasAbility(e.id) and (q == '' or e.low:find(q, 1, true))) then
                    list[#list + 1] = { name = e.name, low = e.low, id = e.id, res = e.res, kind = 'pet' };
                end
            end
        end
        view.list = list;
        return list;
    end
    if (c == 'ab') then
        local function add_kind(k, n, what)
            local nm = AB_KINDS[k];
            if (n > 0 and (q == '' or nm:lower():find(q, 1, true))) then
                list[#list + 1] = { name = nm, low = nm:lower(), kind = 'kind', cat = k, n = n, what = what };
            end
        end
        for _, k in ipairs({ 'ja', 'ws' }) do
            local n = 0;
            for _, e in ipairs(all_of(k)) do
                if (pl:HasAbility(e.id) and not (k == 'ja' and PET_CMDS[e.name])) then n = n + 1; end
            end
            add_kind(k, n, 'ability');
        end
        if (q == '' or ('ranged attack'):find(q, 1, true)) then
            list[#list + 1] = { name = 'Ranged Attack', low = 'ranged attack', kind = 'act', cmd = '/ra <t>' };
        end
        local nm = 0;
        for id = 0, #MOUNTS do if (pl:HasKeyItem(3072 + id)) then nm = nm + 1; end end
        add_kind('mount', nm, 'mount');
        if (pet_out()) then
            local np = 0;
            for _, e in ipairs(all_of('ja')) do if (PET_CMDS[e.name] and pl:HasAbility(e.id)) then np = np + 1; end end
            add_kind('pet', np, 'command');
        end
        view.list = list;
        return list;
    end
    if (c == 'item') then
        local inv, seen = mm:GetInventory(), {};
        for _, b in ipairs({ 0, 3 }) do
            for s = 1, (inv and inv:GetContainerCountMax(b) or 0) do
                local it = inv:GetContainerItem(b, s);
                if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535 and not seen[it.Id]) then
                    seen[it.Id] = true;
                    local res = rm:GetItemById(it.Id);
                    local nm = rname(res);
                    -- temporary items all listed, as the game's (dev 12-21: Limbus data cards, no targets)
                    if (nm ~= nil and (b == 3 or (res.Targets or 0) ~= 0) and (q == '' or nm:lower():find(q, 1, true))) then
                        list[#list + 1] = { name = nm, low = nm:lower(), id = it.Id, res = res, kind = 'item', n = it.Count, bag = b, slot = s };
                    end
                end
            end
        end
        if (az()) then table.sort(list, function (a, b) return a.low < b.low; end); end   -- else bag order, as the game's
    else
        local src = all_of((c == 'ja' or c == 'ws') and c or 'ma');
        local bs = nil;
        local mag, want = is_magic(c), kind_of(c);
        if (mag) then local okB, r = pcall(blu_set, pl); bs = okB and r or nil; end
        local count = {};   -- c == 'ma': spells of each kind
        for _, e in ipairs(src) do
            if (c == 'ma' or q == '' or e.low:find(q, 1, true)) then
                local ok = false;
                if (e.kind == 'ma') then
                    local trust = h ~= nil and h.is_trust(e.res);
                    local gear = GEAR_SPELLS[e.name];
                    if ((c == 'trust') == trust and (want == nil or want == 0 or e.res.Type == want)
                        and (pl:HasSpell(e.res.Index) or (gear ~= nil and carries(gear)))) then
                        ok = trust or (h == nil) or h.spell_on_job(e.res);
                        if (ok and bs ~= nil and e.res.Skill == 43) then ok = bs[e.res.Index] == true; end
                    end
                else
                    ok = pl:HasAbility(e.id) and not (c == 'ja' and PET_CMDS[e.name]);
                end
                if (ok) then
                    if (c == 'ma') then count[e.res.Type] = (count[e.res.Type] or 0) + 1;
                    else list[#list + 1] = e; end
                end
            end
        end
        if (c == 'ma') then
            for _, k in ipairs(KINDS) do
                if ((count[k[1]] or 0) > 0 and (q == '' or k[2]:lower():find(q, 1, true))) then
                    list[#list + 1] = { name = k[2], low = k[2]:lower(), kind = 'kind', cat = 'ma' .. k[1], n = count[k[1]] };
                end
            end
        end
    end
    view.list = list;
    return list;
end

-- An item on yourself, used by its bag and slot, not by name (dev 12-23: "Old Case +1" lit and picked, a plain Old
-- Case opened; "using itemID prob smarter"). The client's own item use, XiPackets GP_CLI_COMMAND_ITEM_USE (0x037,
-- size 0x14): 0x04 UniqueNo (target's server id), 0x08 ItemNum (0: the server decides), 0x0C ActIndex (target's
-- index), 0x0E PropertyItemIndex (slot), 0x10 Category (bag). Only while that slot still holds the same item; false
-- otherwise, and the caller sends the name as before.
local function item_on_me(e)
    if (e == nil or e.bag == nil or e.slot == nil) then return false; end
    local ok, sent = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        local it = mm:GetInventory():GetContainerItem(e.bag, e.slot);
        if (it == nil or it.Id ~= e.id or (it.Count or 0) < 1) then return false; end
        local pt = mm:GetParty();
        local sid, idx = pt:GetMemberServerId(0), pt:GetMemberTargetIndex(0);
        if ((sid or 0) == 0 or (idx or 0) == 0) then return false; end
        local head = bit.bor(0x37, bit.lshift(0x14 / 4, 9));
        local b = { bit.band(head, 0xFF), bit.rshift(head, 8), 0x00, 0x00 };
        local function u32(v) for k = 0, 3 do b[#b + 1] = bit.band(bit.rshift(v, 8 * k), 0xFF); end end
        u32(sid); u32(0);
        b[#b + 1], b[#b + 2] = bit.band(idx, 0xFF), bit.rshift(idx, 8);
        b[#b + 1], b[#b + 2] = e.slot, 0;
        u32(e.bag);
        AshitaCore:GetPacketManager():AddOutgoingPacket(0x37, b);
        return true;
    end);
    return ok and sent == true;
end

local function use(e)
    if (e.kind == 'kind') then   -- Magic's / Abilities' kinds: open that kind's list, keys on its first row
        cat, filter[1], view.key = e.cat, '', nil;
        kb.col, kb.lrow, kb.scroll = 'right', 1, true;
        return;
    end
    if (e.kind == 'act') then send(e.cmd); return; end
    if (e.kind == 'mount') then send(('/mount "%s"'):format(e.name)); return; end
    local cmd = ({ ma = '/ma', ja = '/ja', ws = '/ws', item = '/item', pet = '/pet' })[e.kind];
    if (cmd == nil) then return; end
    local tag = target_of(e.res);
    -- self-only items too (dev 12-21: the game's Items puts its arrow on you first, as Phalanx; meeb used Silent Oil
    -- at once): first pick arms, the same item again uses it
    if (tag == '<me>' and not CF.try(e.kind, e.res, e.name)) then return; end   -- armed: again casts / uses
    if (tag ~= '<me>') then CF.cancel(); end
    -- enemy-only (Targets 0x20 and none of 0x01-0x10): meeb's own pick of a monster (modules/mobpick.lua; dev 12-17
    -- on 1476: <st> and <stnpc> both let the arrow reach the Home Point and party members). The cast is still held
    -- back in M.packet_out unless its target is a mob.
    if ((e.kind == 'ma' or e.kind == 'ja' or e.kind == 'ws') and MP.enemy_only(e.res)) then
        local id = (e.kind == 'ma') and e.res.Index or nil;
        MP.try(e.kind, cmd, e.name, function ()
            if (id ~= nil) then mob_only.id, mob_only.name, mob_only.until_t = id, e.name, os.clock() + 30; end
        end, true);
        return;
    end
    MP.cancel();
    -- an item on yourself: used by its bag and slot, not by name (dev 12-23: "Old Case +1" lit and picked, a plain Old
    -- Case opened; "using itemID prob smarter"). The client's own item use, XiPackets GP_CLI_COMMAND_ITEM_USE (0x037,
    -- size 0x14): 0x04 UniqueNo (target's server id), 0x08 ItemNum (0: the server decides), 0x0C ActIndex (target's
    -- index), 0x0E PropertyItemIndex (slot), 0x10 Category (bag). Only while that slot still holds the same item;
    -- otherwise the name, as before.
    if (e.kind == 'item' and tag == '<me>' and item_on_me(e)) then return; end
    -- a <stal> / <stpt> the game refuses goes again with <st> (modules/stfall.lua, dev 12-18: Protect)
    local okf, SF = pcall(require, 'modules/stfall');
    local base = ('%s "%s"'):format(cmd, e.name);
    if (okf) then   -- (held while the game's target arrow is still up from an earlier pick: modules/stfall.lua)
        SF.go(base, SF.tag(base, tag), function (t2) st_note(e.kind, e.res, t2); end, send);
        return;
    end
    st_note(e.kind, e.res, tag);
    send(base .. ' ' .. tag);
end

local function tip(e)
    if (e.kind == 'kind') then
        local w = e.what or 'spell';
        imgui.SetTooltip(('%s: %d %s'):format(e.name, e.n or 0, (e.n == 1) and w or ((w == 'ability') and 'abilities' or (w .. 's'))));
        return;
    end
    if (e.kind == 'act') then imgui.SetTooltip(e.name .. '\n' .. e.cmd); return; end
    local r = e.res;
    local s = e.name;
    if (e.kind == 'ma' and (r.ManaCost or 0) > 0) then s = s .. ('\nMP cost %d'):format(r.ManaCost); end
    if (e.kind == 'ws') then s = s .. '\nWeapon skill'; end
    if (e.kind == 'item' and e.n ~= nil) then s = s .. ('\nCarried: %d'):format(e.n); end
    -- what a click does (dev 12-16: no sign that a click uses the item)
    local on = (MP.enemy_only(r) and (e.kind == 'ma' or e.kind == 'ja' or e.kind == 'ws')) and 'a monster (arrows pick it, Enter casts)' or tag_who(target_of(r));
    if (e.kind == 'item') then s = s .. ('\n\nClick: use on %s\nRight click: more'):format(on);
    elseif (e.kind == 'ma') then s = s .. ('\n\nClick: cast on %s'):format(on);
    elseif (e.kind == 'ja' or e.kind == 'ws' or e.kind == 'pet') then s = s .. ('\n\nClick: use on %s'):format(on);
    elseif (e.kind == 'mount') then s = s .. '\n\nClick: mount'; end
    imgui.SetTooltip(s);
end

-- an item row's right-click menu: use on you / on your target, its description, meeb Bags (moving and dropping live
-- there). Targets: the item resource's flags as target_of reads them (0x01 you, 0xFC anyone else).
local function target_set()
    local ok, idx = pcall(function () local tg = mm:GetTarget(); return tg:GetTargetIndex(tg:GetIsSubTargetActive()); end);
    return ok and (idx or 0) ~= 0;
end
local function item_menu(e, n)
    if (not imgui.BeginPopupContextItem('##gcmd_ctx_' .. n)) then return; end
    imgui.TextDisabled(e.name .. ((e.n and e.n > 1) and ('  x' .. e.n) or ''));
    local tg = (e.res and e.res.Targets) or 0;
    if (bit.band(tg, 0x01) ~= 0 and ML.selectable('Use (self)##gcmd_ctx_me')) then
        if (not item_on_me(e)) then send(('/item "%s" <me>'):format(e.name)); end
    end
    if (bit.band(tg, 0xFC) ~= 0) then
        local has = target_set();
        if (not has) then imgui.BeginDisabled(); end
        if (ML.selectable('Use (target)##gcmd_ctx_t')) then send(('/item "%s" <t>'):format(e.name)); end
        if (not has) then imgui.EndDisabled(); end
    end
    local okd, ew = pcall(require, 'modules/equipwin');
    local d = (okd and type(ew.desc) == 'function' and e.res ~= nil) and ew.desc(e.res) or '';
    if (d ~= '') then
        imgui.Separator();
        imgui.PushTextWrapPos(imgui.GetCursorPosX() + theme.px(240));
        local okn, ni = pcall(require, 'modules/npcitem');   -- slot, level and jobs (dev 12-26)
        if (okn) then ni.jobs_line(e.res); end
        imgui.TextDisabled(d);
        imgui.PopTextWrapPos();
    end
    imgui.Separator();
    local bw = package.loaded['modules/bagwin'];
    if (bw ~= nil and bw.actions ~= nil and e.bag ~= nil and e.slot ~= nil) then
        -- meeb Items' rows know their bag and slot: Move to and Drop right here (dev 12-17: opening meeb Bags from the
        -- menu was "redundant and silly")
        bw.actions(e, e.where or 'items');
    elseif (ML.selectable('Open meeb Bags (move, drop)##gcmd_ctx_bag')) then
        if (bw ~= nil) then bw.open = true; end
    end
    imgui.EndPopup();
end
M.item_menu = item_menu;   -- meeb Items rows use it too (modules/itemwin.lua)

local function draw_list(c, w, h)
    -- Find: Up on the list's first row goes in (keyboard), Down / Enter / Escape come back out (dev 12-14). Out: the
    -- box is left out for one frame, so ImGui lets go of it (an active item not drawn in a frame is dropped).
    if (not has_find(c)) then
        filter[1], kb.find, kb.to_find, kb.wait, kb.from_find = '', false, false, false, false;
    elseif (kb.from_find) then
        kb.from_find, kb.find, kb.wait = false, false, false;
        imgui.Dummy({ w, imgui.GetFrameHeight() });
    else
        if (kb.to_find) then
            pcall(imgui.SetWindowFocus);   -- this window first (it never takes focus on its own: NoFocusOnAppearing)
            imgui.SetKeyboardFocusHere();
            kb.to_find, kb.find, kb.wait = false, true, true;
        end
        imgui.SetNextItemWidth(w);
        imgui.InputTextWithHint('##gcmd_find', 'Find...', filter, 64);
        if (imgui.IsItemActive() == true) then kb.find, kb.wait = true, false;   -- typing (keys or a click into it)
        elseif (not kb.wait) then kb.find = false; end                         -- clicked out of it
    end
    if (is_ability(c) and c ~= 'ab') then
        if (imgui.SmallButton('< ' .. AB_KINDS[c] .. '##gcmd_abk')) then
            cat, filter[1], view.key = 'ab', '', nil;
        end
        if (imgui.IsItemHovered()) then imgui.SetTooltip('Back to the kinds of abilities (Escape / Back)'); end
    end
    local kd = kind_of(c);
    if (kd ~= nil) then
        local lab = 'Magic';
        for _, k in ipairs(KINDS) do if (k[1] == kd) then lab = k[2]; end end
        if (imgui.SmallButton('< ' .. lab .. '##gcmd_kinds')) then cat, filter[1], view.key = 'ma', '', nil; end
        if (imgui.IsItemHovered()) then imgui.SetTooltip('Back to the kinds of magic (Escape / Back)'); end
    end
    local list = build(c);
    -- whole rows only: the height fits a number of rows and the scroll stops on a row (dev 12-17: top and bottom rows
    -- were cut in half at the list's edges)
    local st = imgui.GetStyle();
    local rh = imgui.GetTextLineHeightWithSpacing();
    local pady, spy = st.WindowPadding.y or 8, st.ItemSpacing.y or 4;
    local nrows = math.max(1, math.floor((h - 2 * pady + spy) / rh));
    kb.page = nrows;
    ML.child_push();
    imgui.BeginChild('##gcmd_list', { w, nrows * rh - spy + 2 * pady }, BORDER);
    ML.child_pop();
    local h2 = hotbar();
    local sz = imgui.GetTextLineHeight();
    local dl = imgui.GetWindowDrawList();
    local my_mp_now = 0;
    pcall(function () my_mp_now = mm:GetParty():GetMemberMP(0) or 0; end);
    if (#list == 0) then imgui.TextDisabled('Nothing here.'); end
    local hover_e = nil;   -- the row the target bar shows: under the mouse, else the keys' row
    for n, e in ipairs(list) do
        local x, y = imgui.GetCursorScreenPos();
        local ic = nil;
        if (e.kind == 'kind' or e.kind == 'act') then ic = ML.name_tex(e.name); end   -- kinds: their own pictures
        if (ic == nil and h2 ~= nil and h2.action_icon ~= nil) then
            local okI, r = pcall(h2.action_icon, e.kind, e.res);
            ic = okI and r or nil;
        end
        if (ic ~= nil and ic.ptr ~= nil) then
            V1[1], V1[2], V2[1], V2[2] = x, y, x + sz, y + sz;
            UV1[2] = (ic.pack and ic.art ~= nil and ic.art < 1) and ic.art or 1;   -- pack icon: art without its label
            DL.AddImage(dl, ic.ptr, V1, V2, UV0, UV1, 0xFFFFFFFF);
            UV1[2] = 1;
        end
        imgui.Dummy({ sz, sz });
        imgui.SameLine();
        local label = e.name .. ((e.kind == 'item' and e.n and e.n > 1) and ('  x' .. e.n) or '')
            .. ((e.kind == 'kind') and ('  (' .. (e.n or 0) .. ')  >') or '') .. '##gcmd_e' .. n;
        local key = kb.on and kb.col == 'right' and kb.lrow == n;
        -- spells: their MP cost at the right in the theme's MP colour (grey when short), as meeb Magic (dev 12-16)
        local cost = (e.kind == 'ma' and e.res) and (e.res.ManaCost or 0) or 0;
        if (cost > 0) then
            -- one full-width row, so the highlight sits behind the MP; the name is cut with '..' before the MP column
            -- (dev 12-17 on 1464: long names ran into the MP and the highlight covered its first digit)
            local cs = cost .. ' MP';
            local rx = select(1, imgui.GetCursorScreenPos());
            local room = imgui.GetContentRegionAvail() or (w - sz);
            local csw = imgui.CalcTextSize(cs) or 0;
            ML.sel_push();
            ML.lit(key, false, room);
            if (ML.selectable('##gcmd_e' .. n, key, 0, { room, 0 })) then use(e); end
            ML.sel_pop();
            if (key and kb.scroll) then imgui.SetScrollHereY(0.5); kb.scroll = false; end
            if (imgui.IsItemHovered()) then tip(e); hover_e = e; elseif (key and hover_e == nil) then hover_e = e; end
            local name_room = room - csw - theme.px(10);
            if (e.fit == nil or e.fit_room ~= name_room) then
                local t = e.name;
                if ((imgui.CalcTextSize(t) or 0) > name_room) then
                    while (#t > 1 and (imgui.CalcTextSize(t .. '..') or 0) > name_room) do t = t:sub(1, -2); end
                    t = t .. '..';
                end
                e.fit, e.fit_room = t, name_room;
            end
            V1[1], V1[2] = rx, y;
            local ink = key and ML.ink(nil) or nil;   -- on the lit row: its own text colour, fainter when not ready
            local function col(ok, c)
                if (ink == nil) then return ok and c or imgui.GetColorU32(ImGuiCol_TextDisabled); end
                return imgui.GetColorU32({ ink[1], ink[2], ink[3], ok and 1 or 0.6 });
            end
            DL.AddText(dl, V1, col(ready(e.res), imgui.GetColorU32(ImGuiCol_Text)), e.fit);
            local c = theme.P.mp or { 76, 156, 255 };
            V1[1] = rx + room - csw;
            DL.AddText(dl, V1, col(cost <= my_mp_now, theme.u32(c[1], c[2], c[3], 255)), cs);
        else
            local grey = (e.kind == 'ma' and e.res ~= nil and not ready(e.res));   -- no-MP spells on recast
            ML.sel_push();
            if (grey) then imgui.PushStyleColor(ImGuiCol_Text, GREY); end
            ML.lit(key, false, imgui.GetContentRegionAvail() or (w - sz));
            if (ML.selectable(label, key, nil, nil, grey)) then use(e); end
            if (grey) then imgui.PopStyleColor(1); end
            ML.sel_pop();
            if (key and kb.scroll) then imgui.SetScrollHereY(0.5); kb.scroll = false; end
            if (imgui.IsItemHovered()) then tip(e); hover_e = e; elseif (key and hover_e == nil) then hover_e = e; end
            if (e.kind == 'item') then item_menu(e, n); end
        end
    end
    local bar = package.loaded['modules/bar'];
    if (bar ~= nil and bar.set_menu_hover ~= nil and hover_e ~= nil) then
        pcall(bar.set_menu_hover, hover_e.kind, hover_e.res);
    end
    if (not imgui.IsMouseDown(0)) then
        local sy = imgui.GetScrollY() or 0;
        local snap_y = math.floor(sy / rh + 0.5) * rh;
        if (math.abs(snap_y - sy) > 0.5) then imgui.SetScrollY(snap_y); end
    end
    imgui.EndChild();
end

local function engaged()
    local ok, st = pcall(function ()
        local idx = mm:GetParty():GetMemberTargetIndex(0);
        return mm:GetEntity():GetStatus(idx);
    end);
    return ok and st == 1;
end

local function has_target()
    local ok, idx = pcall(function () local tg = mm:GetTarget(); return tg:GetTargetIndex(tg:GetIsSubTargetActive()); end);
    return ok and (idx or 0) ~= 0;
end

-- another player targeted: entity index 0x400 .. 0x6FF is a player (below: NPCs and monsters, above: pets and trusts),
-- and not you
local function pc_target()
    local ok, idx, me = pcall(function ()
        local tg = mm:GetTarget();
        return tg:GetTargetIndex(tg:GetIsSubTargetActive()), mm:GetParty():GetMemberTargetIndex(0);
    end);
    return ok and idx ~= nil and idx >= 0x400 and idx < 0x700 and idx ~= me;
end
-- Trade: the game's own command menu row, picked as its keys would (no packet). With a player targeted it reads
-- Chat, Magic, Abilities, Trust, Items, Trade, Check (dev's screenshot 12-15), so Trade is row 6 of 7; any other
-- row count is not picked and is said in chat, so the row can be checked.
local function trade()
    local cur, n = U.game_window_cursor('playermo');
    if (n == 7 and U.game_pick('playermo', 6, true)) then return; end
    print(('meeb Trade: the game\'s command menu has %s rows here (7 expected); use the game\'s menu for this trade '
        .. 'and tell the dev.'):format(tostring(n)));
end

-- the left column: { label, action }; action: a list kind, or a function
-- Engaged, in the game's own order (dev's screenshots 12-14 and 12-16): Switch Target, Magic, Abilities, Trust,
-- Items, Disengage, Treasure (pool not empty), Check; the same at any TP (dev 12-16), so weapon skills are in
-- Abilities (after the job abilities). Equipment: not on the game's engaged
-- list, so only when not engaged. Switch Target and Treasure pick the game's own row (no text command found).
local function pool_any()
    local ok, inv = pcall(function () return mm:GetInventory(); end);
    if (not ok or inv == nil) then return false; end
    for slot = 0, 9 do
        local it = inv:GetTreasurePoolItem(slot);
        local id = (it ~= nil) and it.ItemId or 0;
        if (id ~= nil and id ~= 0 and id ~= 65535) then return true; end
    end
    return false;
end
local function my_tp()
    local ok, tp = pcall(function () return mm:GetParty():GetMemberTP(0); end);
    return ok and tonumber(tp) or 0;
end
-- the game's row 'row' of 'n' (n: the rows its menu should have now); else said in chat, with the reason: the row
-- count, or the game's keys on another window (U.focus_id; game_pick only presses where the game would, manager
-- +0x54 = the window), or the game refusing the press. dev 12-17: "7 rows here (7 expected)" was the old message
-- for every failure, so the count was blamed when the press was what failed.
local function native_row(name, row, n)
    return function ()
        local cur, have = U.game_window_cursor('playermo');
        if (have == n and U.game_pick('playermo', row, true)) then return; end
        local why;
        if (have ~= n) then
            why = ('the game\'s command menu has %s rows here (%d expected)'):format(tostring(have), n);
        else
            local okf, f = pcall(U.focus_id);
            f = (okf and f ~= nil) and f:gsub('%s+$', '') or '';
            if (f ~= 'playermo') then
                why = ('the game\'s keys are on %s, not its command menu (playermo)'):format((f ~= '') and f or 'no window');
                if (f == 'inline') then why = why .. ': close the chat line, then pick it again'; end
            else
                why = ('the game did not take the pick (its command menu has the keys and %d rows)'):format(n);
            end
        end
        print(('meeb %s: %s. Use the game\'s menu for now and tell the dev.'):format(name, why));
    end
end
-- The game's Chat row (dev 12-19: meeb Commands had none). The game's command menu, not engaged, has Chat as its
-- first row, except with a monster targeted, where Attack takes that row and Chat isn't there (dev's shots 12-19:
-- monster: Attack, Magic, Abilities, Trust, Items, Check; player: Chat, Magic, Abilities, Trust, Items, Trade, Check).
-- It keeps all ten rows' buttons whether shown or not (dumps 12-19), so the shown rows can't be read from them.
-- A monster: spawn flags 0x10, as the cast check below.
local CHAT_ROW = 1;
local function mob_target()
    local ok, idx = pcall(function () local tg = mm:GetTarget(); return tg:GetTargetIndex(tg:GetIsSubTargetActive()); end);
    if (not ok or (idx or 0) == 0) then return false; end
    local okf, fl = pcall(function () return mm:GetEntity():GetSpawnFlags(idx); end);
    return okf and fl ~= nil and bit.band(fl, 0x10) ~= 0;
end
local function entries()
    local t = {};
    -- Chat first, as the game's menu (dev 12-19 shot: Chat, Magic, Abilities, ...): Enter opens the game's input line;
    -- Right hands the game's menu the keys on its Chat row, so Right again there opens its chat modes
    if (not engaged() and not mob_target()) then t[#t + 1] = { 'Chat', 'chat' }; end
    local function equip()
        t[#t + 1] = { 'Equipment', function ()
            local ok, ew = pcall(require, 'modules/equipwin');
            if (ok) then ew.free = not ew.free; equip_ours = ew.free; end
        end };
    end
    if (engaged()) then
        local pool = pool_any();
        local n = 7 + (pool and 1 or 0);
        local pick_st = native_row('Switch Target', 1, n);
        t[#t + 1] = { 'Switch Target', function ()
            pick_st();
            local okS, sp = pcall(require, 'modules/stpick');   -- off by default: the arrow's enemy, read only
            if (okS) then sp.arm(); end
        end };
        t[#t + 1] = { 'Magic', 'ma0' };
        t[#t + 1] = { 'Abilities', 'ab' };
        t[#t + 1] = { 'Trust', 'trust' };
        t[#t + 1] = { 'Items', 'item' };
        t[#t + 1] = { 'Disengage', function () send('/attackoff'); end };
        if (pool) then t[#t + 1] = { 'Treasure', native_row('Treasure', n - 1, n) }; end
        t[#t + 1] = { 'Check', function () send('/check <t>'); end };
        return t;
    end
    -- Attack only with a monster targeted, as the game's menu (a player targeted shows Chat there, dev's shot 12-19)
    if (mob_target()) then t[#t + 1] = { 'Attack', function () send('/attack <t>'); end }; end
    t[#t + 1] = { 'Magic', 'ma0' };
    t[#t + 1] = { 'Abilities', 'ab' };
    t[#t + 1] = { 'Trust', 'trust' };
    t[#t + 1] = { 'Items', 'item' };
    equip();
    if (pc_target()) then t[#t + 1] = { 'Trade', trade }; end
    -- Treasure above Check, as the game's own menu shows it while the pool holds something (dev 12-18). Its row in
    -- the game's menu: the last, or the one before Check (as engaged); not checked in game out of combat
    if (pool_any()) then
        t[#t + 1] = { 'Treasure', function ()
            local _, have = U.game_window_cursor('playermo');
            have = tonumber(have) or 0;
            native_row('Treasure', has_target() and (have - 1) or have, have)();
        end };
    end
    if (has_target()) then t[#t + 1] = { 'Check', function () send('/check <t>'); end }; end
    return t;
end

-- Magic and Abilities go to the game's own menu (dev 12-18): only the game's spell / ability list opens its target
-- pick limited to the valid targets (typed /ma "..." <stpt> / <stpc> / no tag, with MeebUI unloaded too, did not;
-- the game's list with Enter, and a click in the meeb list on it (modules/listwin.lua), did). Rows in the game's
-- command menu, read with /mui cmd rows (dev 12-18: Magic row 2 of 7 with you or a player targeted; engaged:
-- Switch Target, Magic, Abilities, dev's screenshots 12-14 / 12-16). The cursor is moved to the row and read back
-- before Ok is pressed (modules/ui.lua game_pick); if it doesn't read back, nothing is pressed and meeb's own list
-- is pressed and nothing opens; the numbers go to chat. While the game's menus beyond its command menu have the keys,
-- this menu steps aside (not drawn, no keys, the game's menu shown); back on the command menu (Escape), it takes its
-- place again. meeb's own Magic / Abilities lists here (they sent /ma "..." <st..>) are no longer opened (dev 12-18).
local HAND = { ma0 = 2, ab = 3 };
local hand = { on = false, t = 0 };
local function handoff(act)
    local row = HAND[act];
    if (row == nil) then return false; end
    if (U.game_pick('playermo', row, true, 'move')) then
        local cur = U.game_window_cursor('playermo');
        if (cur == row and U.game_pick('playermo', row, true, 'ok')) then
            hand.on, hand.t = true, os.clock();
            cat = nil;
            pcall(MK.release, 'cmd');
            return true;
        end
        print(('[meebui] meeb Commands: the game\'s command menu cursor reads %s after moving to row %d, so nothing was '
            .. 'pressed. Use /mui cmd off for the game\'s menu and tell the dev.'):format(tostring(cur), row));
        return true;
    end
    local cur, n = U.game_window_cursor('playermo');
    local okf, f = pcall(U.focus_id);
    -- another game menu has the keys (dev 12-18 07:06: the main menu, 'menuwind', open with Status): the command menu
    -- can't take the row until it is closed
    if (okf and f ~= nil and f ~= '' and f ~= 'playermo') then
        print(('[meebui] meeb Commands: the game\'s %s menu has the keys. Close it (Escape), then pick %s again.')
            :format((f == 'menuwind') and 'main' or f, (act == 'ab') and 'Abilities' or 'Magic'));
        return true;
    end
    print(('[meebui] meeb Commands: the game did not take row %d (cursor %s of %s, keys on %s). Use /mui cmd off for '
        .. 'the game\'s menu and tell the dev.'):format(row, tostring(cur), tostring(n), (okf and f ~= '') and f or 'none'));
    return true;
end
-- Chat: ok = open the game's input line (its Chat row pressed); else only its cursor moved to Chat and the keys left
-- to the game's menu (hand.keep) until they leave it and come back, or its cursor leaves the Chat row.
local function chat_hand(ok)
    local b = CHAT_ROW;
    if (snap.all or mob_target()) then return; end
    if (not U.game_pick('playermo', b, true, 'move')) then
        print('[meebui] meeb Commands: the game\'s command menu did not take the Chat row. Use /mui cmd off for the game\'s menu and tell the dev.');
        return;
    end
    if (ok) then pcall(U.game_pick, 'playermo', b, true, 'ok'); end
    -- Right: also press the game's Right on its Chat row, so its chat modes open at once and its command menu stays
    -- hidden behind them (dev 12-23: the game's command menu popped up over the chat log). If the key can't be sent,
    -- the game's menu is shown as before, so Right there opens the modes.
    local opened = false;
    if (not ok and U.game_key ~= nil) then
        local okk, r = pcall(U.game_key, 'playermo', 3);
        opened = okk and r == true;
    end
    hand.on, hand.t, hand.keep, hand.left, hand.btn = true, os.clock(), not ok, false, b;
    hand.hidden = opened;
    cat = nil;
    pcall(MK.release, 'cmd');
end
function M.handed() return hand.on; end

-- an entry picked (click, Enter, pad confirm): its function, or its list opened / closed
local function pick(act)
    if (act == 'chat') then chat_hand(true); return; end
    if (HAND[act] ~= nil and handoff(act)) then return; end
    if (type(act) == 'function') then act();
    else cat = (cat == act) and nil or act; filter[1] = ''; view.key = nil; end
end

-- keys and pad, while the game's menu is open under this one (modules/menukeys.lua)
-- While the game's target arrow is up (Switch Target, a <st> pick), its keys are the game's, as with the game's own
-- menu: numpad, arrows, Enter and Escape aren't claimed here (dev 12-17: numpad movement was blocked after Switch
-- Target). Ashita ITarget:GetIsSubTargetActive, as modules/stpick.lua.
local function arrow_up()
    local ok, a = pcall(function () return mm:GetTarget():GetIsSubTargetActive(); end);
    return ok and a ~= nil and a ~= 0 and a ~= false;
end
-- The game's keys on its chat log (numpad + moves them there, as in the game without this menu; dev 12-17: Enter to
-- open the full log was taken by this menu): the log's keys stay the game's until they come back to its menu.
local LOG_FOCUS = { logwindo = true, logwin2 = true, fulllog = true };
local function log_focus()
    local okf, f = pcall(U.focus_id);
    return okf and f ~= nil and LOG_FOCUS[(f:gsub('%s+$', ''))] == true;
end
local function keys(ents)
    if (cat == nil) then kb.find, kb.wait, kb.to_find = false, false, false; end   -- no list: no Find box
    if (arrow_up()) then MK.pop('cmd'); return; end   -- (anything queued before the arrow opened is dropped)
    if (log_focus()) then MK.pop('cmd'); return; end
    -- another game menu has the keys (dev 12-19: the main menu opened while engaged, its Up / Down went to this
    -- menu): they stay that menu's, as in the game, until they come back to the command menu
    local okf, f = pcall(U.focus_id);
    f = (okf and f ~= nil) and f:gsub('%s+$', '') or '';
    if (f ~= '' and f ~= 'playermo' and f ~= 'inline') then MK.pop('cmd'); pcall(MK.release, 'cmd'); return; end
    -- a pick up (meeb's monster pick, or a self-only spell / item armed: modules/confirm.lua): the arrows and numpad are
    -- the game's again, to run and turn the camera, as with the game's own arrow (dev 12-21)
    MK.claim('cmd', cat ~= nil, cat ~= nil and kb.find, MP.armed() ~= nil or CF.armed() ~= nil);
    local q, qp = MK.pop('cmd');
    if (q == nil) then return; end
    kb.on = true;
    for i, c in ipairs(q) do
        -- an armed self-only pick (modules/confirm.lua): Enter casts it; any other key drops it, Escape only that
        local dropped = false;
        if (CF.armed() ~= nil and c ~= 'ok') then CF.cancel(); dropped = (c == 'back'); end
        -- meeb's monster pick (modules/mobpick.lua): Tab / Shift+Tab move it (the arrows are the camera's then, as with
        -- the game's own arrow), Enter sends, Escape drops it; the pad's left / right still move it
        if (MP.armed() ~= nil and c ~= nil) then
            if (c == 'prev' or c == 'left' or c == 'up') then MP.step(-1);
            elseif (c == 'next' or c == 'right' or c == 'down') then MP.step(1);
            elseif (c == 'ok') then MP.fire();
            elseif (c == 'back') then MP.cancel(); end
            c = nil;
        end
        if (c == 'next' or c == 'prev') then c = nil; end   -- (a Tab queued as the pick ended)
        local list = (cat ~= nil) and build(cat) or nil;
        if (dropped) then c = nil; end
        if (list == nil) then kb.col = 'left'; end
        if (kb.find and list ~= nil) then   -- out of the Find box, to the list's first row (Escape also empties it)
            if (c == 'down' or c == 'ok' or c == 'back') then   -- (only these: an Up still queued stays in the box)
                if (c == 'back') then filter[1] = ''; end
                kb.from_find, kb.find, kb.col, kb.lrow, kb.scroll = true, false, 'right', 1, true;
            end
        elseif (c == 'up' and kb.col == 'right' and kb.lrow == 1 and list ~= nil and has_find(cat) and not (qp and qp[i])) then
            kb.to_find = true;   -- keyboard Up on the list's first row: into Find
        elseif (c == 'up' or c == 'down') then
            local d = (c == 'up') and -1 or 1;
            -- wraps round, as the game's menus do (dev 12-15): Up on the first row goes to the last, Down on the last to the first
            if (kb.col == 'left') then kb.row = ((kb.row + d - 1) % math.max(#ents, 1)) + 1;
            else kb.lrow = ((kb.lrow + d - 1) % math.max(#list, 1)) + 1; kb.scroll = true; end
        elseif (c == 'left' and cat == 'ma0' and kb.lrow <= math.max(1, kb.page or 8)) then
            -- every spell, Left on its first page: the kinds of magic (dev 12-17, as the game's menu)
            cat, filter[1], view.key = 'ma', '', nil;
            kb.col, kb.lrow, kb.scroll = 'right', 1, true;
        elseif ((c == 'left' or c == 'right') and list ~= nil
            and (solo_list(cat) or (kb.col == 'right' and has_find(cat)))) then
            -- a list shown alone: Left / Right a page up / down, as the game's lists (dev 12-17); in Items and Trust
            -- too once in the list (dev 12-21; Escape goes back to the column)
            local pg = math.max(1, kb.page or 8);
            kb.col = 'right';
            kb.lrow = math.max(1, math.min(#list, kb.lrow + ((c == 'left') and -pg or pg)));
            kb.scroll = true;
        elseif (c == 'right') then
            -- as the game's menu (dev 12-16): Right on an entry with a list (Magic, Abilities, ...) opens it and
            -- goes in; on one that only acts (Attack, Check, ...) it does nothing
            local e = (kb.col == 'left') and ents[kb.row] or nil;
            if (e ~= nil and e[2] == 'chat') then
                chat_hand(false);
            elseif (e ~= nil and HAND[e[2]] ~= nil and not snap.all and handoff(e[2])) then
                -- (the game's own Magic / Abilities menu has it now)
            elseif (e ~= nil and type(e[2]) ~= 'function' and not snap.all) then
                if (cat ~= e[2]) then cat = e[2]; filter[1] = ''; view.key = nil; end
                kb.col, kb.lrow, kb.scroll = 'right', 1, true;
            elseif (kb.col == 'right' and list ~= nil and list[kb.lrow] ~= nil and list[kb.lrow].kind == 'kind') then
                use(list[kb.lrow]);   -- Right on one of Magic's kinds opens it, as Enter
            elseif (list ~= nil) then kb.col = 'right'; end
        elseif (c == 'left') then
            kb.col = 'left';
        elseif (c == 'back' and is_ability(cat) and cat ~= 'ab') then
            -- an ability kind's list: back to Abilities' kinds, on that kind's row
            local was = cat;
            cat, filter[1], view.key = 'ab', '', nil;
            kb.col, kb.lrow, kb.scroll = 'right', 1, true;
            for r, e2 in ipairs(build('ab')) do if (e2.cat == was) then kb.lrow = r; end end
        elseif (c == 'back' and cat == 'ma0') then
            cat, kb.col = nil, 'left';
        elseif (c == 'back' and kind_of(cat) ~= nil) then
            -- a kind's spells: back to Magic's kinds, on that kind's row
            local was = cat;
            cat, filter[1], view.key = 'ma', '', nil;
            kb.col, kb.lrow, kb.scroll = 'right', 1, true;
            for r, e2 in ipairs(build('ma')) do if (e2.cat == was) then kb.lrow = r; end end
        elseif (c == 'back') then
            cat, kb.col = nil, 'left';
        elseif (c == 'ok' and not snap.all) then
            if (kb.col == 'left') then
                local e = ents[kb.row];
                if (e ~= nil) then
                    pick(e[2]);
                    if (cat ~= nil and cat == e[2]) then kb.col, kb.lrow, kb.scroll = 'right', 1, true; end
                end
            elseif (list ~= nil and list[kb.lrow] ~= nil) then
                use(list[kb.lrow]);
            end
        end
    end
end

local last_w, last_h = 0, 0;   -- the menu's size last frame (to keep it off meebChat)
local anchor = { open_at = nil, x = nil, y = nil };   -- where the game's menu was when it opened
local function draw(native)
    local d = imgui.GetIO().DisplaySize;
    -- no dark patch over the game's menu place any more: with the menu hidden it was the black box left behind this
    -- one (dev in game 12-13)
    local ex, ey = tonumber(cfg.cmd_x), tonumber(cfg.cmd_y);
    if (ex == nil or ey == nil) then
        -- the game's own menu sits on its log's top edge and moves as the log grows and shrinks (dev 12-19: a tester's
        -- meeb Commands jumped up and down as lines came in): its place is taken once when the menu opens and kept
        -- while it stays open. A place saved in Move windows stays put always.
        if (native) then
            if (anchor.open_at ~= opened_at or anchor.x == nil) then
                anchor.open_at, anchor.x, anchor.y = opened_at, math.floor(out[2] * d.x), math.floor(out[3] * d.y);
            end
            ex, ey = anchor.x, anchor.y;
        else ex, ey = math.floor(d.x * 0.02), math.floor(d.y * 0.55); end
    end
    -- over a meebChat window: moved above it, or right of it when there's no room above (modules/offchat.lua)
    if (not snap.all and last_w > 0) then
        local oko, OC = pcall(require, 'modules/offchat');
        if (oko) then ex, ey = OC.place(ex, ey, last_w, last_h); end
    end
    imgui.SetNextWindowPos({ ex, ey }, ImGuiCond_Always);
    snap.raise('cmd');
    snap.pre('cmd', true);
    local fp = theme.font_push((tonumber(cfg.cmd_fs) or 100) / 100);
    if (imgui.Begin('##meebui_cmd', P_OPEN, (kb.find or kb.to_find) and FLAGS_FIND or FLAGS)) then
        snap.post('cmd', snap.all);
        snap.grab('cmd');
        local wx, wy = imgui.GetWindowPos();
        last_w, last_h = imgui.GetWindowSize();
        if (snap.dragging('cmd')) then
            if (wx ~= cfg.cmd_x or wy ~= cfg.cmd_y) then cfg.cmd_x, cfg.cmd_y, moved = wx, wy, true; end
        elseif (moved) then
            moved = false;
            pcall(settings.save, 'bar');
        end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        imgui.BeginGroup();
        ML.title('Commands');
        -- the left column: wide enough for its longest row with the '> ' cursor mark (dev 12-17: "Switch Target"
        -- showed as "Switch T" at a bigger font)
        local ents = entries();
        local solo = solo_list(cat);
        if (solo) then kb.col = 'right'; end
        local bw = theme.px(110);
        local iwx = (ML.icons_on() and (math.floor(imgui.GetFontSize() + 0.5) + theme.px(4))) or 0;   -- as ML.icon
        for _, e in ipairs(ents) do
            local tw = imgui.CalcTextSize('> ' .. e[1]) + iwx + theme.px(10);
            if (tw > bw) then bw = tw; end
        end
        if (native) then keys(ents); end
        kb.row = math.max(1, math.min(#ents, kb.row));
        for i, e in ipairs(solo and {} or ents) do
            local act = e[2];
            local key = kb.on and kb.col == 'left' and kb.row == i;
            -- the open list's entry, with the keys' cursor on another row: dim, so the lit bar is where the cursor is
            -- (dev 12-14: Magic stayed lit after Left while the cursor was on Items)
            local open = type(act) == 'string' and (cat == act or (act == 'ma0' and is_magic(cat)) or (act == 'ab' and is_ability(cat)));
            local dim = kb.on and not key and open;
            ML.sel_push();
            ML.lit(open or key, dim, bw);
            local iw = ML.icon(e[1]);
            if (ML.selectable(e[1] .. '##gcmd_' .. e[1], open or key, 0, { bw - iw, 0 })) then
                if (not snap.all) then pick(act); end
            end
            ML.sel_pop();
        end
        if (not native) then
            if (ML.close('##gcmd_close')) then M.free = false; end
        end
        imgui.EndGroup();
        if (cat ~= nil) then
            if (not solo_list(cat)) then imgui.SameLine(); end
            imgui.BeginGroup();
            draw_list(cat, theme.px(240), theme.px(220));
            imgui.EndGroup();
        end
    end
    imgui.End();
    theme.font_pop(fp);
end

-- Each list's resources are read once (all_of); the first time a list was opened that cost a stall (dev 12-14:
-- the first ability after opening meeb Commands was slow). Read them ahead, one list a frame, while it is shut.
local WARM = { 'ma', 'ja', 'ws' };
local warmed = 0;
-- then the icons of what you can use now (loaded on a list's first draw otherwise), six a frame; again after a job
-- change. ic: { kind index, row, list }
local ic = { k = 1, n = 1, list = nil, job = nil };
local WARM_IC = { 'ma1', 'ma2', 'ma5', 'ma4', 'ma3', 'ma6', 'ma7', 'ja', 'ws' };   -- Magic by kind ('ma' is the kinds)
local function warm_icons()
    local h = hotbar();
    if (h == nil or h.action_icon == nil or filter[1] ~= '') then return; end
    local pl = mm:GetPlayer();
    local job = pl and (pl:GetMainJob() * 100 + pl:GetSubJob()) or nil;
    if (job ~= ic.job) then ic.job, ic.k, ic.n, ic.list = job, 1, 1, nil; end
    if (ic.k > #WARM_IC) then return; end
    if (ic.list == nil) then
        local okB, l = pcall(build, WARM_IC[ic.k]);
        ic.list = (okB and l ~= nil) and { unpack(l) } or {};
        view.key = nil;
    end
    for _ = 1, 6 do
        local e = ic.list[ic.n];
        if (e == nil) then ic.k, ic.n, ic.list = ic.k + 1, 1, nil; return; end
        pcall(h.action_icon, e.kind, e.res);
        ic.n = ic.n + 1;
    end
end

local probe_at = nil;   -- /meebui cmd probe <seconds>: when to list the game windows
local rows_at, rows_last = nil, nil;   -- /meebui cmd rows <seconds>: until when to read the game menu rows
-- Outgoing c2s 0x01A GP_CLI_ACTION (atom0s XiPackets): ActIndex u16 @0x08, ActionID u16 @0x0A (0x03 Cast Magic),
-- ActionBuf[0] @0x0C = SpellId. A cast of the enemy-only spell picked from the Magic list is dropped when the picked
-- target's spawn flags lack 0x10 (mob), with a line in chat. Only that one cast, within 30 s of the pick.
function M.packet_out(e)
    if (e.id ~= 0x1A or mob_only.id == nil) then return; end
    if (os.clock() > mob_only.until_t) then mob_only.id = nil; return; end
    local d = e.data_modified;
    if (d == nil or #d < 0x10) then return; end
    if (struct.unpack('H', d, 0x0B) ~= 3 or struct.unpack('H', d, 0x0D) ~= mob_only.id) then return; end
    local idx = struct.unpack('H', d, 0x09);
    local name = mob_only.name;
    mob_only.id = nil;
    local flags = 0;
    pcall(function () flags = mm:GetEntity():GetSpawnFlags(idx) or 0; end);
    if (bit.band(flags, 0x10) ~= 0) then return; end
    e.blocked = true;
    print(('meeb Commands: %s only goes on an enemy, so it was not cast.'):format(name or 'That spell'));
end

function M.render()
    if (cfg == nil) then return; end
    pcall(CF.tick);
    pcall(MP.tick);
    if (probe_at ~= nil and os.clock() >= probe_at) then probe_at = nil; pcall(M.command, 'probe'); end
    -- /mui cmd rows <seconds>: for that long, a line each time the game's command menu is open and its cursor or row
    -- count changes (dev 12-18: a single read after a wait fired before the menu was open)
    if (rows_at ~= nil) then
        if (os.clock() >= rows_at) then rows_at, rows_last = nil, nil; print('meeb Commands rows: done.');
        else
            local cur, n = U.game_window_cursor('playermo');
            local key = tostring(cur) .. '/' .. tostring(n);
            if (cur ~= nil and key ~= rows_last) then
                rows_last = key;
                local okR, m = pcall(M.command, 'rows');
                print(tostring(m));
            end
        end
    end
    if (warmed < #WARM and not was_open and not M.free) then
        warmed = warmed + 1;
        pcall(all_of, WARM[warmed]);
    elseif (warmed == #WARM and not was_open and not M.free) then
        warm_icons();
    end
    if (cfg.cmd_replace ~= true) then
        if (was_open) then M.restore(); end
        if (M.free) then draw(false); end
        return;
    end
    local ok, n = pcall(U.game_windows, WANT, out, false, true);   -- true: still open while we hide it
    for k in pairs(ids) do ids[k] = nil; end
    pcall(U.game_window_ids, ids);
    if (not ok or n == 0) then
        if (was_open) then pcall(U.game_windows_vis, HIDE, 1); pcall(U.game_windows_cursor, HIDE, 1); pcall(U.help_bar, 'cmd', false); end
        chat_back();
        -- the game's menu closed (Escape): meeb equipment opened from it closes with it (dev 12-14)
        if (was_open and equip_ours) then
            local okE, ew = pcall(require, 'modules/equipwin');
            if (okE) then ew.free = false; end
        end
        if (was_open) then equip_ours = false; end
        if (was_open) then   -- the menu closed: an armed self-only pick goes with it, and a click pick
            CF.cancel();
            local a = MP.armed();
            if (a == nil or not a.keys) then MP.cancel(); end   -- (a keys pick shut the menu itself: it stays up)
        end
        was_open, hand.on = false, false;
        if (not M.free) then cat = nil; end
        kb.on, kb.col, kb.row, kb.lrow, kb.find, kb.to_find, kb.from_find, kb.wait = false, 'left', 1, 1, false, false, false, false;
        for k in pairs(base) do base[k] = nil; end
        for k in pairs(ids) do base[k] = true; end
        if (M.free) then draw(false); end
        return;
    end
    if (not was_open) then opened_at = os.clock(); hand.on = false; end
    was_open = true;
    -- handed to the game's own Magic / Abilities menu: stand aside until its command menu has the keys again
    if (hand.on) then
        local okf, f = pcall(U.focus_id);
        if (okf and f ~= 'playermo') then hand.left = true; end
        local back = okf and f == 'playermo' and os.clock() - hand.t > 0.3;
        if (back and hand.keep and not hand.left) then
            -- Right on Chat: the game's menu keeps the keys while its cursor stays on Chat
            back = U.game_window_cursor('playermo') ~= hand.btn;
        end
        if (back) then
            hand.on, hand.keep, hand.hidden = false, false, false;
            kb.col = 'left';
        else
            chat_back();   -- (its Chat menu is the game's again)
            -- the game's command menu stays hidden while its chat modes are open from meeb's Chat row (hand.hidden)
            local v = hand.hidden and 0 or 1;
            pcall(U.game_windows_vis, HIDE, v);
            pcall(U.game_windows_cursor, HIDE, v);
            pcall(U.help_bar, 'cmd', true);   -- the top help bar stays hidden in the game's lists too (dev 12-18 shot)
            MK.pop('cmd');
            pcall(MK.release, 'cmd');
            return;
        end
    end
    -- only windows that open with the menu (its help strip...), in its first half second: later ones (the cast bar,
    -- a target pick, a game list) are not the menu's (dev 12-14: casttime / targetwi / ability were taken in).
    -- Listed in /meebui cmd probe, not in chat.
    if (os.clock() - opened_at < 0.5) then
        for id in pairs(ids) do
            if (not base[id] and not KEEP[id] and not HIDE[id]) then HIDE[id] = true; told[id] = true; end
        end
    end
    pcall(U.game_windows_vis, HIDE, 0);
    pcall(U.game_windows_cursor, HIDE, 0);   -- its pointing arrow draws through the visibility bytes (dev 12-13)
    if (ids['chatctrl'] and U.focus_id() ~= 'chatctrl') then   -- a Chat menu left behind: not over meeb's lists
        pcall(U.game_windows_vis, CHATW, 0); pcall(U.game_windows_cursor, CHATW, 0); chat_hidden = true;
    elseif (chat_hidden and not ids['chatctrl']) then
        chat_back();   -- (closed: its bytes back for the next time it opens)
    end
    pcall(U.help_bar, 'cmd', true);          -- and the top help bar with the hidden menu's help
    M.free = false;
    draw(true);
end

-- Unload or switched off while open: give the game its windows back.
function M.restore()
    if (was_open) then pcall(U.game_windows_vis, HIDE, 1); pcall(U.game_windows_cursor, HIDE, 1); was_open = false; end
    chat_back();
    pcall(U.help_bar, 'cmd', false);
end

function M.set_cfg(t) cfg = t; end

function M.command(arg, arg2)
    if (cfg == nil) then return nil; end
    if (arg == 'open') then
        M.free = not M.free;
        return nil;
    end
    -- /mui cmd rows <seconds>: the game's command menu row under its cursor and its row count, and what decides
    -- its rows (engaged, a target and which kind), to map where Magic and Abilities sit in each case before meeb
    -- Commands hands them to the game's own lists (dev 12-18: only the game's list gives its limited target pick)
    if (arg == 'rows') then
        local secs = tonumber(arg2);
        if (secs ~= nil and secs > 0) then
            rows_at = os.clock() + math.min(secs, 60);
            rows_last = nil;
            return ('meeb Commands: game menu rows read for %d s. Open the game\'s menu and move its cursor.'):format(math.min(secs, 60));
        end
        local cur, n = U.game_window_cursor('playermo');
        local okT, idx = pcall(function () local tg = mm:GetTarget(); return tg:GetTargetIndex(0); end);
        local okS, sp = pcall(function () return mm:GetEntity():GetSpawnFlags(idx); end);
        local okf, f = pcall(U.focus_id);
        return ('meeb Commands rows: cursor %s of %s | engaged %s | target index %s flags %s | focus %s'):format(
            tostring(cur), tostring(n), tostring(engaged()), tostring(okT and idx or '-'),
            (okS and sp) and ('0x%X'):format(sp) or '-', (okf and f ~= '') and f or 'none');
    end
    if (arg == 'probe') then   -- every open game window with its frame and visibility (which one holds a leftover)
        local secs = tonumber(arg2);
        if (secs ~= nil and secs > 0) then   -- later: time to open a menu that typing closes (auto-translate, dev 12-15)
            probe_at = os.clock() + math.min(secs, 60);
            return ('meeb Commands: game windows listed in %d s. Open the menu now.'):format(math.min(secs, 60));
        end
        local all, tmp = {}, {};
        pcall(U.game_window_ids, all);
        print('meeb Commands: open game windows (hidden by this menu: ' .. table.concat((function ()
            local t = {}; for k in pairs(HIDE) do t[#t + 1] = k; end; return t; end)(), ', ') .. ')');
        pcall(U.game_windows, all, tmp, true, true);
        local okf, f = pcall(U.focus_id);
        print('  focus: ' .. ((okf and f ~= '') and f or 'none'));
        local okh, h = pcall(U.help_state);
        if (okh) then print('  ' .. h); end
        return nil;
    end
    if (arg == 'reset') then
        cfg.cmd_x, cfg.cmd_y = nil, nil;
        pcall(snap.detach, 'cmd');
        pcall(settings.save, 'bar');
        return 'meeb Commands menu: back where the game\'s command menu opens.';
    end
    if (arg == 'trace') then return M.command('probe', arg2 or '5'); end
    if (arg == 'echo') then echo = not echo; MK.diag = echo; return 'meeb Commands: sent commands ' .. (echo and 'printed.' or 'not printed.'); end
    if (arg == 'az') then
        cfg.cmd_az = (cfg.cmd_az ~= true);
        pcall(settings.save, 'bar');
        return 'meeb Commands lists: ' .. (cfg.cmd_az and 'A to Z.' or 'the game\'s order.');
    end   -- (dev 12-17: tried "/mui cmd trace")
    -- only nil / on / off switch it: any other word printed nothing and flipped it (dev 12-17: "/mui cmd trace doesn't
    -- do anything"; the other agent's R21)
    if (arg ~= nil and arg ~= '' and arg ~= 'on' and arg ~= 'off') then
        return 'meeb Commands: /mui cmd [on|off|open|az|probe [secs]|trace [secs]|echo|reset]';
    end
    if (arg == 'on' or arg == 'off') then cfg.cmd_replace = (arg == 'on'); else cfg.cmd_replace = (cfg.cmd_replace ~= true); end
    pcall(settings.save, 'bar');
    return 'meeb Commands menu ' .. (cfg.cmd_replace and 'on: it takes the place of the game\'s command menu.' or 'off.');
end

return M;
