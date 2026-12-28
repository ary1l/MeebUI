--[[
    MeebUI: Sortie radar. In Outer Ra'Kaznar [U1] / [U2] / [U3] a small window shows the current sector's NM and,
    in sectors E-H, its Bitzer: distance, direction and position. Gone outside those zones.
    Port of SortieRadar 1.2.0 (Psyn, Windower; github.com/Superdela/ffxi-windower-addons): its landing spots, boss
    room exit (100 from the arena spot: the A-D region there or the sector before), A-D walking regions, zone-in
    band (A + D), track once per sector (asked again after 10 s without updates), Bitzer from the entity list.

    Sources (checked 2026-12):
      zones ........ 275 / 133 / 189 = Outer Ra'Kaznar [U1] / [U2] / [U3] (sortieradar).
      indices ...... NM / Bitzer target indices from sortieradar (Windower version, not re-verified):
                     /meebui sortie index <A-H> <nm|bitzer> <n> overrides one per character.
      sector ....... SortieRadar 1.2.0 (above); /meebui sortie <A-H> sets it by hand. Another Sortie zone straight
                     after: a new run (A).
      0x0F5 x/y/z 0 = NM dead / despawned; a State other than 1: the track ended (SortieRadar).
      0x0F5 out .... XiPackets GP_CLI_COMMAND_TRACKING_START (size 0x08): 0x04 ActIndex u32. Asks the server to
                     track an entity (wide scan tracking).
      0x0F6 out .... XiPackets GP_CLI_COMMAND_TRACKING_END (size 0x08): 0x04 padding, always 0.
      0x016 out .... XiPackets GP_CLI_COMMAND_CHARREQ (size 0x08): 0x04 ActIndex u16, 0x06 padding. The server
                     answers with a 0x00E for that entity.
      0x0F5 in ..... XiPackets GP_SERV_COMMAND_TRACKING_POS (0x18): 0x04 x, 0x08 (height), 0x0C (ground),
                     0x12 ActIndex u16, 0x14 State (1 START, 2 LOSE, 3 END). Axes as sortieradar read them.
      0x00E in ..... XiPackets GP_SERV_COMMAND_CHAR_NPC: 0x08 ActIndex u16, 0x0A SendFlg (0x01 Position),
                     0x0C x, 0x10 z (height), 0x14 y. Ashita GetLocalPositionX / Y are the ground axes, Z height.
      header ....... id:9 size:7 (4-byte words): an 8-byte packet = byte 1 0x04.
    Packets go out only in those zones with the window on: the track once per sector (again after 10 s without an
    update; swapped every 3 s in the zone-in band), the Bitzer request every 5 s while it isn't loaded; tracking is
    ended when leaving the zone, turning it off or unloading.
--]]

local imgui    = require('imgui');
local settings = require('settings');
local theme    = require('modules/theme');
local hilite = require('modules/hilite'); -- settings hover preview
local snap = require('modules/snap'); -- windows snap together while dragged
local DL = theme.DL;

local M = {};

local ZONES = { [275] = true, [133] = true, [189] = true };

local SECTORS = {
    A = { nm = { 'Abject Obdella',       144 } },
    B = { nm = { 'Biune Porxie',         223 } },
    C = { nm = { 'Cachaemic Bhoot',      285 } },
    D = { nm = { 'Demisang Deleterious', 373 } },
    E = { nm = { 'Esurient Botulus',     427 }, bitzer = { 'Bitzer E', 837 } },
    F = { nm = { 'Fetid Ixion',          498 }, bitzer = { 'Bitzer F', 838 } },
    G = { nm = { 'Gyvewrapped Naraka',   552 }, bitzer = { 'Bitzer G', 839 } },
    H = { nm = { 'Haughty Tulittia',     622 }, bitzer = { 'Bitzer H', 840 } },
};

