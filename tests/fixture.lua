-- Only timed tests require a declared topology and exact block order.
package.path = 'lua/?.lua;' .. package.path
local args = rex.args
local manifest = args.columns or {{assert(args.top),assert(args.bottom)}}
assert(type(manifest)=='table' and #manifest > 0 and tonumber(args.seconds))
local function validate(index)
  assert(#index.columns == #manifest, 'unexpected column count')
  for i, col in ipairs(index.columns) do
    local ids = manifest[i]
    assert(type(ids) == 'table' and #ids == col.count, 'unexpected pair or column size')
    for j, id in ipairs(col.ids) do
      assert(ids[j] == id, 'unexpected block order')
    end
  end
end
require('parfocal.controller')(rex, validate)
