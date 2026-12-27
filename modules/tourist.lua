--[[
* MeebUI Tourist: a picture of the zone you are going to, while it loads. The Tourist addon: original Windower addon
* Copyright (c) 2025/2026 Bryenne - Sylph [DragonGuard], github.com/Bryenne-Sylph/tourist (zoning lookup improved
* by Kenshi); Ashita v4 port by dev, made with the author's permission on condition of credit (FFXIAH forum thread
* 58775). modules/tourist_zonelines.lua and modules/tourist_subtitles.lua are the original data, unchanged, under
* the original author's terms (their headers). Off until turned on (Settings > Tourist; key tourist_on in bar.lua).
*
*   settings ..... config/addons/meebui/<Name>_<id>/tourist.lua (alias 'tourist'). The first time, the character's
*                  config/addons/tourist/<Name>_<id>/settings.lua is brought over.
*   pictures ..... the original data/<large|small>/<zone>.png: addons/meebui/assets/tourist/, else the tourist addon's
*                  own addons/tourist/data/. Your own: <that folder>/custom/<zone or file>.<png|jpg|bmp|tga|dds>.
*   packets ...... (atom0s XiPackets) out 0x005E GP_CLI_MAPRECT: RectID 0x04, MyRoomExitBit 0x16, MyRoomExitMode
*                  0x17. out 0x005B GP_CLI_EVENTEND: EndPara 0x08 (option), ActIndex 0x0C, EventPara 0x12 (Windower
*                  'Menu ID'). out 0x000C GP_CLI_GAMEOK: zone loaded. out 0x00E7 GP_CLI_REQLOGOUT. in 0x000A login,
*                  in 0x000B GP_SERV_LOGOUT: LogoutState 0x04, the zone server's port at 0x0C (port % 1000 = zone,
*                  as the original).
*   addon ........ while the standalone tourist addon is loaded, this does nothing (/addon unload tourist).
]]--

require('common');
local chat       = require('chat');
local imgui      = require('imgui');
local settings   = require('settings');
local primitives = require('primitives');
local fonts      = require('fonts');
local scaling    = require('scaling');
local vtime      = require('ffxi.time');
local W          = require('modules/widgets');

local TR = { };

TR.defaults = T{
    small       = false,      -- 512 x 300 pictures (else 1024 x 582)
    static      = false,      -- the same picture every time (static_file)
    fadein      = false,
    sdmask      = false,      -- Shihu-Danhu: a mystery picture, not the zone it sends you to
    static_file = 'nozone',
    imported    = false,      -- the tourist addon's settings were looked for
};

local RECT_MOG_EXIT = 0x71726D7A;                     -- 'zmrq' (0x005E RectID)
local LOGOUT_SKIP   = { [1] = true, [4] = true, [8] = true }; -- LOGOUT, CANCELL, TIMEOUT (0x000B)
local ALPHA_MAX     = 200;                            -- the original's picture alpha
local FADE_OUT_RATE = 400;                            -- alpha per second (original: -4 every 10 ms)
local FADE_IN_RATE  = 800;                            -- alpha per second (original: +4 every 5 ms)
local SAFETY_SECS   = 60;                             -- fades out if 0x000C never comes
local SIZES         = { large = { w = 1024, h = 582 }, small = { w = 512, h = 300 } };
local EXTS          = { 'png', 'jpg', 'bmp', 'tga', 'dds' };

