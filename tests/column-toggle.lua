-- Offline action-to-controller scenarios. No live Rex session or config changes.
package.path = 'lua/?.lua;'..package.path
local function leaf(id) return {block_id=id} end
local function split(id, direction, ratio, before, after)
  return {split={split_id=id,direction=direction,ratio=ratio,before=before,after=after}}
end
local function scenario(first, second, mode)
  local control = os.tmpname()
  os.remove(control)
  local args = {sid='fixture',wid='tab',discover=true,control=control,column='1:'..first,
    journal=control..'.json',generation='test',status=control..'.status'}
  local ratio = {a=.61,b=.61}
  local removed, focus, revision, frame, stopped, writes = {}, first, 1, 86, nil, 0
  local zoomed
  local replaced
  local function column(id)
    if removed[id] then return leaf(id) end
    local last = replaced==id and id..'3' or id..'2'
    return split(id,'vertical',ratio[id],leaf(id),leaf(last))
  end
  local function view()
    local layout = split('cols','horizontal',.4,column('a'),column('b'))
    local layer = {kind='tiled',layer_id='layer',blocks={{creator_name='com.superlogical.terminal',owner='client:mac'}},layout=layout}
    layer.blocks = {}
    for _, id in ipairs({'a','a2','a3','b','b2','b3'}) do
      layer.blocks[#layer.blocks+1] = {block_id=id, creator_name='com.superlogical.terminal', owner='client:mac'}
    end
    return {session_id='fixture',revision=revision,active_window_id='tab',
      windows={{window_id='tab',focused_block_id=focus,tiled_zoomed_block_id=zoomed,layers={layer}}}}
  end
  local fake = {json=rex.json,args=args,session={view=view,
    list_clients=function() return {clients={{client_id='client:mac',info={kind='app'}}}} end,
    resize_pane=function(op)
      local id = op.before_block_id
      assert(op.direction=='vertical' and op.after_block_id==id..'2' and not removed[id])
      ratio[id], revision, writes = op.ratio, revision+1, writes+1
      return {revision=revision}
    end},
    call=function(_, arg)
      local id = arg.block_id:sub(1,1)
      local top = math.floor(frame*ratio[id]+.5)
      return {owner='client:mac',rows=(id==arg.block_id and top or frame-top)-4}
    end,
    stop=function(code) stopped=code end}
  local start, emit, drain = require('fake-rex')(fake)
  local function change(id)
    focus, revision = id, revision+1
    emit('session_view_changed',{revision=revision}); drain()
  end
  local function toggle(rev, block)
    local f = assert(io.open(control..'.column','w'))
    assert(f:write(rev or revision,':',block or focus,'\n')); assert(f:close())
    emit('client_connected'); drain()
  end
  local function stop()
    assert(io.open(control,'w')):close(); emit('client_connected'); drain()
    os.remove(control); os.remove(control..'.claimed')
  end
  local function check(left, right)
    assert(math.abs(ratio[first]-left)<1e-9 and math.abs(ratio[second]-right)<1e-9,
      string.format('%s: got %g/%g, expected %g/%g',mode,ratio[first],ratio[second],left,right))
  end
  if mode=='dragtopo' then
    -- A drag at preflight plus another column's topology change stays manual.
    local reads = 0
    fake.session.view = function()
      reads = reads + 1
      if reads == 3 then
        ratio[first] = .54
        removed[second] = true
        revision = revision + 1
        return view()
      end
      return view()
    end
    start(); drain()
    assert(writes == 0 and ratio[first] == .54,
      string.format('combined drag/topology overwritten: %g writes=%d', ratio[first], writes))
    fake.session.view = view
    stop()
    assert(stopped == 0 and ratio[first] == .54)
    assert(not io.open(args.journal)); assert(os.remove(args.status))
    return
  end
  if mode=='drag' then
    -- A drag detected at preflight suppresses re-expansion for the same focus.
    local reads = 0
    fake.session.view = function()
      reads = reads + 1
      if reads == 3 then
        ratio[first] = .54
        revision = revision + 1
        return view()
      end
      return view()
    end
    start(); drain()
    assert(writes == 0 and ratio[first] == .54,
      string.format('preflight drag overwritten: %g writes=%d', ratio[first], writes))
    fake.session.view = view
    change(second); change(first)
    assert(writes == 1 and ratio[first] == .8)
    stop()
    assert(ratio[first] == .54)
    assert(not io.open(args.journal)); assert(os.remove(args.status))
    return
  end
  if mode=='stale' then revision=2 end
  start(); drain()
  if mode=='stale' then
    assert(stopped==1 and writes==0)
  else
    check(.8,.61)
    change(second); change(second..'2'); assert(writes==1)
    frame=50; emit('terminal.size_changed'); drain(); check(.78,.61)
    toggle(revision-1); toggle(revision,first); check(.78,.61)
    if mode=='race' then
      -- A toggle based on the previous view must not swallow queued focus.
      focus, revision = first..'2', revision+1
      emit('session_view_changed',{revision=revision})
      toggle(revision-1,second); check(.22,.61)
      -- Invalidate the first restore preflight. Retry restore, never expand.
      local reads = 0
      fake.session.view = function()
        reads=reads+1
        if reads==2 then revision=revision+1 end
        return view()
      end
      toggle(); check(.61,.61)
    elseif mode=='refocus' then
      toggle(); check(.78,.22)
      local reads = 0
      fake.session.view = function()
        reads=reads+1
        if reads==2 then focus,revision=first..'2',revision+1 end
        return view()
      end
      toggle(); check(.22,.61)
      stop(); check(.61,.61)
    elseif mode=='replace' then
      toggle(); check(.78,.22)
      -- Same key, split ID and ratio, different second pane. Never restore
      -- the formerly managed divider, even when stopping the entire tab.
      replaced=first; change(first..'3'); check(.78,.22)
      change(second); check(.78,.78)
      stop(); check(.78,.61)
    elseif mode=='remove' then
      removed[second]=true; change(first..'2'); check(.22,.61)
      removed[first]=true; change(first); check(.22,.61)
    elseif mode=='manual' then
      ratio[first]=.57; change(first); toggle(); check(.57,.61)
    elseif mode=='recover' then
      emit('client_disconnected',{client_id='client:mac'}); assert(stopped==0)
      args.column, args.recover, stopped = nil, true, nil
      start(); drain(); check(.61,.61)
    elseif mode=='shared' then
      -- A size callback observing a guest's departure must process the
      -- pending column request, not publish Active with it still queued.
      local clients = fake.session.list_clients
      local shared = true
      fake.session.list_clients = function()
        if shared then
          return {clients={{client_id='client:mac',info={kind='app'}},
            {client_id='guest',info={kind='app'}}}}
        end
        return clients()
      end
      local base_writes, second_before = writes, ratio[second]
      focus, revision = second, revision+1
      emit('session_view_changed',{revision=revision}); drain()
      toggle(revision, second)
      assert(writes == base_writes and ratio[second] == second_before)
      shared = false
      emit('terminal.size_changed'); drain()
      fake.session.list_clients = clients
      assert(ratio[second] > second_before + .1,
        string.format('pending request was not processed: %g', ratio[second]))
      local file = assert(io.open(args.status)); local status = file:read('*a'); file:close()
      assert(status:find('Active:', 1, true), status)
      local settled = writes
      emit('client_connected', {}); drain()
      assert(writes == settled, 'unrelated client event changed the layout again')
      stop()
    elseif mode=='dragfocus' then
      -- A drag coalesced with a focus change still expands the new focus.
      focus, revision = first, revision+1
      emit('session_view_changed', {revision=revision}); drain()
      ratio[first] = .6
      focus, revision = first..'2', revision+1
      emit('session_view_changed', {revision=revision}); drain()
      assert(math.abs(ratio[first] - .4) < 1e-8,
        string.format('coalesced drag and focus: %g', ratio[first]))
      stop()
    elseif mode=='resume' then
      -- A frame change during suspension is consumed when sharing ends.
      frame = 86; emit('terminal.size_changed'); drain()
      local clients = fake.session.list_clients
      local shared = true
      fake.session.list_clients = function()
        if shared then
          return {clients={{client_id='client:mac',info={kind='app'}},
            {client_id='guest',info={kind='app'}}}}
        end
        return clients()
      end
      revision = revision+1
      emit('session_view_changed',{revision=revision}); drain()
      frame = 40
      emit('terminal.size_changed'); drain()
      assert(ratio[first] == .8, 'frame change during pause wrote')
      shared = false
      emit('client_disconnected', {client_id='guest'}); drain()
      fake.session.list_clients = clients
      assert(ratio[first] < .79,
        string.format('resume did not reflow: %g', ratio[first]))
      stop()
    elseif mode=='focusnotice' then
      -- A focus change during the rejection retry keeps the notice once shown.
      local list = fake.session.list_clients
      local calls = 0
      fake.session.list_clients = function()
        calls = calls + 1
        if calls == 2 then return nil, 'temporary lookup' end
        return list()
      end
      local f = assert(io.open(control..'.column','w'))
      assert(f:write(revision - 1, ':', focus, '\n')); assert(f:close())
      emit('client_connected')
      focus, revision = first, revision + 1
      emit('session_view_changed', {revision=revision})
      drain()
      fake.session.list_clients = list
      local status_file = assert(io.open(args.status)); local status = status_file:read('*a')
      status_file:close()
      assert(status:find('retry column toggle', 1, true), status)
      stop()
    elseif mode=='notice' then
      -- A fresh request before a stale notice's retry clears the old notice.
      local list = fake.session.list_clients
      local calls = 0
      fake.session.list_clients = function()
        calls = calls + 1
        if calls == 2 then return nil, 'temporary lookup' end
        return list()
      end
      local function request(rev)
        local f = assert(io.open(control..'.column','w'))
        assert(f:write(rev, ':', focus, '\n')); assert(f:close())
      end
      request(revision - 1)
      emit('client_connected')
      request(revision)
      emit('client_connected')
      drain()
      fake.session.list_clients = list
      local file = assert(io.open(args.status)); local status = file:read('*a'); file:close()
      assert(status:find('Active:', 1, true), status)
      assert(not status:find('retry column toggle', 1, true), status)
      stop()
    elseif mode=='pause' then
      -- A claimed request that meets a pause stays pending and is not lost.
      local base_writes, first_before, second_before = writes, ratio[first], ratio[second]
      zoomed = 'a'
      focus, revision = second, revision+1
      emit('session_view_changed',{revision=revision}); drain()
      assert(writes == base_writes and ratio[first] == first_before and ratio[second] == second_before)
      toggle(revision, second)
      assert(writes == base_writes and ratio[first] == first_before and ratio[second] == second_before)
      zoomed = nil
      -- An unrelated transient API retry must not hide the rejection message.
      local list_clients = fake.session.list_clients
      local list_calls = 0
      fake.session.list_clients = function()
        list_calls = list_calls + 1
        if list_calls == 2 then return nil, 'temporary lookup' end
        return list_clients()
      end
      revision = revision+1
      emit('session_view_changed',{revision=revision}); emit('terminal.size_changed'); drain()
      fake.session.list_clients = list_clients
      -- The pending request is revalidated, not replayed: the unzoom changed
      -- its revision, so it is rejected with an explicit message.
      assert(writes == base_writes and ratio[first] == first_before and ratio[second] == second_before)
      local file = assert(io.open(args.status)); local status = file:read('*a'); file:close()
      assert(status:find('focus or layout changed; retry column toggle', 1, true), status)
      -- The tab is still usable: a fresh request for the focused stack succeeds.
      toggle(); assert(ratio[second] > second_before + .1, ratio[second])
      stop()
    else
      toggle(); check(.78,.22)
      change(first); toggle(); check(.61,.22)
      change(first..'2'); frame=86; emit('terminal.size_changed'); drain(); check(.61,.2)
      if mode=='stop' then stop() else change(second); toggle() end
      check(.61,.61)
    end
    assert(stopped==0)
  end
  assert(not io.open(args.journal,'r')); assert(os.remove(args.status))
end
for _, mode in ipairs({'stale','race','refocus','replace','remove','manual','recover','pause','notice','focusnotice','shared','resume','drag','dragtopo','dragfocus','stop','toggle'}) do
  scenario('a','b',mode); scenario('b','a',mode)
end
print('PASS: focused-column isolation, independent toggles, resize, stale target, removal, manual edit, recovery and stop')
