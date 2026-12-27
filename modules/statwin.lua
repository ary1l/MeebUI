--[[
* MeebUI: meeb Status, a read-only page of your character (/meebui status). Its own window, opened and closed by
* command. With 'meeb Status' on (Game UI page, stat_replace), it also takes the place of the game's own status page
* while the game's Status menu is open: the page ('persona ', Character Status) is hidden and this is drawn where it
* was; the menu's list ('statcom ', Status Menu) stays (meeb main menu draws it). Ids: Team-XIUI/XIUIplus
* src/shared/native_menu_windows.hpp. Hidden with the visibility bytes, with a solid patch under it as meeb
* equipment (the game kept drawing parts of its equipment window). Escape closes it with the game's menu.
* Nothing is sent.
*
* Sources:
*   values ........ Ashita v4 IPlayer (plugins/sdk/Ashita.h): GetHPMax, GetMPMax, Get(Main|Sub)Job(Level),
*                   GetJobMasterLevel, GetItemLevel, GetExpCurrent / GetExpNeeded, GetLimitPoints, GetMeritPoints /
*                   GetMeritPointsMax, GetJobPoints / GetJobPointsSpent / GetCapacityPoints (by job), GetStat /
*                   GetStatModifier, GetAttack, GetDefense, GetResist, GetNation, GetRank, GetJobLevel.
*   orders ........ stats STR DEX VIT AGI INT MND CHR, resists Fire Ice Wind Earth Lightning Water Light Dark, nation
*                   0 San d'Oria / 1 Bastok / 2 Windurst: atom0s XiPackets world/server/0x0061.
*   names ......... IResourceManager:GetString('jobs.names_abbr', id), as modules/jobchange.lua.
*   Status pages .. Job Levels 'joblevel', Master Levels 'masterle', Combat Skills 'btlskill', Magic Skills 'mgcskill',
*                   Craft Skills 'trdskill' (GetCraftSkill: GetSkill, GetRank, IsCapped; ranks LandSandBoat craft_rank)
*                   (the dev's probe 12-15; right of the character page). Shown here as a panel right of meeb Status,
*                   the game's page hidden. Values: IPlayer GetJobLevel / GetJobMasterLevel / GetJobMasterFlags (bit =
*                   job id: atom0s XiPackets world/server/0x001B job_mastery_flags) / GetCombatSkill(id):GetSkill(),
*                   IsCapped() (skill ids: Ashita sdk ffxi/player.h combatskills_t). Skills at 0 are left out, as the
*                   game's pages do (dev's screenshots 12-15).
--]]

require('common');
local imgui = require('imgui');
local bit   = require('bit');
local settings = require('settings');
local theme = require('modules/theme');
local ML    = require('modules/menulook');   -- the meeb menus' shared look: panel opacity, title, row icons
local snap  = require('modules/snap');
local U     = require('modules/ui');

local M = { open = false };

local STATS = { 'STR', 'DEX', 'VIT', 'AGI', 'INT', 'MND', 'CHR' };
local NATION = { [0] = 'San d\'Oria', [1] = 'Bastok', [2] = 'Windurst' };
-- the nation's colour on its rank (dev 12-15: red San d'Oria, blue Bastok, green Windurst)
local NATION_COL = { [0] = { 0.95, 0.40, 0.40, 1 }, [1] = { 0.45, 0.65, 1, 1 }, [2] = { 0.45, 0.85, 0.45, 1 } };
local GOLD = { 0.85, 0.75, 0.45, 1 };

