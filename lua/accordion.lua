-- Strict timed fixtures or a discoverable, app-bound tab controlled by toggle.sh.
local geometry = require('parfocal.geometry')
local args = rex.args
local sid, wid = assert(args.sid), assert(args.wid)
local discover = args.discover == true
local manifest = args.columns
if not discover and not manifest then manifest = {{assert(args.top), assert(args.bottom)}} end
local minimum = assert(tonumber(args.minimum_rows or 0))
assert(minimum >= 0 and minimum == math.floor(minimum))
-- Demo overrides can opt into dense sizing from four panes.
local dense = args.dense_rows and assert(tonumber(args.dense_rows))
assert(not dense or (dense >= 1 and dense == math.floor(dense)))
assert(discover or (type(manifest) == 'table' and #manifest > 0))
local seconds = tonumber(args.seconds)
local share = assert(tonumber(args.share or 0.8))
local delay = assert(tonumber(args.delay_ms or 12)) / 1000
assert(share > 0.5 and share <= 0.95 and delay >= 0 and delay <= 0.1)
assert((seconds and seconds > 0 and seconds <= 120) or
  (discover and not seconds and type(args.control) == 'string'))
assert(assert(rex.session.view{}).session_id == sid, 'listener session mismatch')
local original, layer_id, app_id
local selected, applied, heights, manual = {}, {}, {}, {}
local preferences = {}
local seen, pending, stopped = -1, nil, false
local suspended = false
local reads, writes, events = 0, 0, 0

local function log(message)
  -- Detached controllers keep failure diagnostics, not a permanent activity log.
  if args.control and not stopped and not message:match('^reflow stopped') then return end
  print(message)
  io.flush()
end

local function snapshot()
  local view = assert(rex.session.view{session_id=sid})
  reads = reads + 1
  assert(view.session_id == sid and view.revision >= seen, 'unexpected session or stale view')
  seen = view.revision
  local window
  for _, w in ipairs(view.windows or {}) do
    if w.window_id == wid then window = w end
  end
  assert(window, 'target window gone')
  if view.active_window_id ~= wid or window.tiled_zoomed_block_id or window.zoomed_block_id then
    return nil
  end
  -- Rex keeps minimized floats in the window even when only tiles are visible.
  -- Never index or resize their blocks. Visible floats still suspend writes.
  local layer
  for _, candidate in ipairs(window.layers or {}) do
    if candidate.kind == 'tiled' and not layer then
      layer = candidate
    elseif candidate.kind ~= 'floating' or candidate.state ~= 'minimized' then
      return nil, 'Hide floating layers before enabling Parfocal'
    end
  end
  if not layer then return nil, 'Parfocal requires a tiled layer' end
  local root = layer.layout
  local index = assert(geometry.index(root))
  if not discover then
    assert(#index.columns == #manifest, 'unexpected column count')
    for i, col in ipairs(index.columns) do
      local ids = manifest[i]
      assert(type(ids) == 'table' and #ids == col.count, 'unexpected pair or column size')
      for j, id in ipairs(col.ids) do
        assert(ids[j] == id, 'unexpected block order')
      end
    end
  end
  local focus = window.focused_block_id
  assert(index.by_id[focus], 'focus outside layout')
  if original then
    assert(layer.layer_id == layer_id, 'layer changed')
    -- restore validates the complete ordered split topology, including IDs.
    if not discover then assert(geometry.restore(root, original, focus)) end
  end
  local owner
  for _, b in ipairs(layer.blocks) do
    assert(b.creator_name == 'com.superlogical.terminal', 'not a terminal')
    if owner and b.owner and owner ~= b.owner then
      suspended = true
      return nil
    end
    owner = owner or b.owner
  end
  return {root=root, focus=focus, layer=layer.layer_id, owner=owner, index=index}
end

local function check_clients(owner)
  local result = assert(rex.session.list_clients{session_id=sid})
  local app
  for _, c in ipairs(result.clients or {}) do
    local kind = c.info and c.info.kind
    if kind ~= 'cli' then
      if kind ~= 'app' or app then suspended = true; return false end
      app = assert(c.client_id)
    end
  end
  if (discover and not app) or (owner and owner ~= app) then
    suspended = true
    return false
  end
  suspended = false
  if original then assert(app == app_id, 'client changed') end
  return app
end

local function target_share(col, owner)
  local preferred, floor = share, minimum
  if dense and col.count >= 4 then preferred, floor = .90, dense
  elseif discover and col.count >= 4 and floor == 6 then preferred, floor = .90, 3 end
  preferred = preferences[col.ids[1]] or preferred
  if floor == 0 or col.count == 1 then return preferred end
  if not owner then return nil, 'unsettled' end
  local rows = {}
  for _, id in ipairs(col.ids) do
    local size, err = rex.call('com.superlogical.terminal.size',
      {session_id=sid, block_id=id, args={}})
    if not size then
      -- A close may invalidate a leaf between the view and the size read.
      -- Do not consume the newer revision: its event will rebuild the plan.
      local view = assert(rex.session.view{session_id=sid})
      if view.revision > seen then return nil, 'stale' end
      error(tostring(err))
    end
    if size.owner ~= owner or not size.rows or size.rows <= 0 then return nil, 'unsettled' end
    rows[id] = size.rows
  end
  local total = geometry.measure(col, rows)
  -- Compact Mac headers can cost nearer three rows; still validate
  -- every leaf against the same split tree before accepting the sample.
  if not total and floor <= 3 and col.count >= 4 then total = geometry.measure(col, rows, 3) end
  -- Rex clamps the two new leaves when splitting an already small pane.
  if not total and discover and col.count >= 4 then
    total = geometry.measure(col, rows, 4, 3) or geometry.measure(col, rows, 3, 3)
  end
  if not total then return nil, 'unsettled' end
  return geometry.adaptive(preferred, total, col.count, floor), nil, total
end

local function restoration(state)
  local plan = {}
  for _, col in ipairs(state.index.columns) do
    local ops = assert(geometry.restore(state.root, original, col.ids[1]))
    for _, op in ipairs(ops) do
      if applied[op.split_id] then plan[#plan+1] = op end
    end
  end
  return plan
end

-- Rebase on a fresh snapshot after a compatible topology change. Carry
-- original ratios only for surviving vertical splits we still control.
local function mark_manual(index, id)
  local col = index.column_of_split[id]
  if not col then return end
  local key = col.ids[1]
  manual[key] = true
  -- Use the previous selection even if the drag and click were coalesced.
  if discover and selected[key] then
    local fraction = geometry.edited_share(col, selected[key], id)
    if fraction then
      -- At or below an even split the selected pane would no longer expand.
      preferences[key] = fraction > 1/col.count and fraction or nil
    end
  end
end

local function reconcile(state, released)
  if not original then return end
  local previous = assert(geometry.index(original))
  local old = previous.splits
  if geometry.restore(state.root, original, state.focus) then
    -- Track repeated manual edits, even during a pause or before first focus.
    for id, split in pairs(state.index.splits) do
      if not applied[id] and old[id].ratio ~= split.ratio then
        old[id].ratio = split.ratio
        mark_manual(state.index, id)
      end
    end
    return
  end
  local function copy(node)
    local split = node.split
    if not split then return {block_id=node.block_id}, 1 end
    local id = split.split_id
    local before, left = copy(split.before)
    local after, right = copy(split.after)
    -- Rex can rebalance a surviving divider on split (e.g. 4/5). Keep
    -- the baseline, not ownership: only a subsequent write can reclaim it.
    local balanced = math.abs(split.ratio - left/(left+right)) < 1e-9
    local keep = (applied[id] or (released[id] and balanced)) and old[id]
      and previous.column_of_split[id] and state.index.column_of_split[id]
    return {split={split_id=id, direction=split.direction,
      ratio=keep and old[id].ratio or split.ratio,
      before=before, after=after}}, left+right
  end
  for key in pairs(preferences) do
    if not selected[key] then preferences[key] = nil end
  end
  for key in pairs(selected) do
    local before, after = previous.by_id[key], state.index.by_id[key]
    if not before or not after or after.ids[1] ~= key or
        not geometry.restore(after.root, before.root, key) then
      selected[key], heights[key], manual[key] = nil, nil, nil
      preferences[key] = nil
    end
  end
  original = copy(state.root)
end

local function update(disable, reflow)
  local start, previous_revision = os.clock(), seen
  local state, unavailable = snapshot()
  -- A size callback can read a newer focus before its view notification.
  -- Leave that revision for the normal focus handler.
  if reflow and seen ~= previous_revision then seen = previous_revision; return 'stale' end
  if not state then
    assert(original, unavailable or 'Activate the target tab and unzoom its panes before enabling Parfocal')
    return
  end
  local released = {}
  for id, ratio in pairs(applied) do
    local split = state.index.splits[id]
    if not state.index.column_of_split[id] or math.abs(split.ratio - ratio) > 1e-9 then
      released[id] = true
      applied[id] = nil
      mark_manual(state.index, id)
    end
  end
  local app = check_clients(state.owner)
  if app == false then
    assert(original, 'requires a single local app')
    return 'suspended'
  end
  if discover then reconcile(state, released) end
  local target = reflow and selected[reflow] or state.focus
  local col = state.index.by_id[target]
  local key = col.ids[1]
  if reflow then
    if not selected[reflow] or key ~= reflow or manual[key] or not heights[key] then return end
  elseif not disable and selected[key] == target then return end
  if not original then
    original, layer_id, app_id = state.root, state.layer, app
  end
  local plan, measured
  if disable then
    plan = restoration(state)
  else
    local wanted, reason, total = target_share(col, state.owner)
    if not wanted then
      -- Remember a too-short stack so the next larger frame can expand it.
      if total and not reason then selected[key], heights[key] = target, total end
      return reason
    end
    -- Rounding can shift the sum by a row or two after our own writes.
    if reflow and (not total or math.abs(total - heights[key]) <= 2) then return end
    plan = assert(geometry.plan(col.root, target, wanted))
    measured = total
  end

  -- Each write can race with focus, a drag or a topology change. Only
  -- continue if the next snapshot matches the preceding write revision.
  local expected = seen
  for _, op in ipairs(plan) do
    local current = snapshot()
    if not current or seen ~= expected then
      if reflow then seen = expected end
      return 'stale'
    end
    if check_clients(current.owner) == false then return 'suspended' end
    assert(current.owner == state.owner and current.focus == state.focus)
    assert(current.index.splits[op.split_id].ratio == op.previous, 'divider changed')
    if not reflow then selected[key] = nil end
    local result = assert(rex.session.resize_pane{session_id=sid, direction=op.direction,
      before_block_id=op.before_block_id, after_block_id=op.after_block_id, ratio=op.ratio})
    applied[op.split_id], writes = op.ratio, writes + 1
    log(string.format('%s %.8f revision=%s work_ms=%.3f', disable and 'restore' or 'resize',
      op.ratio, result.revision, (os.clock()-start)*1000))
    if result.revision ~= expected + 1 then return 'stale' end
    expected = result.revision
    seen = expected
  end
  selected[key], heights[key], manual[key] = target, measured, nil
end

local retries = 0
local function run(disable)
  if stopped then return end
  local ok, result = pcall(update, disable)
  -- A terminal status update can race the final restore. Rebuild once
  -- from scratch; never replay a stale op or override a changed ratio.
  if disable and discover and ok and result == 'stale' then
    ok, result = pcall(update, true)
    if ok and result == 'stale' then ok, result = false, 'restore revision unstable' end
  end
  if ok and (result == 'stale' or result == 'unsettled') and not disable then
    retries = retries + 1
    if retries <= (result == 'unsettled' and 5 or 3) then
      local wait = result == 'unsettled' and math.min(.48, 0.080 * 2^(retries-1)) or 0.012
      pending = rex.after(wait, function() pending = nil; run(false) end)
      return
    end
    if result == 'unsettled' then
      retries = 0
      log('skip inconsistent terminal sizes')
      return
    end
    ok, result = false, 'unstable layout'
  end
  retries = 0
  if not ok or disable then
    stopped = true
    if pending then pending:cancel() end
    log(string.format('stop events=%d reads=%d writes=%d reason=%s', events, reads, writes,
      ok and (result or 'expired') or tostring(result)))
    rex.stop(ok and 0 or 1)
  end
end

-- Window resizes do not advance session.view.revision. Coalesce terminal
-- notifications separately so they cannot cancel or delay focus work.
local resize_timer
if discover then
  rex.on('terminal.size_changed', function(ctx)
    if stopped or ctx.session_id ~= sid or not original then return end
    if resize_timer then resize_timer:cancel() end
    resize_timer = rex.after(.24, function()
      resize_timer = nil
      if stopped or pending then return end
      local keys = {}
      for key in pairs(selected) do keys[#keys+1] = key end
      for _, key in ipairs(keys) do
        local ok, result = pcall(update, false, key)
        if not ok then log('reflow stopped: '..tostring(result)); stopped=true; rex.stop(1); return end
        if result then return end
      end
    end)
  end)
end

local queued = 0
rex.on('session_view_changed', function(ctx, ev)
  if stopped or ctx.session_id ~= sid then return end
  events = events + 1
  if ev.revision <= seen then return end
  -- Wait for the last focus in a burst, not a succession of intermediate
  -- layouts that may reach the terminal out of order.
  if pending then
    if not discover or retries > 0 then return end
    pending:cancel()
    pending = nil
  end
  if delay == 0 then run(false); return end
  queued = queued + 1
  local quiet = discover and queued >= 8 and math.max(delay, .16) or delay
  pending = rex.after(quiet, function() pending = nil; queued = 0; run(false) end)
end)
if seconds then rex.after(seconds, function() run(true) end) end
local function control()
  if not args.control then return end
  local file = io.open(args.control, 'r')
  if file then file:close(); run(true); return true end
end
if args.control then
  rex.on('client_connected', function(ctx)
    if ctx.session_id == sid then control() end
  end)
  rex.on('client_disconnected', function(ctx, event)
    if ctx.session_id ~= sid or stopped then return end
    if event.client_id == app_id then
      stopped = true
      rex.stop(0)
    elseif not control() and suspended and not pending then
      pending = rex.after(.05, function() pending = nil; run(false) end)
    end
  end)
end
-- Start inside the event loop so startup failures can use the same stop path.
rex.after(0.001, function() if not control() then run(false) end end)
