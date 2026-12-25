--[[
* MeebUI: "No MeebSwap file for this job" (dev 12-22, for new players). When you change to a job that has no
* LuAshitacast job file where LuAshitacast looks (its state.lua AutoLoadProfile: luashitacast\<Name>_<id>\<JOB>.lua,
* then luashitacast\<Name>_<JOB>.lua), and MeebSwap's example for that job is there (luashitacast\examples\<JOB>.lua),
* one small line offers to make one: Make one copies the example to luashitacast\<Name>_<id>\<JOB>.lua and runs
* /lac load (MeebSwap's editor then opens on it once). Not for <JOB> / Never ask are kept (settings alias nofile).
* Nothing is written without a click. A DefaultProfile in LuAshitacast's own settings isn't read here.
--]]

local M = {};
local imgui = require('imgui');
local bit = require('bit');
local settings = require('settings');

M.defaults = T{ on = true, skip = T{} };
local cfg = nil;
local last = nil;   -- name .. job last checked
local ask = nil;    -- { job, path, example } while the line shows
local done = nil;   -- { text, until } after Make one

local function root() return AshitaCore:GetInstallPath() .. 'config\\addons\\luashitacast\\'; end
local function exists(p) return (p ~= nil) and ashita.fs.exists(p); end

function M.load()
    cfg = settings.load(M.defaults, 'nofile');
end

local function check()
    local mm = AshitaCore:GetMemoryManager();
    local party, player = mm:GetParty(), mm:GetPlayer();
    if (party == nil) or (player == nil) then return; end
    local name, id, job = party:GetMemberName(0), party:GetMemberServerId(0), player:GetMainJob();
    if (name == nil) or (name == '') or (job == nil) or (job == 0) or (id == nil) or (id == 0) then return; end
    local key = name .. ':' .. tostring(job);
    if (key == last) then return; end
    last, ask = key, nil;
    local abbr = AshitaCore:GetResourceManager():GetString('jobs.names_abbr', job);
    if (type(abbr) ~= 'string') then return; end
    abbr = abbr:gsub('%z', '');
    if (abbr == '') or (cfg.skip[abbr] == true) then return; end
    local r = root();
    local example = r .. 'examples\\' .. abbr .. '.lua';
    if not exists(example) then return; end -- no MeebSwap here
    local mine = ('%s%s_%u\\%s.lua'):format(r, name, id, abbr);
    if exists(mine) or exists(('%s%s_%s.lua'):format(r, name, abbr)) then return; end
    ask = { job = abbr, path = mine, dir = ('%s%s_%u\\'):format(r, name, id), example = example };
end

local function make()
    local f = io.open(ask.example, 'rb');
    if (f == nil) then return 'Could not read the ' .. ask.job .. ' example.'; end
    local text = f:read('*a');
    f:close();
    if not ashita.fs.exists(ask.dir) then ashita.fs.create_directory(ask.dir); end
    if exists(ask.path) then return ask.job .. '.lua is there already.'; end
    local o = io.open(ask.path, 'wb');
    if (o == nil) then return 'Could not write ' .. ask.path .. '.'; end
    o:write(text);
    o:close();
    AshitaCore:GetChatManager():QueueCommand(-1, '/lac load');
    return ask.job .. '.lua made from MeebSwap\'s example. MeebSwap\'s set editor opens on it: Getting started has the steps.';
end

function M.render()
    if (cfg == nil) or (cfg.on ~= true) then return; end
    local ok = pcall(check);
    if not ok then return; end
    if (done ~= nil) then
        if (os.clock() > done.until_) then done = nil; return; end
    elseif (ask == nil) then
        return;
    end
    local d = imgui.GetIO().DisplaySize;
    local w = (d ~= nil) and (d.x or d[1]) or 1024;
    imgui.SetNextWindowPos({ w / 2, 90 }, ImGuiCond_Always, { 0.5, 0 });
    imgui.SetNextWindowBgAlpha(0.9);
    local flags = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoSavedSettings,
        ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoMove);
    if imgui.Begin('##meeb_nofile', { true }, flags) then
        if (done ~= nil) then
            imgui.TextUnformatted(done.text);
        else
            imgui.TextUnformatted('No MeebSwap file for ' .. ask.job .. ' yet, so your gear won\'t swap on it.');
            if imgui.Button('Make one##nofile_make') then
                done = { text = make(), until_ = os.clock() + 8 };
                ask = nil;
            end
            if (ask ~= nil) and imgui.IsItemHovered() then   -- (nil once Make one is clicked: report 36)
                imgui.SetTooltip('Copies MeebSwap\'s ' .. ask.job .. ' example as your ' .. ask.job .. '.lua and loads it.');
            end
            if (ask ~= nil) then
                imgui.SameLine();
                if imgui.Button('Not for ' .. ask.job .. '##nofile_skip') then
                    cfg.skip[ask.job] = true;
                    settings.save('nofile');
                    ask = nil;
                end
                imgui.SameLine();
                if imgui.Button('Never ask##nofile_never') then
                    cfg.on = false;
                    settings.save('nofile');
                    ask = nil;
                end
            end
        end
    end
    imgui.End();
end

-- Settings (on the Job Change page): the line on or off, and the jobs set to "Not for" back
function M.setting()
    if (cfg == nil) then return; end
    imgui.Separator();
    local v = { cfg.on == true };
    if imgui.Checkbox('Offer to make a MeebSwap file on a job that has none##nofile_on', v) then
        cfg.on = v[1];
        last = nil; -- asked again on this job
        settings.save('nofile');
    end
    if imgui.IsItemHovered() then
        imgui.SetTooltip('On a job with no MeebSwap file, one line at the top offers Make one (MeebSwap\'s example for it).');
    end
    local skipped = {};
    for j, on in pairs(cfg.skip) do if on then skipped[#skipped + 1] = j; end end
    if (#skipped > 0) then
        table.sort(skipped);
        imgui.TextDisabled('Not asked on: ' .. table.concat(skipped, ', '));
        imgui.SameLine();
        if imgui.SmallButton('Ask on all jobs again##nofile_reset') then
            cfg.skip = T{};
            last = nil;
            settings.save('nofile');
        end
    end
end

return M;
