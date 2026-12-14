-- rex --autostart=false do tests/geometry.lua (or lua tests/geometry.lua)
local here = package.path:match('^([^?]*)%?%.lua;') or 'tests/'
package.path = here .. '../lua/?.lua;lua/?.lua;' .. package.path
local geometry = require('parfocal.geometry')
local policy = require('parfocal.policy')
for _, case in ipairs({
  {true, 8, nil, .8, 8}, {true, 0, nil, .8, 0}, {true, 6, nil, .9, 3},
  {false, 6, nil, .8, 6}, {true, 8, 2, .9, 2},
}) do
  local share, rows = policy.sizing(4, case[1], .8, case[2], case[3])
  assert(share == case[4] and rows == case[5], 'four-pane sizing override')
end
local function leaf(id) return {block_id = id} end
local function split(id, a, b, ratio, direction)
  return {split = {split_id = id, before = a, after = b,
    ratio = ratio or 0.5, direction = direction or 'vertical'}}
end
local function close(a, b) assert(math.abs(a-b) < 1e-8, a .. ' ~= ' .. b) end
do
  local tree = split('outer', leaf('a'), split('inner', leaf('b'), leaf('c'), .8125), .2)
  local col = geometry.index(tree).by_id.b
  close(geometry.edited_share(col, 'b', 'inner'), .65)
  close(geometry.edited_share(col, 'b', 'outer'), .65)
  assert(not geometry.edited_share(col, 'a', 'inner'))
  assert(not geometry.edited_share(col, 'b', 'width'))
end
local function clone(node)
  local s = node.split
  if not s then return leaf(node.block_id) end
  return split(s.split_id, clone(s.before), clone(s.after), s.ratio, s.direction)
end

-- Simulate Rex's border resolution by finding the split separating the
-- supplied block IDs, not by writing to the planner's claimed split ID.
local function contains(node, id)
  local s = node.split
  return node.block_id == id or (s and (contains(s.before,id) or contains(s.after,id)))
end
local function resolve(node, a, b)
  local s = node.split
  if not s then return nil end
  if contains(s.before,a) and contains(s.after,b) then return s end
  return resolve(s.before,a,b) or resolve(s.after,a,b)
end
local function apply(root, plan)
  local result, seen = clone(root), {}
  for _, op in ipairs(plan) do
    local s = assert(resolve(result, op.before_block_id, op.after_block_id))
    assert(s.direction == 'vertical' and op.direction == s.direction)
    assert(s.split_id == op.split_id and not seen[s.split_id])
    assert(op.previous == s.ratio and op.ratio > 0 and op.ratio < 1)
    seen[s.split_id], s.ratio = true, op.ratio
  end
  return result
end
local function same(x,y)
  assert(x.block_id == y.block_id)
  if x.split then
    local a,b = x.split,y.split
    assert(a.direction == b.direction and a.split_id == b.split_id and a.ratio == b.ratio)
    same(a.before,b.before); same(a.after,b.after)
  end
end