local cfg = nil;
local moved = false;
local P_OPEN = { true };

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);
local PANEL_BG = theme.u32(14, 12, 6, 200);
local COVER    = theme.u32(14, 12, 6, 250);
-- the cover patches aren't needed while the meebhide plugin hides the game's pages outright
local function nh_on() local ok, on = pcall(U.native_hide_on); return ok and on == true; end
local SWANT = { ['statcom '] = true, ['statcom2'] = true };   -- the game's Status menu (its list; 'statcom2' in the dev's probe 12-15)
local PWANT = { ['persona '] = true, ['mp_stat '] = true };   -- its character status page (mp_stat: as a monster, dev's screenshot 12-25)
-- the small Master Level / Exemplar Points box the game shows at the top left with the Status list ('level', the dev's
-- probe 12-15; seen drawing beside meeb Status 12-16): hidden with persona. 'levmerit' is the same box in its Limit/
-- Merit form (dev's probe 12-18: 16,208 to 128,296 like 'level', shown 1 1; its number drew over meeb Status'
-- 'Character' line)
local PEEK = { ['level   '] = true, ['levmerit'] = true };
-- Status list pages not drawn meeb yet (the dev's probes 12-15): while one is open, meeb Status stands aside and the
-- game's page shows, so the two don't draw over each other. Merit Points, Trust Ascension (Alter Ego Points), Unity.
local OTHER = { ['meritcat'] = true, ['meritinf'] = true, ['bluehelp'] = true, ['fe_main '] = true, ['fp_cat  '] = true,
    ['fp_info '] = true, ['ut_menu '] = true, ['quest00 '] = true };
-- lists meeb draws itself and hides the game's (mainwin SOLO; Trust Ascension off 12-16); quest00: the meeb lists
-- (mirrorwin) hide the game's Quests page while they draw it
local OTHER_MEEB = { ['quest00 '] = true, ['fp_cat  '] = true, ['fp_cat2 '] = true };
local oout = {};
local sout, pout = {}, {};
-- the Status menu's pages (window id -> title); each one's skills as { id, name }
local PAGES = { joblevel = 'Job Levels', masterle = 'Master Levels', btlskill = 'Combat Skills', mgcskill = 'Magic Skills',
    trdskill = 'Craft Skills', ['profile '] = 'Profile', ['evitem  '] = 'Currencies' };   -- Profile: the dev's probe 12-16 (130,48-382,226)
-- crafts: GetCraftSkill index 0 = Fishing (Ashita sdk ffxi/player.h craftskills_t order; sruon/captain fishmon uses 0),
-- ranks 0-15 (LandSandBoat scripts/enum/craft_rank.lua)
local CRAFTS = { 'Fishing', 'Woodworking', 'Smithing', 'Goldsmithing', 'Clothcraft', 'Leathercraft', 'Bonecraft',
    'Alchemy', 'Cooking', 'Synergy' };
local RANKS = { [0] = 'Amateur', 'Recruit', 'Initiate', 'Novice', 'Apprentice', 'Journeyman', 'Craftsman', 'Artisan',
    'Adept', 'Veteran', 'Expert', 'Authority', 'Luminary', 'Master', 'Grandmaster', 'Legend' };
local PAGEW = {};
for k in pairs(PAGES) do PAGEW[k] = true; end
local page_out, page_hidden = {}, false;
local COMBAT = { { 1, 'Hand-to-Hand' }, { 2, 'Dagger' }, { 3, 'Sword' }, { 4, 'Great Sword' }, { 5, 'Axe' },
    { 6, 'Great Axe' }, { 7, 'Scythe' }, { 8, 'Polearm' }, { 9, 'Katana' }, { 10, 'Great Katana' }, { 11, 'Club' },
    { 12, 'Staff' }, { 22, 'Automaton Melee' }, { 23, 'Automaton Ranged' }, { 24, 'Automaton Magic' },
    { 25, 'Archery' }, { 26, 'Marksmanship' }, { 27, 'Throwing' }, { 28, 'Guarding' }, { 29, 'Evasion' },
    { 30, 'Shield' }, { 31, 'Parrying' } };
local MAGIC = { { 32, 'Divine' }, { 33, 'Healing' }, { 34, 'Enhancing' }, { 35, 'Enfeebling' }, { 36, 'Elemental' },
    { 37, 'Dark' }, { 38, 'Summoning' }, { 39, 'Ninjutsu' }, { 40, 'Singing' }, { 41, 'String' }, { 42, 'Wind' },
    { 43, 'Blue Magic' }, { 44, 'Geomancy' }, { 45, 'Handbell' } };
local BLUE = { 0.55, 0.75, 1, 1 };
local hidden = false;
local mastery = nil;   -- mastery rank from 0x001B (M.packet_in)
local mon = nil;       -- Monstrosity { rank, prestige } from 0x0063 type 3 (M.packet_in)
-- Profile values (dev's screenshot 12-16 of the game's page: Nation, Race, Home Point, Rank + Rank Points, Mastery
-- Rank, Mentor, Monstrosity Gladiator Rank, Prestige):
--   IPlayer GetNation / GetRank / GetRankPoints / GetHomepoint (zone id; 0x0061 BindZoneNo), Ashita sdk Ashita.h
--   race: IEntity GetRace; ids LandSandBoat scripts/enum/race.lua (1 Hume M .. 8 Galka)
--   Monstrosity: atom0s XiPackets world/server/0x0063 type 0x03, data at +0x08: flags u32 +0x04 (rank = (flags >> 2)
--   & 3: Gla, CG, HCG as listed there), prestige u32 +0x0C (& 0xFFFF). Shown once the server sends it (login, zone).
--   Rank points: the raw value; how full the game's bar is per rank is not checked, so no bar.
--   Mentor flag colour: left out (0x001B mastery_rank above 10 picks the flag; not checked which colour is which).
local RACES = { 'Hume (M)', 'Hume (F)', 'Elvaan (M)', 'Elvaan (F)', 'Tarutaru (M)', 'Tarutaru (F)', 'Mithra', 'Galka' };
-- Currencies / Currencies 2 ('evitem  ' both, docs/native-window-ids.md): the game asks the server (0x010F / 0x0115) when
-- the page opens and draws the reply (0x0113 / 0x0118) without keeping it (atom0s XiPackets world/server 0x0113,
-- 0x0118). Offsets below are from those layouts (packet start, header included); names follow XiPackets' field names,
-- not the game's own text. Only the ones above 0 are listed. Which page: the last of the two packets to arrive.
local CUR1 = {
    { 0x04, 'i4', 'Conquest Points (San d\'Oria)' }, { 0x08, 'i4', 'Conquest Points (Bastok)' },
    { 0x0C, 'i4', 'Conquest Points (Windurst)' }, { 0x10, 'u2', 'Beastmen\'s Seals' },
    { 0x12, 'u2', 'Kindred\'s Seals' }, { 0x14, 'u2', 'Kindred\'s Crests' }, { 0x16, 'u2', 'High Kindred\'s Crests' },
    { 0x18, 'u2', 'Sacred Kindred\'s Crests' }, { 0x1A, 'u2', 'Ancient Beastcoins' }, { 0x1C, 'u2', 'Valor Points' },
    { 0x1E, 'u2', 'Scylds' }, { 0x20, 'i4', 'Guild Points (Fishing)' }, { 0x24, 'i4', 'Guild Points (Woodworking)' },
    { 0x28, 'i4', 'Guild Points (Smithing)' }, { 0x2C, 'i4', 'Guild Points (Goldsmithing)' },
    { 0x30, 'i4', 'Guild Points (Weaving)' }, { 0x34, 'i4', 'Guild Points (Leathercraft)' },
    { 0x38, 'i4', 'Guild Points (Bonecraft)' }, { 0x3C, 'i4', 'Guild Points (Alchemy)' },
    { 0x40, 'i4', 'Guild Points (Cooking)' }, { 0x44, 'i4', 'Cinders' }, { 0x48, 'u1', 'Fire Fewell' },
    { 0x49, 'u1', 'Ice Fewell' }, { 0x4A, 'u1', 'Wind Fewell' }, { 0x4B, 'u1', 'Earth Fewell' },
    { 0x4C, 'u1', 'Lightning Fewell' }, { 0x4D, 'u1', 'Water Fewell' }, { 0x4E, 'u1', 'Light Fewell' },
    { 0x4F, 'u1', 'Dark Fewell' }, { 0x50, 'i4', 'Ballista Points' }, { 0x54, 'i4', 'Fellow Points' },
    { 0x58, 'u2', 'Chocobucks (San d\'Oria)' }, { 0x5A, 'u2', 'Chocobucks (Bastok)' },
    { 0x5C, 'u2', 'Chocobucks (Windurst)' }, { 0x5E, 'u2', 'Daily Tally' }, { 0x60, 'i4', 'Research Marks' },
    { 0x64, 'u1', 'Wizened Tunnel Worms' }, { 0x65, 'u1', 'Wizened Morion Worms' },
    { 0x66, 'u1', 'Wizened Phantom Worms' }, { 0x68, 'i4', 'Moblin Marbles' }, { 0x6C, 'u2', 'Infamy' },
    { 0x6E, 'u2', 'Prestige' }, { 0x70, 'i4', 'Legion Points' }, { 0x74, 'i4', 'Sparks Of Eminence' },
    { 0x78, 'i4', 'Shining Stars' }, { 0x7C, 'i4', 'Imperial Standing' }, { 0x80, 'i4', 'Assault Points (Leujaoam)' },
    { 0x84, 'i4', 'Assault Points (Mamool Ja T.G.)' }, { 0x88, 'i4', 'Assault Points (Lebros)' },
    { 0x8C, 'i4', 'Assault Points (Periqia)' }, { 0x90, 'i4', 'Assault Points (Ilrusi Atoll)' },
    { 0x94, 'i4', 'Tokens' }, { 0x98, 'i4', 'Zeni' }, { 0x9C, 'i4', 'Jettons' }, { 0xA0, 'i4', 'Therion Ichor' },
    { 0xA4, 'i4', 'Allied Notes' }, { 0xA8, 'u2', 'Copper Aman Vouchers' }, { 0xAA, 'u2', 'Login Points' },
    { 0xAC, 'i4', 'Cruor' }, { 0xB0, 'i4', 'Resistance Credits' }, { 0xB4, 'i4', 'Dominion Notes' },
    { 0xB8, 'u1', 'Echelon Trophies (5th)' }, { 0xB9, 'u1', 'Echelon Trophies (4th)' },
    { 0xBA, 'u1', 'Echelon Trophies (3rd)' }, { 0xBB, 'u1', 'Echelon Trophies (2nd)' },
    { 0xBC, 'u1', 'Echelon Trophies (1st)' }, { 0xBD, 'u1', 'Cave Conservation Points' },
    { 0xBE, 'u1', 'Imperial Army ID Tags' }, { 0xBF, 'u1', 'OP Credits' }, { 0xC0, 'i4', 'Traverser Stones' },
    { 0xC4, 'i4', 'Voidstones' }, { 0xC8, 'i4', 'Kupofried\'s Corundums' }, { 0xCC, 'u1', 'Moblin Pheromone Sacks' },
    { 0xCE, 'u1', 'Rem\'s Tale Ch. 1' }, { 0xCF, 'u1', 'Rem\'s Tale Ch. 2' }, { 0xD0, 'u1', 'Rem\'s Tale Ch. 3' },
    { 0xD1, 'u1', 'Rem\'s Tale Ch. 4' }, { 0xD2, 'u1', 'Rem\'s Tale Ch. 5' }, { 0xD3, 'u1', 'Rem\'s Tale Ch. 6' },
    { 0xD4, 'u1', 'Rem\'s Tale Ch. 7' }, { 0xD5, 'u1', 'Rem\'s Tale Ch. 8' }, { 0xD6, 'u1', 'Rem\'s Tale Ch. 9' },
    { 0xD7, 'u1', 'Rem\'s Tale Ch. 10' }, { 0xD8, 'b0.9', 'Bloodshed Plans' }, { 0xD8, 'b9.9', 'Umbrage Plans' },
    { 0xD8, 'b18.9', 'Ritualistic Plans' }, { 0xD8, 'b27.9', 'Tutelary Plans' }, { 0xD8, 'b36.9', 'Primacy Plans' },
    { 0xE0, 'u2', 'Reclamation Marks' }, { 0xE4, 'i4', 'Unity Accolades' }, { 0xE8, 'u2', 'Fire Crystals (stored)' },
    { 0xEA, 'u2', 'Ice Crystals (stored)' }, { 0xEC, 'u2', 'Wind Crystals (stored)' },
    { 0xEE, 'u2', 'Earth Crystals (stored)' }, { 0xF0, 'u2', 'Lightning Crystals (stored)' },
    { 0xF2, 'u2', 'Water Crystals (stored)' }, { 0xF4, 'u2', 'Light Crystals (stored)' },
    { 0xF6, 'u2', 'Dark Crystals (stored)' }, { 0xF8, 'u2', 'Deeds' },
};
local CUR2 = {
    { 0x04, 'i4', 'Bayld' }, { 0x08, 'u2', 'Kinetic Units' }, { 0x0A, 'u1', 'Coalition Imprimaturs' },
    { 0x0B, 'u1', 'Mystical Canteens' }, { 0x0C, 'i4', 'Obsidian Fragments' }, { 0x10, 'u2', 'Lebondopt Wings' },
    { 0x12, 'u2', 'Pulchridopt Wings' }, { 0x14, 'i4', 'Mweya Plasm Corpuscles' }, { 0x18, 'u1', 'Ghastly Stones' },
    { 0x19, 'u1', 'Ghastly Stones +1' }, { 0x1A, 'u1', 'Ghastly Stones +2' }, { 0x1B, 'u1', 'Verdigris Stones' },
    { 0x1C, 'u1', 'Verdigris Stones +1' }, { 0x1D, 'u1', 'Verdigris Stones +2' }, { 0x1E, 'u1', 'Wailing Stones' },
    { 0x1F, 'u1', 'Wailing Stones +1' }, { 0x20, 'u1', 'Wailing Stones +2' }, { 0x21, 'u1', 'Snowslit Stones' },
    { 0x22, 'u1', 'Snowslit Stones +1' }, { 0x23, 'u1', 'Snowslit Stones +2' }, { 0x24, 'u1', 'Snowtip Stones' },
    { 0x25, 'u1', 'Snowtip Stones +1' }, { 0x26, 'u1', 'Snowtip Stones +2' }, { 0x27, 'u1', 'Snowdim Stones' },
    { 0x28, 'u1', 'Snowdim Stones +1' }, { 0x29, 'u1', 'Snowdim Stones +2' }, { 0x2A, 'u1', 'Snoworb Stones' },
    { 0x2B, 'u1', 'Snoworb Stones +1' }, { 0x2C, 'u1', 'Snoworb Stones +2' }, { 0x2D, 'u1', 'Leafslit Stones' },
    { 0x2E, 'u1', 'Leafslit Stones +1' }, { 0x2F, 'u1', 'Leafslit Stones +2' }, { 0x30, 'u1', 'Leaftip Stones' },
    { 0x31, 'u1', 'Leaftip Stones +1' }, { 0x32, 'u1', 'Leaftip Stones +2' }, { 0x33, 'u1', 'Leafdim Stones' },
    { 0x34, 'u1', 'Leafdim Stones +1' }, { 0x35, 'u1', 'Leafdim Stones +2' }, { 0x36, 'u1', 'Leaforb Stones' },
    { 0x37, 'u1', 'Leaforb Stones +1' }, { 0x38, 'u1', 'Leaforb Stones +2' }, { 0x39, 'u1', 'Duskslit Stones' },
    { 0x3A, 'u1', 'Duskslit Stones +1' }, { 0x3B, 'u1', 'Duskslit Stones +2' }, { 0x3C, 'u1', 'Dusktip Stones' },
    { 0x3D, 'u1', 'Dusktip Stones +1' }, { 0x3E, 'u1', 'Dusktip Stones +2' }, { 0x3F, 'u1', 'Duskdim Stones' },
    { 0x40, 'u1', 'Duskdim Stones +1' }, { 0x41, 'u1', 'Duskdim Stones +2' }, { 0x42, 'u1', 'Duskorb Stones' },
    { 0x43, 'u1', 'Duskorb Stones +1' }, { 0x44, 'u1', 'Duskorb Stones +2' }, { 0x45, 'u1', 'Pellucid Stones' },
    { 0x46, 'u1', 'Fern Stones' }, { 0x47, 'u1', 'Taupe Stones' }, { 0x48, 'u2', 'Mellidopt Wings' },
    { 0x4A, 'u2', 'Escha Beads' }, { 0x4C, 'i4', 'Escha Silt' }, { 0x50, 'i4', 'Potpourri' },
    { 0x54, 'i4', 'Hallmarks' }, { 0x58, 'i4', 'Total Hallmarks' }, { 0x5C, 'i4', 'Badges Of Gallantry' },
    { 0x60, 'i4', 'Crafter Points' }, { 0x64, 'u1', 'Fire Crystals (set)' }, { 0x65, 'u1', 'Ice Crystals (set)' },
    { 0x66, 'u1', 'Wind Crystals (set)' }, { 0x67, 'u1', 'Earth Crystals (set)' },
    { 0x68, 'u1', 'Lightning Crystals (set)' }, { 0x69, 'u1', 'Water Crystals (set)' },
    { 0x6A, 'u1', 'Light Crystals (set)' }, { 0x6B, 'u1', 'Dark Crystals (set)' }, { 0x6C, 'u1', 'MC-I-SR01s (set)' },
    { 0x6D, 'u1', 'MC-I-SR02s (set)' }, { 0x6E, 'u1', 'MC-I-SR03s (set)' },
    { 0x6F, 'u1', 'Liquefaction Spheres (set)' }, { 0x70, 'u1', 'Induration Spheres (set)' },
    { 0x71, 'u1', 'Detonation Spheres (set)' }, { 0x72, 'u1', 'Scission Spheres (set)' },
    { 0x73, 'u1', 'Impaction Spheres (set)' }, { 0x74, 'u1', 'Reverberation Spheres (set)' },
    { 0x75, 'u1', 'Transfixion Spheres (set)' }, { 0x76, 'u1', 'Compression Spheres (set)' },
    { 0x77, 'u1', 'Fusion Spheres (set)' }, { 0x78, 'u1', 'Distortion Spheres (set)' },
    { 0x79, 'u1', 'Fragmentation Spheres (set)' }, { 0x7A, 'u1', 'Gravitation Spheres (set)' },
    { 0x7B, 'u1', 'Light Spheres (set)' }, { 0x7C, 'u1', 'Darkness Spheres (set)' },
    { 0x80, 'i4', 'Silver Aman Vouchers' }, { 0x84, 'i4', 'Domain Points' }, { 0x88, 'i4', 'Domain Points (today)' },
    { 0x8C, 'i4', 'Mog Segments' }, { 0x90, 'i4', 'Gallimaufry' },
};
local cur = nil;   -- { page = 1 or 2, rows = { { name, value }, ... } }
local MON_RANK = { [0] = 'Gladiator', 'Champion Gladiator', 'High Champion Gladiator' };
local V1, V2 = { 0, 0 }, { 0, 0 };

local mm = AshitaCore:GetMemoryManager();
local rm = AshitaCore:GetResourceManager();

local function abbr(id) return (id == 23) and 'MON' or rm:GetString('jobs.names_abbr', id) or ('#' .. tostring(id)); end

local function call(o, f, ...)
    local ok, v = pcall(o[f], o, ...);
    return ok and v or nil;
end

local GREEN, RED = { 0.45, 0.85, 0.45, 1 }, { 0.95, 0.45, 0.4, 1 };
-- one thin bar with its label and numbers on it: cur / max, filled in col (rgb 0-255)
local PV1, PV2 = { 0, 0 }, { 0, 0 };
local function prog(label, cur, max, col)
    if (max == nil or max <= 0) then return; end
    local f = math.max(0, math.min(1, cur / max));
    local w = imgui.GetContentRegionAvail();
    if (type(w) == 'table') then w = w.x or w[1]; end
    w = math.max(theme.px(160), w or 0);
    local h = math.floor(imgui.GetFontSize() * 0.9 + 0.5);
    local x, y = imgui.GetCursorScreenPos();
    local dl = imgui.GetWindowDrawList();
    PV1[1], PV1[2], PV2[1], PV2[2] = x, y, x + w, y + h;
    theme.DL.AddRectFilled(dl, PV1, PV2, theme.u32(0, 0, 0, 120), theme.px(3));
    PV2[1] = x + math.floor(w * f + 0.5);
    if (f > 0) then theme.DL.AddRectFilled(dl, PV1, PV2, theme.u32(col[1], col[2], col[3], 200), theme.px(3)); end
    local txt = ('%s  %d / %d'):format(label, cur, max);
    PV1[1], PV1[2] = x + theme.px(4), y + math.floor((h - imgui.GetFontSize()) / 2);
    theme.DL.AddText(dl, PV1, theme.u32(255, 255, 255, 235), txt);
    imgui.Dummy({ w, h + theme.px(2) });
end

local function body(pl)
    local party = mm:GetParty();
    local name = party and party:GetMemberName(0) or '';
    local mj, sj = call(pl, 'GetMainJob') or 0, call(pl, 'GetSubJob') or 0;
    local ml, sl = call(pl, 'GetMainJobLevel') or 0, call(pl, 'GetSubJobLevel') or 0;
    imgui.TextColored(GOLD, name);
    local title = U.title_name(pl);
    if (title ~= nil) then imgui.SameLine(); imgui.TextDisabled(title); end
    local rows = {};
    rows[#rows + 1] = { 'Job', ('%s%d'):format(abbr(mj), ml) .. ((sj ~= 0 and sj ~= 23) and ('/%s%d'):format(abbr(sj), sl) or '') };
    if (mj == 23) then
        local okh, sp, inf = pcall(function () return require('modules/homewin').monster(); end);
        if (okh and sp ~= nil) then rows[#rows + 1] = { 'Species', sp }; end
        if (okh and inf ~= nil) then rows[#rows + 1] = { 'Infamy', inf }; end
    end
    local master = (mj ~= 23) and call(pl, 'GetJobMasterLevel', mj) or 0;
    if (master > 0) then rows[#rows + 1] = { 'Master level', master }; end
    -- 0x0061 ilvl: the client adds 99 when it is 1 or more (atom0s XiPackets); seen 12-16: 20 here, ILv 119 in game
    local il = call(pl, 'GetItemLevel') or 0;
    if (il > 0) then rows[#rows + 1] = { 'Item level', il + 99 }; end
    rows[#rows + 1] = { 'HP', call(pl, 'GetHPMax') or 0 };
    rows[#rows + 1] = { 'MP', call(pl, 'GetMPMax') or 0 };
    -- (EXP: the bar under these rows)
    if (ml >= 75) then
        rows[#rows + 1] = { 'Merits', ('%d / %d'):format(call(pl, 'GetMeritPoints') or 0, call(pl, 'GetMeritPointsMax') or 0) };
        rows[#rows + 1] = { 'Limit points', call(pl, 'GetLimitPoints') or 0 };
    end
    -- the lesser rows (dev 12-16: a lot in a small space): on hover of Character's '(more)'
    local more = {};
    if (ml >= 99) then
        rows[#rows + 1] = { 'Job points', call(pl, 'GetJobPoints', mj) or 0 };
        more[#more + 1] = ('Job points spent  %d'):format(call(pl, 'GetJobPointsSpent', mj) or 0);
        more[#more + 1] = ('Capacity points  %d'):format(call(pl, 'GetCapacityPoints', mj) or 0);
    end
    local nat = call(pl, 'GetNation');
    imgui.TextColored({ 0.55, 0.75, 1, 1 }, 'Character');
    imgui.SameLine();
    imgui.TextColored(NATION_COL[nat] or { 0.8, 0.8, 0.8, 1 }, ('Rank %d'):format(call(pl, 'GetRank') or 0));
    if (imgui.IsItemHovered()) then imgui.SetTooltip(NATION[nat] or 'Nation not known'); end
    imgui.SameLine();
    imgui.TextColored({ 0.55, 0.75, 1, 1 }, 'Mastery');
    imgui.SameLine();
    imgui.Text(mastery and tostring(mastery) or '?');
    if (imgui.IsItemHovered()) then imgui.SetTooltip(mastery and 'Mastery rank (Status > Profile)'
        or 'Mastery rank: shows after your next zone or job change'); end
    if (#more > 0) then
        imgui.SameLine();
        imgui.TextDisabled('(more)');
        if (imgui.IsItemHovered()) then imgui.SetTooltip(table.concat(more, '\n')); end
    end
    U.stat_grid('##mst_core', nil, rows, 2, imgui.CalcTextSize('Master level'));
    -- progress bars (dev 12-16, QoL): EXP to the next level; at 99, limit points to the next merit (10,000 LP = 1 merit,
    -- bg-wiki Merit Points) when limit mode is on, and capacity points to the next job point (30,000 CP = 1 JP, bg-wiki
    -- Job Points)
    if (ml < 99 or call(pl, 'GetIsLimitModeEnabled') ~= true) then
        prog('EXP', call(pl, 'GetExpCurrent') or 0, call(pl, 'GetExpNeeded') or 0, theme.P.tp_rdy);
    else
        prog('Next merit', call(pl, 'GetLimitPoints') or 0, 10000, theme.P.mp or theme.P.tp_rdy);
    end
    if (ml >= 99) then prog('Next job point', call(pl, 'GetCapacityPoints', mj) or 0, 30000, theme.P.hp_full or theme.P.tp_rdy); end
    -- exemplar points to the next master level (dev 12-17: the game's Master Level box is hidden with meeb Status).
    -- Ashita SDK IPlayer GetMasteryFlags / GetMasteryExp / GetMasteryExpNeeded, from 0x0061 masteryinfo_t (atom0s
    -- XiPackets): flags 0x01 Master Levels unlocked, 0x02 this job capped on exemplar points
    local mf = call(pl, 'GetMasteryFlags') or 0;
    if (ml >= 99 and bit.band(mf, 0x01) ~= 0) then
        local ep, need = call(pl, 'GetMasteryExp') or 0, call(pl, 'GetMasteryExpNeeded') or 0;
        if (bit.band(mf, 0x02) ~= 0) then prog('Exemplar (capped)', math.max(need, 1), math.max(need, 1), theme.P.mp or theme.P.tp_rdy);
        elseif (need > 0) then prog('Exemplar points', ep, need, theme.P.mp or theme.P.tp_rdy); end
    end
    -- base, then the bonus from gear and buffs in green (red when lowered), as the game's page
    rows = {};
    for i, s in ipairs(STATS) do
        local b, m = call(pl, 'GetStat', i - 1) or 0, call(pl, 'GetStatModifier', i - 1) or 0;
        rows[#rows + 1] = { s, b, nil, (m ~= 0) and ((m > 0 and '+' or '') .. m) or nil, (m < 0) and RED or GREEN };
    end
    rows[#rows + 1] = { 'Attack', call(pl, 'GetAttack') or 0 };
    rows[#rows + 1] = { 'Defense', call(pl, 'GetDefense') or 0 };
    U.stat_grid('##mst_attr', 'Attributes', rows, 3, imgui.CalcTextSize('Master level') * 0.5);
    -- (resistances: on meeb Equipment, not here, dev 12-15)
end

local function skill_rows(pl, list)
    local rows = {};
    for _, k in ipairs(list) do
        local ok, v, cap = pcall(function ()
            local sk = pl:GetCombatSkill(k[1]);
            return sk:GetSkill(), sk:IsCapped();
        end);
        if (ok and v ~= nil and v > 0) then rows[#rows + 1] = { k[2], v, cap and GOLD or nil }; end
    end
    return rows;
end

local function profile_body(pl)
    local nat = call(pl, 'GetNation');
    local rows = {};
    rows[#rows + 1] = { 'Nation', NATION[nat] or '?', NATION_COL[nat] };
    local party = mm:GetParty();
    local ti = party and call(party, 'GetMemberTargetIndex', 0) or nil;
    local race = (ti ~= nil) and call(mm:GetEntity(), 'GetRace', ti) or nil;
    rows[#rows + 1] = { 'Race', RACES[race] or '?' };
    local hp = call(pl, 'GetHomepoint');
    rows[#rows + 1] = { 'Home point', (hp ~= nil and hp ~= 0) and (rm:GetString('zones.names', hp) or ('Zone ' .. hp)) or '?' };
    rows[#rows + 1] = { 'Rank', call(pl, 'GetRank') or 0, NATION_COL[nat] };
    rows[#rows + 1] = { 'Rank points', call(pl, 'GetRankPoints') or 0 };
    rows[#rows + 1] = { 'Mastery rank', mastery or '?' };
    U.stat_grid('##mst_profile', nil, rows, 1, imgui.CalcTextSize('Gladiator rank'));
    rows = {
        { 'Gladiator rank', mon and (MON_RANK[mon[1]] or '?') or '?' },
        { 'Prestige', mon and mon[2] or '?' },
    };
    U.stat_grid('##mst_mons', 'Monstrosity', rows, 1, imgui.CalcTextSize('Gladiator rank'));
    if (mastery == nil or mon == nil) then imgui.TextDisabled('? shows after your next zone.'); end
end

local function rd(d, o, k)
    local b1, b2, b3, b4 = d:byte(o + 1, o + 4);
    if (k == 'u1') then return b1; end
    if (k == 'u2') then return b1 + b2 * 256; end
    local v = b1 + b2 * 256 + b3 * 65536 + b4 * 16777216;
    if (k == 'i4' and v >= 2147483648) then v = v - 4294967296; end
    if (k:sub(1, 1) == 'b') then   -- 'bN.W': W bits from bit N of a uint64 at o
        local n, w = k:match('^b(%d+)%.(%d+)$');
        local hi = rd(d, o + 4, 'u4');
        local all = v + hi * 4294967296;
        return math.floor(all / 2 ^ tonumber(n)) % 2 ^ tonumber(w);
    end
    return v;
end

local function currency_body()
    if (cur == nil) then imgui.TextDisabled('Waiting for the server: close and open the page again.'); return; end
    if (#cur.rows == 0) then imgui.TextDisabled('None yet.'); return; end
    local fs = imgui.GetFontSize();
    local function tw(t) local x = imgui.CalcTextSize(t); return (type(x) == 'table') and (x.x or x[1]) or x; end
    local nw, vw = 0, 0;
    for _, r in ipairs(cur.rows) do
        nw = math.max(nw, tw(r[1]));
        vw = math.max(vw, tw(tostring(r[2])));
    end
    local w = 2 * (nw + vw + fs * 1.8 + 16) + fs;
    local h = math.min(math.ceil(#cur.rows / 2), 18) * (imgui.GetTextLineHeightWithSpacing() + 2) + fs * 0.5;
    -- no border: 0 on Ashita 4.3+ (child flags), false before (as choicewin); a bare false crashed on 4.3 (dev 12-17)
    if (imgui.BeginChild('##mst_cur', { w, h }, ((ashita.interface_version or 0) >= 4.3) and 0 or false)) then U.stat_grid('##mst_cur_g', nil, cur.rows, 2); end
    imgui.EndChild();
end

local function page_body(pl, id)
    local mj, sj = call(pl, 'GetMainJob') or 0, call(pl, 'GetSubJob') or 0;
    local rows = {};
    if (id == 'profile ') then profile_body(pl); return;
    elseif (id == 'evitem  ') then currency_body(); return;
    elseif (id == 'joblevel' or id == 'masterle') then
        local flags = call(pl, 'GetJobMasterFlags') or 0;
        for j = 1, 22 do
            local name = rm:GetString('jobs.names', j) or abbr(j);
            local c = (j == mj) and GOLD or ((j == sj) and BLUE or nil);
            if (id == 'joblevel') then
                rows[#rows + 1] = { name, call(pl, 'GetJobLevel', j) or 0, c };
            elseif (bit.band(flags, bit.lshift(1, j)) ~= 0) then
                rows[#rows + 1] = { name, call(pl, 'GetJobMasterLevel', j) or 0, c };
            end
        end
        -- as a monster: its species' levels first (dev 12-25: "how can i see my monstrosity job levels tho")
        if (id == 'joblevel' and mj == 23) then
            local okl, lv = pcall(function () return require('modules/homewin').levels(); end);
            if (okl and lv ~= nil and lv[1] ~= nil) then
                local t = {};
                for _, r in ipairs(lv) do t[#t + 1] = { r[1], r[2], GOLD }; end
                U.stat_grid('##mst_monlv', 'Monstrosity', t, 2);
                U.stat_grid('##mst_page_' .. id, 'Jobs', rows, 2);
                return;
            end
        end
        if (#rows == 0) then imgui.TextDisabled('No job mastered yet.'); return; end
    elseif (id == 'trdskill') then   -- one column: craft, rank, (skill); capped in gold
        local fs = imgui.GetFontSize();
        local x0 = imgui.GetCursorPosX();
        for i, name in ipairs(CRAFTS) do
            local ok, v, rk, cap = pcall(function ()
                local c = pl:GetCraftSkill(i - 1);
                return c:GetSkill(), c:GetRank(), c:IsCapped();
            end);
            if (ok and v ~= nil) then
                local c = cap and GOLD or { 1, 1, 1, 1 };
                imgui.SetCursorPosX(x0);
                imgui.TextColored(c, name);
                imgui.SameLine(x0 + fs * 7);
                imgui.TextColored(c, RANKS[rk] or ('rank ' .. tostring(rk)));
                local t = ('(%d)'):format(v);
                imgui.SameLine(x0 + fs * 13.5 - imgui.CalcTextSize(t));
                imgui.TextColored(c, t);
            end
        end
        return;
    else
        rows = skill_rows(pl, (id == 'btlskill') and COMBAT or MAGIC);
        if (#rows == 0) then imgui.TextDisabled('None yet.'); return; end
        imgui.TextDisabled('Gold: capped for your level.');
    end
    U.stat_grid('##mst_page_' .. id, nil, rows, 2);
end

-- The open Status page (id), in meeb Status' place (sx, sy: its top left), Status itself not drawn meanwhile (dev
-- 12-18: Currencies beside Status was big and cluttered; "render on top of status and hide status when its active")
local function draw_page(id, sx, sy)
    imgui.SetNextWindowPos({ sx, sy }, ImGuiCond_Always);
    -- moves as Status does (Move windows), the same saved place: the page sits where Status is (dev 12-19: the
    -- Profile page couldn't be moved)
    snap.raise('stat');
    snap.pre('stat', true);
    local fp = theme.font_push((tonumber(cfg.stat_fs) or 100) / 100);
    if (imgui.Begin('##meebui_stat_page', P_OPEN, FLAGS)) then
        snap.post('stat', snap.all);
        snap.grab('stat');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('stat')) then
            if (wx ~= cfg.stat_x or wy ~= cfg.stat_y) then cfg.stat_x, cfg.stat_y, moved = wx, wy, true; end
        elseif (moved) then
            moved = false;
            pcall(settings.save, 'bar');
        end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        M.rect, M.rect_at = { wx, wy, wx + ww, wy + wh }, os.clock();
        ML.title((id == 'evitem  ' and cur ~= nil and cur.page == 2) and 'Currencies 2' or PAGES[id]);
        local pl = mm:GetPlayer();
        if (pl ~= nil) then page_body(pl, id); end
    end
    imgui.End();
    theme.font_pop(fp);
end

local function draw(native, page)
    local d = imgui.GetIO().DisplaySize;
    -- a solid patch over the game's page, under every ImGui window; only while meeb Status sits there: once moved the
    -- patch was a black box left behind (dev 12-16), and the visibility bytes hide the page on their own
    if (native and cfg.stat_x == nil and not nh_on()) then
        V1[1], V1[2] = math.floor(pout[2] * d.x), math.floor(pout[3] * d.y);
        V2[1], V2[2] = math.ceil(pout[4] * d.x), math.ceil(pout[5] * d.y);
        theme.DL.AddRectFilled(imgui.GetBackgroundDrawList(), V1, V2, COVER, theme.px(4));
    end
    local ex, ey = tonumber(cfg.stat_x), tonumber(cfg.stat_y);
    if (ex == nil or ey == nil) then
        if (native) then ex, ey = math.floor(pout[2] * d.x), math.floor(pout[3] * d.y);
        else ex, ey = math.floor(d.x * 0.30), math.floor(d.y * 0.20); end
    end
    if (page ~= nil) then draw_page(page, ex, ey); return; end   -- a Status page open: it takes Status' place
    imgui.SetNextWindowPos({ ex, ey }, ImGuiCond_Always);
    snap.raise('stat');
    snap.pre('stat', true);
    local fp = theme.font_push((tonumber(cfg.stat_fs) or 100) / 100);
    if (imgui.Begin('##meebui_stat', P_OPEN, FLAGS)) then
        snap.post('stat', snap.all);
        snap.grab('stat');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('stat')) then
            if (wx ~= cfg.stat_x or wy ~= cfg.stat_y) then cfg.stat_x, cfg.stat_y, moved = wx, wy, true; end
        elseif (moved) then
            moved = false;
            pcall(settings.save, 'bar');
        end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');   -- meeb Commands' look
        ML.title('Status');
        local pl = mm:GetPlayer();
        if (pl == nil) then imgui.TextDisabled('Not loaded yet.'); else body(pl); end
        if (not native and ML.close('##gstat_close')) then M.open = false; end
        M.rect, M.rect_at = { wx, wy, wx + ww, wy + wh }, os.clock();
    end
    imgui.End();
    theme.font_pop(fp);
end

function M.render()
    if (cfg == nil) then return; end
    local native = false;
    if (cfg.stat_replace == true) then
        local okS, nS = pcall(U.game_windows, SWANT, sout, false, true);   -- true: still open while hidden
        local okP, nP = pcall(U.game_windows, PWANT, pout, false, true);
        native = okS and okP and nS > 0 and nP > 0;
        if (native) then
            local okO, nO = pcall(U.game_windows, OTHER, oout, false, false);   -- false: only while shown
            if (okO and nO > 0) then native = false; end
            -- meeb's own lists for these hide the game's (modules/mainwin.lua SOLO): open counts there
            local okM, nM = pcall(U.game_windows, OTHER_MEEB, oout, false, true);
            if (okM and nM > 0) then native = false; end
        end
    end
    if (native) then pcall(U.game_windows_vis, PWANT, 0); pcall(U.game_windows_vis, PEEK, 0); hidden = true;
    elseif (hidden) then pcall(U.game_windows_vis, PWANT, 1); pcall(U.game_windows_vis, PEEK, 1); hidden = false; end
    -- a page picked from the Status list: hidden, drawn in meeb Status' place instead of it
    local np = 0;
    if (native) then
        local okp, n = pcall(U.game_windows, PAGEW, page_out, false, true);
        np = okp and n or 0;
    end
    if (native or M.open) then draw(native, (np > 0) and page_out[1] or nil); end
    if (np > 0) then
        pcall(U.game_windows_vis, PAGEW, 0); page_hidden = true;
        local d = imgui.GetIO().DisplaySize;
        V1[1], V1[2] = math.floor(page_out[2] * d.x), math.floor(page_out[3] * d.y);   -- a patch over the game's page
        V2[1], V2[2] = math.ceil(page_out[4] * d.x), math.ceil(page_out[5] * d.y);
        if (cfg.stat_x == nil and not nh_on()) then theme.DL.AddRectFilled(imgui.GetBackgroundDrawList(), V1, V2, COVER, theme.px(4)); end
    elseif (page_hidden) then
        pcall(U.game_windows_vis, PAGEW, 1); page_hidden = false;
    end
end

-- Unload or switched off: the game's page shows again.
function M.restore()
    if (hidden) then pcall(U.game_windows_vis, PWANT, 1); pcall(U.game_windows_vis, PEEK, 1); hidden = false; end
    if (page_hidden) then pcall(U.game_windows_vis, PAGEW, 1); page_hidden = false; end
end

function M.set_cfg(t) cfg = t; end

-- Mastery rank: 0x001B mastery_rank (u8 at 0x66; 0-10, more than 10 also carries the mentor flag, so % 10;
-- atom0s XiPackets world/server/0x001B). No Ashita getter, so it shows once the server sends 0x001B (login, zone,
-- job change).
function M.packet_in(e)
    if (e.id == 0x113 or e.id == 0x118) then
        local d = e.data;
        local list = (e.id == 0x113) and CUR1 or CUR2;
        if (d == nil or #d < list[#list][1] + 4) then return; end
        local rows = {};
        for _, f in ipairs(list) do
            local ok, v = pcall(rd, d, f[1], f[2]);
            if (ok and v ~= nil and v ~= 0) then rows[#rows + 1] = { f[3], v }; end
        end
        cur = { page = (e.id == 0x113) and 1 or 2, rows = rows };
        return;
    end
    if (e.id == 0x063) then
        local d = e.data;
        if (d ~= nil and #d >= 0x18 and (d:byte(5) + d:byte(6) * 256) == 0x03) then
            local fl = d:byte(0x0C + 1);
            local pr = d:byte(0x14 + 1) + d:byte(0x14 + 2) * 256;
            mon = { bit.band(bit.rshift(fl, 2), 3), pr };
        end
        return;
    end
    if (e.id ~= 0x01B) then return; end
    local b = e.data and e.data:byte(0x66 + 1);
    if (b ~= nil) then
        if (b > 10) then b = ((b - 1) % 10) + 1; end
        mastery = b;
    end
end

function M.command(arg)
    if (cfg == nil) then return nil; end
    if (arg == 'reset') then
        cfg.stat_x, cfg.stat_y = nil, nil;
        pcall(snap.detach, 'stat');
        pcall(settings.save, 'bar');
        return 'meeb Status: back to its first place.';
    end
    M.open = not M.open;
    return nil;
end

return M;
