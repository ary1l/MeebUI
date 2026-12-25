--[[
* MeebUI: the game's small option menus as meeb lists, drawn by mainwin.lua (SOLO) with the meeb main menu on (dev
* 12-25: 1.0 should have a meeb version of everything but the Config pages).
*
* Source: the client's own menu file (ROM/119/51.DAT): each menu's button numbers, their places, and the picture that is
* each button's label, read off the client's font (handoff tools/menu-labels). The same reading gives the labels the dev
* already confirmed in game (Macros, Abilities' kinds, Distribution, Items' sort, Communication), so these are read, not
* guessed. ord: button numbers top to bottom where that isn't 1, 2, 3; alt: the count with the menu's title.
* chk: drawn only while the open window's own buttons have these numbers in this order, else the game's own shows.
* by: opened from one of the meeb lists in mirrorwin.lua: drawn beside it, at its lit row.
* A click picks at once, except the rows in M.CARE (they throw something away: those take a second click).
* Not here: pages with lists of your own names (books, sets, friends), handled elsewhere.
--]]
local M = {};

M.CARE = { ['Delete'] = true, ['Delete Line'] = true, ['Remove All'] = true, ['Empty Pot'] = true, ['Dry Flowers'] = true,
    ['Paste'] = true, ['Paste Line'] = true, ['Dissolve'] = true, ['Disband'] = true, ['Remove'] = true,
    ['Drop'] = true, ['Kick'] = true, ['Stop Sale'] = true, ['Warn Player'] = true, ['Mute Player'] = true,
    ['Ignore Sender'] = true, ['Decline'] = true, ['Rmv. Member'] = true, ['Remove Member'] = true };

local FAMILY = { 'Aquans', 'Amorphs', 'Arcana', 'Undead', 'Vermin', 'Demons', 'Dragons', 'Birds', 'Beasts', 'Plantoids',
    'Lizards', 'Luminians', 'Luminions', 'Beastmen', 'Empty', 'Vorageans', 'Archaics', 'Elementals' };