-- Warp landing spots (SortieRadar 1.2.0, Psyn; the warp NPCs' own spots, as IncessantVoid's NPC table has them):
-- x / y ground, z height (Ashita GetLocalPosition*). Within WARP_TOL on each axis = landed there.
local WARPS = {
    {-836.0,-20.0,-178.0,'A'},{-460.0,96.0,-150.0,'A'},{-460.0,35.5,-140.0,'A'},   -- zone-in, Device A / Ghatjot exit, from E
    {-344.0,-20.0,-150.0,'B'},{-404.5,-20.0,-140.0,'B'},
    {-460.0,-136.0,-150.0,'C'},{-460.0,-75.5,-140.0,'C'},
    {-576.0,-20.0,-150.0,'D'},{-515.5,-20.0,-140.0,'D'},
    {580.0,31.5,100.0,'E'},{280.0,276.0,70.0,'E'},{186.5,-20.0,60.0,'E'},           -- drop to E, Dhartok exit, Aminon exit
    {631.5,-20.0,100.0,'F'},{876.0,280.0,70.0,'F'},
    {580.0,-71.5,100.0,'G'},{880.0,-316.0,70.0,'G'},
    {528.5,-20.0,100.0,'H'},{284.0,-320.0,70.0,'H'},
    -- boss arenas: Ghatjot, Leshonn, Skomora, Degei, the E-H bosses, Aminon
    {-900.0,416.0,-200.0,'Boss'},{-24.0,420.0,-200.0,'Boss'},{-20.0,-456.0,-200.0,'Boss'},
    {-896.0,-460.0,-200.0,'Boss'},{624.0,-620.0,100.0,'Boss'},{184.0,-660.0,100.0,'Boss'},
};
-- SortieRadar 1.2.0's numbers (measured in game with its //sr pos)
local WARP_TOL       = 3.0;
local POLL           = 0.5;
local TRACK_RETRY    = 10;    -- s without a track update before asking again
local BITZER_PING    = 5;     -- s between asks while the Bitzer isn't loaded
-- yalms (ground) from an arena's landing spot: inside its room within, out of it past. SortieRadar had 100 to leave
-- and only the landing spot to enter; in game (owner, /meebui sortie where, Gartell's room, after a Sage Warp): 102-104
-- from (624, -620) inside the arena. The nearest other landing spot is ~400 away, at another height.
local BOSS_ROOM_R    = 150;
local BOSS_HEIGHT    = 10;    -- and this close to the arena's height
local WEST_X, OVERLAP_N, OVERLAP_S = -700, 100, -235;   -- zone-in corridor: A, A + D, D
local START_EXTRA, DUAL_SWAP = 'D', 3;                  -- zone-in band: D's NM too, the one track swapped every 3 s

local cfg = nil;            -- bar.lua settings table (sortie_* keys live there)
local sector = 'A';
local nm, nm2, bz = {}, {}, {};   -- { x, y, st = 'wait' | 'ok' | 'lost' | 'range' }
local dual = nil;           -- the zone-in band: D's NM shown too
local tracking = false;     -- a 0x0F5 sent since the last 0x0F6
local track_idx, track_at, upd_at, ping_at = nil, -math.huge, -math.huge, -math.huge;
local boss_dest, prev_sector = nil, nil;
local inzone = false;
local inzone_id = 0;        -- the Sortie zone this run is in (a new one: a new run, at A)
local next_poll = 0;
local placed, moved = false, false;
local p_open = { true };

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground);
local COL = {
    title = { 0.85, 0.75, 0.45, 1.0 },
    name  = { 1.00, 1.00, 1.00, 1.0 },
    label = { 0.62, 0.66, 0.72, 1.0 },
    dist  = { 0.55, 1.00, 0.55, 1.0 },
    dir   = { 1.00, 0.82, 0.25, 1.0 },
    pos   = { 0.70, 0.70, 0.75, 1.0 },
    wait  = { 0.55, 0.55, 0.60, 1.0 },
    lost  = { 1.00, 0.45, 0.35, 1.0 },
};
local PANEL_BG = theme.u32(10, 12, 20, 150);
local ACCENT   = theme.u32(110, 150, 230);

