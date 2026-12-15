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
  local replaced
  local function column(id)
    if removed[id] then return leaf(id) end
    local last = replaced==id and id..'3' or id..'2'
    return split(id,'vertical',ratio[id],leaf(id),leaf(last))
  end
  local function view()
    local layout = split('cols','horizontal',.4,column('a'),column('b'))
    local layer = {kind='tiled',layer_id='layer',blocks={{creator_name='com.superlogical.terminal',owner='mac'}},layout=layout}
    return {session_id='fixture',revision=revision,active_window_id='tab',
      windows={{window_id='tab',focused_block_id=focus,layers={layer}}}}
  end
  local fake = {args=args,session={view=view,
    list_clients=function() return {clients={{client_id='mac',info={kind='app'}}}} end,
    resize_pane=function(op)
      local id = op.before_block_id
      assert(op.direction=='vertical' and op.after_block_id==id..'2' and not removed[id])
      ratio[id], revision, writes = op.ratio, revision+1, writes+1
      return {revision=revision}
    end},
    call=function(_, arg)
      local id = arg.block_id:sub(1,1)
      local top = math.floor(frame*ratio[id]+.5)
      return {owner='mac',rows=(id==arg.block_id and top or frame-top)-4}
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
    assert(io.open(control,'w')):close(); emit('client_connected'); drain(); os.remove(control)
  end
  local function check(left, right)
    assert(math.abs(ratio[first]-left)<1e-9 and math.abs(ratio[second]-right)<1e-9,
      string.format('%s: got %g/%g, expected %g/%g',mode,ratio[first],ratio[second],left,right))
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
      emit('client_disconnected',{client_id='mac'}); assert(stopped==0)
      args.column, args.recover, stopped = nil, true, nil
      start(); drain(); check(.61,.61)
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
for _, mode in ipairs({'stale','race','refocus','replace','remove','manual','recover','stop','toggle'}) do
  scenario('a','b',mode); scenario('b','a',mode)
end
print('PASS: focused-column isolation, independent toggles, resize, stale target, removal, manual edit, recovery and stop')