M.LIST = {
    -- sorting and filters
    ['abisortw'] = { 'Sort', { 'Manual' } },
    ['emosortw'] = { 'Sort', { 'Manual' } },
    ['mgcsortw'] = { 'Sort', { 'Auto', 'Manual' } },
    ['blusortw'] = { 'Sort', { 'Auto', 'Manual', 'Set Spells' } },
    ['bluesibo'] = { 'Magic Spells', FAMILY, alt = 19 },
    ['pupsibor'] = { 'Attachments', { 'Fire', 'Ice', 'Wind', 'Earth', 'Thunder', 'Water', 'Light', 'Dark' } },
    ['cmbhwin '] = { 'Options', { 'Favorite', 'Unfavorite' } },
    ['mapscan '] = { 'Map', { 'Track', 'Remote Scan' }, alt = 3 },
    ['searchle'] = { 'Search', { 'Rank 1', 'Rank 2', 'Rank 3', 'Rank 4', 'Rank 5', 'Rank 6', 'Rank 7', 'Rank 8', 'Rank 9',
        'Rank 10' }, alt = 11 },
    ['itmstora'] = { 'Move to', { 'Inventory', 'Mog Safe', 'Mog Safe 2', 'Storage', 'Mog Locker', 'Mog Satchel', 'Mog Sack',
        'Mog Case', 'Mog Wardrobe', 'Mog Wardrobe 2', 'Mog Wardrobe 3', 'Mog Wardrobe 4', 'Mog Wardrobe 5',
        'Mog Wardrobe 6', 'Mog Wardrobe 7', 'Mog Wardrobe 8' } },
    -- friends
    ['flistmai'] = { 'Friend List', { 'To List', 'Messages', 'Online Stat.' }, alt = 4 },
    ['olstat  '] = { 'Online Stat.', { 'Online', 'Away', 'Invisible' } },
    ['blkmain '] = { 'Options', { 'Delete' }, alt = 2 },
    -- party
    ['prty4   '] = { 'Party', { 'Form', 'Dissolve' }, alt = 3 },
    ['prty5us '] = { 'Languages', { 'English', 'French', 'German', 'Japanese', 'Other' }, alt = 6 },
    ['alarm   '] = { 'Alarm Type', { 'Off', '1', '2', '3', '4', '5', '6', '7' } },
    -- macros and equipment sets
    ['mcrselop'] = { 'Options', { 'Confirm', 'Change Name', 'Copy', 'Paste', 'Delete' }, alt = 6 },
    ['mcrbedit'] = { 'Macro', { 'Copy', 'Paste', 'Delete' } },
    ['mcrledit'] = { 'Macro line', { 'Copy Line', 'Paste Line', 'Delete Line' } },
    ['mcresmn '] = { 'Options', { 'Edit', 'Change Name', 'Copy', 'Paste', 'Delete', 'Use Current', 'Equip', 'Style Lock' }, alt = 9 },
    -- gardening and furniture
    ['plnt1   '] = { 'Gardening', { 'Examine', 'Plant Seeds', 'Exit' } },
    ['plnt2   '] = { 'Gardening', { 'Examine', 'Dry Flowers', 'Empty Pot', 'Exit' } },
    ['plnt3   '] = { 'Gardening', { 'Examine', 'Feed Crystal', 'Dry Flowers', 'Empty Pot', 'Exit' } },
    ['plnt4   '] = { 'Gardening', { 'Examine', 'Harvest', 'Dry Flowers', 'Empty Pot', 'Exit' } },
    ['plnt5   '] = { 'Gardening', { 'Examine', 'Harvest', 'Exit' } },
    ['plnt6   '] = { 'Gardening', { 'Examine', 'Empty Pot', 'Exit' } },
    ['rmlo1   '] = { 'Layout', { 'Layout', 'Remove All', 'Back' } },
    ['rmlo2   '] = { 'Layout', { 'Rearrange', 'Remove', 'Layout', 'Remove All' } },
    ['rmlo3   '] = { 'Layout', { 'Remove All', 'Exit' } },
    -- Mog House > Remodel's list of styles: these five names, in this order, are the game's own (the dev's probe 12-25). It asks after.
    -- rmlo2 (a placed piece picked): its four rows' help lines in the same probe match these names.
    ['roomlist'] = { 'Remodel', { 'No changes', 'San d\'Orian style', 'Bastokan style', 'Windurstian style', 'Mog Patio' } },
    ['rmlo4   '] = { 'Layout', { 'Equip', 'Rearrange', 'Remove', 'Layout', 'Remove All' } },
    -- Monstrosity
    ['mp_pmode'] = { 'Commands', { 'Chat', 'Attack', 'Switch Target', 'Magic', 'Abilities', 'Disengage', 'Treasure', 'Check' },
        ord = { 1, 2, 3, 4, 5, 6, 8, 7 } },
    ['mp_mnabi'] = { 'Monstrosity', { 'Monster Traits', 'Monster Skills', 'Monster Abilities' } },
    ['mp_mncst'] = { 'Monstrosity', { 'Species', 'Faculties', 'Naming' } },
    ['mp_abisc'] = { 'Abilities', { 'Monster Skills', 'Monster Abilities' }, alt = 3 },
    ['mp_mnnm '] = { 'Naming', { 'Descriptor 1', 'Descriptor 2' } },
    ['mp_mntp2'] = { 'Species', { 'Aquans', 'Amorphs', 'Arcana', 'Archaia', 'Undead', 'Vermin', 'Vorageans', 'Elementals',
        'Empty', 'Demons', 'Dragons', 'Birds', 'Beasts', 'Plantoids', 'Lizards', 'Luminians', 'Luminions', 'Beastmen',
        'Other', 'Unsort' } },
    ['mp_dead '] = { 'Monstrosity', { 'Retry', 'Cancel' } },
    -- Linkshell > a shell's menu, and a member's (12-25: these were listed in mirrorwin.lua, but their labels are pictures,
    -- so they had stayed the game's). link2 / link3 open only for a worn shell: their picture says Equip, the game draws
    -- Unequip over it (as the dev's shot of link4). by: the meeb list it opens from.
    ['link1   '] = { 'Linkshell', { 'Name Link', 'Drop' }, alt = 3, by = 'link5   ' },
    ['link2   '] = { 'Linkshell', { 'Link List', 'Unequip', 'Create Pearl' }, alt = 4, by = 'link5   ' },
    ['link3   '] = { 'Linkshell', { 'Link List', 'Unequip', 'Create Pearl' }, alt = 4, by = 'link5   ' },
    ['link7   '] = { 'Linkshell', { 'Tell', 'To Sack', 'Kick' }, alt = 4, by = 'link12  ' },
    ['link8   '] = { 'Linkshell', { 'Tell', 'To Pearl', 'Kick' }, alt = 4, by = 'link12  ' },
    ['link10  '] = { 'Linkshell', { 'Tell' }, alt = 2, by = 'link12  ' },
    ['lscswin '] = { 'Languages', { 'View All', 'Japanese', 'English', 'Other' }, by = 'link5   ' },
    -- Search: Refine (Search Results' first row), its lists, and Edit Comment's second lists
    ['scsibori'] = { 'Narrow by', { 'Area', 'Name', 'Job', 'Country', 'Race', 'Level', 'Master Level', 'Rank', 'Request', 'Unity',
        'Friend', 'Linkshell', 'Linkshell 2', 'Ballista', 'Comment' }, ord = { 1, 2, 3, 4, 5, 6, 15, 7, 14, 12, 8, 9, 13, 10, 11 },
        alt = 16, by = 'scresult' },
    ['searchjo'] = { 'Job', { 'Warrior', 'Monk', 'White Mage', 'Black Mage', 'Red Mage', 'Thief', 'Paladin', 'Dark Knight',
        'Beastmaster', 'Bard', 'Ranger', 'Samurai', 'Ninja', 'Dragoon', 'Summoner', 'Blue Mage', 'Corsair', 'Puppetmaster',
        'Dancer', 'Scholar', 'Geomancer', 'Rune Fencer' }, alt = 23 },
    ['searchra'] = { 'Race', { 'Hume', 'Elvaan', 'Tarutaru', 'Mithra', 'Galka' }, alt = 6 },
    ['searchna'] = { 'Country', { 'San d\'Oria', 'Bastok', 'Windurst' }, alt = 4 },
    ['acoption'] = { 'Options', { 'Delete' }, alt = 2, by = 'scresult' },
    ['sccompar'] = { 'Comment', { 'Seek Party', 'Find Member', 'Other' }, alt = 4 },
    ['sccomite'] = { 'Comment', { 'Want to Sell', 'Want to Buy', 'Other' }, alt = 4 },
    ['sccomls '] = { 'Comment', { 'Looking for LS', 'Recruiting', 'Other' }, alt = 4 },
    -- Auction House: the first menu, the categories, sorting, and an item's menu
    ['auc1    '] = { 'Auction House', { 'Bid', 'Sell', 'Sales Status' }, alt = 4 },
    ['auc2    '] = { 'Auction House', { 'Weapons', 'Armor', 'Scrolls', 'Medicines', 'Furnishings', 'Materials', 'Food',
        'Crystals', 'Others' }, alt = 10 },
    ['aucweapo'] = { 'Weapons', { 'Hand-to-Hand', 'Daggers', 'Swords', 'Great Swords', 'Axes', 'Great Axes', 'Scythes',
        'Polearms', 'Katana', 'Great Katana', 'Clubs', 'Staves', 'Ranged', 'Instruments', 'Ammo & Misc.' }, alt = 16 },
    ['aucarmor'] = { 'Armor', { 'Shields', 'Head', 'Neck', 'Body', 'Hands', 'Waist', 'Legs', 'Feet', 'Back', 'Earrings',
        'Rings' }, alt = 12 },
    ['aucammo '] = { 'Ammo & Misc.', { 'Ammunition', 'Fishing Gear', 'Pet Items', 'Grips' }, alt = 5 },
    ['aucmagic'] = { 'Scrolls', { 'White Magic', 'Black Magic', 'Songs', 'Ninjutsu', 'Summoning', 'Dice', 'Geomancy' }, alt = 8 },
    ['aucmater'] = { 'Materials', { 'Smithing', 'Goldsmithing', 'Clothcraft', 'Leathercraft', 'Bonecraft', 'Woodworking',
        'Alchemy', 'Alchemy 2' }, alt = 9 },
    ['aucfood '] = { 'Food', { 'Meals', 'Ingredients', 'Fish' }, alt = 4 },
    ['aucmeals'] = { 'Meals', { 'Meat & Eggs', 'Seafood', 'Vegetables', 'Soups', 'Breads & Rice', 'Sweets', 'Drinks' }, alt = 8 },
    ['aucitem '] = { 'Others', { 'Misc.', 'Misc. 2', 'Misc. 3', 'Beast-made', 'Cards', 'Ninja Tools', 'Cursed Items',
        'Automaton' }, ord = { 1, 7, 8, 2, 3, 4, 5, 6 }, alt = 9 },
    ['auc3    '] = { 'Auction', { 'Price History', 'Bid', 'Sort' }, alt = 4 },
    ['auc4    '] = { 'Auction', { 'Price History', 'Stop Sale' }, alt = 3 },
    ['wepsort '] = { 'Sort', { 'Reset List', 'By Damage', 'By Delay', 'By Level', 'Job', 'Race' }, alt = 7 },
    ['armsort '] = { 'Sort', { 'Reset List', 'By Defense', 'By Resistance', 'By Level', 'Job', 'Race' }, alt = 7 },
    -- Status > Unity (its pages: modules/pagewin.lua)
    ['ut_menu '] = { 'Unity', { 'Unity Info', 'Ranking Info', 'Unity Lists' }, alt = 4 },
    -- a friend's menu and a message that came in
    ['flmes   '] = { 'Friend', { 'Tell', 'Send Message', 'View Messages' } },
    ['mes1rcv '] = { 'Message', { 'Reply', 'Ignore Sender', 'Leave Unread', 'Exit' }, alt = 5 },
    ['mes2frnd'] = { 'Friend request', { 'Accept', 'Decline', 'Ignore Sender', 'Leave Unread' }, alt = 5 },
    ['mes3send'] = { 'Message', { 'Send', 'Cancel' }, alt = 3 },
    -- the rest that had no meeb version
    ['magselec'] = { 'Magic', { 'White Magic', 'Black Magic', 'Songs', 'Ninjutsu', 'Summoning', 'Blue Magic', 'Geomancy' }, cmd = true },
    ['bankmenu'] = { 'Storage', { 'Mog Safe', 'Mog Safe 2' } },
    ['mapv2   '] = { 'Markers', { 'Check', 'Markers', 'Change Name' }, alt = 4 },
    ['charlnk '] = { 'Player', { 'Tell', 'Request', 'Cancel Request', 'Copy to Clipboard', 'Search', 'Target', 'Warn Player',
        'Thumbs Up', 'Mute Player' }, ord = { 1, 4, 5, 9, 2, 3, 6, 8, 7 } },
    ['mcrmogc '] = { 'Storage', { 'Inventory', 'Mog Safe', 'Mog Safe 2', 'Storage', 'Mog Locker', 'Mog Satchel', 'Mog Sack',
        'Mog Case', 'Mog Wardrobe', 'Mog Wardrobe 2', 'Mog Wardrobe 3', 'Mog Wardrobe 4', 'Mog Wardrobe 5', 'Mog Wardrobe 6',
        'Mog Wardrobe 7', 'Mog Wardrobe 8' }, ord = { 1, 2, 9, 3, 4, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16 } },
};
for _, v in pairs(M.LIST) do v.chk = true; end

-- does the open window have these buttons in this order (top to bottom, then left to right)?
local BT, NO = {}, {};
function M.matches(U, id, sub)
    local ok, n = pcall(U.game_window_buttons, id, BT);
    if (not ok or n == nil) then return false; end
    local want, k = {}, 0;
    for r = 1, #sub[2] do want[sub.ord and sub.ord[r] or r] = true; end
    for i = #NO, 1, -1 do NO[i] = nil; end
    for i = 1, n do
        local no = BT[i][1];
        if (want[no]) then want[no] = nil; k = k + 1; NO[k] = { no, BT[i][2], BT[i][3] }; end
    end
    if (k ~= #sub[2]) then return false; end
    table.sort(NO, function (a, b) if (a[3] ~= b[3]) then return a[3] < b[3]; end return a[2] < b[2]; end);
    for r = 1, k do if (NO[r][1] ~= (sub.ord and sub.ord[r] or r)) then return false; end end
    return true;
end

return M;
