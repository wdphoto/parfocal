-- Pure Lua. Input is a tiled layer's layout, not a window or a session.
local policy = require('parfocal.policy')
local M = {}
local EPSILON = 1e-9

local function fraction(x)
  return type(x) == 'number' and x > 0 and x < 1
end

local function valid_id(x)
  return type(x) == 'string' and x ~= ''
end

-- Horizontal branches separate columns; vertical splits inside them form
-- stacks. A single root divider may also separate the upper columns from
-- a full-width bottom pane. Structural dividers are never accordion writes.
function M.index(root)
  local blocks, splits, columns, column_of_split = {}, {}, {}, {}
  local function new_column(node)
    local col = {root=node, ids={}, count=0}
    columns[#columns+1] = col
    return col
  end
  local function visit(node, column)
    if type(node) ~= 'table' then return false end
    local s, id = node.split, node.block_id
    if s == nil then
      if not valid_id(id) or blocks[id] then return false end
      column = column or new_column(node)
      blocks[id] = column
      column.count = column.count + 1
      column.ids[column.count] = id
      return true
    end
    if id ~= nil or type(s) ~= 'table' or not valid_id(s.split_id)
        or splits[s.split_id] or not fraction(s.ratio) then return false end
    -- Keep the live split table by reference: callers that adopt a manual
    -- baseline update the original tree deliberately (see reconcile).
    splits[s.split_id] = s
    if s.direction == 'vertical' then
      if node == root and type(s.before) == 'table' and type(s.before.split) == 'table'
          and s.before.split.direction == 'horizontal' and type(s.after) == 'table'
          and s.after.split == nil then
        return visit(s.before) and visit(s.after)
      end
      column = column or new_column(node)
      column_of_split[s.split_id] = column
    elseif s.direction ~= 'horizontal' or column then
      return false
    end
    return visit(s.before, column) and visit(s.after, column)
  end
  if not visit(root) then return nil, 'unsupported or invalid layout' end
  return {columns=columns, by_id=blocks, splits=splits, column_of_split=column_of_split}
end

-- A nested divider's ratio is relative to its parent, not the column.
-- Ignore edits in sibling subtrees that don't resize the selected pane.
function M.edited_share(col, focus, divider)
  local function visit(node, height, affected)
    local s = node.split
    if not s then
      if affected and node.block_id == focus then return height end
      return nil
    end
    affected = affected or s.split_id == divider
    return visit(s.before, height*s.ratio, affected)
        or visit(s.after, height*(1-s.ratio), affected)
  end
  return visit(col.root, 1, false)
end

local function inspect(root, focus)
  local index, err = M.index(root)
  if not index then return nil, err end
  if not index.by_id[focus] then return nil, 'focus not found' end
  return index.by_id[focus]
end

-- Size reports can lag the server tree. Reject mixed generations before
-- deriving a new target. Four rows of chrome and two rows of tolerance
-- are empirical estimates for the local Mac client, not Rex guarantees.
local chrome = policy.chrome
function M.measure(col, rows, overhead, tolerance)
  local padding = overhead or chrome
  local total = 0
  for _, id in ipairs(col.ids) do
    if not rows[id] or rows[id] <= 0 then return nil end
    total = total + rows[id]
  end
  local function fits(node, height)
    local s = node.split
    if not s then return math.abs(rows[node.block_id] + padding - height) <= (tolerance or policy.tolerance) end
    return fits(s.before, height*s.ratio) and fits(s.after, height*(1-s.ratio))
  end
  if fits(col.root, total + padding*col.count) then return total end
end

-- Reserve up to one rounding row per neighbor. In tight stacks use
-- half the per-pane surplus for rounding, leaving room for focus.
function M.adaptive(share, total, count, minimum, overhead)
  local padding = overhead or chrome
  if count == 1 then return share end
  if total <= minimum * count then return nil end
  local margin = math.min(1, (total / count - minimum) / 2)
  local neighbor = (minimum + padding + margin) / (total + count * padding)
  local cap = 1 - (count - 1) * neighbor
  if cap <= 1 / count then return nil end
  return math.min(share, cap)
end

-- A change addresses the divider by a representative leaf on each side.
-- Keep split_id and the observed ratio for stale-plan checks by the caller.
local function change(out, s, before, after, ratio)
  if math.abs(ratio - s.ratio) > EPSILON then
    out[#out + 1] = {
      split_id = s.split_id, previous = s.ratio, ratio = ratio,
      direction = 'vertical', before_block_id = before, after_block_id = after,
    }
  end
end

function M.plan(root, focus, share)
  if share == nil then share = policy.share end
  if not fraction(share) then return nil, 'invalid share' end
  local col, err = inspect(root, focus)
  if not col then return nil, err end
  if col.count == 1 then return {} end
  local other = (1 - share) / (col.count - 1)
  local out = {}
  local function weigh(node)
    local s = node.split
    if not s then return node.block_id == focus and share or other, node.block_id end
    local left, a = weigh(s.before)
    local right, b = weigh(s.after)
    if not left or not right then return nil end
    local ratio = left / (left + right)
    if not fraction(ratio) then return nil end
    change(out, s, a, b, ratio)
    return left + right, a
  end
  if not weigh(col.root) then return nil, 'unrepresentable ratio' end
  return out
end

-- Compare the entire topology before returning a restoration plan. Only the
-- column containing anchor is restored. The caller owns the original snapshot.
function M.restore(root, original, anchor)
  local col, err = inspect(root, anchor)
  if not col then return nil, err end
  local saved, why = inspect(original, anchor)
  if not saved then return nil, why end
  local out = {}
  local function match(node, old, inside)
    local s, t = node.split, old.split
    if not s then return node.block_id == old.block_id and node.block_id end
    if not t or s.split_id ~= t.split_id or s.direction ~= t.direction then return nil end
    inside = inside or node == col.root
    local a = match(s.before, t.before, inside)
    local b = match(s.after, t.after, inside)
    if not a or not b then return nil end
    if inside then change(out, s, a, b, t.ratio) end
    return a
  end
  if not match(root, original, false) then return nil, 'topology changed' end
  return out
end

return M
