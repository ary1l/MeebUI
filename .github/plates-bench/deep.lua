dofile('pull.lua'); pull(12); ashita = { memory = { read_float = function () return 1; end } }; AshitaCore:GetMemoryManager():GetEntity().GetActorPointer = function () return 1; end; require('modules/clock').now = REAL;
print(plates.command('cost', 'deep')); local t = REAL(); while (REAL() - t < 31) do step(200); end