-- Mog house exits: [MyRoomExitBit][MyRoomExitMode] = zone (the original's get_mog_exit)
local MOG_EXITS = {
    [1] = { [1] = 230, [2] = 231, [3] = 232 },              -- San d'Oria
    [2] = { [1] = 234, [2] = 235, [3] = 236 },              -- Bastok
    [3] = { [1] = 238, [2] = 239, [3] = 240, [4] = 241 },   -- Windurst
    [4] = { [1] = 243, [2] = 244, [3] = 245, [4] = 246 },   -- Jeuno
    [5] = { [1] = 48,  [2] = 50 },                          -- Aht Urhgan
    [9] = { [1] = 256, [2] = 257 },                         -- Adoulin
};

local cfg, bar_cfg = nil, nil;
local on = false;
local addon_on, addon_at = false, -10;
local zonelines, subs, rect_map = nil, nil, nil;   -- loaded on start
local st = { zone_id = 999, mog_house = false, entered_from = nil, sub_text = nil, test = false, logging_out = false };
local ui = { img = nil, sub = nil, fade = nil, alpha = 0, last = nil, shown_at = 0 };

local function say(m) print(chat.header('tourist'):append(chat.message(m))); end

local function u8(d, o)  return d:byte(o + 1) or 0; end
local function u16(d, o) local a, b = d:byte(o + 1, o + 2); return (a or 0) + (b or 0) * 0x100; end
local function u32(d, o)
    local a, b, c, e = d:byte(o + 1, o + 4);
    return (a or 0) + (b or 0) * 0x100 + (c or 0) * 0x10000 + (e or 0) * 0x1000000;
end
local function argb(a) return math.floor(math.max(0, math.min(255, a))) * 0x1000000 + 0xFFFFFF; end
local function cur_zone()
    local p = AshitaCore:GetMemoryManager():GetParty();
    return (p and p:GetMemberZone(0)) or 0;
end
local function not_found() st.zone_id, st.sub_text = 999, nil; end

local function standalone()
    local now = os.clock();
    if (now - addon_at >= 1) then
        addon_at = now;
        local ok, r = pcall(function () return AddonManager:IsLoaded('tourist'); end);
        addon_on = ok and r == true;
    end
    return addon_on;
end
function TR.addon_loaded() return addon_on; end

----------------------------------------------------------------------------------------------------
-- pictures
----------------------------------------------------------------------------------------------------
-- the folder holding large\ and small\: MeebUI's assets, else the tourist addon's data (nil: neither)
local dir_cache = nil;
function TR.picture_dir()
    if (dir_cache ~= nil) then return dir_cache or nil; end
    dir_cache = false;
    for _, d in ipairs({ ('%s\\assets\\tourist'):fmt(addon.path),
        ('%saddons\\tourist\\data'):fmt(AshitaCore:GetInstallPath()) }) do
        if (ashita.fs.exists(d .. '\\large') or ashita.fs.exists(d .. '\\small')) then dir_cache = d; break; end
    end
    return dir_cache or nil;
end

local function find_image(id)
    local dir = TR.picture_dir();
    if (dir == nil) then return nil; end
    local size = cfg.small and 'small' or 'large';
    local names = { };
    if (not cfg.static and id ~= nil and id ~= 999) then names[#names + 1] = tostring(id); end
    names[#names + 1] = cfg.static_file;
    for _, n in ipairs(names) do
        for _, ext in ipairs(EXTS) do
            local p = ('%s\\custom\\%s.%s'):fmt(dir, n, ext);
            if (ashita.fs.exists(p)) then return p; end
        end
        local p = ('%s\\%s\\%s.png'):fmt(dir, size, n);
        if (ashita.fs.exists(p)) then return p; end
    end
    return nil;
end

local function box()
    local s = cfg.small and SIZES.small or SIZES.large;
    return math.floor((scaling.window.w - s.w) / 2), math.floor((scaling.window.h - s.h) / 2), s.w, s.h;
end

local function destroy_ui()
    if (ui.img) then ui.img:destroy(); ui.img = nil; end
    if (ui.sub) then ui.sub:destroy(); ui.sub = nil; end
    ui.fade, ui.last = nil, nil;
end

local function show_subtitle(x, y, text)
    local small = cfg.small;
    local off = small and (248 - (#text * 9) / 2) or (504 - (#text * 15) / 2);
    ui.sub = fonts.new({
        visible = true, can_focus = false, locked = true,
        font_family = 'Candara', font_height = small and 14 or 22, bold = true, italic = true,
        color = argb(ALPHA_MAX), color_outline = 0xC8000000, draw_flags = FontDrawFlags.Outlined,
        position_x = x + off, position_y = y + (small and 280 or 545), text = text,
        background = { visible = false },
    });
end

local function show_ui(id)
    destroy_ui();
    local path = find_image(id);
    if (path == nil) then
        if (st.test) then say(('No picture for zone %s.'):fmt(tostring(id))); end
        return false;
    end
    local x, y, w, h = box();
    ui.img = primitives.new({ visible = false, can_focus = false, locked = true, position_x = x, position_y = y });
    ui.img.texture, ui.img.width, ui.img.height = path, w, h;
    local fade_in = cfg.fadein and not st.test;
    ui.alpha = fade_in and 10 or ALPHA_MAX;
    ui.img.color, ui.img.visible = argb(ui.alpha), true;
    ui.shown_at, ui.fade = os.clock(), fade_in and 'in' or nil;
    if (st.sub_text) then show_subtitle(x, y, st.sub_text); end
    return true;
end

local function start_fade_out()
    if (ui.img == nil) then return; end
    if (ui.sub) then ui.sub:destroy(); ui.sub = nil; end
    ui.fade, ui.last = 'out', nil;
end

----------------------------------------------------------------------------------------------------
-- where you are going (the original's lookups)
----------------------------------------------------------------------------------------------------
local function find_zoneline(rect)
    local list = rect_map[rect];
    if (list == nil) then not_found(); return; end
    local here = cur_zone();
    for _, v in ipairs(list) do
        if (v.from == here) then st.zone_id = v.to; return; end
    end
    st.zone_id = list[1].to;
end

local function mog_exit(region, mode)
    local r = MOG_EXITS[region];
    if (r == nil) then return; end
    if (mode == 127) then
        st.zone_id = 280;                                   -- Mog Garden
    elseif ((mode == 125 or mode == 126) and region <= 3) then
        st.zone_id, st.mog_house = (mode == 125) and 998 or 0, true;   -- floor change
    elseif (r[mode]) then
        st.zone_id = r[mode];
    end
end

local function event_end(d)
    local option = u16(d, 0x08);
    local index  = u16(d, 0x0C);
    local menu   = u16(d, 0x12);
    local zone   = cur_zone();
    local name   = (AshitaCore:GetMemoryManager():GetEntity():GetName(index) or ''):lower();
    if (subs[menu]) then
        local z = subs[menu][zone];
        if (z and not z.zone) then z = z[option]; end
        if (z and z.zone) then st.sub_text = z.sub; else not_found(); end
    end
    if (name == 'burrow investigator') then
        if (option == 1 or option == 2) then st.sub_text = 'Meeble Burrows Dig Site'; end
    elseif (name == 'mog dinghy') then
        if (zone == 280 and option == 1) then
            if (st.entered_from) then
                st.zone_id, st.entered_from = st.entered_from, nil;
            else
                st.mog_house, st.zone_id = true, 0;
            end
        elseif (menu == 808 or menu == 440 or menu == 896) then
            st.entered_from = zone;
        end
    elseif (name == 'shihu-danhu') then
        if (cfg.sdmask) then st.zone_id = 991; end
    end
    if (zone == 3 and menu == 0) then   -- Purgonorgo Isle (Manaclipper, by Vana'diel time)
        local t = vtime.get_game_hours() * 60 + vtime.get_game_minutes();
        st.zone_id = ((t > 400 and t < 540) or (t > 1160 and t < 1260)) and 994 or 999;
    end
end

local function packet_out(e)
    if (standalone()) then return; end
    if (e.id == 0x05E) then
        local rect = u32(e.data, 0x04);
        if (st.mog_house or rect == RECT_MOG_EXIT) then
            st.mog_house, st.zone_id = false, cur_zone();
            mog_exit(u8(e.data, 0x16), u8(e.data, 0x17));
        else
            find_zoneline(rect);
        end
    elseif (e.id == 0x05B) then
        event_end(e.data);
    elseif (e.id == 0x00C) then
        start_fade_out();
    elseif (e.id == 0x0E7) then
        st.logging_out = true;
    end
end

local function packet_in(e)
    if (e.id == 0x00A) then st.logging_out = false; return; end
    if (e.id ~= 0x00B or standalone()) then return; end
    local state = u32(e.data, 0x04);
    if (state == 4) then st.logging_out = false; end   -- logout cancelled
    if (LOGOUT_SKIP[state] or st.logging_out) then return; end
    if (st.zone_id == 0 or st.zone_id == 998) then
        st.mog_house = true;
    else
        if (st.zone_id < 900 or st.zone_id == 999) then st.zone_id = u16(e.data, 0x0C) % 1000; end
        st.mog_house = false;
    end
    if (ui.img == nil) then show_ui(st.zone_id); end
end

local function present()
    if (ui.img == nil) then return; end
    local now = os.clock();
    if (ui.fade == nil and not st.test and now - ui.shown_at > SAFETY_SECS) then start_fade_out(); end
    if (ui.fade == nil) then return; end
    local dt = ui.last and (now - ui.last) or 0;
    ui.last = now;
    if (ui.fade == 'in') then
        ui.alpha = math.min(ALPHA_MAX, ui.alpha + FADE_IN_RATE * dt);
        if (ui.alpha >= ALPHA_MAX) then ui.fade = nil; end
        ui.img.color = argb(ui.alpha);
    else
        ui.alpha = ui.alpha - FADE_OUT_RATE * dt;
        if (ui.alpha <= 0) then
            destroy_ui();
            st.test = false;
            not_found();
        else
            ui.img.color = argb(ui.alpha);
        end
    end
end

-- shows zone id's picture until hidden (nil: hides it)
function TR.test(id)
    if (id == nil) then st.test = false; destroy_ui(); return; end
    st.test = true;
    return show_ui(id);
end
function TR.testing() return st.test and ui.img ~= nil; end

----------------------------------------------------------------------------------------------------
-- /tourist (the original's commands)
----------------------------------------------------------------------------------------------------
local TOGGLES = { static = 'static', small = 'small', fadein = 'fadein', sd = 'sdmask', sdmask = 'sdmask' };
local function command(e)
    local a = e.command:args();
    if (#a == 0 or a[1]:lower() ~= '/tourist') then return; end
    e.blocked = true;
    if (cfg == nil) then return; end
    local sub = (a[2] or ''):lower();
    if (sub == '') then if (TR.on_open ~= nil) then TR.on_open(); end
    elseif (sub == 'test') then
        if (a[3] == nil) then TR.test(nil); say('Picture hidden.'); else TR.test(tonumber(a[3]) or 999); end
    elseif (TOGGLES[sub] ~= nil) then
        local k = TOGGLES[sub];
        cfg[k] = not cfg[k];
        settings.save('tourist');
        say(('%s: %s'):fmt(k, cfg[k] and 'on' or 'off'));
    else
        say('/tourist: open the Tourist page.  small | fadein | sd | static: switch that option.');
        say('/tourist test <zone id>: show that zone\'s picture (/tourist test alone hides it).');
    end
end

----------------------------------------------------------------------------------------------------
-- on / off, settings
----------------------------------------------------------------------------------------------------
local function import()
    if (cfg == nil or cfg.imported) then return; end
    local folder = settings.settings_path():match('([^\\]+)\\+$');
    if (folder == nil or folder == 'defaults') then return; end
    cfg.imported = true;
    local path = ('%sconfig\\addons\\tourist\\%s\\settings.lua'):fmt(AshitaCore:GetInstallPath(), folder);
    if (ashita.fs.exists(path)) then
        local fn = loadfile(path);
        local ok, old = false, nil;
        if (fn ~= nil) then ok, old = pcall(fn); end
        if (ok and type(old) == 'table') then
            for _, k in ipairs({ 'small', 'static', 'fadein', 'sdmask' }) do
                if (type(old[k]) == 'boolean') then cfg[k] = old[k]; end
            end
            if (type(old.static_file) == 'string' and old.static_file:match('^[%w_%-]+$')) then
                cfg.static_file = old.static_file;
            end
            say('Options brought over from the tourist addon.');
        end
    end
    settings.save('tourist');
end

function TR.start()
    if (on) then return; end
    if (rect_map == nil) then
        zonelines, subs, rect_map = require('modules/tourist_zonelines'), require('modules/tourist_subtitles'), { };
        for _, v in pairs(zonelines) do   -- (pairs: one entry is keyed by its id, not an index)
            rect_map[v.id] = rect_map[v.id] or { };
            table.insert(rect_map[v.id], v);
        end
    end
    on, addon_at, dir_cache = true, -10, nil;
    import();
    if (standalone()) then say('The tourist addon is loaded: /addon unload tourist, and this takes over.'); end
end
function TR.stop()
    if (not on) then return; end
    on = false;
    st.test = false;
    pcall(destroy_ui);
end
function TR.running() return on; end
TR.unload = TR.stop;

local report = require('modules/report');
report.hook('packet_out', 'goomui_tourist_out', 'Tourist packets', packet_out, TR.running);
report.hook('packet_in', 'goomui_tourist_in', 'Tourist packets', packet_in, TR.running);
report.hook('d3d_present', 'goomui_tourist', 'Tourist', present, TR.running);
report.hook('command', 'goomui_tourist_cmd', 'Tourist command', command, TR.running);

function TR.set_cfg(s)
    cfg = s;
    if (on) then import(); end
end
function TR.set_bar(b)
    bar_cfg = b;
    if (b ~= nil and b.tourist_on) then TR.start(); else TR.stop(); end
end

----------------------------------------------------------------------------------------------------
-- Settings > Tourist
----------------------------------------------------------------------------------------------------
local ui_p = { zone = { 234 } };

local function toggle(label, key, tip)
    local v = { cfg[key] == true };
    if (imgui.Checkbox(label, v)) then cfg[key] = v[1]; settings.save('tourist'); end
    W.hover(tip);
end

function TR.page()
    local fs = imgui.GetFontSize();
    W.section('Tourist', 'Tourist (Bryenne\'s addon, Ashita port by dev) inside MeebUI: a picture of the zone you '
        .. 'are going to, while it loads. Unload the tourist addon when this is on.');
    local v = { bar_cfg ~= nil and bar_cfg.tourist_on == true };
    if (imgui.Checkbox('Use Tourist##tr_on', v) and bar_cfg ~= nil) then
        bar_cfg.tourist_on = v[1];
        TR.set_bar(bar_cfg);
        settings.save('bar');
    end
    W.hover('This character. Also /tourist. The first time, the tourist addon\'s options for this character are '
        .. 'brought over.');
    if (not on or cfg == nil) then return; end
    if (TR.addon_loaded()) then
        W.warn('The tourist addon is loaded: /addon unload tourist');
        W.hover('While it is loaded this does nothing, so two pictures never show.');
    end
    local dir = TR.picture_dir();
    if (dir == nil) then
        imgui.TextColored(W.accent(), 'No pictures found.');
        W.hover('Tick Tourist pictures on the MeebSuite app\'s Home: they download from Bryenne\'s own tourist '
            .. 'repository into addons\\meebui\\assets\\tourist. A tourist addon folder\'s pictures are used too.');
    else
        imgui.TextDisabled('Pictures: ' .. ((dir:find('meebui', 1, true) ~= nil) and 'MeebUI assets' or 'the tourist addon\'s folder'));
        W.hover(dir .. '\\. Your own pictures: ' .. dir .. '\\custom\\<zone id>.png (or jpg, bmp, tga, dds).');
    end
    local pick = W.choice_row('Size', { { 'large', 'Large (1024 x 582)' }, { 'small', 'Small (512 x 300)' } },
        cfg.small and 'small' or 'large', 'tr_size', W.col());
    if (pick ~= nil) then cfg.small = (pick == 'small'); settings.save('tourist'); end
    toggle('Fade in##tr_fadein', 'fadein', 'The picture fades in instead of showing at once. It always fades out.');
    toggle('Same picture every time##tr_static', 'static', 'Always the default picture (' .. cfg.static_file
        .. '), not the zone\'s.');
    toggle('Keep Shihu-Danhu\'s destination a surprise##tr_sd', 'sdmask', 'Her teleport shows a mystery picture, not '
        .. 'the zone it sends you to.');
    W.section('Try a picture', 'Shows a zone\'s picture now, as it would show when zoning.');
    local n = W.number('Zone id##tr_zone', ui_p.zone[1], 0, 999, { int = true });
    if (n ~= nil) then ui_p.zone[1] = n; end
    imgui.SameLine();
    if (TR.testing()) then
        if (imgui.Button('Hide##tr_hide')) then TR.test(nil); end
    elseif (imgui.Button('Show##tr_show')) then
        TR.test(ui_p.zone[1]);
    end
    W.hover('Also /tourist test <zone id>. 234: Bastok Mines.');
end

return TR;
