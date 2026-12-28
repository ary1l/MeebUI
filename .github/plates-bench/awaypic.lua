-- the target bar while it stands in for a plate off the screen, in each kind's colours, beside your own targeted plate
local th = require('modules/theme'); th.set_ui_scale(1.04); BASE, FONT = 17, 17; cfg.look, cfg.letters, cfg.outline, cfg.name_col = 'small', 'close', 'thin', 'meeb';
for i in pairs(E) do E[i] = nil; end CAM.z = -14; E[1024] = { name = 'Aldine', kind = 'pc', x = 0, z = 0, hp = 98, sid = 100, status = 0 }; group({ 1024 }); TARGET = 1024; ZONE = 289;
RING.cursor_rgb = function () return { 255, 228, 110 }; end
local dl = imgui.GetBackgroundDrawList(); local rd = plates.render; local DL = th.DL;
plates.render = function (R) rd(R);
    for k, v in ipairs({ { 'npc', '11.2', 'Bivouac#4 Administrator', nil }, { 'mob', '14.6', '64%  Robber Crab', 0.64 } }) do
        for m = 0, 1 do local x, y, w, h = 400 + m * 330, 300 + (k - 1) * 52, 290, v[4] and 38 or 24;
            local c = (v[1] == 'mob') and th.u32(60, 16, 20, 200) or th.u32(14, 62, 34, 200); th.plate(dl, x, y, x + w, y + h, c, 'bar');
            if (v[4]) then th.bar(dl, x + 8, y + 22, w - 16, 10, v[4], th.HP_U32[64]); end
            th.text_outlined(dl, x + 10, y + 3, th.u32(120, 230, 120), v[2]); th.text_outlined(dl, x + 52, y + 3, 0xFFFFFFFF, v[3]);
            if (m == 1) then plates.mark_box(dl, x, y, x + w, y + h); end end end end
step(200); shot('away');