local function reset_track()
    nm  = { x = 0, y = 0, st = 'wait' };
    nm2 = { x = 0, y = 0, st = 'wait' };
    bz  = { x = 0, y = 0, st = 'wait' };
    upd_at, ping_at = -math.huge, -math.huge;
end
reset_track();

-- target index for sector s, kind 'nm' / 'bitzer': override (per character) or the table's
local function index_of(s, kind)
    local o = cfg and cfg.sortie_idx;
    local v = (type(o) == 'table') and tonumber(o[s .. '_' .. kind]) or nil;
    return v or SECTORS[s][kind][2];
end

local function send(id, bytes) AshitaCore:GetPacketManager():AddOutgoingPacket(id, bytes); end
local function track_start(idx)
    send(0xF5, struct.pack('BBBBI4', 0xF5, 0x04, 0, 0, idx):totable());
    tracking, track_idx, track_at = true, idx, os.clock();
end
local function track_end()
    if (not tracking) then return; end
    send(0xF6, struct.pack('BBBBI4', 0xF6, 0x04, 0, 0, 0):totable());
    tracking, track_idx, track_at = false, nil, -math.huge;
end
local function char_req(idx) send(0x16, struct.pack('BBBBI2I2', 0x16, 0x04, 0, 0, idx, 0):totable()); end

local function zone() return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end

local function player_pos()
    local mm = AshitaCore:GetMemoryManager();
    local idx = mm:GetParty():GetMemberTargetIndex(0);
    if (idx == nil or idx == 0) then return nil; end
    local e = mm:GetEntity();
    return e:GetLocalPositionX(idx), e:GetLocalPositionY(idx), e:GetLocalPositionZ(idx);
end

local function set_sector(s)
    if (s == 'Boss') then
        if (sector ~= 'Boss') then sector = 'Boss'; track_end(); end
        return;
    end
    if (SECTORS[s] == nil or s == sector) then return; end
    track_end();
    sector, boss_dest, dual = s, nil, nil;
    reset_track();
    track_start(index_of(s, 'nm'));
end

local function find_warp(x, y, z)
    for _, w in ipairs(WARPS) do
        if (math.abs(x - w[1]) <= WARP_TOL and math.abs(y - w[2]) <= WARP_TOL and math.abs(z - w[3]) <= WARP_TOL) then
            return w;
        end
    end
    return nil;
end

-- in a boss room however you got there (a warp addon skips the landing spot): its landing spot, else nil
local function boss_room(x, y, z)
    for _, w in ipairs(WARPS) do
        if (w[4] == 'Boss' and math.abs(z - w[3]) <= BOSS_HEIGHT) then
            local dx, dy = x - w[1], y - w[2];
            if (dx * dx + dy * dy <= BOSS_ROOM_R * BOSS_ROOM_R) then return w; end
        end
    end
    return nil;
end

local function land(w)
    if (w[4] == 'Boss') then
        if (sector == 'Boss') then return; end
        prev_sector, boss_dest = sector, w;
        set_sector('Boss');
    elseif (w[4] ~= sector) then
        set_sector(w[4]);
    end
end

-- Walking between A-D (their floor: height -100 to -190; never E-H, never a boss room). SortieRadar 1.2.0's regions.
local function walk_sector(x, y, z)
    if (z > -100 or z < -190) then return nil; end
    if (x <= WEST_X) then return (y >= OVERLAP_S) and 'A' or 'D'; end
    if (x <= -560 and y > 25) then return 'A'; end
    if (y >= 15 and x >= -560 and x <= -360) then return 'A'; end
    if (x >= -360 and y >= -65 and y <= 25) then return 'B'; end
    if (y <= -65 and x >= -560 and x <= -360) then return 'C'; end
    if (x <= -560 and y >= -65 and y <= 25) then return 'D'; end
    return nil;
end
local function in_start_area(x, y, z)
    return z <= -100 and z >= -190 and x <= WEST_X and y >= OVERLAP_S and y <= OVERLAP_N;
end

