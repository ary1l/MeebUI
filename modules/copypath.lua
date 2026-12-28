-- A folder or file for the player to open: its path, and a button that copies it to paste in Windows' File Explorer.
-- MeebUI doesn't open it itself (dev 12-28): ShellExecute runs Windows' message loop inside the call. Called while a window is
-- being drawn, the game can go on under it, a new ImGui frame starts inside the old one, and what the old one had open stays
-- open for good. MeebUI stopped right after it, and later a click crashed the game (Ashita.dll 4.3.2.1 +0x42722: ImGui
-- 1.92.3 SetNavFocusScope with no window). Nothing here calls Windows: only the clipboard, as Copy line does.
local imgui = require('imgui');
local W = require('modules/widgets');
local C = { };
local copied, at = nil, 0;
-- make: called on Copy (makes the folder when it isn't there)
function C.row(path, id, make)
    path = path:gsub('\\+$', '');
    if (imgui.Button(((copied == id and os.clock() - at < 3) and 'Copied' or 'Copy folder') .. '###cp_' .. id)) then
        if (make ~= nil) then make(); end
        pcall(imgui.SetClipboardText, path);
        copied, at = id, os.clock();
    end
    W.hover('Copies the folder\'s path. In Windows, open any folder, click the bar at its top, paste and press Enter.');
    imgui.SameLine();
    imgui.PushTextWrapPos(0);
    imgui.TextDisabled(path);
    imgui.PopTextWrapPos();
end
return C;
