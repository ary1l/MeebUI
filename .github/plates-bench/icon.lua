local n = require('modules/nameicon'); local function t(f) local a = REAL(); f(); return (REAL() - a) * 1000; end
print('first', t(function () n.get('bag', 13) end)); for _, h in ipairs({ 14, 15, 16, 18, 20, 24, 26 }) do io.write(('%d px %.2f ms  '):format(h, t(function () n.get('bag', h) end))); end print(); print(n.info());