function M.packet_in(e)
    if (not inzone or sector == 'Boss' or cfg == nil or cfg.show_sortie == false) then return; end
    local sd = SECTORS[sector];
    if (sd == nil) then return; end
    if (e.id == 0x0F5) then
        local d = e.data;   -- each e.data read copies the packet: once
        local idx = struct.unpack('I2', d, 0x12 + 1);
        local t = (idx == index_of(sector, 'nm')) and nm or ((dual and idx == index_of(dual, 'nm')) and nm2 or nil);
        if (t == nil) then return; end
        if (struct.unpack('I4', d, 0x14 + 1) ~= 1) then
            -- the server ended the track (a zone, another scan): asked again at the next poll
            if (not dual) then upd_at, track_at = -math.huge, -math.huge; end
            return;
        end
        local x, h, y = struct.unpack('fff', d, 0x04 + 1);
        if (x == 0 and h == 0 and y == 0) then t.st = 'lost'; -- all-zero = dead / despawned
        else t.x, t.y, t.st = x, y, 'ok'; end
        upd_at = os.clock();
    end
end

-- the Bitzer from the client's own entity list; the server asked (0x016) only while it isn't loaded
local function update_bitzer(idx, now)
    local e = AshitaCore:GetMemoryManager():GetEntity();
    local x, y = e:GetLocalPositionX(idx), e:GetLocalPositionY(idx);
    if ((e:GetServerId(idx) or 0) ~= 0 and (x ~= 0 or y ~= 0)) then
        local st = e:GetStatus(idx) or 0;
        if ((e:GetHPPercent(idx) or 0) == 0 or st == 2 or st == 3) then bz.st = 'lost';
        else bz.x, bz.y, bz.st = x, y, 'ok'; end
    else
        if (bz.st ~= 'ok') then bz.st = 'range'; end
        if (now - ping_at >= BITZER_PING) then ping_at = now; char_req(idx); end
    end
end

local DIRS = { 'N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW' };
local function cardinal(dx, dy)
    local a = math.deg(math.atan2(dx, dy));
    if (a < 0) then a = a + 360; end
    return DIRS[math.floor((a + 22.5) / 45) % 8 + 1];
end

-- one target a row: its name, then (at the same x for both rows) distance, direction, position
local function draw_target(name, t, px, py, col_x)
    imgui.TextColored(COL.name, name);
    imgui.SameLine(col_x);
    if (t.st == 'ok') then
        local dx, dy = t.x - px, t.y - py;
        imgui.TextColored(COL.dist, ('%5.0fy'):format(math.sqrt(dx * dx + dy * dy)));
        imgui.SameLine();
        imgui.TextColored(COL.dir, ('%-2s'):format(cardinal(dx, dy)));
        imgui.SameLine();
        imgui.TextColored(COL.pos, ('%.0f, %.0f'):format(t.x, t.y));
    elseif (t.st == 'lost') then
        imgui.TextColored(COL.lost, 'despawned');
    elseif (t.st == 'range') then
        imgui.TextColored(COL.wait, 'out of range');
    else
        imgui.TextColored(COL.wait, 'searching...');
    end
end

