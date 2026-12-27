--[[
* MeebUI: meeb Conquest (off by default, /meebui conquest; shows only while the game's Region Info > Conquest is open). Who holds each conquest region, days to the tally, your
* conquest points and the nations' standing, read only. Nothing is sent: it shows what the game's own conquest packet
* last said.
*
* Sources:
*   packet ........ 0x05E GP_SERV_COMMAND_CONQUEST (atom0s XiPackets lists the id, layout "Todo"). Layout from two
*                   sources that agree: LandSandBoat src/map/packets/s2c/0x05e_conquest.h (GPL-3.0) and Windower Lua
*                   addons/libs/packets/fields.lua incoming[0x05E]. Offsets with the 4-byte header:
*                   0x04 Balance (rank 1-3 per nation: San d'Oria bits 0-1, Bastok 2-3, Windurst 4-5; LSB GetBalance),
*                   0x05 Alliance, 0x1A + 4 * region: { ranking with beastmen, ranking without, graphics, owner },
*                   0x86 / 0x87 / 0x88 this region's bar % San d'Oria / Bastok / Windurst (with beastmen),
*                   0x8C days to tally, 0x90 conquest points (int32), 0x94 beastmen bar %.
*                   Besieged (same packet, both sources agree on the bytes): 0xA0 overview u32 (bits from the low end:
*                   Astral Candescence 2, Al Zahbi orders 2, Mamool Ja level 4, Troll level 4, Undead Swarm level 4,
*                   then their orders 3 each), 0xA4 / 0xA8 / 0xAC one u32 per stronghold (Mamook, Halvung, Arrapago:
*                   orders 3, forces 8, level 4, mirrors 4, then prisoners 4; LSB puts one unknown bit before
*                   prisoners, Windower doesn't: LSB's is used), 0xB0 Imperial Standing (int32). Names of the values
*                   from LSB data/enums al_zahbi_orders, beastman_orders, besieged_stronghold, and Windower's notes.
*   owner ......... 0 none, else nation + 1 (LSB 0x05e_conquest.cpp; nations data/enums/nation.yaml: 0 San d'Oria,
*                   1 Bastok, 2 Windurst, 3 Beastmen): 1 San d'Oria, 2 Bastok, 3 Windurst, 4 Beastmen.
*   regions ....... 0-18 in LSB data/enums/region.yaml order (= Windower's field order), Ronfaure .. Tavnazian Arch.
*   when sent ..... LSB: on the client's conquest request (0x05A), at the tally, and on some influence gains. When the
*                   client asks is not checked in game here.
* Untested in game.
--]]

require('common');
local imgui    = require('imgui');
local settings = require('settings');
local bit      = require('bit');
local theme    = require('modules/theme');
local snap     = require('modules/snap');
local okU, U   = pcall(require, 'modules/ui');

-- Shown only while the game's own Conquest view is open (Menu > Region Info > Conquest; dev 12-17: it stayed up
-- over Status > Job Points). Its windows, from the client's window table (docs/native-window-ids.md, XIUI+):
-- 'conquer1' Conquest Map, 'conq6sta' Conquest Status, 'conq3pts' Conquest Points. Any of them open counts, hidden
-- by MeebUI too (any_vis), so hiding the game's boxes later keeps this one up. Which of the three the game opens
-- first is not checked in game.
local M = {};

local REGIONS = { 'Ronfaure', 'Zulkheim', 'Norvallen', 'Gustaberg', 'Derfland', 'Sarutabaruta', 'Kolshushu',
    'Aragoneu', 'Fauregandi', 'Valdeaunia', 'Qufim Island', 'Li\'Telor', 'Kuzotz', 'Vollbow', 'Elshimo Lowlands',
    'Elshimo Uplands', 'Tu\'Lia', 'Movalpolos', 'Tavnazian Arch.' };
local NATIONS = { 'San d\'Oria', 'Bastok', 'Windurst', 'Beastmen' };
local SHORT = { 'S', 'B', 'W', 'Bm' };   -- "Here" line (dev's screenshot 12-17: Bastok and Beastmen both read B)

local cfg = nil;
local data = nil;     -- the last 0x05E: { owner = { [1..19] }, bars = { s, b, w, bm }, days, cp, rank = { s, b, w } }
local placed, moved = false, false;
local p_open = { true };

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground);
local WHITE    = theme.u32(255, 255, 255);
local DIM      = theme.u32(170, 170, 180);
local GOLD     = theme.u32(240, 210, 120);
-- the nations' colours as meeb Status (dev 12-15: red San d'Oria, blue Bastok, green Windurst)
local COL = { theme.u32(235, 90, 90), theme.u32(100, 150, 245), theme.u32(110, 205, 110), theme.u32(190, 150, 100) };

local function u16(d, o) return d:byte(o + 1) + d:byte(o + 2) * 256; end
local function u32(d, o) return u16(d, o) + u16(d, o + 2) * 65536; end

-- Campaign (0x071 mode 2) and Colonization (0x071 mode 3), from atom0s XiPackets world/server/0x0071 (bitfields low
-- bit first). Offsets with the 4-byte header.
--   mode 2: 0x09 ZoneOffset (0 or 13), 0x0C Allied Notes (int32), 0x10 zones held (5 bits each: S, B, W, Bm),
--           0x14 7 nations x u32 (Reconnaissance 4 bits, 14 unused, Morale 7, Prosperity 7: S, B, W, Orc, Quadav,
--           Yagudo, Dark Kindred), 0x30 13 zones x 12 bytes (u32: 1 unused, Owner 3, Fortifications 10,
--           Resources 10, Heroism 8; 4 influence bytes S B W Bm (x 0.4); u32: max Fortifications 10, max Resources 10).
--   mode 3: 0x10 coalition ranks (4 bits each: Pioneers, Peacekeepers, Couriers, Scouts, Inventors, Mummers),
--           0x14 9 zones x u32 (the first unused; Colonization rate 7 bits, bivouacs 3, max bivouacs 3),
--           0x38 Bayld (int32).
local CAMP_ZONES = { 'Southern San d\'Oria', 'East Ronfaure', 'Jugner Forest', 'Vunkerl Inlet', 'Batallia Downs',
    'La Vaule', 'The Eldieme Necropolis', 'Bastok Markets', 'North Gustaberg', 'Grauberg', 'Pashhow Marshlands',
    'Rolanberry Fields', 'Beadeaux', 'Crawlers\' Nest', 'Windurst Waters', 'West Sarutabaruta', 'Fort Karugo-Narugo',
    'Meriphataud Mountains', 'Sauromugue Champaign', 'Castle Oztroja', 'Garlaige Citadel', 'Beaucedine Glacier',
    'Xarcabard', 'Castle Zvahl Baileys', 'Castle Zvahl Keep', 'Throne Room' };
local CAMP_NATIONS = { 'San d\'Oria', 'Bastok', 'Windurst', 'Orcs', 'Quadav', 'Yagudo', 'Dark Kindred' };
local COLO_ZONES = { 'Yahse Hunting Grounds', 'Ceizak Battlegrounds', 'Foret de Hennetiel', 'Yorcia Weald',
    'Morimar Basalt Fields', 'Marjami Ravine', 'Kamihr Drifts', 'Ra\'Kaznar' };
local COALITIONS = { 'Pioneers', 'Peacekeepers', 'Couriers', 'Scouts', 'Inventors', 'Mummers' };
local ZAHBI_ORDERS = { [0] = 'Defend Al Zahbi', 'Intercept Enemy', 'Invade Enemy Base', 'Recover the Orb' };
local BEAST_ORDERS = { [0] = 'Training', 'Advancing', 'Attacking', 'Retreating', 'Defending', 'Preparing' };
local BESIEGED = { 'Mamool Ja Savages', 'Troll Mercenaries', 'Undead Swarm' };
local AC_HOLDER = { [0] = 'Al Zahbi', 'Mamool Ja Savages', 'Troll Mercenaries', 'Undead Swarm' };
local besg = nil;   -- { standing, orders, ac, groups = { [1..3] = { orders, forces, level, mirrors, prisoners } } }
local camp = nil;   -- { notes, held = { s, b, w, bm }, nations = { { recon, morale, prosp } }, zones = { [1..26] = { owner, ... } } }
local colo = nil;   -- { ranks = { [1..6] }, zones = { [1..8] = { rate, biv, max } }, bayld }

local function bits(v, at, n) return bit.band(bit.rshift(v, at), bit.lshift(1, n) - 1); end

local function packet_071(d)
    local mode = d:byte(0x04 + 1);
    if (mode == 2 and #d >= 0xCC) then
        local function i32(o) local v = u32(d, o); if (v >= 0x80000000) then v = v - 0x100000000; end return v; end
        camp = camp or { zones = {} };
        camp.notes = i32(0x0C);
        local h = u32(d, 0x10);
        camp.held = { bits(h, 0, 5), bits(h, 5, 5), bits(h, 10, 5), bits(h, 15, 5) };
        camp.nations = {};
        for n = 1, 7 do
            local v = u32(d, 0x14 + 4 * (n - 1));
            camp.nations[n] = { bits(v, 0, 4), bits(v, 18, 7), bits(v, 25, 7) };
        end
        local off = d:byte(0x09 + 1);
        if (off == 0 or off == 13) then
            for i = 0, 12 do
                local o = 0x30 + 12 * i;
                local a, m = u32(d, o), u32(d, o + 8);
                camp.zones[off + i + 1] = { owner = bits(a, 1, 3), fort = bits(a, 4, 10), res = bits(a, 14, 10),
                    hero = bits(a, 24, 8), fort_max = bits(m, 0, 10), res_max = bits(m, 10, 10) };
            end
        end
    elseif (mode == 3 and #d >= 0x3C) then
        local t = { ranks = {}, zones = {} };
        local r = u32(d, 0x10);
        for i = 1, 6 do t.ranks[i] = bits(r, 4 * (i - 1), 4); end
        for i = 1, 8 do
            local v = u32(d, 0x14 + 4 * i);   -- (the first entry unused)
            t.zones[i] = { rate = bits(v, 0, 7), biv = bits(v, 7, 3), max = bits(v, 10, 3) };
        end
        local b = u32(d, 0x38);
        t.bayld = (b >= 0x80000000) and (b - 0x100000000) or b;
        colo = t;
    end
end

-- The last 0x05E is kept in conqcache_<name>.txt (time, then the bytes in hex), read back on the first frame in game:
-- the game asks for it only now and then, so after a reload meeb had nothing while the game showed its own copy
-- (tester's screenshot 12-18, outside a conquest area: "Not read yet" with the map up).
local saved_at = nil;   -- os.time of the cached packet while the shown data came from the file
local cache_tried = false;
local function me()
    local ok, n = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberName(0); end);
    return (ok and n ~= nil and n ~= '') and n or nil;
end
local function cache_path(n) return ('%s\\conqcache_%s.txt'):format(addon.path, n); end

local function parse_05e(d)
    if (d == nil or #d < 0x98) then return false; end
    local t = { owner = {}, rank = {} };
    for i = 1, #REGIONS do t.owner[i] = d:byte(0x1A + 4 * (i - 1) + 3 + 1); end
    t.bars = { d:byte(0x86 + 1), d:byte(0x87 + 1), d:byte(0x88 + 1), d:byte(0x94 + 1) };
    t.days = d:byte(0x8C + 1);
    t.cp = u32(d, 0x90);
    local bal = d:byte(0x04 + 1);
    for n = 1, 3 do t.rank[n] = bit.band(bit.rshift(bal, 2 * (n - 1)), 3); end
    if (#d >= 0xB4) then
        local ov = u32(d, 0xA0);
        local b = { ac = bits(ov, 0, 2), orders = bits(ov, 2, 2), groups = {} };
        for i = 1, 3 do
            local g = u32(d, 0xA4 + 4 * (i - 1));
            b.groups[i] = { orders = bits(g, 0, 3), forces = bits(g, 3, 8), level = bits(g, 11, 4),
                mirrors = bits(g, 15, 4), prisoners = bits(g, 20, 4) };
        end
        local st = u32(d, 0xB0);
        b.standing = (st >= 0x80000000) and (st - 0x100000000) or st;
        besg = b;
    end
    data = t;
    return true;
end

function M.packet_in(e)
    if (e.id == 0x071) then if (e.data ~= nil and #e.data > 0x05) then packet_071(e.data); end return; end
    if (e.id ~= 0x05E) then return; end
    if (not parse_05e(e.data)) then return; end
    saved_at = nil;
    cache_tried = true;
    local n = me();
    if (n == nil) then return; end
    local f = io.open(cache_path(n), 'w');
    if (f ~= nil) then
        f:write(tostring(os.time()), '\n', (e.data:gsub('.', function (c) return ('%02X'):format(c:byte()); end)), '\n');
        f:close();
    end
end

local function cache_load()
    if (cache_tried or data ~= nil) then return; end
    local n = me();
    if (n == nil) then return; end
    cache_tried = true;
    local f = io.open(cache_path(n), 'r');
    if (f == nil) then return; end
    local t, hex = tonumber(f:read('*l') or ''), f:read('*l') or '';
    f:close();
    if (t == nil or #hex < 2 * 0x98 or hex:find('[^0-9A-F]')) then return; end
    local d = hex:gsub('..', function (h) return string.char(tonumber(h, 16)); end);
    if (parse_05e(d)) then saved_at = t; end
end

-- its own place, told to snap every frame (snap.home): it makes room for meebChat and other menus, and that isn't saved
local home_x, home_y = nil, nil;
local function place()
    if (placed) then return; end
    local x, y = cfg.conq_x, cfg.conq_y;
    if (x == nil or x < 0) then
        local io = imgui.GetIO();
        x, y = math.floor(io.DisplaySize.x - theme.px(260)), theme.px(140);
    end
    home_x, home_y = x, y;
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    placed = true;
end

-- { text, colour } pieces per line
local function lines()
    local out = {};
    if (data == nil) then
        out[1] = { { 'Conquest', GOLD } };
        out[2] = { { 'Not read yet: open the game\'s Region Info > Conquest once.', DIM } };
        return out;
    end
    local head = { { 'Conquest', GOLD }, { ('  tally in %d day%s'):format(data.days, data.days == 1 and '' or 's'), DIM } };
    out[#out + 1] = head;
    if (saved_at ~= nil) then
        out[#out + 1] = { { ('Saved %s; the game sends new figures now and then.'):format(os.date('%b %d %H:%M', saved_at)), DIM } };
    end
    local order = {};
    for n = 1, 3 do if (data.rank[n] >= 1 and data.rank[n] <= 3) then order[#order + 1] = n; end end
    table.sort(order, function (a, b) return data.rank[a] < data.rank[b]; end);
    if (#order > 0) then
        local l = { { 'Standing ', DIM } };
        for i, n in ipairs(order) do
            l[#l + 1] = { ('%d %s'):format(data.rank[n], NATIONS[n]), COL[n] };
            if (i < #order) then l[#l + 1] = { ', ', DIM }; end
        end
        out[#out + 1] = l;
    end
    local b = data.bars;
    if ((b[1] or 0) + (b[2] or 0) + (b[3] or 0) + (b[4] or 0) > 0) then
        local l = { { 'Here ', DIM } };
        for n = 1, 4 do
            l[#l + 1] = { ('%s %d%%'):format(SHORT[n], b[n] or 0), COL[n] };
            if (n < 4) then l[#l + 1] = { '  ', DIM }; end
        end
        out[#out + 1] = l;
    end
    for i, nm in ipairs(REGIONS) do
        local o = data.owner[i] or 0;
        out[#out + 1] = { { nm, WHITE }, { '\t', DIM }, { NATIONS[o] or 'none', COL[o] or DIM } };
    end
    out[#out + 1] = { { ('Conquest points %d'):format(data.cp), DIM } };
    return out;
end

-- The game's Conquest Status ('Regional Control / Next tally / Regional Influence', top right) and Conquest Points
-- boxes say what this panel says: hidden while it shows with data (kept open, only invisible, so the check above
-- still sees them), shown again when it goes. (dev's screenshot 12-17) The map ('conquer1') too (dev 12-17 22:54:
-- "region info is fine to block it showing its map and just show the meebmenu"); whether the map heeds the
-- visibility bytes is not checked in game yet.
local function lines_camp()
    local out = { { { 'Campaign', GOLD }, { ('  Allied Notes %d'):format(camp.notes or 0), DIM } } };
    local h = camp.held;
    local l = { { 'Areas held ', DIM } };
    for n = 1, 4 do
        l[#l + 1] = { ('%s %d'):format(SHORT[n], h[n] or 0), COL[n] };
        if (n < 4) then l[#l + 1] = { '  ', DIM }; end
    end
    out[#out + 1] = l;
    for n, nm in ipairs(CAMP_NATIONS) do
        local v = camp.nations[n];
        out[#out + 1] = { { nm, (n <= 3) and COL[n] or COL[4] }, { '\t', DIM },
            { ('recon %d  morale %d  prosperity %d'):format(v[1], v[2], v[3]), WHITE } };
    end
    for i, nm in ipairs(CAMP_ZONES) do
        local z = camp.zones[i];
        if (z ~= nil) then
            out[#out + 1] = { { nm, WHITE }, { '\t', DIM }, { NATIONS[z.owner] or 'none', COL[z.owner] or DIM },
                { ('  fort %d/%d  res %d/%d  heroism %d%%'):format(z.fort, z.fort_max, z.res, z.res_max, z.hero), DIM } };
        end
    end
    return out;
end

local function lines_besg()
    local out = { { { 'Besieged', GOLD }, { ('  Imperial Standing %d'):format(besg.standing or 0), DIM } } };
    out[#out + 1] = { { 'Al Zahbi', WHITE }, { '\t', DIM }, { ZAHBI_ORDERS[besg.orders] or '?', WHITE } };
    out[#out + 1] = { { 'Astral Candescence', WHITE }, { '\t', DIM },
        { AC_HOLDER[besg.ac] or '?', (besg.ac == 0) and GOLD or COL[1] } };
    for i, nm in ipairs(BESIEGED) do
        local g = besg.groups[i];
        out[#out + 1] = { { nm, WHITE }, { '\t', DIM }, { ('level %d  %s'):format(g.level, BEAST_ORDERS[g.orders] or '?'),
            (g.orders == 1 or g.orders == 2) and COL[1] or WHITE },
            { ('  forces %d  mirrors %d  prisoners %d'):format(g.forces, g.mirrors, g.prisoners), DIM } };
    end
    return out;
end

local function lines_colo()
    local out = { { { 'Colonization', GOLD }, { ('  Bayld %d'):format(colo.bayld or 0), DIM } } };
    local l = { { 'Coalition ranks ', DIM } };
    for i, nm in ipairs(COALITIONS) do
        l[#l + 1] = { ('%s %d'):format(nm, colo.ranks[i] or 0), WHITE };
        if (i < #COALITIONS) then l[#l + 1] = { '  ', DIM }; end
    end
    out[#out + 1] = l;
    for i, nm in ipairs(COLO_ZONES) do
        local z = colo.zones[i];
        out[#out + 1] = { { nm, WHITE }, { '\t', DIM },
            { ('%d%%  bivouacs %d/%d'):format(z.rate, z.biv, z.max), (z.rate >= 100) and GOLD or WHITE } };
    end
    return out;
end

-- The Region Info pages: the game's windows that show each one (docs/native-window-ids.md; which of them a page opens
-- is not checked in game), what to draw, and whether there is data yet. The first open one shows.
local PAGES = {
    { wins = { conquer1 = true, conq6sta = true, conq3pts = true }, lines = function () return lines(); end,
      ready = function () return data ~= nil; end },
    { wins = { beseige1 = true, beseige2 = true, imperial = true }, lines = function () return lines_besg(); end,
      ready = function () return besg ~= nil; end },
    -- (ids are 8 wide, space-padded)
    { wins = { campresu = true, ['campsan '] = true, camparea = true, ['allied  '] = true }, lines = function () return lines_camp(); end,
      ready = function () return camp ~= nil; end },
    { wins = { coloresu = true, colorank = true, colopoin = true }, lines = function () return lines_colo(); end,
      ready = function () return colo ~= nil; end },
};

-- The Region Info map: tester's probe 12-18 (Region Info > Conquest, map up) listed only 'region  ', 'cnqframe' (the
-- Region Info Menu, focus) and 'conq3pts' open, so the map is the 'cnqframe' window. Hidden with a page's own boxes
-- while meeb Conquest shows that page (keys still go to it; only its look goes). Rides conq_on, off by default.
for _, pg in ipairs(PAGES) do
    pg.hide = { cnqframe = true };
    for k in pairs(pg.wins) do pg.hide[k] = true; end
end

local dup_hidden = nil;   -- the page whose game windows MeebUI hid
local function dup_vis(page, v)
    if (not okU or U.game_windows_vis == nil) then return; end
    if (v == 0) then
        if (dup_hidden ~= nil and dup_hidden ~= page) then pcall(U.game_windows_vis, dup_hidden.hide, 1); end
        pcall(U.game_windows_vis, page.hide, 0);
        dup_hidden = page;
    elseif (dup_hidden ~= nil) then
        pcall(U.game_windows_vis, dup_hidden.hide, 1);
        dup_hidden = nil;
    end
end
local page_out = {};
local function open_page()
    if (not okU or U.game_windows == nil) then return nil; end
    for _, pg in ipairs(PAGES) do
        local ok, n = pcall(U.game_windows, pg.wins, page_out, false, true);
        if (ok and (n or 0) > 0) then return pg; end
    end
    return nil;
end

function M.render()
    if (cfg == nil or cfg.conq_on ~= true) then placed = false; dup_vis(nil, 1); return; end
    local pl = AshitaCore:GetMemoryManager():GetPlayer();
    if (pl == nil or pl:GetLoginStatus() ~= 2) then placed = false; return; end
    cache_load();
    local pg = open_page();
    -- closed: dup_hidden is kept, so turning meeb Conquest off (or a page with no data) shows the game's again even
    -- if the game reuses its windows on the next open
    if (pg == nil) then return; end
    -- Campaign / Colonization before their first packet: the game's own page alone
    if (pg ~= PAGES[1] and not pg.ready()) then dup_vis(nil, 1); return; end
    if (pg.ready()) then dup_vis(pg, 0); else dup_vis(nil, 1); end
    local ls = pg.lines();
    place();
    snap.home(home_x, home_y);
    snap.pre('conq', true);
    local flags = snap.held() and bit.bor(FLAGS, ImGuiWindowFlags_NoMove) or FLAGS;
    p_open[1] = true;
    if (imgui.Begin('##meebui_conq', p_open, flags)) then
        snap.post('conq', true);
        local wx, wy = imgui.GetWindowPos();
        local pad, gap = theme.px(6), theme.px(12);
        local lh = imgui.GetTextLineHeight();
        -- a tab ('\t') puts what follows in a second column
        local c1, w = 0, 0;
        for _, l in ipairs(ls) do
            if (#l >= 3 and l[2][1] == '\t') then c1 = math.max(c1, (imgui.CalcTextSize(l[1][1]))); end
        end
        for _, l in ipairs(ls) do
            local lw = 0;
            for _, p in ipairs(l) do
                if (p[1] == '\t') then lw = c1 + gap; else lw = lw + (imgui.CalcTextSize(p[1])); end
            end
            w = math.max(w, lw);
        end
        imgui.Dummy({ w + pad * 2, #ls * lh + pad * 2 });
        local dl = imgui.GetWindowDrawList();
        local ww, wh = imgui.GetWindowSize();
        -- the meeb menus' panel at their opacity (Look & game UI > meeb menus), as the other meeb windows
        local okL, ML = pcall(require, 'modules/menulook');
        theme.plate(dl, wx, wy, wx + ww, wy + wh, okL and ML.bg() or theme.u32(14, 12, 6, 150), 'conq');
        local y = wy + pad;
        for _, l in ipairs(ls) do
            local x = wx + pad;
            for _, p in ipairs(l) do
                if (p[1] == '\t') then
                    x = wx + pad + c1 + gap;
                else
                    theme.text_outlined(dl, x, y, p[2], p[1]);
                    x = x + (imgui.CalcTextSize(p[1]));
                end
            end
            y = y + lh;
        end
        -- the help on the title line only, so it never covers the rows (dev 12-17)
        local mp = imgui.GetIO().MousePos;
        if (imgui.IsWindowHovered() and mp ~= nil and mp.y ~= nil and mp.y < wy + pad + lh) then
            imgui.SetTooltip((pg == PAGES[1]) and ('Who holds each region, from the game\'s last conquest update.\nStanding: 1 is first.'
                .. ' Here: the bars of the region you are in.\nThe game\'s Conquest Status and Points boxes hide while this shows.\n/mui conquest to close.')
                or 'From the game\'s last update of this map. The game\'s own boxes hide while this shows.\n/mui conquest to close.');
        end
        local nx, ny = math.floor(wx + 0.5), math.floor(wy + 0.5);
        -- kept on screen: the first-load spot (screen right - 260) left the wider Conquest page past the edge (tester
        -- 12-18); moved back in on the next frame, by its real size
        local ds = imgui.GetIO().DisplaySize;
        if (ds ~= nil and ds.x > 0 and not snap.dragging('conq')) then
            local cx = math.max(0, math.min(nx, math.floor(ds.x - ww)));
            local cy = math.max(0, math.min(ny, math.floor(ds.y - wh)));
            if (cx ~= nx or cy ~= ny) then nx, ny, placed = cx, cy, false; end
        end
        if (not snap.shifted('conq')) then
            home_x, home_y = nx, ny;
            if (nx ~= cfg.conq_x or ny ~= cfg.conq_y) then cfg.conq_x, cfg.conq_y, moved = nx, ny, true; end
        end
        if (moved and imgui.IsMouseReleased(0)) then moved = false; pcall(settings.save, 'bar'); end
    end
    imgui.End();
end

function M.restore() dup_vis(nil, 1); end

function M.set_cfg(t) cfg = t; placed = false; end

function M.command(arg)
    if (cfg == nil) then return nil; end
    cfg.conq_on = (cfg.conq_on ~= true);
    pcall(settings.save, 'bar');
    return 'meeb Conquest ' .. (cfg.conq_on and 'on.' or 'off.');
end

return M;
