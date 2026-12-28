-- Starts a program and comes straight back: CreateProcessA (kernel32), which waits for nothing and handles no window messages
-- while it runs (modules/copypath.lua says why that matters). true when Windows started it.
local ffi = require('ffi');
local M = { };
-- (names of its own: modules/report.lua declares the same two with other types)
local def = [[
    typedef struct { uint32_t cb; char* r1; char* desk; char* title; uint32_t x, y, w, h, cw, ch, fill, flags; uint16_t show, cb2; void* r2; void* i; void* o; void* e; } meeb_startupinfo;
    typedef struct { void* process; void* thread; uint32_t pid, tid; } meeb_processinfo;
    int __stdcall meeb_start_process(const char* app, char* cmd, void* pa, void* ta, int inherit, uint32_t flags, void* env, const char* dir, meeb_startupinfo* si, meeb_processinfo* pi) __asm__("CreateProcessA");
    int __stdcall meeb_close_handle(void* h) __asm__("CloseHandle");
]];
function M.run(path)
    pcall(ffi.cdef, def);
    local ok, r = pcall(function ()
        local K = ffi.load('kernel32');
        local si, pi = ffi.new('meeb_startupinfo'), ffi.new('meeb_processinfo');
        si.cb = ffi.sizeof('meeb_startupinfo');
        local cmd = '"' .. path .. '"';
        local buf = ffi.new('char[?]', #cmd + 1, cmd);
        if (K.meeb_start_process(path, buf, nil, nil, 0, 0, nil, path:match('^(.*)[\\/]'), si, pi) == 0) then return false; end
        K.meeb_close_handle(pi.process);
        K.meeb_close_handle(pi.thread);
        return true;
    end);
    return ok and r == true;
end
return M;
