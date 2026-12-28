--[[
* MeebUI: ring module.
* From targetring 2.10.0 (Broguypal Windower original; Ashita v4 port).
--]]

require('common');

local d3d       = require('d3d8');
local ffi       = require('ffi');
local chat      = require('chat');
local settings  = require('settings');
local theme     = require('modules/theme');  -- the target cursor's palette colours
local C         = ffi.C;
local parse_action = require('modules/action');
local dupes     = require('modules/dupes'); -- resent 0x028 (modules/dupes.lua)
local ui        = require('modules/ui');
local crumb     = require('modules/crumb'); -- crash marker steps (modules/crumb.lua)
local towns     = require('modules/towns'); -- GEO rings hidden in towns (geo_town)
local dev       = d3d.get_device();

-- Per-frame device calls straight through the vtable with reused out-buffers: the d3d8 library's methods
-- (libs/d3d8/interfaces/idirect3ddevice8.lua) make a new FFI buffer on every Get and read self.lpVtbl on every call,
-- each a new Lua object; Rings make dozens a frame. Same calls, same arguments, This first.
local DV = { };
do
    local VT = dev.lpVtbl;
    DV.GetRS, DV.SetRS, DV.GetTSS, DV.SetTSS = VT.GetRenderState, VT.SetRenderState, VT.GetTextureStageState, VT.SetTextureStageState;
    DV.GetVS, DV.SetVS, DV.GetTr, DV.GetVP, DV.Draw = VT.GetVertexShader, VT.SetVertexShader, VT.GetTransform, VT.GetViewport, VT.DrawPrimitiveUP;
    DV.dw = ffi.new('DWORD[1]');
    DV.matv, DV.matp = ffi.new('D3DMATRIX[1]'), ffi.new('D3DMATRIX[1]');
    DV.mv, DV.mp = ffi.cast('float *', DV.matv), ffi.cast('float *', DV.matp);   -- m[r][c] = [r * 4 + c]
    DV.vport = ffi.new('D3DVIEWPORT8[1]');
    DV.vpu = ffi.cast('uint32_t *', DV.vport);                                   -- X, Y, Width, Height
end

local M = { };

-- Reload-safe typedef; ffi.sizeof throws on an unknown type.
if (not pcall(ffi.sizeof, 'tr_vertex_t')) then
    ffi.cdef[[
        typedef struct { float x, y, z, rhw; uint32_t color; } tr_vertex_t;
    ]];
end

----------------------------------------------------------------------------------------------------
-- Constants (ported 1:1 from the Windower module unless noted)
----------------------------------------------------------------------------------------------------
local MAX_VERTS     = 8190;                 -- multiple of 6
local STRIDE        = ffi.sizeof('tr_vertex_t');
local TWO_PI        = math.pi * 2.0;
local HALF_PI       = math.pi * 0.5;
local CLEARANCE     = 0.05;
local MAIN_BAND     = 0.075;
local GLOW_BAND     = 0.900;
local GLOW_ALPHA    = 0.200;
local INNER_SCALE   = 0.680;
local INNER_BAND    = 0.030;
local REAR_FADE     = 0.120;
local RUNE_SIZE     = 0.120;
local RUNE_THICK    = 0.200;
local PULSE_DEPTH   = 0.200;
local PULSE_SECS    = 0.800;
local ARROW_TIP     = 0.960;
local ARROW_BASE    = 0.520;
local ARROW_HALF    = 0.300;
local ARROW_NOTCH   = 0.720;
local PLAYER_FOOT   = 0.640;
local HUMANOID      = 1.150;
local COLOR_MOB     = 0xE6FF6A3C;
local COLOR_PC      = 0xE64CC4FF;
local COLOR_NPC     = 0xE62EA84E;   -- deep green

-- Range tints. The base hue survives inside range, washes toward amber across
-- the marginal band, then sinks into a dim slate past it, so a bright ring
-- always means reachable.
local RANGE_HYST    = 0.50;         -- yalms of overlap so the edge doesn't flicker
local FILL_SCALE    = 0.98;         -- fill stops just inside the main band

-- Actor (display) object offsets. GetActorPointer already hands back the display
-- object, so these match the Windower module's display_ptr + field layout.
local OFF_POS       = 0x678;                -- x, height, z  (model root / nameplate base)
local OFF_OBJ       = 0x034;                -- same layout, used for target type 3 (doors etc)
local OFF_HEADING   = 0x048;

-- GEO-HUD ring palette and tuning.
local GEO_GREEN     = 0xE63CFF6A;
local GEO_RED       = 0xE6FF3C3C;
local GEO_GLOW_MUL  = 1.18;
local GEO_GLOW_BAND = 0.34;
local GEO_MAIN_BAND = 0.12;
local BUBBLE_BAND   = 0.030;        -- boundary ring thickness, as a fraction of radius
local BUBBLE_ALPHA  = 0.60;
local ENTRUST_LIFE  = 600.0;        -- fallback expiry when no Colure Active data exists for the carrier
local BUFF_COLURE   = 612;          -- Colure Active
local COLURE_GRACE  = 2.5;          -- seconds after the cast before Colure Active must be present
local GEO_TICK      = 0.25;         -- seconds between bubble/tag rebuilds
local GEO_JOB       = 21;
local BUFF_WIDENED  = 508;
local GONE_GRACE    = 8.0;          -- seconds a vanished mob keeps its tag
local DEAD_CONFIRM  = 0.6;          -- seconds of 0 HP before the tag drops
local MAX_INDEX     = 0x900;

-- Indicolure duration (BG-Wiki Category:Geomancy / Compendium of Colure):
-- (180 + gear seconds + 2s per JP rank) * (1 + augment percent / 100).
local INDI_BASE     = 180.0;
local INDI_JP_STEP  = 2.0;
local GEO_JP_INDI   = 9;            -- 0x08D packet index, Indicolure Spell Effect Dur. (XiPackets)
local AUG_INDI_DUR  = 1250;         -- system 1 augment "Indi. eff. dur." (Windower extdata / LuAshitacast)
local LIVE_TTL      = 0.2;          -- outgoing equip packet trusted over memory this long (LuAshitacast)
local LAND_TAIL     = 0.6;          -- keep sampling after the spell lands
local SAMPLE_WINDOW = 12.0;

-- Action categories that can generate enmity when they finish.
local TAG_CATEGORY = {
    [1] = true, [2] = true, [3] = true, [4] = true, [5] = true,
    [6] = true, [13] = true, [14] = true, [15] = true,
};

-- Full Circle, Concentric Pulse, Mending Halation, Radial Arcana.
local LUOPAN_JA = { [345] = true, [353] = true, [354] = true, [355] = true };

-- 0x028 category 8 cmd_arg for Geomancy: 'cage' start, 'spge' interrupt (XiPackets).
local MAGIC_GEO_START     = 1701273955;
local MAGIC_GEO_INTERRUPT = 1701277811;

-- Element id -> ARGB, GEO-HUD's orb palette (theme.ELEMENT_RGB), 90% alpha.
local ELEMENT_COLOR = {};
for i, n in ipairs(theme.ELEMENT_ORDER) do
    local c = theme.ELEMENT_RGB[n];
    ELEMENT_COLOR[i - 1] = theme.argb(c[1], c[2], c[3], 0xE6);
end

-- Zones where every mob already has the party on its hate list.
local AUTO_TAG_ZONE = {
    [287] = true,       -- Maquette Abdhaljs-Legion B (Ambuscade)
};

-- Colure suffix -> bubble applies to allies (true) or enemies (false).
local COLURE_BUFF = {
    Regen = true, Refresh = true, Haste = true, Fury = true, Barrier = true,
    Acumen = true, Fend = true, Precision = true, Voidance = true, Focus = true,
    Attunement = true, STR = true, DEX = true, VIT = true, AGI = true,
    INT = true, MND = true, CHR = true,
};
local COLURE_DEBUFF = {
    Poison = true, Wilt = true, Frailty = true, Fade = true, Malaise = true,
    Slip = true, Torpor = true, Vex = true, Languor = true, Slow = true,
    Paralysis = true, Gravity = true,
};

local GLYPH = {
    { -1.55,  0.00, -1.10,  0.42 },
    { -1.10,  0.42, -0.65,  0.00 },
    { -0.65,  0.00, -1.10, -0.42 },
    { -1.10, -0.42, -1.55,  0.00 },
    { -0.35, -0.70,  0.30,  0.00 },
    {  0.30,  0.00, -0.35,  0.70 },
    {  0.45, -0.70,  1.10,  0.00 },
    {  1.10,  0.00,  0.45,  0.70 },
};

