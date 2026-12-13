-- Foreground, read-only probe. No block content or window labels are logged.
local sid, wid = assert(rex.args.sid), assert(rex.args.wid)
local last, highest = nil, -1
local function observe(kind, context, revision)
  assert(context == sid, 'unexpected event session')
  if kind == 'event' and rex.args.mode == 'filtered' and revision <= highest then
    print(string.format('skip %s %s', revision, highest))
    io.flush()
    return
  end
  local start = os.clock()
  local view, err = rex.session.view{session_id = sid}
  local ms = (os.clock() - start) * 1000
  assert(view, err)
  assert(view.session_id == sid)
  local focus, zoom = '-', false
  for _, window in ipairs(view.windows or {}) do
    if window.window_id == wid then
      focus = window.focused_block_id or '-'
      zoom = not not (window.tiled_zoomed_block_id or window.zoomed_block_id)
    end
  end
  local changed = last ~= nil and last ~= focus
  if view.revision >= highest then last, highest = focus, view.revision end
  print(string.format('%s %s %s %s %s %s %s %.3f', kind, revision, view.revision,
    focus, tostring(changed), tostring(view.active_window_id == wid), tostring(zoom), ms))
  io.flush()
end
rex.on('session_view_changed', function(ctx, ev)
  observe('event', ctx.session_id, assert(ev.revision))
end)
observe('ready', sid, '-')
