--[[
* MeebUI: status icons from the client's resources (GetStatusIconByIndex), as imgui texture ids, made once per id and
* shared (meebTimers and the target bar's debuff icons used to each make their own copy).
* Returns { tex, ptr } (ptr: the imgui texture id), or nil when the icon can't be made. A miss is not tried again.
--]]

require('common');
local d3d8 = require('d3d8');
local ffi  = require('ffi');

local M = {};
local ICON_OVERRIDE = { [623] = 62 }; -- XIUI: Rampart's icon is the BCNM one, Sentinel's used
local icons = {};

function M.get(id)
    local e = icons[id];
    if (e ~= nil) then return e or nil; end
    icons[id] = false;
    local dev = d3d8.get_device();
    local res = AshitaCore:GetResourceManager():GetStatusIconByIndex(ICON_OVERRIDE[id] or id);
    if (dev == nil or res == nil or res.Bitmap == nil or (res.ImageSize or 0) <= 0) then return nil; end
    local tp = ffi.new('IDirect3DTexture8*[1]');
    if (ffi.C.D3DXCreateTextureFromFileInMemoryEx(dev, res.Bitmap, res.ImageSize, 0xFFFFFFFF, 0xFFFFFFFF, 1, 0,
        ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED, ffi.C.D3DX_DEFAULT, ffi.C.D3DX_DEFAULT, 0xFF000000, nil, nil, tp) ~= ffi.C.S_OK) then
        return nil;
    end
    local tex = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', tp[0]));
    e = { tex = tex, ptr = tonumber(ffi.cast('uint32_t', tex)) };
    icons[id] = e;
    return e;
end

-- made already (a new one takes a moment)
function M.have(id) return icons[id] ~= nil; end

return M;