local default_settings = T{
    enabled = true,
    under   = true,     -- ground rings (target + GEO) under the game's UI and every window (LATE); false = old top layer
    hide    = T{ },     -- boxes rings stay out of (the game's own chat log etc): x, y, w, h per box, fractions of the screen
    hide_log = true,    -- rings stay out of the game's own chat logs, at their size each moment (modules/ui.lua game_windows)
    arrow   = true,
    runes   = true,
    fade    = true,
    flip    = false,    -- invert the facing-arrow heading if it points the wrong way
    scale   = 1.0,
    slices  = 48,

    -- Range feedback: in range the ring is lightly filled, out of range it is
    -- an empty outline.
    range        = true,
    range_geo    = false,   -- fill the GEO bubble rings the same way
    range_base   = 20.0,    -- standard magic range
    range_fill   = 0.35,    -- fill strength (normal alpha blend, not additive)
    range_hitbox = true,    -- add both hitboxes, so a big NM reads correctly

    -- GEO bubble rings (ported from GEO-HUD)
    geo         = true,
    geo_slices  = 24,
    geo_radius  = 6.0,      -- base Geo-/Indi- bubble radius in yalms
    geo_cap     = 16,       -- max rings drawn at once
    geo_scan    = 35.0,     -- yalms around the luopan to consider
    geo_cure    = true,     -- Cure on an ally with hate tags that ally's mobs
    geo_buffs   = true,     -- ring party members inside a buff (Geo-Regen etc) bubble
    geo_bubble  = true,     -- draw the bubble boundary itself
    geo_town    = true,     -- hide GEO rings in towns (modules/towns.lua)
    geo_indi_jp = -1,       -- Indicolure duration JP rank from 0x08D; -1 = not seen yet
    -- Target cursor over the target's head (see Target cursor below)
    cursor       = true,
    cursor_color = 'mp',     -- 'white' or a MeebUI palette colour (M.CURSOR_COLORS), following the colour preset
    cursor_sub   = 'tp_rdy', -- the target you are picking (<st>), and item / <stnpc> / <stpc> picks
    cursor_size  = 1.0,
    cursor_style = 'gem',    -- M.CURSOR_STYLES
    cursor_float = false,    -- drifts up and down
    cursor_spin  = true,     -- the crystal turns
    cursor_lift  = 12,       -- screen px higher over players, clearing the master level stars on their nameplate
    migrated    = false,    -- old targetring settings imported
};
M.defaults = default_settings;

local cfg = default_settings;   -- replaced by M.set_cfg once the settings lib loads

local tr = {
    verts   = ffi.new('tr_vertex_t[?]', MAX_VERTS),
    count   = 0,
    m       = { },      -- view * projection, row-major, 1..16
    cosv    = { },
    sinv    = { },
    saved   = { rs = { }, tss = { } },
    vx      = 0,
    vy      = 0,
    vw      = 0,
    vh      = 0,
    hub     = 0.0,
    span    = 0.0,
    fk      = 0.0,      -- fade: 1 - REAR_FADE while fading, else 0 (set_hub)
    fspan   = 1.0,      -- fade: span while fading, else 1 (no divide by 0)
    debug   = false,
    gcos    = { },
    gsin    = { },
    in_range = { },     -- entity index -> was inside the range edge last frame
    ent     = nil,      -- per-frame entity manager
    self_index = 0,     -- per-frame own entity index
    pulse   = 1.0,      -- per-frame ring pulse
    zsel    = 0.0,      -- 1 while zpull is in use (ground_ring's branchless points)
    zpull   = 0.0,      -- yalms the depth is pulled toward the camera (LATE's depth test; 0 = depth as is)
    persp   = false,
    p33     = 0.0,      -- _33 / _34
    p43     = 0.0,      -- _43
    pk      = 1.0,      -- |_34|: clip w per yalm of view depth
    p34     = 0.0,      -- raw _34 / _44 (shown by /meebui ring cuts)
    p44     = 0.0,
};

local geo = {
    rings       = { },      -- draw cache: { index, radius, color }
    count       = 0,
    next_tick   = 0.0,
    id_index    = { },      -- server id -> entity index
    id_miss     = { },      -- server id -> os.clock() of last failed full scan
    id_miss_n   = 0,
    party_index = { },      -- entity index -> true (party + alliance)
    party_ids   = { },      -- server id -> true (party + alliance)
    tagged      = { },      -- server id -> os.clock() when tagged
    hate        = { },      -- ally id -> { mob id -> true }
    missing     = { },      -- server id -> first frame it vanished
    dying       = { },      -- server id -> first frame at 0 HP
    widened     = { },      -- party server id -> Widened Compass
    geo_id      = nil,      -- server id of the geomancer we watch
    luopan      = nil,      -- entity index of the luopan
    spell       = nil,      -- last Geo- spell name
    element     = nil,      -- last Geo- spell element
    is_buff     = false,    -- last Geo- spell buffs allies
    indi_buff   = false,    -- self-carried Indi- spell buffs allies
    status      = 'idle',

    -- Widened Compass is captured when the cast starts, because the bubble
    -- keeps the radius it was created with even after the buff drops.
    wide_luopan = false,
    wide_indi   = false,
    pending     = nil,      -- snapshot taken at category 8
    pending_by  = nil,      -- caster the snapshot belongs to
    pending_at  = 0.0,

    indi_id     = nil,      -- who is carrying the Indi bubble
    indi_at     = 0.0,      -- when the self-carried Indi landed
    colure      = { },      -- party server id -> Colure Active (0x076)
    party6      = { },      -- entity index -> true (own party, slots 0-5)
    indi_elem   = nil,
    entrust     = { },      -- target server id -> { element, wide, at }
    bubbles     = { },      -- boundary circles: { index, radius, color }
    bubble_n    = 0,
    job         = nil,
};

-- Indi/Entrust duration for casts we make ourselves. Gear is sampled across the
-- cast and the best reading wins, since land time is usually aftercast already.
local dur = {
    live     = { },     -- equip slot -> { container, index, os.clock() } from outgoing 0x050/0x051
    cache    = { },     -- item id .. extdata -> { flat, pct }
    until_at = nil,
    best     = -1,
    flat     = 0,
    pct      = 0,
    self_at  = nil,
    self_exp = nil,
    land_id  = nil,
    land_at  = nil,
    mode     = nil,     -- 'self' or 'entrust': which timer the current sample feeds
    jp       = nil,
};

local function build_ring_table(n, cosv, sinv)
    for i = 0, n do
        local a = (i / n) * TWO_PI;
        cosv[i] = math.cos(a);
        sinv[i] = math.sin(a);
    end
end

local function build_slices()
    local n = math.floor(cfg.slices);
    if (n < 8) then n = 8; elseif (n > 128) then n = 128; end
    cfg.slices = n;
    build_ring_table(n, tr.cosv, tr.sinv);

    local g = math.floor(cfg.geo_slices);
    if (g < 8) then g = 8; elseif (g > 96) then g = 96; end
    cfg.geo_slices = g;
    build_ring_table(g, tr.gcos, tr.gsin);
end

----------------------------------------------------------------------------------------------------
-- Math / projection
----------------------------------------------------------------------------------------------------
local scale_alpha = theme.scale_alpha;

-- No branch: whether this ring fades is picked once in set_hub (tr.fk 0: 1.0 exactly, as before). The 'fade off'
-- test here got a side trace that aborted (JIT error 34, ~255 per 20 s in MeebUI's old perf timer).
local function fade(dist)
    local t = math.min(math.max((dist - tr.hub) / tr.fspan, 0.0), 1.0);
    return 1.0 - tr.fk * math.sqrt(t);
end

local function update_matrices()
    if (DV.GetTr(dev, C.D3DTS_VIEW, DV.matv) ~= C.S_OK) then return false; end
    if (DV.GetTr(dev, C.D3DTS_PROJECTION, DV.matp) ~= C.S_OK) then return false; end
    if (DV.GetVP(dev, DV.vport) ~= C.S_OK) then return false; end

    local m, mv, mp = tr.m, DV.mv, DV.mp;
    for r = 0, 3 do
        local a, b, c, d = mv[r * 4], mv[r * 4 + 1], mv[r * 4 + 2], mv[r * 4 + 3];
        for col = 0, 3 do
            m[r * 4 + col + 1] = a * mp[col] + b * mp[4 + col] + c * mp[8 + col] + d * mp[12 + col];
        end
    end

    tr.vx, tr.vy, tr.vw, tr.vh = DV.vpu[0], DV.vpu[1], DV.vpu[2], DV.vpu[3];
    -- perspective projection (_44 = 0, _34 != 0; FFXI's _34 isn't exactly 1): clip w = _34 * view depth, so a
    -- depth nearer by d yalms is _33/_34 + _43 / (w - |_34| * d) (LATE: depth-tested rings; tr.zpull is in w units)
    local p34, p44 = mp[11], mp[15];
    tr.p34, tr.p44 = p34, p44;
    tr.persp = (math.abs(p34) > 1e-6 and math.abs(p44) <= 1e-5 * math.abs(p34));
    if (tr.persp) then
        tr.p33, tr.p43, tr.pk = mp[10] / p34, mp[14], math.abs(p34);
    end

    return tr.vw > 0 and tr.vh > 0;
end

-- FFXI ground coords are x/z with height on the D3D y axis.
local function project(x, h, z)
    local m = tr.m;
    local cw = x * m[4] + h * m[8] + z * m[12] + m[16];
    if (cw <= 0.0001) then return nil; end

    local rhw = 1.0 / cw;
    local nx = (x * m[1] + h * m[5] + z * m[9] + m[13]) * rhw;
    local ny = (x * m[2] + h * m[6] + z * m[10] + m[14]) * rhw;
    if (nx < -4.0 or nx > 4.0 or ny < -4.0 or ny > 4.0) then return nil; end

    local nz = (x * m[3] + h * m[7] + z * m[11] + m[15]) * rhw;
    if (tr.zpull > 0.0) then
        local wv = cw - tr.zpull;
        nz = (wv > 0.05) and (tr.p33 + tr.p43 / wv) or 0.0;
    end
    nz = math.min(math.max(nz, 0.0), 1.0);

    return tr.vx + (nx + 1.0) * tr.vw * 0.5, tr.vy + (1.0 - ny) * tr.vh * 0.5, nz, rhw;
end

-- Ring vertices share one ground plane, so the constant height row of the
-- view-projection is folded in once by the caller instead of per point.
local function project_flat(x, z, kx, ky, kz, kw)
    local m = tr.m;
    local cw = x * m[4] + z * m[12] + kw;
    if (cw <= 0.0001) then return nil; end

    local rhw = 1.0 / cw;
    local nx = (x * m[1] + z * m[9] + kx) * rhw;
    local ny = (x * m[2] + z * m[10] + ky) * rhw;
    if (nx < -4.0 or nx > 4.0 or ny < -4.0 or ny > 4.0) then return nil; end

    local nz = (x * m[3] + z * m[11] + kz) * rhw;
    if (tr.zpull > 0.0) then
        local wv = cw - tr.zpull;
        nz = (wv > 0.05) and (tr.p33 + tr.p43 / wv) or 0.0;
    end
    nz = math.min(math.max(nz, 0.0), 1.0);

    return tr.vx + (nx + 1.0) * tr.vw * 0.5, tr.vy + (1.0 - ny) * tr.vh * 0.5, nz, rhw;
end

----------------------------------------------------------------------------------------------------
-- Range test
--------------------------------------------------------------------------------
-- Ashita's distance is centre-to-centre, so the real reach of a cast or a swing
-- is base range plus both hitboxes; a large NM is in range well past 20 yalms.
local function hitbox_of(ent, index)
    if (not cfg.range_hitbox or index == nil or index == 0) then return 0.0; end

    local h = ent:GetModelHitboxSize(index);
    if (type(h) ~= 'number' or h <= 0.0 or h > 20.0) then return 0.0; end

    return h;
end

-- The edge carries half a yalm of overlap so a target hovering on the boundary
-- doesn't strobe between filled and empty.
local function in_range(ent, index)
    if (not cfg.range) then return false; end

    local dsq = ent:GetDistance(index);
    if (type(dsq) ~= 'number' or dsq <= 0.0) then return false; end

    local near = cfg.range_base + hitbox_of(ent, tr.self_index) + hitbox_of(ent, index);
    if (tr.in_range[index]) then
        near = near + RANGE_HYST;
    end

    local inside = math.sqrt(dsq) <= near;
    tr.in_range[index] = inside;

    return inside;
end

--------------------------------------------------------------------------------
-- Batch
----------------------------------------------------------------------------------------------------
assert(STRIDE == 20, 'tr_vertex_t layout');
local VF = ffi.cast('float *', tr.verts);      -- tr.verts keeps the memory alive
local VU = ffi.cast('uint32_t *', tr.verts);
local function flush()
    if (tr.count >= 3) then
        DV.Draw(dev, C.D3DPT_TRIANGLELIST, tr.count / 3, tr.verts, STRIDE);
    end
    tr.count = 0;
end

local function vert(x, y, z, rhw, color)
    -- plain float / uint32 writes (tr_vertex_t: 4 floats then a uint32, 20 bytes): no cdata reference made per vertex
    local i = tr.count * 5;
    VF[i], VF[i + 1], VF[i + 2], VF[i + 3] = x, y, z, rhw;
    VU[i + 4] = color;
    tr.count = tr.count + 1;
end

local function room()
    if (tr.count + 6 > MAX_VERTS) then
        flush();
    end
end

----------------------------------------------------------------------------------------------------
-- Primitives
----------------------------------------------------------------------------------------------------
local function quad(ax, az, bx, bz, cx, cz, dx, dz, h, color)
    local x1, y1, z1, w1 = project(ax, h, az);
    if (x1 == nil) then return; end
    local x2, y2, z2, w2 = project(bx, h, bz);
    if (x2 == nil) then return; end
    local x3, y3, z3, w3 = project(cx, h, cz);
    if (x3 == nil) then return; end
    local x4, y4, z4, w4 = project(dx, h, dz);
    if (x4 == nil) then return; end

    local c1 = scale_alpha(color, fade(1.0 / w1));
    local c2 = scale_alpha(color, fade(1.0 / w2));
    local c3 = scale_alpha(color, fade(1.0 / w3));
    local c4 = scale_alpha(color, fade(1.0 / w4));

    room();
    vert(x1, y1, z1, w1, c1);
    vert(x2, y2, z2, w2, c2);
    vert(x3, y3, z3, w3, c3);
    vert(x1, y1, z1, w1, c1);
    vert(x3, y3, z3, w3, c3);
    vert(x4, y4, z4, w4, c4);
end

-- Two passes: project every slice into a scratch strip, then emit the quads. Carrying the previous
-- slice's 10 values in locals (and project_flat's nil exits) made side traces LuaJIT x86 could not
-- assemble: "NYI: register coalescing too complex" (abort error 34), ~1,000 per 20 s in MeebUI's old perf timer.
-- Pass 1 has no branches; pass 2 skips a quad when a corner fails project_flat's tests.
local ground_ring;   -- in a do block: ring.lua's main chunk is at Lua's 200-local limit
do
    local GR_MAX = 129;                                         -- slices 8..128 (build_slices), points 0..slices
    local GR_V  = ffi.new('tr_vertex_t[?]', GR_MAX * 2);        -- [2i] inner, [2i+1] outer
    tr.gr_v = GR_V;   -- keeps the memory alive: an ffi.cast pointer does not (LuaJIT ext_ffi_semantics, GC of cdata)
    local GR_F  = ffi.cast('float *', GR_V);
    local GR_U  = ffi.cast('uint32_t *', GR_V);
    local GR_QW = ffi.new('double[?]', GR_MAX);                 -- min(cw - 0.0001): > 0 in front of the camera
    local GR_QN = ffi.new('double[?]', GR_MAX);                 -- min(4 - |nx|, 4 - |ny|): >= 0 near the screen

    -- project_flat + fade + scale_alpha into scratch slot k, without branches. Returns its two test values.
    local function gr_point(k, x, z, kx, ky, kz, kw, color)
        local m = tr.m;
        local cw = x * m[4] + z * m[12] + kw;
        local rhw = 1.0 / math.max(cw, 0.0001);
        local nx = (x * m[1] + z * m[9] + kx) * rhw;
        local ny = (x * m[2] + z * m[10] + ky) * rhw;
        local nz = (x * m[3] + z * m[11] + kz) * rhw;
        -- LATE's depth pull (tr.zsel 1 while it draws, else 0), without a branch: see project
        nz = nz + tr.zsel * (tr.p33 + tr.p43 / math.max(cw - tr.zpull, 0.05) - nz);
        nz = math.min(math.max(nz, 0.0), 1.0);
        local j = k * 5;
        GR_F[j]     = tr.vx + (nx + 1.0) * tr.vw * 0.5;
        GR_F[j + 1] = tr.vy + (1.0 - ny) * tr.vh * 0.5;
        GR_F[j + 2], GR_F[j + 3] = nz, rhw;
        GR_U[j + 4] = scale_alpha(color, fade(1.0 / rhw));
        return cw - 0.0001, math.min(4.0 - math.abs(nx), 4.0 - math.abs(ny));
    end

    local function gr_vert(k)
        local j, i = k * 5, tr.count * 5;
        VF[i], VF[i + 1], VF[i + 2], VF[i + 3] = GR_F[j], GR_F[j + 1], GR_F[j + 2], GR_F[j + 3];
        VU[i + 4] = GR_U[j + 4];
        tr.count = tr.count + 1;
    end

    ground_ring = function(cx, cz, height, radius, band, color, cosv, sinv, slices)
        if (radius <= 0.0) then return; end
        if (slices >= GR_MAX) then slices = GR_MAX - 1; end

        local ri = math.max(radius - band * 0.5, 0.01);
        local ro = radius + band * 0.5;
        local h = height - CLEARANCE;
        local m = tr.m;

        local kx = h * m[5] + m[13];
        local ky = h * m[6] + m[14];
        local kz = h * m[7] + m[15];
        local kw = h * m[8] + m[16];

        for i = 0, slices do
            local ca, sa = cosv[i], sinv[i];
            local wi, ni = gr_point(i * 2,     cx + ri * ca, cz + ri * sa, kx, ky, kz, kw, color);
            local wo, no = gr_point(i * 2 + 1, cx + ro * ca, cz + ro * sa, kx, ky, kz, kw, color);
            GR_QW[i], GR_QN[i] = math.min(wi, wo), math.min(ni, no);
        end

        for i = 1, slices do
            if (math.min(GR_QW[i - 1], GR_QW[i]) > 0.0 and math.min(GR_QN[i - 1], GR_QN[i]) >= 0.0) then
                local p, c = (i - 1) * 2, i * 2;
                room();
                gr_vert(p); gr_vert(p + 1); gr_vert(c);
                gr_vert(c); gr_vert(p + 1); gr_vert(c + 1);
            end
        end
    end
end

-- Flat fan across the ring's interior. Drawn under the bands with the same
-- additive blend, so it reads as a faint wash rather than a solid plate.
local function ground_disc(cx, cz, height, radius, color, cosv, sinv, slices)
    if (radius <= 0.0) then return; end

    local h = height - CLEARANCE;
    local m = tr.m;

    local kx = h * m[5] + m[13];
    local ky = h * m[6] + m[14];
    local kz = h * m[7] + m[15];
    local kw = h * m[8] + m[16];

    local ox, oy, oz, ow = project_flat(cx, cz, kx, ky, kz, kw);
    if (ox == nil) then return; end
    local oc = scale_alpha(color, fade(1.0 / ow));

    local pex, pey, pez, pew, pec;
    local have_prev = false;

    for i = 0, slices do
        local ca, sa = cosv[i], sinv[i];
        local ex, ey, ez, ew = project_flat(cx + radius * ca, cz + radius * sa, kx, ky, kz, kw);

        if (ex == nil) then
            have_prev = false;
        else
            local ec = scale_alpha(color, fade(1.0 / ew));

            if (have_prev) then
                room();
                vert(ox, oy, oz, ow, oc);
                vert(pex, pey, pez, pew, pec);
                vert(ex, ey, ez, ew, ec);
            end

            pex, pey, pez, pew, pec = ex, ey, ez, ew, ec;
            have_prev = true;
        end
    end
end

-- A point in the arrow's frame (fwd along the heading, side across it). Top level, not a closure inside
-- facing_arrow: a nested function there was a new closure plus its upvalues every draw (~430 B a frame).
local function arrow_pt(cx, cz, fx, fz, sx, sz, radius, fwd, side)
    return cx + fx * radius * fwd + sx * radius * side,
           cz + fz * radius * fwd + sz * radius * side;
end

local function facing_arrow(cx, cz, height, radius, aim, color)
    local fx, fz = math.cos(aim), math.sin(aim);
    local sx, sz = -fz, fx;
    local h = height - CLEARANCE;

    local tx, tz = arrow_pt(cx, cz, fx, fz, sx, sz, radius, ARROW_TIP, 0.0);
    local lx, lz = arrow_pt(cx, cz, fx, fz, sx, sz, radius, ARROW_BASE, ARROW_HALF);
    local rx, rz = arrow_pt(cx, cz, fx, fz, sx, sz, radius, ARROW_BASE, -ARROW_HALF);
    local nx, nz = arrow_pt(cx, cz, fx, fz, sx, sz, radius, ARROW_NOTCH, 0.0);

    quad(tx, tz, lx, lz, nx, nz, nx, nz, h, color);
    quad(tx, tz, nx, nz, rx, rz, rx, rz, h, color);
end

-- Runes live in a local frame: u runs radially outward, v tangentially, so the
-- glyph stays upright relative to the ring wherever it sits.
local function ring_marker(cx, cz, height, radius, at, face, color)
    local seat = radius * (1.0 + INNER_SCALE) * 0.5;
    local scale = radius * RUNE_SIZE;
    local h = height - CLEARANCE;

    local px, pz = math.cos(at), math.sin(at);
    local ox, oz = math.cos(face), math.sin(face);
    local txv, tzv = -oz, ox;

    local bx = cx + px * seat;
    local bz = cz + pz * seat;

    for i = 1, #GLYPH do
        local g = GLYPH[i];
        local du = (g[3] - g[1]) * scale;
        local dv = (g[4] - g[2]) * scale;
        local len = math.sqrt(du * du + dv * dv);

        if (len > 0.0001) then
            local nu = -dv / len * RUNE_THICK * scale * 0.5;
            local nv = du / len * RUNE_THICK * scale * 0.5;

            local u0, v0 = g[1] * scale, g[2] * scale;
            local u1, v1 = g[3] * scale, g[4] * scale;

            quad(bx + ox * (u0 + nu) + txv * (v0 + nv), bz + oz * (u0 + nu) + tzv * (v0 + nv),
                 bx + ox * (u1 + nu) + txv * (v1 + nv), bz + oz * (u1 + nu) + tzv * (v1 + nv),
                 bx + ox * (u1 - nu) + txv * (v1 - nv), bz + oz * (u1 - nu) + tzv * (v1 - nv),
                 bx + ox * (u0 - nu) + txv * (v0 - nv), bz + oz * (u0 - nu) + tzv * (v0 - nv),
                 h, color);
        end
    end
end

----------------------------------------------------------------------------------------------------
-- Device state
----------------------------------------------------------------------------------------------------
local RS_SAVE = {
    C.D3DRS_ALPHABLENDENABLE,
    C.D3DRS_SRCBLEND,
    C.D3DRS_DESTBLEND,
    C.D3DRS_ZENABLE,
    C.D3DRS_ZFUNC,
    C.D3DRS_ZWRITEENABLE,
    C.D3DRS_ALPHATESTENABLE,
    C.D3DRS_LIGHTING,
    C.D3DRS_CULLMODE,
    C.D3DRS_FOGENABLE,
};

local TSS_SAVE = {
    C.D3DTSS_COLOROP,
    C.D3DTSS_COLORARG1,
    C.D3DTSS_ALPHAOP,
    C.D3DTSS_ALPHAARG1,
};

local function begin_state()
    local s = tr.saved;

    for i = 1, #RS_SAVE do
        s.rs[i] = (DV.GetRS(dev, RS_SAVE[i], DV.dw) == 0) and DV.dw[0] or nil;
    end

    for i = 1, #TSS_SAVE do
        s.tss[i] = (DV.GetTSS(dev, 0, TSS_SAVE[i], DV.dw) == 0) and DV.dw[0] or nil;
    end

    s.shader = (DV.GetVS(dev, DV.dw) == 0) and DV.dw[0] or nil;

    local _, tex = dev:GetTexture(0);
    s.tex = tex;

    -- DrawPrimitiveUP leaves stream 0 set to NULL (Direct3D 8 / 9 docs, DrawPrimitiveUP remarks), so the game's
    -- vertex buffer goes back after the draw: a game that skips re-binding a buffer it thinks is still bound would
    -- otherwise draw from nothing. GetStreamSource adds a reference: released in end_state.
    local _, vb, stride = dev:GetStreamSource(0);
    s.vb, s.stride = vb, stride;

    dev:SetTexture(0, nil);
    DV.SetTSS(dev, 0, C.D3DTSS_COLOROP, C.D3DTOP_SELECTARG1);
    DV.SetTSS(dev, 0, C.D3DTSS_COLORARG1, C.D3DTA_DIFFUSE);
    DV.SetTSS(dev, 0, C.D3DTSS_ALPHAOP, C.D3DTOP_SELECTARG1);
    DV.SetTSS(dev, 0, C.D3DTSS_ALPHAARG1, C.D3DTA_DIFFUSE);

    DV.SetRS(dev, C.D3DRS_ALPHABLENDENABLE, 1);
    DV.SetRS(dev, C.D3DRS_SRCBLEND, C.D3DBLEND_SRCALPHA);
    DV.SetRS(dev, C.D3DRS_DESTBLEND, C.D3DBLEND_ONE);
    -- No depth test: at present time the bound depth buffer (same size as the back buffer, D24S8 under dgVoodoo)
    -- does not hold the world's depth, so a Z-tested ring draws (S_OK) but no pixel passes. Measured in game.
    DV.SetRS(dev, C.D3DRS_ZENABLE, 0);
    DV.SetRS(dev, C.D3DRS_ZFUNC, C.D3DCMP_LESSEQUAL);
    DV.SetRS(dev, C.D3DRS_ZWRITEENABLE, 0);
    DV.SetRS(dev, C.D3DRS_ALPHATESTENABLE, 0);
    DV.SetRS(dev, C.D3DRS_LIGHTING, 0);
    DV.SetRS(dev, C.D3DRS_CULLMODE, C.D3DCULL_NONE);
    DV.SetRS(dev, C.D3DRS_FOGENABLE, 0);
    DV.SetVS(dev, bit.bor(C.D3DFVF_XYZRHW, C.D3DFVF_DIFFUSE));
end

local function end_state()
    local s = tr.saved;

    dev:SetTexture(0, s.tex);
    if (s.tex ~= nil) then
        s.tex:Release();
        s.tex = nil;
    end

    if (s.stride ~= nil) then
        dev:SetStreamSource(0, s.vb, s.stride);
    end
    if (s.vb ~= nil) then
        s.vb:Release();
    end
    s.vb, s.stride = nil, nil;

    for i = 1, #TSS_SAVE do
        if (s.tss[i] ~= nil) then
            DV.SetTSS(dev, 0, TSS_SAVE[i], s.tss[i]);
        end
    end

    for i = 1, #RS_SAVE do
        if (s.rs[i] ~= nil) then
            DV.SetRS(dev, RS_SAVE[i], s.rs[i]);
        end
    end

    if (s.shader ~= nil) then
        DV.SetVS(dev, s.shader);
    end
end

----------------------------------------------------------------------------------------------------
-- Entity sampling
----------------------------------------------------------------------------------------------------
-- Flags0 bit 0x200 is the client's own "this slot is live and rendered" bit.
-- Without it, despawned mobs keep answering with stale names and coordinates,
-- which is how rings end up floating over empty ground.
local function is_rendered(ent, index)
    if (index == nil or index == 0 or index >= MAX_INDEX) then return false; end
    if (bit.band(ent:GetRenderFlags0(index), 0x200) == 0) then return false; end
    return ent:GetActorPointer(index) ~= 0;
end

local function ring_radius(ent, index)
    local flags = ent:GetSpawnFlags(index);

    if (bit.band(flags, 0x01) ~= 0) then
        return PLAYER_FOOT * cfg.scale;
    end

    local extent = ent:GetModelSize(index) or 0.0;
    if (extent <= 0.05) then
        extent = ent:GetModelHitboxSize(index) or 0.0;
    end

    if (extent ~= extent or extent <= 0.05) then
        return PLAYER_FOOT * cfg.scale;
    end

    if (extent > HUMANOID) then
        extent = HUMANOID + math.sqrt(extent - HUMANOID) * 0.62;
    end

    local foot = extent * 0.5 * cfg.scale;
    if (foot < 0.45) then foot = 0.45; elseif (foot > 8.0) then foot = 8.0; end

    return foot;
end

-- Returns x, height, z, heading (nil heading when unknown).
local function ring_position(ent, index)
    local ptr = ent:GetActorPointer(index);
    local etype = ent:GetType(index);

    if (ptr ~= nil and ptr ~= 0) then
        local base = (etype == 3) and OFF_OBJ or OFF_POS;
        crumb.sub('rings: actor position read');
        local x = ashita.memory.read_float(ptr + base);
        local h = ashita.memory.read_float(ptr + base + 0x04);
        local z = ashita.memory.read_float(ptr + base + 0x08);
        crumb.back();

        if (x == x and h == h and z == z and math.abs(x) < 10000.0 and math.abs(z) < 10000.0) then
            local aim = ashita.memory.read_float(ptr + OFF_HEADING);
            if (aim ~= aim) then aim = nil; end
            return x, h, z, aim;
        end
    end

    -- Unrendered entities: fall back to the entity record. Ashita's local
    -- position is x / north / height, so y and z swap on the way in.
    local x = ent:GetLocalPositionX(index);
    local h = ent:GetLocalPositionZ(index);
    local z = ent:GetLocalPositionY(index);

    if (x ~= x or h ~= h or z ~= z) then return nil; end

    return x, h, z, ent:GetLocalPositionYaw(index);
end

local function ring_pulse()
    local phase = (os.clock() % PULSE_SECS) / PULSE_SECS;
    return 1.0 - PULSE_DEPTH * 0.5 * (1.0 - math.cos(phase * TWO_PI));
end

local function faction_color(ent, index)
    local flags = ent:GetSpawnFlags(index);

    -- A charmed mob keeps its mob flag, so party membership is checked first.
    if (geo.party_index[index]) then return COLOR_PC; end
    if (bit.band(flags, 0x01) ~= 0) then return COLOR_PC; end
    if (bit.band(flags, 0x10) ~= 0) then return COLOR_MOB; end

    local claim = ent:GetClaimStatus(index);
    if (type(claim) == 'number' and claim ~= 0) then return COLOR_MOB; end

    return COLOR_NPC;
end

-- Fade hub: everything on this ring fades on the side away from the camera.
local function set_hub(x, h, z, radius)
    local _, _, _, hrhw = project(x, h - CLEARANCE, z);
    if (hrhw ~= nil and hrhw > 0.0) then
        tr.hub = 1.0 / hrhw;
        tr.span = radius;
    else
        tr.span = 0.0;
    end
    local on = cfg.fade and tr.span > 0.0;
    tr.fk, tr.fspan = on and (1.0 - REAR_FADE) or 0.0, on and tr.span or 1.0;
end

-- Pass 'fill' runs under normal alpha blending, pass 'band' under additive, so
-- the two are drawn in separate sweeps rather than interleaved per ring.
local function draw_ring(index, pass)
    if (index == nil or index == 0) then return; end

    local ent = tr.ent;
    if (not is_rendered(ent, index)) then return; end

    local x, h, z, aim = ring_position(ent, index);
    if (x == nil) then return; end

    local radius = ring_radius(ent, index);
    local color = faction_color(ent, index);
    local pulse = tr.pulse;

    set_hub(x, h, z, radius);

    if (pass == 'fill') then
        -- Green NPCs report no usable hitbox, so the range edge is unreliable
        -- for them; they always fill rather than reading as out of range.
        if (color == COLOR_NPC or in_range(ent, index)) then
            ground_disc(x, z, h, radius * FILL_SCALE, scale_alpha(color, cfg.range_fill * pulse), tr.cosv, tr.sinv, cfg.slices);
        end
        return;
    end

    local bright = scale_alpha(color, 0.95 * pulse);
    local soft = scale_alpha(color, 0.55 * pulse);

    -- Glow sits in the channel between the two rings, not on the bright one.
    local band_in = radius * INNER_SCALE;
    local band_mid = (band_in + radius) * 0.5;

    ground_ring(x, z, h, band_mid, (radius - band_in) * GLOW_BAND, scale_alpha(color, GLOW_ALPHA * pulse), tr.cosv, tr.sinv, cfg.slices);
    ground_ring(x, z, h, radius, radius * MAIN_BAND, bright, tr.cosv, tr.sinv, cfg.slices);
    ground_ring(x, z, h, band_in, radius * INNER_BAND, soft, tr.cosv, tr.sinv, cfg.slices);

    -- FFXI's ground heading mirrors across the east/west axis in ring space.
    if (aim ~= nil) then
        local face = cfg.flip and aim or -aim;
        if (cfg.arrow) then
            facing_arrow(x, z, h, radius, face, bright);
        end
        if (cfg.runes) then
            ring_marker(x, z, h, radius, face + HALF_PI, face, bright);
            ring_marker(x, z, h, radius, face - HALF_PI, face, bright);
        end
    end
end

--------------------------------------------------------------------------------
-- GEO bubble rings -- entity helpers
--------------------------------------------------------------------------------
local function entity()
    return AshitaCore:GetMemoryManager():GetEntity();
end

local function ent_name(ent, index)
    local n = ent:GetName(index);
    if (n == nil or n == '') then return nil; end
    return n;
end

local function is_luopan(ent, index)
    if (index == nil or index == 0) then return false; end
    local n = ent_name(ent, index);
    if (n == nil) then return false; end
    return n:lower():find('luopan', 1, true) ~= nil;
end

local function is_alive(ent, index)
    if (ent:GetHPPercent(index) == 0) then return false; end
    local st = ent:GetStatus(index);
    return st ~= 2 and st ~= 3;
end

local function is_mob(ent, index)
    if (not is_rendered(ent, index)) then return false; end

    local flags = ent:GetSpawnFlags(index);
    if (bit.band(flags, 0x10) == 0) then return false; end
    if (bit.band(flags, 0x01) ~= 0) then return false; end

    if (geo.party_index[index]) then return false; end
    if (ent_name(ent, index) == nil) then return false; end
    if (is_luopan(ent, index)) then return false; end

    -- An entity slot the client is not actually tracking reports no distance.
    local d = ent:GetDistance(index);
    if (type(d) ~= 'number' or d <= 0.0) then return false; end

    return is_alive(ent, index);
end

-- Server-side position; used for bubble distance, not for drawing.
local function local_pos(ent, index)
    return ent:GetLocalPositionX(index), ent:GetLocalPositionZ(index), ent:GetLocalPositionY(index);
end

-- Geo auras reach the target's hitbox edge on the ground plane, with a hard
-- cut-off (GEO-HUD 2.0.6-2.1.0). The client holds the server-sent hitbox for
-- PCs and mobs alike.
local function in_aura(ent, origin, index, radius)
    local ox, _, oz = local_pos(ent, origin);
    local tx, _, tz = local_pos(ent, index);
    local dx, dz = ox - tx, oz - tz;
    local d = math.sqrt(dx * dx + dz * dz);

    local h = ent:GetModelHitboxSize(index);
    if (type(h) ~= 'number' or h ~= h or h < 0.0 or h > 20.0) then h = 0.0; end

    return d <= radius + h, d;
end

local function dist3(ent, a, b)
    local ax, ah, az = local_pos(ent, a);
    local bx, bh, bz = local_pos(ent, b);
    local dx, dh, dz = ax - bx, ah - bh, az - bz;
    return math.sqrt(dx * dx + dh * dh + dz * dz);
end

-- quick: no full scan (prune_tags). A mob keeps its index while it exists (the client binds a server id to the
-- index the server sends with it and recreates the entity when they differ: XiPackets 0x000E), so a tagged mob that
-- is neither at its cached index nor at the low-12-bit guess is gone; scanning 0x900 slots once a second for each
-- dead mob only made spikes.
local function index_of(id, quick)
    if (id == nil or id == 0) then return nil; end

    local hit = geo.id_index[id];
    if (hit ~= nil) then return hit; end

    local ent = entity();

    -- NPC/mob server ids carry the entity index in the low 12 bits; verified
    -- against GetServerId, so a wrong guess just falls through to the scan.
    local guess = bit.band(id, 0xFFF);
    if (guess < MAX_INDEX and ent:GetServerId(guess) == id) then
        geo.id_index[id] = guess;
        return guess;
    end
    if (quick) then return nil; end

    -- Full scan = 0x900 FFI calls: an id that missed within the last second is not rescanned.
    local now = os.clock();
    local miss = geo.id_miss[id];
    if (miss ~= nil and now - miss < 1.0) then return nil; end

    for i = 0, MAX_INDEX - 1 do
        if (ent:GetServerId(i) == id) then
            geo.id_index[id] = i;
            geo.id_miss[id] = nil;
            return i;
        end
    end

    if (geo.id_miss_n >= 1024) then
        geo.id_miss = { };
        geo.id_miss_n = 0;
        miss = nil;
    end
    if (miss == nil) then geo.id_miss_n = geo.id_miss_n + 1; end
    geo.id_miss[id] = now;
    return nil;
end

local function has_buff(id)
    local buffs = AshitaCore:GetMemoryManager():GetPlayer():GetBuffs();
    if (buffs == nil) then return false; end
    for i = 0, 32 do   -- (counted: pairs aborts moonjit traces; 0 to 32 covers 0- or 1-based)
        if (buffs[i] == id) then return true; end
    end
    return false;
end

local function spell_name(id)
    local res = AshitaCore:GetResourceManager():GetSpellById(id);
    local n = (res ~= nil) and res.Name[1] or nil;
    return (n ~= nil and n ~= '') and n or nil;
end

local function spell_element(id)
    local res = AshitaCore:GetResourceManager():GetSpellById(id);
    return (res ~= nil) and res.Element or nil;
end

--------------------------------------------------------------------------------
-- GEO bubble rings -- bubble + enmity state
--------------------------------------------------------------------------------
-- Geo-Regen / Indi-Fury and friends sit on allies; Geo-Frailty and friends sit
-- on enemies. The suffix decides which side the bubble rings.
local function colure_is_buff(name)
    if (type(name) ~= 'string') then return nil; end

    local suffix = name:match('^[Gg]eo%-(.+)$') or name:match('^[Ii]ndi%-(.+)$');
    if (suffix == nil) then return nil; end

    suffix = suffix:gsub('%s+', '');
    if (COLURE_BUFF[suffix]) then return true; end
    if (COLURE_DEBUFF[suffix]) then return false; end

    return nil;
end

local function is_cure_name(name)
    if (type(name) ~= 'string') then return false; end
    return name:sub(1, 4) == 'Cure' or name:sub(1, 4) == 'Cura' or name == 'Full Cure';
end

local function caster_widened(actor_id)
    local party = AshitaCore:GetMemoryManager():GetParty();
    local self_index = party:GetMemberTargetIndex(0);
    local self_id = (self_index ~= 0) and entity():GetServerId(self_index) or 0;

    if (actor_id == nil or actor_id == self_id) then
        return has_buff(BUFF_WIDENED);
    end

    return geo.widened[actor_id] == true;
end

local function widened_radius(active)
    return active and (cfg.geo_radius * 2.0) or cfg.geo_radius;
end

local function current_radius()
    return widened_radius(geo.wide_luopan);
end

local function refresh_party(ent)
    local party = AshitaCore:GetMemoryManager():GetParty();

    table.clear(geo.party_index);
    table.clear(geo.party_ids);
    table.clear(geo.party6);
    for i = 0, 17 do
        if (party:GetMemberIsActive(i) ~= 0) then
            local idx = party:GetMemberTargetIndex(i);
            if (idx ~= 0) then
                geo.party_index[idx] = true;
                if (i <= 5) then geo.party6[idx] = true; end
                local id = ent:GetServerId(idx);
                if (id ~= 0) then
                    geo.id_index[id] = idx;
                    geo.party_ids[id] = true;
                end
            end
        end
    end
end

-- Luopan is the geomancer's pet: ours first, then any party / alliance member's,
-- then the last one we saw (only ever set from those) while it is still alive.
local function resolve_bubble(ent)
    local party = AshitaCore:GetMemoryManager():GetParty();
    local self_index = party:GetMemberTargetIndex(0);
    local self_id = (self_index ~= 0) and ent:GetServerId(self_index) or 0;

    if (self_index ~= 0) then
        local pet = ent:GetPetTargetIndex(self_index);
        if (is_luopan(ent, pet) and is_alive(ent, pet)) then
            geo.geo_id = self_id;
            geo.luopan = pet;
            return pet;
        end
    end

    for i = 1, 17 do   -- party + alliance
        if (party:GetMemberIsActive(i) ~= 0) then
            local idx = party:GetMemberTargetIndex(i);
            if (idx ~= 0) then
                local pet = ent:GetPetTargetIndex(idx);
                if (is_luopan(ent, pet) and is_alive(ent, pet)) then
                    geo.geo_id = ent:GetServerId(idx);
                    geo.luopan = pet;
                    return pet;
                end
            end
        end
    end

    if (geo.luopan ~= nil and is_luopan(ent, geo.luopan) and is_alive(ent, geo.luopan)) then
        return geo.luopan;
    end

    geo.luopan = nil;
    if (geo.geo_id == nil and AshitaCore:GetMemoryManager():GetPlayer():GetMainJob() == GEO_JOB) then
        geo.geo_id = self_id;
    end

    return nil;
end

local function auto_tagged()
    local zone = AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0);
    return AUTO_TAG_ZONE[zone] == true;
end

local function tag_mob(id)
    if (id == nil or id == 0) then return; end

    local ent = entity();
    local index = index_of(id);
    if (index ~= nil and ent:GetServerId(index) == id) then
        local flags = ent:GetSpawnFlags(index);
        if (bit.band(flags, 0x01) ~= 0 or bit.band(flags, 0x10) == 0) then return; end
        if (geo.party_index[index] or is_luopan(ent, index)) then return; end
    end

    geo.tagged[id] = os.clock();
    geo.missing[id] = nil;
end

local function untag_mob(id)
    geo.tagged[id] = nil;
    geo.missing[id] = nil;
    geo.dying[id] = nil;

    for _, mobs in pairs(geo.hate) do
        mobs[id] = nil;
    end
end

local function note_hate(ally_id, mob_id)
    if (ally_id == nil or mob_id == nil or ally_id == 0 or mob_id == 0) then return; end

    local list = geo.hate[ally_id];
    if (list == nil) then
        list = { };
        geo.hate[ally_id] = list;
    end

    list[mob_id] = true;
end

local function tag_from_ally_hate(ally_id)
    local list = geo.hate[ally_id];
    if (list == nil) then return; end

    for mob_id in pairs(list) do
        tag_mob(mob_id);
    end
end

-- A single 0-HP frame is common on entity updates, so both death and vanishing
-- are confirmed over time before a tag is dropped.
local function prune_tags()
    local ent = entity();
    local now = os.clock();

    for id in pairs(geo.tagged) do
        local index = index_of(id, true);
        if (index == nil or ent:GetServerId(index) ~= id) then
            geo.dying[id] = nil;
            geo.id_index[id] = nil;
            if (geo.missing[id] == nil) then
                geo.missing[id] = now;
            elseif (now - geo.missing[id] > GONE_GRACE) then
                untag_mob(id);
            end
        elseif (not is_alive(ent, index)) then
            if (geo.dying[id] == nil) then
                geo.dying[id] = now;
            elseif (now - geo.dying[id] > DEAD_CONFIRM) then
                untag_mob(id);
            end
        else
            geo.missing[id] = nil;
            geo.dying[id] = nil;
        end
    end

    for ally_id, mobs in pairs(geo.hate) do
        for mob_id in pairs(mobs) do
            if (geo.tagged[mob_id] == nil) then
                local index = index_of(mob_id, true);
                if (index == nil or ent:GetServerId(index) ~= mob_id) then
                    geo.id_index[mob_id] = nil;
                    if (geo.missing[mob_id] == nil) then
                        geo.missing[mob_id] = now;
                    elseif (now - geo.missing[mob_id] > GONE_GRACE) then
                        mobs[mob_id] = nil;
                        geo.missing[mob_id] = nil;
                    end
                elseif (not is_alive(ent, index)) then
                    mobs[mob_id] = nil;
                    geo.missing[mob_id] = nil;
                else
                    geo.missing[mob_id] = nil;
                end
            end
        end
        if (next(mobs) == nil) then
            geo.hate[ally_id] = nil;
        end
    end
end

--------------------------------------------------------------------------------
-- GEO bubble rings -- ring list
--------------------------------------------------------------------------------
local function push_ring(ent, index, green)
    if (geo.count >= cfg.geo_cap) then return; end

    geo.count = geo.count + 1;
    local slot = geo.rings[geo.count];
    if (slot == nil) then
        slot = { };
        geo.rings[geo.count] = slot;
    end

    slot.index = index;
    slot.id = ent:GetServerId(index);
    slot.radius = ring_radius(ent, index);
    slot.color = green and GEO_GREEN or GEO_RED;
end

-- Buff bubbles ring the geomancer's party instead of the enemies around it.
-- origin is the luopan for Geo-, or the carrier for Indi-/Entrust.
local function ring_party_near(ent, origin, radius, marked)
    local party = AshitaCore:GetMemoryManager():GetParty();
    local list = { };

    for i = 0, 5 do
        if (party:GetMemberIsActive(i) ~= 0) then
            local index = party:GetMemberTargetIndex(i);
            if (index ~= 0 and not is_luopan(ent, index) and is_alive(ent, index)) then
                local id = ent:GetServerId(index);
                local within, dist = in_aura(ent, origin, index, radius);
                if (within) then
                    if (not marked[index]) then
                        marked[index] = true;
                        list[#list + 1] = { index = index, dist = dist, id = id };
                    end
                end
            end
        end
    end

    table.sort(list, function (a, b)
        if (a.dist ~= b.dist) then return a.dist < b.dist; end
        return a.id < b.id;
    end);

    for i = 1, #list do
        push_ring(ent, list[i].index, true);
    end
end

-- Indi- sits on the caster, Entrust on its target; neither follows the luopan.
local function build_indi_rings(ent, marked)
    if (geo.indi_id ~= nil and geo.indi_buff) then
        local index = index_of(geo.indi_id);
        if (index ~= nil and geo.party6[index] and is_alive(ent, index)) then
            ring_party_near(ent, index, widened_radius(geo.wide_indi), marked);
        end
    end

    for id, e in pairs(geo.entrust) do
        if (e.buff) then
            local index = index_of(id);
            if (index ~= nil and geo.party6[index] and is_alive(ent, index)) then
                ring_party_near(ent, index, widened_radius(e.wide), marked);
            end
        end
    end
end

-- Debuff bubbles ring only mobs inside the bubble: green when the geomancer
-- already has enmity on them, red when it still needs a tag.
-- Mob slots: a full sweep at most every MOB_SWEEP s finds new mobs; the mobs it found are re-checked every GEO_TICK.
-- Players (target index 1024-1791) are never mobs: the client keeps static NPCs at 0-1023, players at 1024-1791 and
-- spawnables (pets, trusts...) at 1792-2303 (XiPackets 0x000E, entity name). Was all 0x900 slots every 0.25 s on
-- every box (any job) while a party GEO had a luopan out.
local MOB_SWEEP = 1.0;
local function mob_slots(ent)
    local now = os.clock();
    if (geo.mob_list ~= nil and now < (geo.mob_sweep_at or 0)) then return geo.mob_list; end
    geo.mob_sweep_at = now + MOB_SWEEP;
    local list = { };
    for index = 0, 1023 do
        if (is_mob(ent, index)) then list[#list + 1] = index; end
    end
    for index = 1792, MAX_INDEX - 1 do
        if (is_mob(ent, index)) then list[#list + 1] = index; end
    end
    geo.mob_list = list;
    return list;
end

local function build_debuff_rings(ent, luopan, radius)
    geo.auto_tag = auto_tagged();
    local list = { };
    local scan = cfg.geo_scan;

    local slots = mob_slots(ent);
    for i = 1, #slots do
        local index = slots[i];
        if (is_mob(ent, index)) then
            local id = ent:GetServerId(index);
            if (id ~= 0) then
                geo.id_index[id] = index;
                if (dist3(ent, luopan, index) <= scan) then
                    local within, dist = in_aura(ent, luopan, index, radius);
                    if (within) then
                        list[#list + 1] = {
                            index = index,
                            id = id,
                            green = geo.tagged[id] ~= nil or geo.auto_tag,
                            dist = dist,
                        };
                    end
                end
            end
        end
    end

    table.sort(list, function (a, b)
        if (a.green ~= b.green) then return a.green and not b.green; end
        if (a.dist ~= b.dist) then return a.dist < b.dist; end
        return a.id < b.id;
    end);

    for i = 1, #list do
        push_ring(ent, list[i].index, list[i].green);
    end
end

-- true = Colure Active seen, false = seen without it, nil = no data for this carrier.
local function colure_state(ent, id, cast_at, now)
    if (now - cast_at < COLURE_GRACE) then return true; end

    local self_index = AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0);
    if (self_index ~= 0 and ent:GetServerId(self_index) == id) then
        return has_buff(BUFF_COLURE);
    end

    return geo.colure[id];
end

function dur.self_id()
    local index = AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0);
    if (index == 0) then return 0; end
    return entity():GetServerId(index);
end

function dur.jp_rank()
    local rank = dur.jp or cfg.geo_indi_jp;
    if (type(rank) ~= 'number' or rank < 0) then return 0; end
    return rank;
end

function dur.total(flat, pct)
    return (INDI_BASE + flat + dur.jp_rank() * INDI_JP_STEP) * (1.0 + pct / 100.0);
end

function dur.duration()
    if (dur.best >= 0) then return dur.best; end
    return dur.total(0, 0);
end

-- Gear seconds come from the client's own item description text.
function dur.desc_flat(id)
    local res = AshitaCore:GetResourceManager():GetItemById(id);
    if (res == nil) then return 0, 0; end

    local text = res.Description[1];
    if (text == nil or text == '') then return 0, 0; end

    local flat, pct = 0, 0;
    for n, mark in text:lower():gmatch('indicolure[^%+\r\n]-duration[%s"]*%+(%d+)(%%?)') do
        if (mark == '%') then
            pct = pct + tonumber(n);
        else
            flat = flat + tonumber(n);
        end
    end
    return flat, pct;
end

-- Oseem-style augments: 11-bit id, 5-bit value, value + 1 for this id.
function dur.augment_pct(extra)
    if (type(extra) ~= 'string' or #extra < 12) then return 0; end

    local kind, flag = extra:byte(1), extra:byte(2);
    if (kind ~= 2 and kind ~= 3) then return 0; end
    if (bit.band(flag, 0xA8) ~= 0) then return 0; end

    local count = (bit.band(flag, 0x40) ~= 0) and 4 or 5;
    local pct = 0;
    for i = 1, count do
        local lo, hi = extra:byte(i * 2 + 1, i * 2 + 2);
        local word = lo + hi * 256;
        if (bit.band(word, 0x7FF) == AUG_INDI_DUR) then
            pct = pct + bit.rshift(word, 11) + 1;
        end
    end
    return pct;
end

function dur.item_bonus(item)
    local extra = (type(item.Extra) == 'string') and item.Extra or '';
    local key = tostring(item.Id) .. extra;
    local hit = dur.cache[key];
    if (hit == nil) then
        local flat, pct = dur.desc_flat(item.Id);
        hit = { flat, pct + dur.augment_pct(extra) };
        dur.cache[key] = hit;
    end
    return hit[1], hit[2];
end

function dur.equip(index, slot, container)
    if (index == nil or slot == nil or container == nil or slot > 15) then return; end
    dur.live[slot] = { container, index, os.clock() };
end

function dur.slot_item(inv, slot, now)
    local container, index;
    local e = dur.live[slot];
    if (e ~= nil and now - e[3] <= LIVE_TTL) then
        container, index = e[1], e[2];
    else
        local eq = inv:GetEquippedItem(slot);
        if (eq == nil) then return nil; end
        index = bit.band(eq.Index, 0xFF);
        container = bit.rshift(bit.band(eq.Index, 0xFF00), 8);
    end
    if (index == 0) then return nil; end

    local item = inv:GetContainerItem(container, index);
    if (item == nil or item.Id == 0 or item.Count == 0) then return nil; end
    return item;
end

function dur.push()
    if (dur.mode == 'self' and dur.self_at ~= nil) then
        dur.self_exp = dur.self_at + dur.best;
    elseif (dur.mode == 'entrust' and dur.land_id ~= nil and dur.land_at ~= nil) then
        local e = geo.entrust[dur.land_id];
        if (e ~= nil) then e.exp = dur.land_at + dur.best; end
    end
end

function dur.sample()
    if (dur.until_at == nil) then return; end

    local now = os.clock();
    if (now > dur.until_at) then
        dur.until_at = nil;
        return;
    end

    local inv = AshitaCore:GetMemoryManager():GetInventory();
    local flat, pct = 0, 0;
    for slot = 0, 15 do
        local item = dur.slot_item(inv, slot, now);
        if (item ~= nil) then
            local f, p = dur.item_bonus(item);
            flat = flat + f;
            pct = pct + p;
        end
    end

    local total = dur.total(flat, pct);
    if (total > dur.best) then
        dur.best, dur.flat, dur.pct = total, flat, pct;
        dur.push();
    end
end

function dur.begin()
    dur.until_at = os.clock() + SAMPLE_WINDOW;
    dur.best, dur.flat, dur.pct = -1, 0, 0;
    dur.sample();
end

function dur.landed()
    local now = os.clock();
    if (dur.until_at == nil) then
        dur.best, dur.flat, dur.pct = -1, 0, 0;
    end
    dur.until_at = now + LAND_TAIL;
    return now;
end

function dur.clear()
    dur.live = { };
    dur.until_at = nil;
    dur.self_at = nil;
    dur.self_exp = nil;
    dur.land_id = nil;
    dur.land_at = nil;
    dur.mode = nil;
end

local function prune_colures(ent)
    local now = os.clock();

    if (geo.indi_id ~= nil) then
        local up = colure_state(ent, geo.indi_id, geo.indi_at, now);
        local timed_out = geo.indi_id == dur.self_id() and dur.self_exp ~= nil and now > dur.self_exp;
        if (timed_out or up == false or (up == nil and now - geo.indi_at > ENTRUST_LIFE)) then
            geo.indi_id = nil;
            geo.indi_buff = false;
        end
    end

    for id, e in pairs(geo.entrust) do
        local drop;
        if (e.exp ~= nil) then
            -- Our own cast: the timer always ends it. Trusts do not reliably drop
            -- Colure Active in 0x076, so only PCs also need the buff present.
            drop = now > e.exp or (not e.npc and colure_state(ent, id, e.at, now) == false);
        else
            local up = colure_state(ent, id, e.at, now);
            drop = up == false or (up == nil and now - e.at > ENTRUST_LIFE);
        end
        if (drop) then
            geo.entrust[id] = nil;
        end
    end
end

-- Boundary circles: the luopan's bubble, the Indi carrier's, and one per
-- Entrust. Radius comes from the Widened flag captured when each was cast.
local function push_bubble(index, radius, element)
    if (index == nil or index == 0 or radius == nil or radius <= 0.0) then return; end

    geo.bubble_n = geo.bubble_n + 1;
    local slot = geo.bubbles[geo.bubble_n];
    if (slot == nil) then
        slot = { };
        geo.bubbles[geo.bubble_n] = slot;
    end

    slot.index = index;
    slot.id = entity():GetServerId(index);
    slot.radius = radius;
    slot.color = ELEMENT_COLOR[element or 6] or ELEMENT_COLOR[6];
end

local function build_bubbles(ent, luopan)
    geo.bubble_n = 0;
    if (not cfg.geo_bubble) then return; end

    if (luopan ~= nil) then
        push_bubble(luopan, current_radius(), geo.element);
    end

    if (geo.indi_id ~= nil) then
        local index = index_of(geo.indi_id);
        if (index ~= nil and is_alive(ent, index)) then
            push_bubble(index, widened_radius(geo.wide_indi), geo.indi_elem);
        else
            geo.indi_id = nil;
        end
    end

    for id, e in pairs(geo.entrust) do
        local index = index_of(id);
        if (index ~= nil and is_alive(ent, index)) then
            push_bubble(index, widened_radius(e.wide), e.element);
        end
    end
end

local function update_geo()
    local now = os.clock();
    if (now < geo.next_tick) then return; end
    geo.next_tick = now + GEO_TICK;

    geo.count = 0;
    geo.bubble_n = 0;

    local ent = entity();
    refresh_party(ent);

    local job = AshitaCore:GetMemoryManager():GetPlayer():GetMainJob();
    if (job ~= 0) then
        if (geo.job ~= nil and job ~= geo.job) then
            geo.tagged = { };
            geo.hate = { };
            geo.missing = { };
            geo.dying = { };
            geo.spell = nil;
            geo.element = nil;
            geo.is_buff = false;
            geo.luopan = nil;
            geo.wide_luopan = false;
            dur.live = { };
        end
        geo.job = job;
    end

    if (not cfg.geo) then
        geo.status = 'off';
        return;
    end

    prune_tags();

    local luopan = resolve_bubble(ent);
    local radius = current_radius();
    prune_colures(ent);
    build_bubbles(ent, luopan);

    local marked = { };
    if (cfg.geo_buffs) then
        build_indi_rings(ent, marked);
    end

    -- Mob rings only exist while a luopan does; tags are kept for the next one.
    if (luopan == nil) then
        geo.status = (geo.count > 0) and 'indi buff' or 'no bubble';
        return;
    end

    if (geo.is_buff) then
        if (cfg.geo_buffs) then
            ring_party_near(ent, luopan, radius, marked);
        end
        geo.status = ('buff %s r%.1f'):fmt(geo.spell or 'bubble', radius);
    else
        build_debuff_rings(ent, luopan, radius);
        geo.status = ('%s r%.1f'):fmt(geo.spell or 'bubble', radius);
    end
end

local function draw_geo_rings(pass)
    if (not cfg.geo or (geo.count == 0 and geo.bubble_n == 0)) then return; end

    local ent = tr.ent;
    local pulse = tr.pulse;

    -- Bubble boundaries use the finer slice table; they are wide enough that a
    -- 24-segment circle would read as a polygon.
    if (pass == 'fill') then
        for i = 1, geo.bubble_n do
            local b = geo.bubbles[i];
            if (is_rendered(ent, b.index) and ent:GetServerId(b.index) == b.id) then
                local x, h, z = ring_position(ent, b.index);
                if (x ~= nil) then
                    set_hub(x, h, z, b.radius);
                    ground_ring(x, z, h, b.radius, b.radius * BUBBLE_BAND,
                        scale_alpha(b.color, BUBBLE_ALPHA * pulse), tr.cosv, tr.sinv, cfg.slices);
                end
            end
        end
    end

    for i = 1, geo.count do
        local ring = geo.rings[i];

        -- Revalidated every frame: the scan tick is 4Hz, and a mob that dies or
        -- despawns between ticks must not leave a ring hanging in mid-air.
        if (is_rendered(ent, ring.index)
            and ent:GetServerId(ring.index) == ring.id
            and is_alive(ent, ring.index)) then

            local x, h, z = ring_position(ent, ring.index);

            if (x ~= nil) then
                local radius = ring.radius;
                set_hub(x, h, z, radius);

                if (pass == 'fill') then
                    if (cfg.range_geo and in_range(ent, ring.index)) then
                        ground_disc(x, z, h, radius * FILL_SCALE,
                            scale_alpha(ring.color, cfg.range_fill * pulse), tr.gcos, tr.gsin, cfg.geo_slices);
                    end
                else
                    ground_ring(x, z, h, radius * GEO_GLOW_MUL, radius * GEO_GLOW_BAND,
                        scale_alpha(ring.color, GLOW_ALPHA * pulse), tr.gcos, tr.gsin, cfg.geo_slices);
                    ground_ring(x, z, h, radius, radius * GEO_MAIN_BAND,
                        scale_alpha(ring.color, 0.95 * pulse), tr.gcos, tr.gsin, cfg.geo_slices);
                end
            end
        end
    end
end

--------------------------------------------------------------------------------
-- GEO bubble rings -- packets
--------------------------------------------------------------------------------
-- 0x028 (modules/action.lua): only actor, category, param, the target ids and the first result value are used.
local function action_view(e)
    local a = parse_action(e);
    if (a == nil) then return nil; end
    local ids, value = { }, nil;
    for t, tg in ipairs(a.targets) do
        ids[t] = tg.id;
        if (value == nil and tg.results[1] ~= nil) then value = tg.results[1].value; end
    end
    return { actor = a.actor, category = a.category, param = a.param, targets = ids, value = value };
end

-- Remember which mobs already have a given ally on their hate list, so a Cure
-- on that ally can tag the right mobs. Party membership is a server-id set
-- lookup, so most zone traffic (actor neither ally nor mob) costs no index scan
-- and a mob's targets are never resolved to indexes at all.
local function record_party_hate(ent, act)
    local actor_is_ally = geo.party_ids[act.actor] == true;
    if (actor_is_ally) then
        for i = 1, #act.targets do
            local tid = act.targets[i];
            local tindex = index_of(tid);
            if (tindex ~= nil and is_mob(ent, tindex)) then
                note_hate(act.actor, tid);
            end
        end
        return;
    end

    local actor_index = index_of(act.actor);
    if (actor_index == nil or not is_mob(ent, actor_index)) then return; end

    for i = 1, #act.targets do
        local tid = act.targets[i];
        if (geo.party_ids[tid]) then
            note_hate(tid, act.actor);
        end
    end
end

local function apply_action_tags(act)
    local ent = entity();
    record_party_hate(ent, act);

    local spell_id = nil;
    if (act.category == 4) then
        spell_id = act.param;
    elseif (act.category == 8 and act.param == MAGIC_GEO_START) then
        spell_id = act.value;
    end
    local name = (spell_id ~= nil) and spell_name(spell_id) or nil;
    -- Only party / alliance geomancers (self included) own bubbles; an outside GEO's casts are ignored.
    local ally_cast = geo.party_ids[act.actor] == true;
    local is_geo_spell = ally_cast and (name ~= nil) and (name:sub(1, 4) == 'Geo-');
    local is_indi = ally_cast and (name ~= nil) and (name:sub(1, 5) == 'Indi-');
    local now = os.clock();

    -- Only Indi- casts and Geomancy interrupts read 'ours'; skip the lookup otherwise.
    local ours = (is_indi or (act.category == 8 and act.param == MAGIC_GEO_INTERRUPT))
        and act.actor == dur.self_id();

    -- Category 8 is the start of the cast. Widened Compass is sampled here
    -- because the bubble keeps whatever radius it was born with, even if the
    -- buff falls off a second later.
    if (act.category == 8) then
        if (is_geo_spell or is_indi) then
            geo.pending = caster_widened(act.actor);
            geo.pending_by = act.actor;
            geo.pending_at = now;
            if (is_indi and ours) then
                local tid = act.targets[1];
                if (tid ~= nil and tid ~= 0 and tid ~= act.actor) then
                    dur.mode, dur.land_id, dur.land_at = 'entrust', tid, nil;
                else
                    dur.mode = 'self';
                end
                dur.begin();
            end
        elseif (act.param == MAGIC_GEO_INTERRUPT) then
            if (geo.pending_by == act.actor) then
                geo.pending = nil;
                geo.pending_by = nil;
            end
            if (ours) then
                dur.until_at = nil;
            end
        end
        return;
    end

    local function committed_wide()
        local fresh = (now - geo.pending_at) < 8.0 and geo.pending_by == act.actor;
        local wide = (geo.pending ~= nil and fresh) and geo.pending or caster_widened(act.actor);
        geo.pending = nil;
        geo.pending_by = nil;
        return wide;
    end

    -- Anyone finishing a Geo- spell is the geomancer to watch.
    if (is_geo_spell) then
        geo.spell = name;
        local buff = colure_is_buff(name);
        geo.is_buff = (buff == true);
        geo.geo_id = act.actor;
        geo.element = spell_element(act.param);
        geo.wide_luopan = committed_wide();
    elseif (is_indi) then
        local tid = act.targets[1];
        local wide = committed_wide();
        local buff = (colure_is_buff(name) == true);

        -- A different target means Entrust; the bubble rides that ally or NPC.
        if (tid ~= nil and tid ~= 0 and tid ~= act.actor) then
            local tindex = index_of(tid);
            local e = {
                element = spell_element(act.param),
                wide = wide,
                at = now,
                buff = buff,
                npc = tindex ~= nil and bit.band(ent:GetSpawnFlags(tindex), 0x01) == 0,
            };
            geo.entrust[tid] = e;
            if (ours) then
                dur.mode = 'entrust';
                dur.land_id, dur.land_at = tid, dur.landed();
                e.exp = dur.land_at + dur.duration();
                dur.sample();
            end
        else
            geo.indi_id = act.actor;
            geo.indi_elem = spell_element(act.param);
            geo.wide_indi = wide;
            geo.indi_at = now;
            geo.indi_buff = buff;
            if (ours) then
                dur.mode = 'self';
                dur.self_at = dur.landed();
                dur.self_exp = dur.self_at + dur.duration();
                dur.sample();
            end
        end
    end

    if (geo.geo_id == nil) then return; end
    if (not TAG_CATEGORY[act.category]) then return; end

    if (act.actor == geo.geo_id) then
        if (act.category == 6 and LUOPAN_JA[act.param]) then
            geo.luopan = nil;
            geo.wide_luopan = false;
            geo.bubble_n = 0;
            return;
        end

        -- A debuff Geo- tags the mob it was cast on.
        if (is_geo_spell) then
            if (colure_is_buff(name) ~= true) then
                for i = 1, #act.targets do
                    local tindex = index_of(act.targets[i]);
                    if (tindex ~= nil and is_mob(ent, tindex)) then
                        tag_mob(act.targets[i]);
                    end
                end
            end
            return;
        end

        local is_cure = cfg.geo_cure and is_cure_name(name);

        -- The target list is every entity the action affected (XiPackets
        -- 0x028 trg_sum; one log line per entry), so Cura/Curaga splash is
        -- already in it: no radius guess needed.
        for i = 1, #act.targets do
            local tid = act.targets[i];
            if (is_cure and geo.party_ids[tid]) then
                tag_from_ally_hate(tid);
            else
                local tindex = index_of(tid);
                if (tindex ~= nil and is_mob(ent, tindex)) then
                    tag_mob(tid);
                end
            end
        end

        return;
    end

    -- A mob acting on the geomancer puts the geomancer on its hate list.
    for i = 1, #act.targets do
        if (act.targets[i] == geo.geo_id) then
            tag_mob(act.actor);
            return;
        end
    end
end

local function u32_le(data, pos)
    local a, b, c, d = data:byte(pos, pos + 3);
    if (d == nil) then return 0; end
    return a + b * 0x100 + c * 0x10000 + d * 0x1000000;
end

function M.packet_in(e)
    if (e.id == 0x08D) then
        -- jobpoint_t: u16 index:5 job_no:11, u16 next:10 level:6 (XiPackets).
        local d = e.data;   -- once
        for k = 0, 63 do
            local o = 5 + k * 4;
            local a1, a2, b1, b2 = d:byte(o, o + 3);
            if (b2 == nil) then break; end
            local a = a1 + a2 * 256;
            if (bit.band(a, 0x1F) == GEO_JP_INDI and bit.rshift(a, 5) == GEO_JOB) then
                local rank = bit.rshift(b1 + b2 * 256, 10);
                dur.jp = rank;
                if (cfg.geo_indi_jp ~= rank) then
                    cfg.geo_indi_jp = rank;
                    settings.save('ring');
                end
            end
        end
        return;
    end

    if (not cfg.geo) then return; end

    if (e.id == 0x028) then
        if (dupes.repeated(e)) then return; end
        local ok, act = pcall(action_view, e);
        if (ok and act ~= nil) then
            pcall(apply_action_tags, act);
        end
    elseif (e.id == 0x00E) then
        -- HP and status bytes are only meaningful when mask bit 0x04 is set.
        local d = e.data;   -- each e.data read copies the packet: once
        local mask = d:byte(11) or 0;
        if (bit.band(mask, 0x04) ~= 0) then
            local hpp = d:byte(31) or 0;
            local status = d:byte(32) or 0;
            if (hpp == 0 or status == 2 or status == 3) then
                untag_mob(u32_le(d, 5));
            end
        end
    elseif (e.id == 0x076) then
        geo.widened = { };
        geo.colure = { };
        local d = e.data;   -- once (was read 65 times a member)
        for k = 0, 4 do
            local pid = u32_le(d, k * 48 + 5);
            if (pid ~= 0) then
                local widened, colure = false, false;
                for n = 1, 32 do
                    local low = d:byte(k * 48 + 5 + 16 + n - 1) or 0;
                    local high = d:byte(k * 48 + 5 + 8 + math.floor((n - 1) / 4)) or 0;
                    local id = low + 256 * (math.floor(high / 4 ^ ((n - 1) % 4)) % 4);
                    if (id == BUFF_WIDENED) then widened = true; end
                    if (id == BUFF_COLURE) then colure = true; end
                end
                geo.widened[pid] = widened;
                geo.colure[pid] = colure;
            end
        end
    elseif (e.id == 0x00A) then
        geo.tagged = { };
        geo.hate = { };
        geo.missing = { };
        geo.dying = { };
        geo.id_index = { };
        geo.id_miss = { };
        geo.id_miss_n = 0;
        geo.entrust = { };
        geo.count = 0;
        geo.bubble_n = 0;
        geo.luopan = nil;
        geo.indi_id = nil;
        geo.wide_luopan = false;
        geo.wide_indi = false;
        geo.pending = nil;
        geo.pending_by = nil;
        geo.indi_buff = false;
        geo.colure = { };
        dur.clear();
    end
end

function M.packet_out(e)
    if (not cfg.geo) then return; end

    if (e.id == 0x050) then
        dur.equip(e.data:byte(5, 7));
        dur.sample();
    elseif (e.id == 0x051) then
        local d = e.data;   -- once
        local n = math.min(d:byte(5) or 0, 16);
        for i = 0, n - 1 do
            local o = 9 + i * 4;
            dur.equip(d:byte(o, o + 2));
        end
        dur.sample();
    end
end

--------------------------------------------------------------------------------
-- Visibility
--------------------------------------------------------------------------------
local ui_memo = { name = nil, blocked = false };

-- Hidden interface, the map, or the expanded chat log (both take focus as menus).
local function ui_blocks_rings()
    if (ui.hidden()) then return true; end

    local name = ui.menu();
    if (name == '') then return false; end

    -- Same menu as last frame: reuse the verdict.
    if (name == ui_memo.name) then return ui_memo.blocked; end

    local low = name:lower();
    -- (not the small Say / Tell / Party list, 'chatctrl', which also opens as you type: the dev's shot of 12-28, plates and cursor gone with it)
    local blocked = low:find('chatctrl', 1, true) == nil and (low:find('map', 1, true) ~= nil
        or low:find('log', 1, true) ~= nil
        or low:find('chat', 1, true) ~= nil);

    ui_memo.name, ui_memo.blocked = name, blocked;
    return blocked;
end

----------------------------------------------------------------------------------------------------
-- Target cursor: a rounded, down-pointing gem over the target's head (light border, dark ring, lit facets, soft edges),
-- in a MeebUI palette colour (or white) that follows the colour preset. While you sub-target, the first target keeps
-- one in the sub colour, raised 10 px; item / <stnpc> / <stpc> picks (sub-target flags 512, 18, 525) take the sub
-- colour too. Drawn in this pass after the rings, without the depth test, from shapes built once. Placement as in the
-- customtarget addon (Jyouya): the head is skeleton bone 2 (where the game puts the name); doors and other objects
-- (type 3) use their own position, 8 px higher. Rebuilt here: no customtarget code or images.
----------------------------------------------------------------------------------------------------
M.CURSOR_COLORS = { 'white', 'kind', 'hp_full', 'hp_50', 'hp_0', 'mp', 'tp', 'tp_rdy', 'tp_max', 'spell', 'item',
    'hit', 'crit', 'ws', 'heal', 'counter', 'r3' };
M.CURSOR_STYLES = { 'gem', 'flat', 'hollow', 'crystal' };
local CUR_W, CUR_H = 30, 20;    -- the box at size 1 (customtarget's cursor)
local CUR_R      = 4.5;         -- corner radius of the outer edge
local CUR_BORDER = 1.8;         -- light border, then a dark ring, then the core (px at size 1)
local CUR_RING   = 2.5;
local CUR_SEGS   = 4;           -- arc steps per corner
local CUR_FRINGE = 1.0;         -- screen px each edge fades out over (smooth edges at any size)
local CUR_RAISE  = 10;          -- px: your held target's cursor while sub-targeting
local CUR_FLOAT, CUR_FLOAT_SECS = 2.5, 1.6; -- Float: px it drifts up, seconds per drift
local CUR_WHITE  = { 245, 245, 245 };
-- The skeleton: the triangle (top left, top right, bottom point) that, grown by CUR_R, fills the box exactly.
local CUR_V = { { CUR_R, CUR_R }, { CUR_W - CUR_R, CUR_R }, { CUR_W / 2, CUR_H - CUR_R } };
-- Core shading: per facet (edges top, right, left), its two corners and the lift (+ toward white, - toward black)
-- at the centre and at each corner. Gem: facets lit from the top left. Flat: one smooth gradient.
local CUR_FACETS = {
    gem  = { { 1, 2, 0.45, 0.30, 0.05 }, { 2, 3, 0.20, -0.15, -0.45 }, { 3, 1, 0.45, -0.30, 0.30 } },
    flat = { { 1, 2, 0.05, 0.15, 0.15 }, { 2, 3, 0.05, 0.15, -0.20 }, { 3, 1, 0.05, -0.20, 0.15 } },
};
-- Hollow: a colour band with dark edges, see-through inside (insets from the outer edge, px at size 1).
local HOL_OUT, HOL_IN, HOL_END = 0.9, 3.6, 4.5;
-- Crystal: an eight-faced crystal (a square bipyramid) seen side on, turning about its upright axis (Spin).
local cur = nil;                -- the triangle styles' shapes at size 1, built once (cursor_shapes)

-- The outline d px inside a rounded convex shape (the skeleton V grown by R), in box px: V grown by R - d, or past
-- that, V inset (sharp). Returns its points { x, y, outward normal x, y }, its sharp polygon, its edge normal angles
-- and the skeleton's centre (a triangle's incentre).
local function cursor_outline(V, R, d)
    local n = #V;
    local ox, oy = 0, 0;
    if (n == 3) then
        local la = math.sqrt((V[2][1] - V[3][1]) ^ 2 + (V[2][2] - V[3][2]) ^ 2); -- sides opposite each corner
        local lb = math.sqrt((V[3][1] - V[1][1]) ^ 2 + (V[3][2] - V[1][2]) ^ 2);
        local lc = math.sqrt((V[1][1] - V[2][1]) ^ 2 + (V[1][2] - V[2][2]) ^ 2);
        local per = la + lb + lc;
        ox = (la * V[1][1] + lb * V[2][1] + lc * V[3][1]) / per;
        oy = (la * V[1][2] + lb * V[2][2] + lc * V[3][2]) / per;
    else
        for i = 1, n do ox, oy = ox + V[i][1] / n, oy + V[i][2] / n; end
    end
    local N = { }; -- N[i]: the outward normal angle of edge V[i] -> V[i + 1]
    for i = 1, n do
        local a, b = V[i], V[i % n + 1];
        local nx, ny = b[2] - a[2], -(b[1] - a[1]);
        if (nx * ((a[1] + b[1]) / 2 - ox) + ny * ((a[2] + b[2]) / 2 - oy) < 0) then nx, ny = -nx, -ny; end
        N[i] = math.atan2(ny, nx);
    end
    local rad, inset = R - d, 0;
    if (rad < 0) then rad, inset = 0, d - R; end
    local T, pts = { }, { };
    for i = 1, n do
        local a1, a2 = N[(i - 2) % n + 1], N[i]; -- incoming edge, outgoing edge
        local ux, uy, vx, vy = math.cos(a1), math.sin(a1), math.cos(a2), math.sin(a2);
        local m = inset / (1 + ux * vx + uy * vy); -- both edges moved in: the mitre point
        T[i] = { V[i][1] - (ux + vx) * m, V[i][2] - (uy + vy) * m };
        local da = a2 - a1;
        if (da > math.pi) then da = da - 2 * math.pi; elseif (da < -math.pi) then da = da + 2 * math.pi; end
        for st = 0, CUR_SEGS do
            local t = a1 + da * st / CUR_SEGS;
            local nx, ny = math.cos(t), math.sin(t);
            pts[#pts + 1] = { T[i][1] + rad * nx, T[i][2] + rad * ny, nx, ny };
        end
    end
    return pts, T, N, ox, oy;
end

local function cursor_shapes()
    local function at(d) return (cursor_outline(CUR_V, CUR_R, d)); end
    local border, _, _, ox, oy = cursor_outline(CUR_V, CUR_R, 0);
    local _, corners, normals = cursor_outline(CUR_V, CUR_R, CUR_BORDER + CUR_RING);
    return { border = border, ring = at(CUR_BORDER), corners = corners, normals = normals, ox = ox, oy = oy,
        hol = { border, at(HOL_OUT), at(HOL_IN), at(HOL_END) } };
end

-- The palette colour (or white) lifted toward white (t > 0) or darkened toward black (t < 0), as argb.
local function cursor_tint(c, t, alpha)
    -- lift and darken without branches (each is 0 on the other side, which leaves r, g, b exactly as they are):
    -- the if / elseif got side traces that aborted (JIT error 34: MeebUI's old perf timer)
    local lift, dark = math.max(t, 0), 1 + math.min(t, 0);
    local r, g, b = c[1], c[2], c[3];
    r, g, b = (r + (255 - r) * lift) * dark, (g + (255 - g) * lift) * dark, (b + (255 - b) * lift) * dark;
    return theme.argb(math.floor(r + 0.5), math.floor(g + 0.5), math.floor(b + 0.5), alpha);
end

-- Target kind: the ring colours (mobs, players, NPCs) as rgb.
local function argb_rgb(v)
    return { bit.band(bit.rshift(v, 16), 0xFF), bit.band(bit.rshift(v, 8), 0xFF), bit.band(v, 0xFF) };
end
local CUR_KIND = { [COLOR_MOB] = argb_rgb(COLOR_MOB), [COLOR_PC] = argb_rgb(COLOR_PC),
    [COLOR_NPC] = argb_rgb(COLOR_NPC) };

-- Bone 2's offset from the model root (the head), read through the actor's skeleton; nil when unreadable.
local function head_offset(ent, index)
    local rd = ashita.memory.read_uint32;
    local p = rd(ent:GetActorPointer(index) + 0x6B8);
    if (p == 0) then return nil; end
    p = rd(p + 0x0C);
    if (p == 0) then return nil; end
    p = rd(p);
    if (p == 0) then return nil; end
    local bones = ashita.memory.read_uint16(p + 0x32);
    if (bones == 0 or bones > 1024) then return nil; end
    local g = p + 0x30 + 0x04 + 0x1E * bones + 0x04 + 2 * 0x1A + 0x0E; -- bone 2: its offset from the model root
    local f = ashita.memory.read_float;
    local dx, dh, dz = f(g), f(g + 0x04), f(g + 0x08);
    if (dx ~= dx or dh ~= dh or dz ~= dz) then return nil; end
    if (math.abs(dx) > 20 or math.abs(dz) > 20 or math.abs(dh) > 40) then return nil; end
    return dx, dh, dz;
end

-- The head point (x, height, z) and extra px above it, or nil. Doors and other objects (type 3): their own position;
-- an unrendered player (render flags 0): where last seen; anything else unrendered: none (no skeleton read).
local function cursor_anchor(ent, index)
    if (index >= MAX_INDEX) then return nil; end
    local etype = ent:GetType(index);
    local x, h, z;
    if (etype == 3) then
        x, h, z = ent:GetLocalPositionX(index), ent:GetLocalPositionZ(index), ent:GetLocalPositionY(index);
    elseif (not is_rendered(ent, index)) then
        if (etype == 0 and ent:GetRenderFlags0(index) == 0) then
            x, h, z = ent:GetLastPositionX(index), ent:GetLastPositionZ(index), ent:GetLastPositionY(index);
        elseif (etype ~= 0) then
            -- an NPC or object the game doesn't draw as an actor but lets you target (dev 12-20: Mog House
            -- 'Door: Back to Town' had no cursor, and the game's own arrow is hidden with its target frame): its
            -- own position, as doors (type 3). Only the held target / sub-target gets here, so nothing stale shows.
            x, h, z = ent:GetLocalPositionX(index), ent:GetLocalPositionZ(index), ent:GetLocalPositionY(index);
            if (x ~= x or h ~= h or z ~= z or (x == 0 and h == 0 and z == 0)) then return nil; end
            return x, h, z, 8;
        else
            return nil;
        end
    end
    if (x ~= nil) then
        if (x ~= x or h ~= h or z ~= z) then return nil; end
        return x, h, z, (etype == 3) and 8 or 0;
    end
    x, h, z = ring_position(ent, index);
    if (x == nil) then return nil; end
    crumb.sub('rings: cursor (skeleton read)');
    local dx, dh, dz = head_offset(ent, index);
    crumb.back();
    if (dx == nil) then return nil; end
    return x + dx, h + dh, z + dz, 0;
end

-- 'sol: received nil for self' twice from ent:GetType at the top of cursor_anchor, while the same entity manager
-- object answered just before (GetStatus in render) and just after (the skipped-frame note: index 45, same object
-- ok, fresh object ok): a fault inside that one call, not a bad object or target. These run every frame, so LuaJIT
-- compiles them; keep them interpreted to test whether the fault goes with the compiler (jit.off: no trace starts in
-- them and a caller's trace aborts on entering them, LuaJIT lj_record.c rec_func_setup).
if (jit ~= nil and jit.off ~= nil) then
    jit.off(head_offset);
    jit.off(cursor_anchor);
end

-- For modules/plates.lua: the same head point on screen. head_begin() reads the camera, once a frame: the viewport's
-- width and height, or nil. head_at(ent, index): x, y in that viewport and the depth in yalms, or nil (behind the
-- camera). cursor_h(): how high the target cursor stands over the point, 0 when off.
function M.head_begin()
    if (not update_matrices()) then return nil; end
    return tr.vw, tr.vh;
end
-- How big it is (both read only): size_of(ent, index): the height of the box the game keeps round the model now, its
-- width, and that box's height in the model's own data idle and fighting (yalms; nil what doesn't look right).
-- The box: four top corners at actor + 0x958, 16 bytes apart (x, height, z). The model's own data: where head_offset
-- reads its point, after the last point. Box now / box of the model = how big this one is next to its model.
function M.size_of(ent, index)
    local a = ent:GetActorPointer(index);
    if (a == nil or a == 0) then return nil; end
    local f, u16, u32 = ashita.memory.read_float, ashita.memory.read_uint16, ashita.memory.read_uint32;
    local feet, top, cx, cz = f(a + OFF_POS + 4), 0, 0, 0;
    for c = 0, 3 do
        local o = a + 0x958 + c * 16;
        top, cx, cz = top + f(o + 4) / 4, cx + f(o) / 4, cz + f(o + 8) / 4;
    end
    local h, w = feet - top, 0;
    if (not (h > 0.2 and h < 40)) then return nil; end
    for c = 0, 3 do
        local o = a + 0x958 + c * 16;
        w = w + math.sqrt((f(o) - cx) ^ 2 + (f(o + 8) - cz) ^ 2) / 4;
    end
    w = w * 1.414;   -- corner to middle -> side
    if (not (w > 0.2 and w < 40)) then w = nil; end
    local p = u32(a + 0x6B8);
    if (p ~= 0) then p = u32(p + 0x0C); end
    if (p ~= 0) then p = u32(p); end
    if (p == 0) then return h, w; end
    local bones = u16(p + 0x32);
    if (bones == 0 or bones > 1024) then return h, w; end
    local points = p + 0x30 + 0x04 + 0x1E * bones;
    local n = u16(points);
    if (n < 3 or n > 1024) then return h, w; end
    local box = points + 0x04 + 0x1A * n;
    local idle, fight = -f(box), -f(box + 24);
    if (not (idle > 0.2 and idle < 60)) then idle = nil; end
    if (not (fight > 0.2 and fight < 60)) then fight = nil; end
    return h, w, idle, fight;
end
-- How high the game holds somebody's name: the skeleton's point 2 times the model's own scale (a player's body size is in it), and higher for who
-- rides or sits on a chair. person(ent, index): that scale; how high the head reaches, for the playable races' skeletons (nil: a costume, a pet, a
-- mob; and then the height of the skeleton's box); how much higher the seat has it (all in yalms, scaled). Read only.
-- From the client's own code as others wrote it up (XIClient ModelInstance.cpp GetLocatorWorldPosition, SkeletalMeshActor.cpp GetElem, KzCibCollect;
-- kuluu-ffxi's notes of 2026-10-05): the model is at actor + 0x674, its scale at + 0x24 (the height last), its first part at + 0x44 (0x6B8, as
-- above). Point 12: as high as the model is. Names / heads: Hume 2.0 / 1.81 and 1.68, Mithra 2.0 / 1.68, Elvaan 2.4 / 2.09 and 1.97, Tarutaru 1.3 /
-- 1.00, Galka 2.6 / 2.30; the box is a little higher (hair, ears, helmets): the head's end is taken halfway
do
local PERSON = { [2.0] = true, [2.4] = true, [2.6] = true, [1.3] = true };
local SEAT_1D = { [0] = 0, 0.5, 0.5, 0.5, 1.1, -0.7, -0.7, 0.5, 0.05 };       -- (mounts 0x1D and 0x25: by race; down is plus, as there)
local SEAT_25 = { [0] = 0, 0.4, 0.4, 0.4, 0.4, -0.8, -0.8, 0.4, 0.4 };
function M.person(ent, index)
    local a = ent:GetActorPointer(index);
    if (a == nil or a == 0) then return nil; end
    local f, u16, u32, u8 = ashita.memory.read_float, ashita.memory.read_uint16, ashita.memory.read_uint32, ashita.memory.read_uint8;
    local s = f(a + 0x6A0);
    if (not (s > 0.2 and s < 6)) then s = 1; end
    local seat, status = 0, ent:GetStatus(index);
    if (status == 5) then seat = 1.3;
    elseif (status >= 63 and status <= 83) then seat = 0.5;
    elseif (status == 85) then
        local race, mount = ent:GetRace(index) or 0, u32(a + 0x768);
        if (race < 0 or race > 8) then race = 0; end
        local way = (mount ~= 0) and u8(mount + 0x878 + 0x1C + math.max(0, race - 1)) or 0;
        seat = 1.3;
        if (way ~= 0 and way ~= 6 and way ~= 0xFF) then
            local id = ent:GetMountId(index);
            seat = (id == 0x1D) and -SEAT_1D[race] or (id == 0x25) and -SEAT_25[race] or 0.5;
        end
    end
    local p = u32(a + 0x6B8);
    if (p ~= 0) then p = u32(p + 0x0C); end
    if (p ~= 0) then p = u32(p); end
    if (p == 0) then return s, nil, seat * s, nil; end
    local bones = u16(p + 0x32);
    if (bones == 0 or bones > 1024) then return s, nil, seat * s, nil; end
    local points = p + 0x30 + 0x04 + 0x1E * bones;
    local n = u16(points);
    if (n < 13 or n > 1024) then return s, nil, seat * s, nil; end
    local name, own, box = -f(points + 0x04 + 2 * 0x1A + 0x12), -f(points + 0x04 + 12 * 0x1A + 0x12), -f(points + 0x04 + 0x1A * n);
    if (not (box > 0.2 and box < 60)) then box = nil; end
    if (u16(points + 0x04 + 12 * 0x1A) ~= 0 or not PERSON[math.floor(name * 100 + 0.5) / 100] or not (own > name * 0.7 and own < name)) then return s, nil, seat * s, box and box * s; end
    if (box ~= nil and box > own and box < name) then own = (own + box) / 2; end
    return s, own * s, seat * s, box and box * s;
end
end
-- grown: the head point's height times this (1: as the target cursor has it); seat: so many yalms higher. Fourth result: px a yalm takes there.
function M.head_at(ent, index, grown, seat)
    if (not is_rendered(ent, index)) then return nil; end   -- (no actor: nothing to read)
    local x, h, z = ring_position(ent, index);
    if (x == nil) then return nil; end
    local dx, dh, dz = head_offset(ent, index);
    if (dx == nil) then return nil; end
    grown = grown or 1;
    local sx, sy, _, rhw = project(x + dx * grown, h + dh * grown - (seat or 0), z + dz * grown);
    if (sx == nil) then return nil; end
    return sx - tr.vx, sy - tr.vy, 1 / (rhw * (tr.persp and tr.pk or 1)), math.abs(DV.mp[5]) * tr.vh * 0.5 * rhw;
end
-- where its feet and the point tall yalms over them are: x, y, x, y (px; nil: behind the camera or far off the screen)
function M.body_at(ent, index, tall)
    if (not is_rendered(ent, index)) then return nil; end
    local x, h, z = ring_position(ent, index);
    if (x == nil) then return nil; end
    local x1, y1 = project(x, h, z);
    local x2, y2 = project(x, h - tall, z);
    return x1 and x1 - tr.vx, y1 and y1 - tr.vy, x2 and x2 - tr.vx, y2 and y2 - tr.vy;
end
-- y of the point tall yalms over its feet, or nil
function M.top_at(ent, index, tall)
    if (not is_rendered(ent, index)) then return nil; end
    local x, h, z = ring_position(ent, index);
    if (x == nil) then return nil; end
    local _, sy = project(x, h - tall, z);
    return sy and (sy - tr.vy) or nil;
end
-- cursor_room(index, px): the cursor over that entity stands px higher (a plate under it); nil: none.
local room_i, room_px = nil, 0;
function M.cursor_room(index, px) room_i, room_px = index, math.max(0, px or 0); end
function M.cursor_up(index) return (index == room_i) and room_px or 0; end
-- cursor_hide(index, which): no cursor over that entity while this is called each frame (its nameplate has its own mark); which: 1 your
-- target, 2 the one you are picking. cursor_rgb(sub, index): its colour, { r, g, b }; one that goes by who it is: with their index, else nil
local hide_i, hide_at = { 0, 0 }, { -1, -1 };
function M.cursor_hide(index, which) hide_i[which], hide_at[which] = index, os.clock(); end
function M.cursor_hidden(index) local t = os.clock(); return (index == hide_i[1] and t - hide_at[1] < 0.1) or (index == hide_i[2] and t - hide_at[2] < 0.1); end
function M.cursor_rgb(sub, index)
    local key = sub and cfg.cursor_sub or cfg.cursor_color;
    if (key == 'kind' and (index or 0) ~= 0) then return CUR_KIND[faction_color(AshitaCore:GetMemoryManager():GetEntity(), index)]; end
    return theme.P[key];
end
function M.cursor_h() return (cfg.cursor ~= false) and (CUR_H * 1.5 * (cfg.cursor_size or 1.0) + 4) or 0; end
if (jit ~= nil and jit.off ~= nil) then jit.off(M.size_of); jit.off(M.head_at); jit.off(M.person); end
M.ui_blocks = ui_blocks_rings;

-- Drawing in box px: bx, by the box's top left on screen, s the size.
local CUI = { };   -- dl: an ImGui draw list the cursor goes to instead (M.cursor_ui)
local function cursor_fan(pts, cx, cy, bx, by, s, color) -- filled, from a centre point
    local n = #pts;
    if (CUI.dl ~= nil) then CUI.fan(pts, n, bx, by, s, color); return; end
    for i = 1, n do
        local a, b = pts[i], pts[i % n + 1];
        room();
        vert(cx, cy, 0.0, 1.0, color);
        vert(bx + a[1] * s, by + a[2] * s, 0.0, 1.0, color);
        vert(bx + b[1] * s, by + b[2] * s, 0.0, 1.0, color);
    end
end

local function cursor_band(outer, inner, bx, by, s, color) -- between two outlines (same point count)
    local n = #outer;
    for i = 1, n do
        local a, b, p, q = outer[i], outer[i % n + 1], inner[i], inner[i % n + 1];
        local ax, ay, qbx, qby = bx + a[1] * s, by + a[2] * s, bx + b[1] * s, by + b[2] * s;
        local px, py, qx, qy = bx + p[1] * s, by + p[2] * s, bx + q[1] * s, by + q[2] * s;
        room();
        vert(ax, ay, 0.0, 1.0, color);
        vert(qbx, qby, 0.0, 1.0, color);
        vert(qx, qy, 0.0, 1.0, color);
        vert(ax, ay, 0.0, 1.0, color);
        vert(qx, qy, 0.0, 1.0, color);
        vert(px, py, 0.0, 1.0, color);
    end
end

local function cursor_fringe(pts, bx, by, s, color, dir) -- fades to clear over CUR_FRINGE px, out (1) or in (-1)
    if (CUI.dl ~= nil) then return; end   -- (ImGui smooths its own edges)
    local clear = bit.band(color, 0x00FFFFFF);
    local f = CUR_FRINGE * dir;
    local n = #pts;
    for i = 1, n do
        local a, b = pts[i], pts[i % n + 1];
        local ax, ay, qx, qy = bx + a[1] * s, by + a[2] * s, bx + b[1] * s, by + b[2] * s;
        room();
        vert(ax, ay, 0.0, 1.0, color);
        vert(qx, qy, 0.0, 1.0, color);
        vert(qx + b[3] * f, qy + b[4] * f, 0.0, 1.0, clear);
        vert(ax, ay, 0.0, 1.0, color);
        vert(qx + b[3] * f, qy + b[4] * f, 0.0, 1.0, clear);
        vert(ax + a[3] * f, ay + a[4] * f, 0.0, 1.0, clear);
    end
end

-- Gem / flat: light border, dark ring, a core of three facets meeting at the incentre (each edge fading into the ring).
local function draw_gem(bx, by, s, c, facets)
    local cx, cy = bx + cur.ox * s, by + cur.oy * s;
    local border, ring = cursor_tint(c, 0.25, 0xFF), cursor_tint(c, -0.85, 0xFF);
    cursor_fan(cur.border, cx, cy, bx, by, s, border);
    cursor_fringe(cur.border, bx, by, s, border, 1);
    cursor_fan(cur.ring, cx, cy, bx, by, s, ring);
    cursor_fringe(cur.ring, bx, by, s, ring, 1);
    local K, N = cur.corners, cur.normals;
    for _, f in ipairs(facets) do
        local a, b = K[f[1]], K[f[2]];
        local ax, ay, qx, qy = bx + a[1] * s, by + a[2] * s, bx + b[1] * s, by + b[2] * s;
        local co, ca, cb = cursor_tint(c, f[3], 0xFF), cursor_tint(c, f[4], 0xFF), cursor_tint(c, f[5], 0xFF);
        local nx, ny = math.cos(N[f[1]]) * CUR_FRINGE, math.sin(N[f[1]]) * CUR_FRINGE;
        room();
        vert(cx, cy, 0.0, 1.0, co);
        vert(ax, ay, 0.0, 1.0, ca);
        vert(qx, qy, 0.0, 1.0, cb);
        room();
        vert(ax, ay, 0.0, 1.0, ca);
        vert(qx, qy, 0.0, 1.0, cb);
        vert(qx + nx, qy + ny, 0.0, 1.0, bit.band(cb, 0x00FFFFFF));
        vert(ax, ay, 0.0, 1.0, ca);
        vert(qx + nx, qy + ny, 0.0, 1.0, bit.band(cb, 0x00FFFFFF));
        vert(ax + nx, ay + ny, 0.0, 1.0, bit.band(ca, 0x00FFFFFF));
    end
end

-- Hollow: dark edge, colour band, dark edge, nothing inside.
local function draw_hollow(bx, by, s, c)
    local L = cur.hol;
    local dark, band = cursor_tint(c, -0.85, 0xFF), cursor_tint(c, 0.10, 0xFF);
    cursor_band(L[1], L[2], bx, by, s, dark);
    cursor_fringe(L[1], bx, by, s, dark, 1);
    cursor_band(L[2], L[3], bx, by, s, band);
    cursor_band(L[3], L[4], bx, by, s, dark);
    cursor_fringe(L[4], bx, by, s, dark, -1);
end

-- Crystal: a six-sided bipyramid turning on its upright axis, seen a little from above. The faces turned toward you
-- are lit from the top left, a light line round its equator, a glint where the light catches the top, over a dark
-- outline of its silhouette with soft edges. (One table: the main chunk is near Lua's 200 locals.)
local CRY = {
    N = 6, A = 9.0, UP = 9.0, DOWN = 17.0,      -- sides, equator radius, apexes above / below (px at size 1)
    TILT = 0.32,                                -- radians looked down onto it
    EDGE = 1.4,                                 -- dark outline
    GIRDLE = 0.35,                              -- half the equator line's width
    GLINT = 2.6,                                -- the glint's reach
    TURN = 8.0,                                 -- seconds per turn
    ANGLE = 0.35,                               -- radians, when still
    LIGHT = { -0.45, -0.65, 0.61 },             -- toward the light: left, up, toward you (unit)
    -- reused each frame: P[i] = { x, y, depth } in box px (1 the top apex, 2..N+1 the equator, N+2 the bottom
    -- apex); H the outline (CRY.hull); ord, T the hull's work lists
    P = { }, H = { }, ord = { }, T = { },
};
CRY.CT, CRY.ST = math.cos(CRY.TILT), math.sin(CRY.TILT);
CRY.W = 2 * (CRY.A + CRY.EDGE);
CRY.H_ = (CRY.UP + CRY.DOWN) * CRY.CT + 2 * CRY.EDGE;
CRY.O = { CRY.A + CRY.EDGE, CRY.EDGE + CRY.UP * CRY.CT };   -- its centre in the box
for i = 1, CRY.N + 2 do CRY.P[i] = { 0, 0, 0 }; end

function CRY.point(i, x, y, z) -- turned already; tilted here, placed in the box
    local p = CRY.P[i];
    p[1], p[2], p[3] = CRY.A + CRY.EDGE + x, CRY.EDGE + CRY.UP * CRY.CT + y * CRY.CT + z * CRY.ST, z * CRY.CT - y * CRY.ST;
end

function CRY.cross(o, a, b) return (a[1] - o[1]) * (b[2] - o[2]) - (a[2] - o[2]) * (b[1] - o[1]); end
function CRY.less(a, b) return (a[1] < b[1]) or (a[1] == b[1] and a[2] < b[2]); end

-- The outline: the convex hull of P (monotone chain) grown by the outline, each corner with its outward normal
-- (corners mitred, a sharp one capped). Returns the corner count and the hull's centre.
function CRY.hull()
    local P, ord, T, H, n = CRY.P, CRY.ord, CRY.T, CRY.H, CRY.N + 2;
    for i = 1, n do ord[i] = P[i]; end
    table.sort(ord, CRY.less);
    local k = 0;
    for i = 1, n do
        while (k >= 2 and CRY.cross(T[k - 1], T[k], ord[i]) <= 0) do k = k - 1; end
        k = k + 1; T[k] = ord[i];
    end
    local lo = k + 1;
    for i = n - 1, 1, -1 do
        while (k >= lo and CRY.cross(T[k - 1], T[k], ord[i]) <= 0) do k = k - 1; end
        k = k + 1; T[k] = ord[i];
    end
    k = k - 1; -- (the last is the first again)
    local cx, cy = 0, 0;
    for i = 1, k do cx, cy = cx + T[i][1] / k, cy + T[i][2] / k; end
    -- The hull's winding gives every edge's outward side, so the flip is picked once here: a branch inside
    -- the loop got a side trace that aborted (JIT error 34, register coalescing too complex).
    local sg = 1;
    if (k >= 2) then
        local a, b = T[k], T[1];
        if ((b[2] - a[2]) * (b[1] - cx) - (b[1] - a[1]) * (b[2] - cy) < 0) then sg = -1; end
    end
    for i = 1, k do
        local a, b, c = T[(i - 2) % k + 1], T[i], T[i % k + 1];
        local e1x, e1y, e2x, e2y = b[1] - a[1], b[2] - a[2], c[1] - b[1], c[2] - b[2];
        local l1, l2 = math.sqrt(e1x * e1x + e1y * e1y), math.sqrt(e2x * e2x + e2y * e2y);
        local n1x, n1y, n2x, n2y = sg * e1y / l1, -sg * e1x / l1, sg * e2y / l2, -sg * e2x / l2;
        local mx, my = n1x + n2x, n1y + n2y;
        local ml = math.sqrt(mx * mx + my * my);
        local d = math.min(2.5, 2 / ml) * CRY.EDGE; -- mitre length (EDGE / cos of half the turn), capped
        local h = H[i];
        if (h == nil) then h = { }; H[i] = h; end
        h[1], h[2], h[3], h[4] = b[1] + mx / ml * d, b[2] + my / ml * d, mx / ml, my / ml;
    end
    for i = k + 1, #H do H[i] = nil; end
    return k, cx, cy;
end

local function draw_crystal(bx, by, s, c, ang)
    local P = CRY.P;
    CRY.point(1, 0, -CRY.UP, 0);
    for k = 1, CRY.N do
        local p = ang + (k - 1) * 2 * math.pi / CRY.N;
        CRY.point(k + 1, CRY.A * math.sin(p), 0, CRY.A * math.cos(p)); -- across, down, toward you
    end
    CRY.point(CRY.N + 2, 0, CRY.DOWN, 0);
    local _, cx, cy = CRY.hull();
    local dark = cursor_tint(c, -0.85, 0xFF);
    cursor_fan(CRY.H, bx + cx * s, by + cy * s, bx, by, s, dark);
    cursor_fringe(CRY.H, bx, by, s, dark, 1);
    -- faces: the top ring (apex 1) and the bottom ring (apex N + 2)
    local L = CRY.LIGHT;
    local o = CRY.O; -- outward: away from the centre
    for half = 0, 1 do
        local ap = P[(half == 0) and 1 or (CRY.N + 2)];
        local up = (half == 0) and 0.08 or 0;
        -- The equator points go round the axis in order (an affine turn and tilt keep that), so every face of a
        -- half winds the same way: its outward flip is picked once from face 1. Picked per face, the branch got a
        -- side trace that aborted (JIT error 34, NYI: register coalescing too complex: MeebUI's old perf timer).
        local sg = 1;
        do
            local p, q = P[2], P[3];
            local ux, uy, uz = p[1] - ap[1], p[2] - ap[2], p[3] - ap[3];
            local vx, vy, vz = q[1] - ap[1], q[2] - ap[2], q[3] - ap[3];
            local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx;
            if (nx * (ap[1] + p[1] + q[1] - 3 * o[1]) + ny * (ap[2] + p[2] + q[2] - 3 * o[2]) + nz * (ap[3] + p[3] + q[3]) < 0) then
                sg = -1;
            end
        end
        for k = 1, CRY.N do
            local p, q = P[k + 1], P[k % CRY.N + 2];
            local ux, uy, uz = p[1] - ap[1], p[2] - ap[2], p[3] - ap[3];
            local vx, vy, vz = q[1] - ap[1], q[2] - ap[2], q[3] - ap[3];
            local nx, ny, nz = sg * (uy * vz - uz * vy), sg * (uz * vx - ux * vz), sg * (ux * vy - uy * vx);
            if (nz > 0) then -- facing you
                local lit = (nx * L[1] + ny * L[2] + nz * L[3]) / math.sqrt(nx * nx + ny * ny + nz * nz);
                local t = math.max(-0.6, math.min(0.65, 0.75 * lit - 0.05 + up));
                local col = cursor_tint(c, t, 0xFF);
                room();
                vert(bx + ap[1] * s, by + ap[2] * s, 0.0, 1.0, col);
                vert(bx + p[1] * s, by + p[2] * s, 0.0, 1.0, col);
                vert(bx + q[1] * s, by + q[2] * s, 0.0, 1.0, col);
                if (half == 0) then
                    -- the girdle: a light line on the equator's front edges
                    local gc = cursor_tint(c, 0.6, 0xC0);
                    local w = CRY.GIRDLE * s;
                    local ax, ay, qx, qy = bx + p[1] * s, by + p[2] * s, bx + q[1] * s, by + q[2] * s;
                    room();
                    vert(ax, ay - w, 0.0, 1.0, gc);
                    vert(qx, qy - w, 0.0, 1.0, gc);
                    vert(qx, qy + w, 0.0, 1.0, gc);
                    vert(ax, ay - w, 0.0, 1.0, gc);
                    vert(qx, qy + w, 0.0, 1.0, gc);
                    vert(ax, ay + w, 0.0, 1.0, gc);
                end
            end
        end
    end
    -- a glint where the light catches the top (it stays put while the crystal turns): a small four-point star
    do
        local x, y, r = bx + (CRY.O[1] - CRY.A * 0.38) * s, by + (CRY.EDGE + CRY.UP * CRY.CT * 0.5) * s, CRY.GLINT * s;
        local w, clear = 0xF0FFFFFF, 0x00FFFFFF;
        local k = r * 0.28;
        room();
        vert(x, y - r, 0.0, 1.0, clear); vert(x + k, y, 0.0, 1.0, w); vert(x - k, y, 0.0, 1.0, w);
        vert(x, y + r, 0.0, 1.0, clear); vert(x - k, y, 0.0, 1.0, w); vert(x + k, y, 0.0, 1.0, w);
        vert(x - r, y, 0.0, 1.0, clear); vert(x, y - k, 0.0, 1.0, w); vert(x, y + k, 0.0, 1.0, w);
        vert(x + r, y, 0.0, 1.0, clear); vert(x, y + k, 0.0, 1.0, w); vert(x, y - k, 0.0, 1.0, w);
    end
end
-- Runs once a frame (12 faces): interpreted. Its per-face 'facing you' test got a side trace that aborted (JIT
-- error 34, ~240 per 20 s in MeebUI's old perf timer); jit.off: no trace starts in it (as head_offset, cursor_anchor).
if (jit ~= nil and jit.off ~= nil) then jit.off(draw_crystal); end

-- The same cursor on an ImGui draw list, for a target that has a nameplate: it stands right on the plate, over all plates (the plates are ImGui,
-- which is drawn after this pass, so the one over the head lay under them). cx: its middle, foot: where it ends; which: 1 your target,
-- 2 the one you are picking. The same shapes and colours: filled outlines, then the facets, each in its middle colour.
CUI.A, CUI.B, CUI.C = { 0, 0 }, { 0, 0 }, { 0, 0 };
function CUI.abgr(c, a) return bit.band(bit.rshift(c, 16), 0xFF) + bit.band(c, 0xFF00) + bit.band(c, 0xFF) * 0x10000 + a * 0x1000000; end
function CUI.fan(pts, n, bx, by, s, color)
    local DL, dl, A, turn = theme.DL, CUI.dl, CUI.A, 0;
    CUI.verts();   -- (what came before it lies under it)
    for i = 1, n do local a, b = pts[i], pts[i % n + 1]; turn = turn + a[1] * b[2] - b[1] * a[2]; end
    DL.PathClear(dl);
    for i = 1, n do   -- (clockwise, as PathFillConvex wants it)
        local a = pts[(turn > 0) and i or (n + 1 - i)];
        A[1], A[2] = bx + a[1] * s, by + a[2] * s;
        DL.PathLineTo(dl, A);
    end
    DL.PathFillConvex(dl, CUI.abgr(color, 255));
end
function CUI.mid(a, b, c, sh) return math.floor((bit.band(bit.rshift(a, sh), 0xFF) + bit.band(bit.rshift(b, sh), 0xFF) + bit.band(bit.rshift(c, sh), 0xFF)) / 3 + 0.5); end
function CUI.verts()
    local DL, dl, A, B, C3 = theme.DL, CUI.dl, CUI.A, CUI.B, CUI.C;
    for i = 0, tr.count - 3, 3 do
        local a, b, c = i * 5, i * 5 + 5, i * 5 + 10;
        local ca, cb, cc = tonumber(VU[a + 4]), tonumber(VU[b + 4]), tonumber(VU[c + 4]);
        local solid = ca >= 0x1000000 and cb >= 0x1000000 and cc >= 0x1000000;
        local glint = cc == 0xF0FFFFFF and not solid;
        if (solid or glint) then   -- (not the soft edges)
            A[1], A[2], B[1], B[2], C3[1], C3[2] = VF[a], VF[a + 1], VF[b], VF[b + 1], VF[c], VF[c + 1];
            local col = 0xB0FFFFFF;
            if (solid) then col = CUI.mid(ca, cb, cc, 16) + CUI.mid(ca, cb, cc, 8) * 0x100 + CUI.mid(ca, cb, cc, 0) * 0x10000 + CUI.mid(ca, cb, cc, 24) * 0x1000000; end
            DL.AddTriangleFilled(dl, A, B, C3, col);
        end
    end
    tr.count = 0;
end
function CUI.box()
    if (cfg.cursor_style == 'crystal') then return CRY.W, CRY.H_; end
    return CUR_W, CUR_H;
end
-- how high and how wide it is on screen; 0: off
function M.cursor_size() if (cfg.cursor == false) then return 0, 0; end local w, h = CUI.box(); local s = cfg.cursor_size or 1.0; return h * s, w * s; end
function CUI.shape(style, bx, by, s, c)
    if (style == 'crystal') then draw_crystal(bx, by, s, c, cfg.cursor_spin and (os.clock() * TWO_PI / CRY.TURN) or CRY.ANGLE);
    elseif (style == 'hollow') then draw_hollow(bx, by, s, c);
    else draw_gem(bx, by, s, c, CUR_FACETS[style] or CUR_FACETS.gem); end
    CUI.verts();
end
function M.cursor_ui(dl, cx, foot, which, ent, index)
    if (cfg.cursor == false) then return; end
    if (cur == nil) then cur = cursor_shapes(); end
    local key, c = (which == 2) and cfg.cursor_sub or cfg.cursor_color, nil;
    if (key == 'kind') then c = CUR_KIND[faction_color(ent, index)]; elseif (key ~= 'white') then c = theme.P[key]; end
    c = c or CUR_WHITE;
    local w, h = CUI.box();
    local s, style = cfg.cursor_size or 1.0, cfg.cursor_style;
    if (cfg.cursor_float) then foot = foot - CUR_FLOAT * 0.5 * (1 - math.cos(os.clock() * TWO_PI / CUR_FLOAT_SECS)) * s; end
    local bx, by = cx - w / 2 * s, foot - h * s;
    tr.count, CUI.dl = 0, dl;
    local ok, err = pcall(CUI.shape, style, bx, by, s, c);
    CUI.dl, tr.count = nil, 0;
    if (not ok) then error(err, 0); end
    M.cursor_hide(index, which);
end
if (jit ~= nil and jit.off ~= nil) then jit.off(CUI.verts); jit.off(CUI.fan); end

local function draw_cursor(index, key, raise)
    if (index == nil or index == 0 or M.cursor_hidden(index)) then return; end
    local x, h, z, gap = cursor_anchor(tr.ent, index);
    if (x == nil) then return; end
    local sx, sy = project(x, h, z);
    if (sx == nil) then return; end
    if (cur == nil) then cur = cursor_shapes(); end
    local c = nil;
    if (key == 'kind') then
        c = CUR_KIND[faction_color(tr.ent, index)];
    elseif (key ~= 'white') then
        c = theme.P[key];
    end
    if (c == nil) then c = CUR_WHITE; end
    local s = cfg.cursor_size or 1.0;
    local style = cfg.cursor_style;
    local w, hh = CUR_W, CUR_H;
    if (style == 'crystal') then w, hh = CRY.W, CRY.H_; end
    local lift = gap + raise;
    if (cfg.cursor_float) then lift = lift + CUR_FLOAT * 0.5 * (1 - math.cos(os.clock() * TWO_PI / CUR_FLOAT_SECS)); end
    local over = 0; -- players: clear their master level stars
    if (bit.band(tr.ent:GetSpawnFlags(index), 0x01) ~= 0) then over = cfg.cursor_lift or 0; end
    local bx, by = sx - w / 2 * s, sy - (hh + lift) * s - over - M.cursor_up(index); -- centred over the head point, bottom on it
    if (style == 'crystal') then
        draw_crystal(bx, by, s, c, cfg.cursor_spin and (os.clock() * TWO_PI / CRY.TURN) or CRY.ANGLE);
    elseif (style == 'hollow') then
        draw_hollow(bx, by, s, c);
    else
        draw_gem(bx, by, s, c, CUR_FACETS[style] or CUR_FACETS.gem);
    end
end

--------------------------------------------------------------------------------
-- Events
----------------------------------------------------------------------------------------------------
-- One frame's rings and cursors, between begin_state and end_state.
-- ground: false when the late draw already put the rings under the UI this frame (cursor only).
local function draw_frame(has_geo, has_target, has_cursor, index, index_sub, first, pick, ground)
  if (ground) then
    -- Fills first, under a normal alpha blend. Additive fill vanished against
    -- bright terrain, which made the in-range wash unreadable outdoors.
    DV.SetRS(dev, C.D3DRS_DESTBLEND, C.D3DBLEND_INVSRCALPHA);

    if (has_geo) then
        draw_geo_rings('fill');
    end

    if (has_target) then
        draw_ring(index_sub, 'fill');
        draw_ring(index, 'fill');
    end

    flush();

    -- Bands stay additive so they glow on dark ground.
    DV.SetRS(dev, C.D3DRS_DESTBLEND, C.D3DBLEND_ONE);

    if (has_geo) then
        draw_geo_rings('band');
    end

    if (has_target) then
        draw_ring(index_sub, 'band');
        draw_ring(index, 'band');
    end

    flush();
  end

    if (has_cursor) then -- over everything: normal blend, no depth test
        DV.SetRS(dev, C.D3DRS_DESTBLEND, C.D3DBLEND_INVSRCALPHA);
        DV.SetRS(dev, C.D3DRS_ZENABLE, 0);
        draw_cursor(index, pick and cfg.cursor_sub or cfg.cursor_color, 0);
        draw_cursor(first, cfg.cursor_color, CUR_RAISE);
        flush();
    end
end

----------------------------------------------------------------------------------------------------
-- Ground layer under the game's UI
----------------------------------------------------------------------------------------------------
-- At present time the back buffer already holds the game's menus, chat log and party list and the windows drawn
-- before Rings, so ground rings drawn there cover them. FFXI draws the world into its own surface and copies it
-- onto the back buffer with a DrawPrimitiveUP before its UI; ZoneLines draws its world effects just before that
-- copy (modules/zl/late.lua, BeginScene 2 = the world pass, modules/zonelines.lua). The target and GEO ground
-- rings go there too, so the game's UI and every MeebUI / MeebSwap window draw over them. The cursor stays on top.
-- Any frame the late draw does not happen (world on the back buffer, no copy seen, an error), present draws the
-- rings as before, so they never vanish. /meebui ring under: on / off.
local LATE = { ZPULL = 0.3, live = false, snap = require('modules/snap'), cut = { }, ncut = 0, cut_ids = { }, drawn_cuts = 0, mask_state = 'none yet', show = false, wvp = { 0, 0, 0, 0 }, pass = 0, armed = false, busy = false, fired = false, broken = false, hooked = false,
    rt = nil, ds = nil, bb = nil, geo = false, target = false, index = 0, index_sub = nil,
    out = ffi.new('IDirect3DSurface8*[1]'), dw = ffi.new('DWORD[1]'), save_vp = ffi.new('D3DVIEWPORT8[1]') };

LATE.RS_STENCIL = 52; -- D3DRS_STENCILENABLE (D3D8 D3DRENDERSTATETYPE)

function LATE.drop()
    local L = LATE;
    if (L.rt ~= nil) then L.rt.lpVtbl.Release(L.rt); L.rt = nil; end
    if (L.ds ~= nil) then L.ds.lpVtbl.Release(L.ds); L.ds = nil; end
    if (L.bb ~= nil) then L.bb.lpVtbl.Release(L.bb); L.bb = nil; end
end

-- BeginScene: on the world pass, hold its surface, camera and viewport.
function LATE.scene()
    local L = LATE;
    L.pass = L.pass + 1;
    if (L.pass ~= 2 or L.broken or cfg.under == false or not (L.geo or L.target)) then return; end
    if (L.armed) then L.armed = false; L.drop(); end
    local vt, o = dev.lpVtbl, L.out;
    if (vt.GetRenderTarget(dev, o) ~= 0 or o[0] == nil) then return; end
    L.rt = o[0];
    if (vt.GetBackBuffer(dev, 0, 0, o) ~= 0 or o[0] == nil) then L.drop(); return; end
    L.bb = o[0];
    if (L.rt == L.bb) then L.drop(); return; end -- the world is on the back buffer: present draws
    if (vt.GetDepthStencilSurface(dev, o) == 0) then L.ds = o[0]; end
    if (not update_matrices()) then L.drop(); return; end -- the camera; the viewport is read when drawing
    L.armed = true;
end

-- Into the world surface, with the world's camera and viewport; every state it touches goes back.
function LATE.draw(vt)
    local L, o, dw = LATE, LATE.out, LATE.dw;
    local cur_rt, cur_ds = nil, nil;
    if (vt.GetRenderTarget(dev, o) == 0) then cur_rt = o[0]; end
    if (vt.GetDepthStencilSurface(dev, o) == 0) then cur_ds = o[0]; end
    vt.GetViewport(dev, L.save_vp);
    local ps = (vt.GetPixelShader(dev, dw) == 0) and dw[0] or nil;
    local c1 = (DV.GetTSS(dev, 1, C.D3DTSS_COLOROP, dw) == 0) and dw[0] or nil;
    local a1 = (DV.GetTSS(dev, 1, C.D3DTSS_ALPHAOP, dw) == 0) and dw[0] or nil;
    local st = (DV.GetRS(dev, L.RS_STENCIL, dw) == 0) and dw[0] or nil; -- the world pass may leave a stencil test on
    local ok, err = false, 'SetRenderTarget failed';
    if (vt.SetRenderTarget(dev, L.rt, L.ds) == 0) then
        -- SetRenderTarget sets the viewport to the whole surface; ZoneLines draws there the same way
        if (DV.GetVP(dev, DV.vport) == C.S_OK) then
            tr.vx, tr.vy, tr.vw, tr.vh = DV.vpu[0], DV.vpu[1], DV.vpu[2], DV.vpu[3];
        end
        L.wvp[1], L.wvp[2], L.wvp[3], L.wvp[4] = tr.vx, tr.vy, tr.vw, tr.vh;
        vt.SetPixelShader(dev, 0);
        if (st ~= nil and st ~= 0) then DV.SetRS(dev, L.RS_STENCIL, 0); end
        DV.SetTSS(dev, 1, C.D3DTSS_COLOROP, C.D3DTOP_DISABLE);
        DV.SetTSS(dev, 1, C.D3DTSS_ALPHAOP, C.D3DTOP_DISABLE);
        ok, err = true, nil;
        tr.ent = AshitaCore:GetMemoryManager():GetEntity();
        tr.count = 0;
        tr.pulse = ring_pulse();
        begin_state();
        -- Depth test against the world's depth: people and mobs hide the ring behind them. Pulled ZPULL toward
        -- the camera so small bumps in the ground don't cut it. No depth surface or an odd projection: no test.
        if (L.ds ~= nil and tr.persp) then
            DV.SetRS(dev, C.D3DRS_ZENABLE, 1);
            DV.SetRS(dev, C.D3DRS_ZFUNC, C.D3DCMP_LESSEQUAL);
            tr.zpull, tr.zsel = L.ZPULL * tr.pk, 1.0;
            L.drawn_cuts = L.ncut;
            if (L.ncut > 0) then
                ok, err = pcall(L.mask);
                L.mask_state = ok and 'drawn' or ('error: ' .. (tostring(err):match('^[^\n]*') or '?'));
            else
                L.mask_state = 'no windows';
            end
        else
            L.drawn_cuts = 0;
            L.mask_state = (L.ds == nil) and 'no depth surface' or 'odd projection';
        end
        if (ok) then
            ok, err = xpcall(draw_frame, debug.traceback, L.geo, L.target, false, L.index, L.index_sub, nil, false, true);
        end
        tr.zpull, tr.zsel = 0.0, 0.0;
        tr.count = 0;
        end_state();
    end
    vt.SetRenderTarget(dev, cur_rt, cur_ds);
    vt.SetViewport(dev, L.save_vp);
    if (st ~= nil and st ~= 0) then DV.SetRS(dev, L.RS_STENCIL, st); end
    if (c1 ~= nil) then DV.SetTSS(dev, 1, C.D3DTSS_COLOROP, c1); end
    if (a1 ~= nil) then DV.SetTSS(dev, 1, C.D3DTSS_ALPHAOP, a1); end
    if (ps ~= nil) then vt.SetPixelShader(dev, ps); end
    if (cur_rt ~= nil) then cur_rt.lpVtbl.Release(cur_rt); end
    if (cur_ds ~= nil) then cur_ds.lpVtbl.Release(cur_ds); end
    if (not ok) then error(err, 0); end
end

-- MeebUI windows (snap.cuts): nearest depth written there first, so the depth-tested rings skip those pixels.
-- Colour untouched (blend ZERO, ONE). The world's depth is not used again after the copy.
function LATE.mask()
    local c, w, h = LATE.cut, tr.vw, tr.vh;
    DV.SetRS(dev, C.D3DRS_ZWRITEENABLE, 1);
    DV.SetRS(dev, C.D3DRS_ZFUNC, 8);          -- D3DCMP_ALWAYS
    -- Same blend with or without the red: in game (1169) the boxes only held the rings back while tinted. A
    -- ZERO/ONE blend (no colour change) or a zero alpha may be skipped by the wrapper, so the plain boxes use
    -- alpha 1/255 black: no visible change, drawn like the red ones.
    DV.SetRS(dev, C.D3DRS_SRCBLEND, C.D3DBLEND_SRCALPHA);
    DV.SetRS(dev, C.D3DRS_DESTBLEND, C.D3DBLEND_INVSRCALPHA);
    local col = LATE.show and 0x66FF2020 or 0x01000000; -- /meebui ring cuts: tinted red to see where they land
    tr.count = 0;
    for k = 0, LATE.ncut - 1 do
        local i = k * 4;
        local x1, y1 = tr.vx + c[i + 1] * w, tr.vy + c[i + 2] * h;
        local x2, y2 = x1 + c[i + 3] * w, y1 + c[i + 4] * h;
        room();
        vert(x1, y1, 0.0, 1.0, col); vert(x2, y1, 0.0, 1.0, col); vert(x2, y2, 0.0, 1.0, col);
        vert(x1, y1, 0.0, 1.0, col); vert(x2, y2, 0.0, 1.0, col); vert(x1, y2, 0.0, 1.0, col);
    end
    flush();
    DV.SetRS(dev, C.D3DRS_ZWRITEENABLE, 0);
    DV.SetRS(dev, C.D3DRS_ZFUNC, C.D3DCMP_LESSEQUAL);
    DV.SetRS(dev, C.D3DRS_SRCBLEND, C.D3DBLEND_SRCALPHA);
end

-- DrawPrimitiveUP: the first one onto the back buffer after the world pass is the copy; draw just before it.
-- Our own draws also come through here (busy).
function LATE.dpup()
    local L = LATE;
    if (not L.armed or L.busy) then return; end
    local vt, o = dev.lpVtbl, L.out;
    if (vt.GetRenderTarget(dev, o) ~= 0) then return; end
    local cur = o[0];
    local hit = (cur ~= nil and cur == L.bb);
    if (cur ~= nil) then cur.lpVtbl.Release(cur); end
    if (not hit) then return; end
    L.armed, L.busy = false, true;
    local ok, err = pcall(L.draw, vt);
    L.busy = false;
    L.drop();
    if (ok) then
        L.fired = true;
    else
        L.broken = true; -- present draws them from now on (until reload)
        print(chat.header(addon.name):append(chat.error(
            'Rings: drawing under the game UI failed, back to the top layer (please report this line): '
            .. (tostring(err):match('^[^\n]*') or '?'))));
    end
end

ashita.events.register('d3d_beginscene', 'goomui_ring_scene', function ()
    local ok = pcall(LATE.scene);
    if (not ok) then LATE.armed = false; pcall(LATE.drop); end
end);

-- Each present, first thing: did the late draw happen this frame? Nothing planned for the next one yet
-- (an early return in M.render leaves it so: no rings while zoning, dead, or the UI hides them).
function LATE.frame()
    local L = LATE;
    local fired = L.fired;
    if (L.geo or L.target) then L.live = fired; end -- status line: did the last frame that wanted rings draw under
    L.fired, L.pass = false, 0;
    if (L.armed) then L.armed = false; L.drop(); end
    L.geo, L.target = false, false;
    return fired and cfg.under ~= false and not L.broken;
end

function LATE.plan(has_geo, has_target, index, index_sub)
    local L = LATE;
    L.geo, L.target, L.index, L.index_sub = has_geo, has_target, index, index_sub;
    if ((has_geo or has_target) and not L.hooked and cfg.under ~= false) then
        L.hooked = true; -- only once rings are wanted: a callback on every DrawPrimitiveUP otherwise
        ashita.events.register('d3d_dpup', 'goomui_ring_dpup', L.dpup);
    end
end


-- A frame whose draw errors is skipped; Rings turn off (with the error) only when 3 frames in a row fail.
-- Seen once: 'sol: received nil for self' from IEntity:GetType in cursor_anchor while switching targets, on the
-- entity manager object that GetStatus had just used in the same frame. Cause unknown, so the first skipped
-- frame prints the error and whether that object and a freshly fetched one still answer.
local frame = { fails = 0, noted = false };
-- Hide boxes (/meebui ring hide): boxes the player lays over the game's own windows (chat log etc), which meebui
-- can't see. Added to the cuts like MeebUI windows. cfg.hide = x, y, w, h per box as fractions of the screen.
function LATE.add_hide(out, n, ids)
    local h = cfg.hide;
    if (type(h) ~= 'table') then return n; end
    for k = 0, math.floor(#h / 4) - 1 do
        local i, o = k * 4, n * 4;
        if ((h[i + 3] or 0) > 0 and (h[i + 4] or 0) > 0) then
            out[o + 1], out[o + 2], out[o + 3], out[o + 4] = h[i + 1], h[i + 2], h[i + 3], h[i + 4];
            n = n + 1;
            if (ids ~= nil) then ids[n] = 'hide box ' .. (k + 1); end
        end
    end
    return n;
end
-- The game's own chat logs (both log windows and the expanded log), read from its window list (modules/ui.lua),
-- so the cut follows the log as it grows, shrinks and goes away. Re-read at most every 0.1 s.
LATE.LOGS = { ['logwindo'] = true, ['logwin2 '] = true, ['fulllog '] = true };
LATE.gw, LATE.gw_n, LATE.gw_t = { }, 0, -1;
function LATE.add_game(out, n, ids, dump)
    if (cfg.hide_log == false) then return n; end
    local now = os.clock();
    if (dump or now - LATE.gw_t >= 0.1 or now < LATE.gw_t) then
        LATE.gw_t = now;
        local ok, m = pcall(ui.game_windows, LATE.LOGS, LATE.gw, dump);
        LATE.gw_n = ok and m or 0;
    end
    local g = LATE.gw;
    for k = 0, LATE.gw_n - 1 do
        local i, o = k * 5, n * 4;
        out[o + 1], out[o + 2], out[o + 3], out[o + 4] = g[i + 2], g[i + 3], g[i + 4] - g[i + 2], g[i + 5] - g[i + 3];
        n = n + 1;
        if (ids ~= nil) then ids[n] = 'game ' .. g[i + 1]; end
    end
    return n;
end
LATE.editing, LATE.gen = false, 0;
function LATE.edit_draw()
    local imgui = require('imgui');
    local d = imgui.GetIO().DisplaySize;
    local dw, dh = d.x or 0, d.y or 0;
    if (dw <= 0 or dh <= 0) then return; end
    if (type(cfg.hide) ~= 'table') then cfg.hide = T{ }; end
    local h, gone, add, done = cfg.hide, nil, false, false;
    local cond = ImGuiCond_Appearing or 8;
    for k = 0, math.floor(#h / 4) - 1 do
        local i = k * 4;
        imgui.SetNextWindowPos({ h[i + 1] * dw, h[i + 2] * dh }, cond);
        imgui.SetNextWindowSize({ h[i + 3] * dw, h[i + 4] * dh }, cond);
        imgui.PushStyleColor(ImGuiCol_WindowBg, { 0.85, 0.10, 0.10, 0.40 });
        if (imgui.Begin(('Ring hide box %d##ring_hide_%d_%d'):fmt(k + 1, LATE.gen, k), nil, ImGuiWindowFlags_NoCollapse)) then
            imgui.TextUnformatted('Rings stay out of this box.');
            if (imgui.Button('Remove##ring_hide_rm')) then gone = k; end
            local x, y = imgui.GetWindowPos();
            local w, hh = imgui.GetWindowSize();
            h[i + 1], h[i + 2], h[i + 3], h[i + 4] = x / dw, y / dh, w / dw, hh / dh;
        end
        imgui.End();
        imgui.PopStyleColor(1);
    end
    imgui.SetNextWindowPos({ dw * 0.4, dh * 0.15 }, ImGuiCond_FirstUseEver);
    if (imgui.Begin('Ring hide boxes##ring_hide_ctl', nil, ImGuiWindowFlags_AlwaysAutoResize)) then
        imgui.TextUnformatted('Drag and resize each red box over a game window, like the chat log.');
        imgui.TextUnformatted('Ground rings stay out of the boxes. Only seen while this is open.');
        if (imgui.Button('Add box##ring_hide_add')) then add = true; end
        imgui.SameLine();
        if (imgui.Button('Done##ring_hide_done')) then done = true; end
    end
    imgui.End();
    if (gone ~= nil) then
        for _ = 1, 4 do table.remove(h, gone * 4 + 1); end
        LATE.gen = LATE.gen + 1; -- new window ids: each box opens at its own saved place
    end
    if (add) then
        local n = #h;
        h[n + 1], h[n + 2], h[n + 3], h[n + 4] = 0.02, 0.55, 0.30, 0.40;
    end
    if (done) then LATE.editing = false; settings.save('ring'); end
end

local function note_skipped_frame(err, index)
    local line = (tostring(err):match('^[^\n]*') or '?'):gsub('^.-[\\/]addons[\\/]', '');
    local diag = '';
    local old = tr.ent;
    if (old ~= nil and index ~= nil and index ~= 0) then
        local ok_old = pcall(function () return old:GetStatus(index); end);
        local ok_same = pcall(function () return old:GetType(index); end);
        local ok_new = pcall(function () return AshitaCore:GetMemoryManager():GetEntity():GetType(index); end);
        diag = (' | index %d, same object: %s, same call again: %s, fresh object: %s'):fmt(index,
            ok_old and 'ok' or 'fails', ok_same and 'ok' or 'fails', ok_new and 'ok' or 'fails');
    end
    print(chat.header(addon.name):append(chat.error(
        ('Rings skipped a frame (they stay on; please report this line): %s%s'):fmt(line, diag))));
end

function M.render()
    if (LATE.editing) then LATE.edit_draw(); end
    local under = LATE.frame(); -- ground rings already drawn under the UI this frame
    local want_cursor = (cfg.cursor ~= false);
    if (not cfg.enabled and not cfg.geo and not want_cursor) then return; end

    local mm = AshitaCore:GetMemoryManager();
    local player = mm:GetPlayer();
    if (player == nil or player:GetIsZoning() ~= 0) then return; end

    local party = mm:GetParty();
    local self_index = party:GetMemberTargetIndex(0);
    if (self_index == 0) then return; end
    local ent = mm:GetEntity();
    if (ent:GetStatus(self_index) == 4) then return; end
    tr.ent = ent;
    tr.self_index = self_index;

    -- Gear sampling throttled to 20Hz; outgoing 0x050/0x051 still sample instantly.
    if (dur.until_at ~= nil) then
        local snow = os.clock();
        if (snow >= (dur.next_at or 0)) then
            dur.next_at = snow + 0.05;
            pcall(dur.sample);
        end
    end

    local ok, blocked = pcall(ui_blocks_rings);
    if (ok and blocked) then return; end

    local in_town = (cfg.geo_town ~= false and towns.now()); -- Disable in towns: no GEO work at all there
    if (in_town) then geo.status = 'off in town'; else update_geo(); end

    local index = 0;
    local index_sub = nil;
    -- Sub-target colour = the target being picked, as the target bar's blue sub panel and the party list's
    -- sub-target row; your held <t> keeps the main colour.
    local first = nil;  -- the held <t> while sub-targeting: main colour, raised (shows even when it is the one picked)
    local pick = false; -- the cursor marks a pick (<st>, or an item / <stnpc> / <stpc> pick): sub colour

    if (cfg.enabled or want_cursor) then
        -- Ashita libs/ffxi/targets.lua: while sub-targeting, slot 0 is the pick (<st>) and slot 1 the held <t>.
        local target = mm:GetTarget();
        if (target:GetIsSubTargetActive() == 1) then
            index = target:GetTargetIndex(0);
            pick  = true;
            first = target:GetTargetIndex(1);
            if (first == 0) then first = nil; end
            if (first ~= nil and first ~= index) then index_sub = first; end
        elseif (target:GetIsActive(0) ~= 0) then
            index = target:GetTargetIndex(0);
            if (want_cursor) then
                local f = target:GetSubTargetFlags();
                pick = (f == 512 or f == 18 or f == 525);
            end
        end
    end

    local has_target = cfg.enabled and (index ~= 0 or index_sub ~= nil);
    local has_cursor = want_cursor and (index ~= 0 or first ~= nil);
    local has_geo = (cfg.geo and (geo.count > 0 or geo.bubble_n > 0)) and not in_town;
    LATE.plan(has_geo, has_target, index, index_sub);
    LATE.ncut = 0;
    if ((has_geo or has_target) and cfg.under ~= false) then
        local cok, n = pcall(LATE.snap.cuts, LATE.cut); -- MeebUI windows now: the next late draw keeps out of them
        if (cok) then LATE.ncut = n; end
        LATE.ncut = LATE.add_game(LATE.cut, LATE.add_hide(LATE.cut, LATE.ncut, nil), nil);
    end
    if (under) then has_geo, has_target = false, false; end
    if (not has_target and not has_geo and not has_cursor) then return; end
    if (not update_matrices()) then return; end

    crumb.step('rings: draw (D3D)');
    tr.count = 0;
    tr.pulse = ring_pulse();
    begin_state();
    local ok, err = xpcall(draw_frame, debug.traceback, has_geo, has_target, has_cursor, index, index_sub, first, pick, true);
    tr.count = 0; -- a batch cut short by an error is dropped
    end_state();  -- always: the device states go back even when a draw errors
    if (ok) then
        frame.fails = 0;
        return;
    end
    frame.fails = frame.fails + 1;
    if (frame.fails >= 3) then error(err, 0); end -- fails every frame: the guard turns Rings off and prints it
    if (not frame.noted) then
        frame.noted = true;
        note_skipped_frame(err, index);
    end
end

local function status_line()
    return ('MeebUI ring: %s | under %s | scale %.2f | slices %d | arrow %s | runes %s | fade %s | flip %s | geo %s | range %s'):fmt(
        cfg.enabled and 'on' or 'off',
        (cfg.under == false) and 'off' or (LATE.broken and 'failed' or (LATE.live == nil and 'starting'
            or (LATE.live and ('working, cuts ' .. LATE.drawn_cuts .. ' ' .. LATE.mask_state) or 'not seen'))),
        cfg.scale,
        cfg.slices,
        cfg.arrow and 'on' or 'off',
        cfg.runes and 'on' or 'off',
        cfg.fade and 'on' or 'off',
        cfg.flip and 'on' or 'off',
        cfg.geo and 'on' or 'off',
        cfg.range and 'fill' or 'off');
end

-- args[1] is ignored (was /tring); args[2..] are the old sub-commands.
local function cursor_status()
    return ('MeebUI cursor: %s | %s | colour %s | sub %s | size %.2f | float %s | spin %s | lift %d'):fmt(
        cfg.cursor ~= false and 'on' or 'off', tostring(cfg.cursor_style), tostring(cfg.cursor_color),
        tostring(cfg.cursor_sub), cfg.cursor_size or 1.0, cfg.cursor_float and 'on' or 'off',
        cfg.cursor_spin and 'on' or 'off', cfg.cursor_lift or 0);
end

local function one_of(list, v)
    for _, k in ipairs(list) do if (k == v) then return true; end end
    return false;
end

-- /meebui cursor [on|off | style <s> | color|sub <c> | size <n> | float|spin [on|off] | lift <px>
--   | set <on|off> <style> <colour> <sub> <size> <float on|off> <spin on|off> [lift]]   (set: all at once, Apply to all)
function M.cursor_command(args)
    local opt = (#args >= 3) and args[3]:lower() or nil;
    local val = (#args >= 4) and args[4]:lower() or nil;
    local function flag(now)
        if (val == 'on' or val == 'off') then return val == 'on'; end
        return not now;
    end
    if (opt == nil) then
        cfg.cursor = (cfg.cursor == false);
    elseif (opt == 'on' or opt == 'off') then
        cfg.cursor = (opt == 'on');
    elseif (opt == 'style') then
        if (not one_of(M.CURSOR_STYLES, val)) then
            print('MeebUI cursor styles: ' .. table.concat(M.CURSOR_STYLES, ' '));
            return;
        end
        cfg.cursor_style = val;
    elseif (opt == 'color' or opt == 'colour' or opt == 'sub') then
        if (not one_of(M.CURSOR_COLORS, val)) then
            print('MeebUI cursor colours: ' .. table.concat(M.CURSOR_COLORS, ' '));
            return;
        end
        cfg[(opt == 'sub') and 'cursor_sub' or 'cursor_color'] = val;
    elseif (opt == 'size' and tonumber(args[4]) ~= nil) then
        cfg.cursor_size = math.max(0.5, math.min(3.0, tonumber(args[4])));
    elseif (opt == 'lift' and tonumber(args[4]) ~= nil) then
        cfg.cursor_lift = math.max(0, math.min(40, math.floor(tonumber(args[4]) + 0.5)));
    elseif (opt == 'float') then
        cfg.cursor_float = flag(cfg.cursor_float);
    elseif (opt == 'spin') then
        cfg.cursor_spin = flag(cfg.cursor_spin);
    elseif (opt == 'set' and #args >= 10) then
        local v = { };
        for i = 4, 10 do v[i] = args[i]:lower(); end
        if (not one_of(M.CURSOR_STYLES, v[5]) or not one_of(M.CURSOR_COLORS, v[6]) or not one_of(M.CURSOR_COLORS, v[7])
            or tonumber(v[8]) == nil) then
            print('MeebUI cursor set <on|off> <style> <colour> <sub> <size> <float on|off> <spin on|off> [lift]');
            return;
        end
        cfg.cursor, cfg.cursor_style, cfg.cursor_color, cfg.cursor_sub = (v[4] == 'on'), v[5], v[6], v[7];
        cfg.cursor_size = math.max(0.5, math.min(3.0, tonumber(v[8])));
        cfg.cursor_float, cfg.cursor_spin = (v[9] == 'on'), (v[10] == 'on');
        if (tonumber(args[11]) ~= nil) then
            cfg.cursor_lift = math.max(0, math.min(40, math.floor(tonumber(args[11]) + 0.5)));
        end
    else
        print('/meebui cursor [on|off] | style|color|sub <x> | size <n> | float|spin [on|off] | lift <px>');
        return;
    end
    settings.save('ring');
    print(cursor_status());
end

-- Apply to all: these settings on every character (MultiSend /mss, this one included). Returns the command sent.
function M.cursor_apply_all()
    local cmd = ('/mss /meebui cursor set %s %s %s %s %.2f %s %s %d'):fmt(cfg.cursor ~= false and 'on' or 'off',
        cfg.cursor_style, cfg.cursor_color, cfg.cursor_sub, cfg.cursor_size or 1.0, cfg.cursor_float and 'on' or 'off',
        cfg.cursor_spin and 'on' or 'off', cfg.cursor_lift or 0);
    AshitaCore:GetChatManager():QueueCommand(-1, cmd);
    return cmd;
end

function M.command(args)
    local sub = (#args >= 2) and args[2]:lower() or 'status';

    if (sub == 'range') then
        local opt = (#args >= 3) and args[3]:lower() or 'status';
        local val = tonumber(args[4]);

        if (opt == 'on') then
            cfg.range = true;
        elseif (opt == 'off') then
            cfg.range = false;
            tr.in_range = { };
        elseif (opt == 'geo') then
            cfg.range_geo = not cfg.range_geo;
        elseif (opt == 'hitbox') then
            cfg.range_hitbox = not cfg.range_hitbox;
        elseif (opt == 'base' and val ~= nil) then
            cfg.range_base = math.max(1.0, math.min(50.0, val));
        elseif (opt == 'fill' and val ~= nil) then
            cfg.range_fill = math.max(0.02, math.min(0.60, val));
        end

        settings.save('ring');
        print(('MeebUI range: %s | base %.1f | fill %.2f | hitbox %s | geo %s'):fmt(
            cfg.range and 'fill' or 'off',
            cfg.range_base, cfg.range_fill,
            cfg.range_hitbox and 'on' or 'off',
            cfg.range_geo and 'on' or 'off'));
        return;
    end

    if (sub == 'hide') then
        local opt = (#args >= 3) and args[3]:lower() or '';
        if (opt == 'log') then
            cfg.hide_log = (cfg.hide_log == false);
            settings.save('ring');
            print(('MeebUI ring hide log: %s (rings stay out of the game\'s chat logs at their current size)'):fmt(
                cfg.hide_log and 'on' or 'off'));
            return;
        end
        if (opt == 'clear') then
            cfg.hide = T{ };
            LATE.gen = LATE.gen + 1;
            settings.save('ring');
            print('MeebUI ring hide: all boxes removed');
            return;
        end
        LATE.editing = not LATE.editing;
        if (LATE.editing) then
            if (type(cfg.hide) ~= 'table' or #cfg.hide < 4) then cfg.hide = T{ 0.02, 0.55, 0.30, 0.40 }; end
            print('MeebUI ring hide: drag the red boxes over the game\'s chat log (or other game windows), then Done');
        else
            settings.save('ring');
            print(('MeebUI ring hide: %d box(es) saved'):fmt(math.floor(#cfg.hide / 4)));
        end
        return;
    end

    if (sub == 'cuts') then
        LATE.show = not LATE.show;
        local d = require('imgui').GetIO().DisplaySize;
        local ids, out = { }, { };
        local n = LATE.add_game(out, LATE.add_hide(out, LATE.snap.cuts(out, ids), ids), ids, true);
        local w = LATE.wvp;
        print(('MeebUI ring cuts: red boxes %s | windows now %d | last late draw %d, %s | screen %dx%d | world %d,%d %dx%d | proj _33 %.4g _34 %.4g _43 %.4g _44 %.4g'):fmt(
            LATE.show and 'on' or 'off', n, LATE.drawn_cuts, LATE.mask_state, d.x or 0, d.y or 0, w[1], w[2], w[3], w[4],
            tr.p33 * tr.p34, tr.p34, tr.p43, tr.p44));
        for k = 0, n - 1 do
            local i = k * 4;
            print(('  %s: %d,%d %dx%d'):fmt(tostring(ids[k + 1]), out[i + 1] * (d.x or 0), out[i + 2] * (d.y or 0),
                out[i + 3] * (d.x or 0), out[i + 4] * (d.y or 0)));
        end
        return;
    end

    if (sub == 'geo') then
        local opt = (#args >= 3) and args[3]:lower() or 'status';
        local val = tonumber(args[4]);

        if (opt == 'on') then
            cfg.geo = true;
        elseif (opt == 'off') then
            cfg.geo = false;
            geo.count = 0;
        elseif (opt == 'buffs') then
            cfg.geo_buffs = not cfg.geo_buffs;
        elseif (opt == 'cure') then
            cfg.geo_cure = not cfg.geo_cure;
        elseif (opt == 'bubble') then
            cfg.geo_bubble = not cfg.geo_bubble;
            geo.bubble_n = 0;
        elseif (opt == 'radius' and val ~= nil) then
            cfg.geo_radius = math.max(1.0, math.min(40.0, val));
        elseif (opt == 'cap' and val ~= nil) then
            cfg.geo_cap = math.max(1, math.min(50, math.floor(val)));
        elseif (opt == 'scan' and val ~= nil) then
            cfg.geo_scan = math.max(5.0, math.min(60.0, val));
        elseif (opt == 'slices' and val ~= nil) then
            cfg.geo_slices = val;
            build_slices();
        elseif (opt == 'clear') then
            geo.tagged = { };
            geo.hate = { };
            geo.count = 0;
        end

        geo.next_tick = 0.0;
        settings.save('ring');

        print('MeebUI ' .. M.geo_status());
        return;
    end

    if (sub == 'on') then
        cfg.enabled = true;
    elseif (sub == 'off') then
        cfg.enabled = false;
    elseif (sub == 'arrow') then
        cfg.arrow = not cfg.arrow;
    elseif (sub == 'runes') then
        cfg.runes = not cfg.runes;
    elseif (sub == 'fade') then
        cfg.fade = not cfg.fade;
    elseif (sub == 'flip') then
        cfg.flip = not cfg.flip;
    elseif (sub == 'under') then
        cfg.under = (cfg.under == false);
        LATE.live = nil; -- 'starting' until a frame has drawn (the status prints before one runs)
    elseif (sub == 'scale' and args[3] ~= nil) then
        cfg.scale = math.max(0.1, math.min(8.0, tonumber(args[3]) or 1.0));
    elseif (sub == 'slices' and args[3] ~= nil) then
        cfg.slices = tonumber(args[3]) or 48;
        build_slices();
    end

    settings.save('ring');
    print(status_line());
end


function M.geo_status()
    local tags = 0;
    for _ in pairs(geo.tagged) do tags = tags + 1; end

    local indi_left = (dur.self_exp ~= nil) and math.max(0, dur.self_exp - os.clock()) or 0;
    return ('geo: %s | %s | rings %d | bubbles %d | tagged %d | radius %.1f | cap %d | scan %.0f | buffs %s | cure %s | jp %s | indi %d:%02d | last %.0fs (+%d, %d%%)'):fmt(
        cfg.geo and 'on' or 'off',
        geo.status,
        geo.count,
        geo.bubble_n,
        tags,
        current_radius(),
        cfg.geo_cap,
        cfg.geo_scan,
        cfg.geo_buffs and 'on' or 'off',
        cfg.geo_cure and 'on' or 'off',
        (dur.jp ~= nil or (tonumber(cfg.geo_indi_jp) or -1) >= 0) and tostring(dur.jp_rank()) or '?',
        math.floor(indi_left / 60), math.floor(indi_left % 60),
        dur.duration(), dur.flat, dur.pct);
end

-- Settings lib hands a NEW table on every character switch; keep that exact
-- table (the lib saves it by reference).
function M.set_cfg(t)
    cfg = t;
    build_slices();
    tr.in_range = { };
    geo.next_tick = 0.0;
end

-- Side effects for a GUI edit of cfg[key] (mirrors the old commands).
function M.on_change(key)
    if (key == 'range' and not cfg.range) then
        tr.in_range = { };
    elseif (key == 'geo' and not cfg.geo) then
        geo.count = 0;
    elseif (key == 'geo_bubble') then
        geo.bubble_n = 0;
    elseif (key == 'slices' or key == 'geo_slices') then
        build_slices();
    end
    geo.next_tick = 0.0;
end

function M.clear_tags()
    geo.tagged = { };
    geo.hate = { };
    geo.count = 0;
    geo.next_tick = 0.0;
end

M.status_line = status_line;

return M;