local function draw(px, py)
    local sd = SECTORS[sector];
    if (not placed) then -- saved spot once when it appears; dragged freely after that
        imgui.SetNextWindowPos({ cfg.sortie_x, cfg.sortie_y }, ImGuiCond_Always);
        placed = true;
    end
    snap.pre('sortie', true);   -- while dragged: where it snaps; attached: on that edge
    p_open[1] = true;
    -- Lock all (Home): it stays put
    if (imgui.Begin('##meebui_sortie', p_open, snap.held() and bit.bor(FLAGS, ImGuiWindowFlags_NoMove) or FLAGS)) then
        if (hilite.want('content')) then hilite.add_window(); end
        snap.post('sortie', true);
        local wx, wy = imgui.GetWindowPos();
        local ww, wh = imgui.GetWindowSize();
        local dl = imgui.GetWindowDrawList();
        theme.plate(dl, wx, wy, wx + ww, wy + wh, PANEL_BG, 'sortie');
        if (theme.panel_stripe) then DL.AddRectFilled(dl, { wx, wy + 2 }, { wx + theme.px(5), wy + wh - 2 }, ACCENT); end
        imgui.TextColored(COL.title, 'Sortie');
        imgui.SameLine();
        imgui.TextColored(COL.dir, (sector == 'Boss') and 'boss arena' or ('sector ' .. sector .. (dual and (' + ' .. dual) or '')));
        if (sd == nil) then
            imgui.TextColored(COL.wait, 'not tracking here (/meebui sortie A-H)');
        else
            local d2 = dual and SECTORS[dual] or nil;
            local names = { sd.nm[1], d2 and d2.nm[1] or nil, sd.bitzer and sd.bitzer[1] or nil };
            local col_x = 0;
            for i = 1, 3 do if (names[i]) then col_x = math.max(col_x, (imgui.CalcTextSize(names[i]))); end end
            col_x = imgui.GetCursorPosX() + col_x + theme.px(12);
            draw_target(sd.nm[1], nm, px, py, col_x);
            if (d2) then draw_target(d2.nm[1], nm2, px, py, col_x); end
            if (sd.bitzer) then draw_target(sd.bitzer[1], bz, px, py, col_x); end
        end
        local nx, ny = math.floor(wx + 0.5), math.floor(wy + 0.5);
        if (not snap.lowered('sortie') and (nx ~= cfg.sortie_x or ny ~= cfg.sortie_y)) then
            cfg.sortie_x, cfg.sortie_y, moved = nx, ny, true;
        end
        if (moved and imgui.IsMouseReleased(0)) then moved = false; pcall(settings.save, 'bar'); end
    end
    imgui.End();
end

-- MeebUI's settings page, outside Sortie: the radar as it looks in sector F (NM and Bitzer), sample numbers
local function draw_sample()
    local keep = { sector, nm, bz, dual };
    sector, dual = 'F', nil;
    nm = { x = 120, y = 85, st = 'ok' };
    bz = { st = 'range' };
    draw(0, 0);
    sector, nm, bz, dual = keep[1], keep[2], keep[3], keep[4];
end

function M.render(preview)
    local z = zone();
    local here = (cfg ~= nil and cfg.show_sortie ~= false) and ZONES[z] == true;
    if (here and inzone and z ~= inzone_id) then -- straight into another Sortie zone: a new run
        track_end();
        inzone, sector, placed, boss_dest, prev_sector, dual = false, 'A', false, nil, nil, nil;
        reset_track();
    end
    if (not here) then
        if (inzone) then -- left Sortie (or turned off): stop tracking; a new run starts at A
            track_end();
            inzone, sector, placed, boss_dest, prev_sector, dual = false, 'A', false, nil, nil, nil;
            reset_track();
        end
        if (preview and cfg ~= nil and cfg.show_sortie ~= false) then draw_sample(); end
        return;
    end
    inzone, inzone_id = true, z;

    local px, py, pz = player_pos();
    if (px == nil) then return; end

    local now = os.clock();
    if (now >= next_poll) then
        next_poll = now + POLL;
        local w = find_warp(px, py, pz) or ((sector ~= 'Boss') and boss_room(px, py, pz) or nil);
        if (w) then land(w); end
        -- out of a boss room without a known landing spot: the A-D region there, else the sector before it
        if (sector == 'Boss' and boss_dest ~= nil) then
            local dx, dy = px - boss_dest[1], py - boss_dest[2];
            if (math.sqrt(dx * dx + dy * dy) > BOSS_ROOM_R) then
                local back = walk_sector(px, py, pz) or prev_sector or 'A';
                boss_dest = nil;
                set_sector(back);
            end
        end
        if (sector ~= 'Boss') then
            local ws = walk_sector(px, py, pz);
            if (ws ~= nil and ws ~= sector) then set_sector(ws); end
        end
        local sd = SECTORS[sector];
        if (sd ~= nil) then
            local mine = index_of(sector, 'nm');
            local was = dual;
            dual = (sector == 'A' and in_start_area(px, py, pz)) and START_EXTRA or nil;
            if (dual and not was) then nm2 = { x = 0, y = 0, st = 'wait' }; end
            if (dual) then
                if (now - track_at >= DUAL_SWAP) then
                    local other = index_of(dual, 'nm');
                    track_start((track_idx == mine) and other or mine);
                end
            elseif (track_idx ~= mine) then
                track_start(mine);
            elseif (nm.st ~= 'lost' and now - upd_at >= TRACK_RETRY and now - track_at >= TRACK_RETRY) then
                track_start(mine);   -- updates stopped (not when the NM is known dead)
            end
            if (sd.bitzer) then update_bitzer(index_of(sector, 'bitzer'), now); end
        end
    end
    if (sector ~= 'Boss') then draw(px, py); end   -- hidden in a boss arena (nothing to track there)
