-- Benchmark only: explicit disposable pair, no public action or config.
local a = rex.args
local sid, wid = assert(a.sid), assert(a.wid)
assert(rex.session.view{}.session_id == sid)
local function snapshot()
  local v = assert(rex.session.view{session_id=sid})
  assert(v.active_window_id == wid)
  for _, w in ipairs(v.windows) do
    if w.window_id == wid then
      assert(#w.layers == 1 and not w.zoomed_block_id and not w.tiled_zoomed_block_id)
      local s = w.layers[1].layout.split
      assert(s.direction == 'vertical' and s.before.block_id == a.top and s.after.block_id == a.bottom)
      return w.focused_block_id, s.ratio, s.split_id
    end
  end
  error('window gone')
end
local _, original, split = snapshot()
local last, focus, frame, pending, count = original, nil, nil, nil, 0
local function write(ratio)
  assert(rex.session.resize_pane{session_id=sid, direction='vertical',
    before_block_id=a.top, after_block_id=a.bottom, ratio=ratio})
  last, count = ratio, count+1
end
local function update()
  pending = nil
  local target, start, id = snapshot()
  assert(id == split and start == last)
  if target == focus then return end
  if frame then frame:cancel(); frame = nil end
  focus = target
  local goal = target == a.top and a.share or 1-a.share
  if start == goal then return end
  local function step(i)
    frame = nil
    local now, ratio, current = snapshot()
    assert(current == split and ratio == last)
    if now ~= target then focus = nil; return end
    local t = i/a.steps
    local weight = 1-(1-t)^2
    if a.spring then weight = 1-math.exp(-5*t)*math.cos(5*t) end
    write(i == a.steps and goal or start+(goal-start)*weight)
    if i < a.steps then
      frame = rex.after(a.ms/1000/a.steps, function() step(i+1) end)
    end
  end
  if a.steps == 1 then step(1)
  else frame = rex.after(a.ms/1000/a.steps, function() step(1) end) end
end
rex.on('session_view_changed',function(ctx)
  if ctx.session_id == sid and not pending then pending = rex.after(.012,update) end
end)
rex.after(.001,update)
rex.after(a.seconds,function()
  local _, ratio, current = snapshot()
  assert(current == split and ratio == last)
  write(original)
  print('restore writes='..count)
  rex.stop(0)
end)