-- Reconstruct actual heights by cutting a unit rectangle top-down.
local function measure(node, height, heights)
  if not node.split then
    assert(node.block_id == 'p' .. (#heights+1))
    heights[#heights+1] = height
    return
  end
  local s = node.split
  measure(s.before, height*s.ratio, heights)
  measure(s.after, height*(1-s.ratio), heights)
end
local seed = 73471
local function random()
  seed = seed * 16807 % 2147483647
  return seed / 2147483647
end
local function tree(lo, hi, shape)
  if lo == hi then return leaf('p' .. lo) end
  local cut = shape == 'left' and hi-1 or shape == 'right' and lo
    or shape == 'balanced' and math.floor((hi+lo)/2) or lo+math.floor(random()*(hi-lo))
  local ratio = shape == 'balanced' and 0.5 or 0.01+random()*0.98
  return split('s' .. cut, tree(lo,cut,shape), tree(cut+1,hi,shape),ratio)
end
local cases = 0
for _, shape in ipairs({'left','right','balanced','random','random','random','random','random'}) do
  for n=1,12 do
    local root = tree(1,n,shape)
    local original = clone(root)
    for i=1,n do
      local focus = 'p' .. i
      for _, share in ipairs({0.5,0.6,0.7,0.8,0.9,0.95}) do
        local ops = assert(geometry.plan(root,focus,share))
        assert(#ops <= n-1)
        same(root,original)
        local result = apply(root,ops)
        local heights,total = {},0
        measure(result,1,heights)
        assert(#heights == n)
        for j,h in ipairs(heights) do
          close(h, n == 1 and 1 or i == j and share or (1-share)/(n-1))
          total = total+h
        end
        close(total,1)
        assert(#assert(geometry.plan(result,focus,share)) == 0)
        local undo = assert(geometry.restore(result,original,focus))
        same(apply(result,undo),original)
        cases = cases+1
      end
    end
  end
end

local a,b,c = leaf('a'),leaf('b'),leaf('c')
local left = split('ab',a,b,0.37)
local right = split('cd',c,leaf('d'),0.68)
local columns = split('cols',left,right,0.42,'horizontal')
-- A calibrated zero is a real value, not a request for default chrome.
close(geometry.adaptive(.8,30,2,6,0),1-7/30)
close(geometry.adaptive(.8,30,2,6,3),1-10/36)
close(geometry.adaptive(.8,30,2,6),1-11/38)
local first = apply(columns,assert(geometry.plan(columns,'b')))
local second = apply(first,assert(geometry.plan(first,'c')))
close(second.split.ratio,0.42)
close(second.split.before.split.ratio,0.2)
close(second.split.after.split.ratio,0.8)
local index = assert(geometry.index(columns))
assert(#index.columns == 2 and index.by_id.a == index.by_id.b and index.by_id.c ~= index.by_id.a)
local three = assert(geometry.index(split('root',split('pair',a,b),c,2/3))).columns[1]
assert(geometry.measure(three,{a=23,b=23,c=24}) == 70)
assert(not geometry.measure(three,{a=24,b=23,c=37}))
assert(not geometry.measure(three,{a=23,b=23}))
assert(not geometry.adaptive(.8,15,3,6))
assert(not geometry.adaptive(.8,24,4,6))
close(geometry.adaptive(.8,28,4,6),12.5/44)
for count=2,12 do
  local prev = 1/count
  for total=count*6+1,count*6+120 do
    local share = assert(geometry.adaptive(.8,total,count,6))
    assert(share >= prev and share > 1/count and share <= .8)
    assert((1-share)*(total+count*4)/(count-1) >= 10-1e-9)
    prev = share
  end
end
close(geometry.adaptive(.8,74,2,6),.8)
close(geometry.adaptive(.8,36,2,6),.75)
close(geometry.adaptive(.8,32,3,6),.5)
local reset = apply(second,assert(geometry.restore(second,columns,'a')))
same(reset.split.before,left); same(reset.split.after,second.split.after)

-- Kaiju: two columns above a full-width bottom pane. Resizing one stack
-- must not change the other stack, bar height, or left/right divider.
local banded = split('band',columns,leaf('bar'),.825)
local band_index = assert(geometry.index(banded))
assert(#band_index.columns == 3 and band_index.columns[3].ids[1] == 'bar')
assert(band_index.splits.band and not band_index.column_of_split.band)
assert(band_index.column_of_split.cd == band_index.by_id.c)
assert(#assert(geometry.plan(banded,'bar')) == 0)
local grown = apply(banded,assert(geometry.plan(banded,'d')))
close(grown.split.ratio,.825)
close(grown.split.before.split.ratio,.42)
same(grown.split.before.split.before,left)
close(grown.split.before.split.after.split.ratio,.2)
grown.split.ratio = .71 -- drag the bar while a stack is expanded
local restored = apply(grown,assert(geometry.restore(grown,banded,'d')))
same(restored,split('band',columns,leaf('bar'),.71))
assert(#assert(geometry.restore(grown,banded,'bar')) == 0)

-- Task #27: only unambiguous vertical stacks. A full-height sidebar
-- alongside a 2x2 grid is structural even though its width is asymmetric.
local sidebar = split('sidebar',leaf('side'),columns,.21,'horizontal')
local expanded = apply(sidebar,assert(geometry.plan(sidebar,'b')))
close(expanded.split.after.split.before.split.ratio,.20)
close(expanded.split.ratio,.21)
close(expanded.split.after.split.ratio,.42)
same(expanded.split.after.split.after,right)
assert(#assert(geometry.plan(sidebar,'side')) == 0)
same(apply(expanded,assert(geometry.restore(expanded,sidebar,'b'))),sidebar)
-- A single-column footer is indistinguishable from a third terminal.
local footer = split('footer',left,leaf('extra'),.75)
local mixed = split('outer',footer,right,.45,'horizontal')
assert(assert(geometry.index(mixed)).by_id.extra.count == 3)
assert(not geometry.index(split('top',leaf('banner'),columns)))
assert(not geometry.index(split('interior',a,split('cross',b,c,.5,'horizontal'))))
assert(not geometry.index(split('side',leaf('sidebar'),banded,.22,'horizontal')))

assert(#geometry.plan(split('ab',a,b,0.8+1e-11),'a') == 0)
assert(#geometry.plan(split('ab',a,b,0.8+1e-6),'a') == 1)
assert(not geometry.restore(second,first.split.before,'b'))
assert(not geometry.restore(left,split('ab',b,a),'a'))
assert(not geometry.restore(left,split('new',a,b),'a'))
for _, bad in ipairs({0,1,-1,2,0/0,math.huge,'80%',false}) do
  assert(not geometry.plan(left,'a',bad))
end
local cycle = split('cycle',a,b)
cycle.split.after = cycle
for _, bad in ipairs({{},cycle,split('x',a,a),split('x',a,nil),split('x',a,b,1),
  split('x',a,b,0.5,'diagonal'),split('x',leaf('e'),columns),
  split('x',columns,leaf('c')),split('x',columns,split('foot',leaf('e'),leaf('f'))),
  split('nested',banded,leaf('e'),0.5,'horizontal'),
  split('ab',left,c),split('x',a,leaf('')), {block_id='a',split=left.split}}) do
  assert(not geometry.plan(bad,'a'))
end
assert(not geometry.plan(left,'missing'))
-- With three neighbors, adding one tiny sibling to the focused weight
-- rounds back to that weight. A resulting 1.0 divider must never escape.
local extreme = split('x',left,right)
assert(not geometry.plan(extreme,'a',1-2^-53))
print('PASS: '..cases..' geometry cases (seed 73471), column isolation, tolerance, restoration and rejection checks')
