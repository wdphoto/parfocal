-- Run offline suites with a trap: the controller must not create new globals.
-- (Assignment to an existing global is not detected by __newindex.)
package.path = 'lua/?.lua;tests/?.lua;' .. package.path
local leaks = {}
setmetatable(_G, {__newindex=function(t, k, v)
  leaks[#leaks+1] = tostring(k)
  rawset(t, k, v)
end})
for _, name in ipairs({'geometry', 'sharing', 'bottom-bar', 'column-toggle'}) do
  dofile('tests/' .. name .. '.lua')
end
assert(#leaks == 0, 'global writes: ' .. table.concat(leaks, ','))
print('PASS: offline controller suites write no globals')