end

function M.unload() track_end(); end

-- for /meebui's page: the sector now ('A'-'H', 'Boss'; nil outside Sortie)
function M.sector() return inzone and sector or nil; end

function M.set_cfg(t) cfg = t; placed = false; end

-- /meebui sortie [on|off|<A-H|boss>|index <A-H> <nm|bitzer> <n|reset>]; args = the whole command line, split
function M.command(args)
    if (cfg == nil) then return nil; end
    local a = args[3] and args[3]:lower() or nil;
    if (a == nil or a == 'on' or a == 'off') then
        if (a == nil) then cfg.show_sortie = (cfg.show_sortie == false); else cfg.show_sortie = (a == 'on'); end
        pcall(settings.save, 'bar');
        return 'Sortie radar ' .. ((cfg.show_sortie ~= false) and 'on.' or 'off.');
    end
    if (a == 'where') then -- the player's position, the sector, the nearest warp spot (to fix WARPS)
        local px, py, pz = player_pos();
        if (px == nil) then return 'Sortie: no position.'; end
        local near, nd = nil, math.huge;
        for _, w in ipairs(WARPS) do
            local dx, dy, dz = px - w[1], py - w[2], pz - w[3];
            local d = math.sqrt(dx * dx + dy * dy + dz * dz);
            if (d < nd) then near, nd = w, d; end
        end
        local okf, fl, raw = pcall(require('modules/minimap').floor_at, px, pz, py);
        return ('Sortie: zone %d, at %.1f, %.1f, %.1f (x, y, height); map floor %s (%s); sector %s; nearest warp spot %s at %.1f, %.1f, %.1f: %.1f away.')
            :format(zone(), px, py, pz, okf and tostring(fl) or '?', okf and tostring(raw) or tostring(fl), sector,
                near[4], near[1], near[2], near[3], nd);
    end
    if (a == 'index') then
        local s, kind, n = (args[4] or ''):upper(), (args[5] or ''):lower(), args[6] and args[6]:lower() or nil;
        if (SECTORS[s] == nil or SECTORS[s][kind] == nil or n == nil) then
            return 'sortie index <A-H> <nm|bitzer> <n|reset> (Bitzer: E-H only)';
        end
        if (type(cfg.sortie_idx) ~= 'table') then cfg.sortie_idx = {}; end
        local key = s .. '_' .. kind;
        if (n == 'reset') then
            cfg.sortie_idx[key] = nil;
        else
            local v = tonumber(n);
            if (v == nil or v < 1 or v > 4095 or v % 1 ~= 0) then return 'Index: a whole number 1-4095.'; end
            cfg.sortie_idx[key] = v;
        end
        pcall(settings.save, 'bar');
        if (s == sector) then track_end(); reset_track(); next_poll = 0; end
        return ('Sortie %s %s: index %d.'):format(s, kind, index_of(s, kind));
    end
    local s = a:upper();
    if (s == 'BOSS') then s = 'Boss'; end
    if (s ~= 'Boss' and SECTORS[s] == nil) then
        return 'sortie [on|off|where|<A-H|boss>|index <A-H> <nm|bitzer> <n|reset>]';
    end
    set_sector(s);
    return ('Sortie radar: sector %s.'):format(s);
end

return M;
