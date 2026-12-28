dofile('pull.lua'); local th = require('modules/theme'); th.set_ui_scale(1.04); BASE, FONT = 17, 17; cfg.width = 96; cfg.show, cfg.mob_bar = 'all', 'engaged'; CAM.z = -8;
pull(1); E[401].name, E[401].wide, E[401].x, E[401].z, E[401].hp, E[401].tall = 'Apollyon Crawler', 5, -1.5, 1, 32, 2.5; DEB[E[401].sid] = { { 13, 33 }, { 164, 418 } }; step(200); shot('big');
