-- Simulate a tab with a full-width bottom pane and native size events; no real window interaction.
package.path = 'lua/?.lua;' .. package.path

local revision, focus, frame = 1, 'top', 86
local band, width, stack = .825, .5, .5
local stopped, writes = nil, 0
local function leaf(id) return {block_id=id} end
local function split(id, direction, ratio, a, b)
  return {split={split_id=id,direction=direction,ratio=ratio,before=a,after=b}}
end
local terminal = {creator_name='com.superlogical.terminal',owner='mac'}
local function blocks()
  return {
    {block_id='left', creator_name=terminal.creator_name, owner=terminal.owner},
    {block_id='top', creator_name=terminal.creator_name, owner=terminal.owner},
    {block_id='bottom', creator_name=terminal.creator_name, owner=terminal.owner},
    {block_id='bar', creator_name=terminal.creator_name, owner=terminal.owner},
    {block_id='a', creator_name=terminal.creator_name, owner=terminal.owner},
    {block_id='a2', creator_name=terminal.creator_name, owner=terminal.owner},
    {block_id='b', creator_name=terminal.creator_name, owner=terminal.owner},
    {block_id='b2', creator_name=terminal.creator_name, owner=terminal.owner},
  }
end
local function view()
  local columns = split('columns','horizontal',width,leaf('left'),
    split('right','vertical',stack,leaf('top'),leaf('bottom')))
  local layer = {kind='tiled',layer_id='layer',blocks=blocks(),
    layout=split('band','vertical',band,columns,leaf('bar'))}
  return {session_id='fixture',revision=revision,active_window_id='tab',
    windows={{window_id='tab',focused_block_id=focus,layers={layer}}}}
end
local function round(value) return math.floor(value + .5) end
local fake = {
  json=rex.json,
  args={sid='fixture',wid='tab',discover=true,control='/dev/null/not-a-file',minimum_rows=6},
  session={view=view,list_clients=function() return {clients={{client_id='mac',info={kind='app'}}}} end,
    resize_pane=function(op)
      assert(op.direction=='vertical' and op.before_block_id=='top' and op.after_block_id=='bottom',
        'structural divider must not be written')
      stack, revision, writes = op.ratio, revision+1, writes+1
      return {revision=revision}
    end},
  call=function(method, arg)
    assert(method=='com.superlogical.terminal.size')
    local upper = round(frame*band)
    local first = round(upper*stack)
    local available = {left=upper,top=first,bottom=upper-first,bar=frame-upper}
    return {owner='mac',rows=available[arg.block_id]-4}
  end,
  stop=function(code) stopped=code end,
}
local stop_file = os.tmpname()
os.remove(stop_file)
local function write_stop()
  local file = assert(io.open(stop_file,'w')); assert(file:close())
end
local start, emit, drain = require('fake-rex')(fake)
start()
local function changed()
  revision = revision+1
  emit('session_view_changed',{revision=revision})
end
local function resized()
  for _=1,4 do emit('terminal.size_changed') end
  drain()
end
local function close(a,b) assert(math.abs(a-b)<1e-9, tostring(a)..' ~= '..tostring(b)) end

drain()
close(stack,.8)
assert(writes==1)
focus='bar'; changed(); drain()
assert(writes==1 and not stopped)
frame=58; resized()
close(stack,1-11/48)
assert(writes==2 and band==.825 and width==.5 and focus=='bar')
frame=86; resized()
close(stack,.8)
assert(writes==3)

-- A user can drag the width and bar dividers without forfeiting the upper
-- stack's automatic reflow. That manual geometry survives disabling.
frame, band, width = 58, .69, .58
changed(); drain(); resized()
close(stack,1-11/40)
assert(writes==4 and not stopped and band==.69 and width==.58)
focus='bottom'; changed(); drain()
close(stack,11/40)
assert(writes==5)
fake.args.control=stop_file
write_stop()
emit('client_connected'); drain()
assert(stopped==0 and writes==6 and stack==.5 and band==.69 and width==.58)
print('PASS: bottom bar focus, coalesced frame reflow, manual width and bar, selective restoration')

-- Exercise both orders without relying on pairs() iteration order.
for _, bad in ipairs({'a','b'}) do
  local ratios = {a=.5,b=.5}
  local function column(id)
    return split(id,'vertical',ratios[id],leaf(id),leaf(id..'2'))
  end
  revision, focus, frame, stopped = 1, 'a', 86, nil
  fake.args.control, fake.args.delay_ms = '/dev/null/not-a-file', 80
  fake.session.view = function()
    local v = view()
    v.windows[1].layers[1].layout = split('cols','horizontal',.5,column('a'),column('b'))
    return v
  end
  fake.session.resize_pane = function(op)
    local id = op.before_block_id
    assert(ratios[id] and op.direction=='vertical' and op.after_block_id==id..'2')
    ratios[id], revision = op.ratio, revision+1
    return {revision=revision}
  end
  local missing
  fake.args.status = os.tmpname()
  local function status()
    local f = assert(io.open(fake.args.status))
    local data = f:read('*a')
    assert(f:close())
    return data:match('^state=[^\n]*\n([^\n]*)') or data:match('^([^\n]*)')
  end
  fake.call = function(_, arg)
    local id = arg.block_id:sub(1,1)
    local first = round(frame*ratios[id])
    return {owner='mac',rows=missing==id and 0 or (arg.block_id==id and first or frame-first)-4}
  end
  start(); drain(); focus='b'; changed(); drain()
  close(ratios.a,.8); close(ratios.b,.8)
  frame, missing = 50, bad
  resized()
  close(ratios[bad],.8); close(ratios[bad=='a' and 'b' or 'a'],.78)
  assert(status()=='Paused: waiting for terminal sizes')
  missing=nil; resized()
  assert(status()=='Active: managing this tab')
  close(ratios.a,.78); close(ratios.b,.78)
  -- Size callback fires while the focus debounce is pending.
  frame=86; emit('terminal.size_changed'); focus='a2'; changed(); drain()
  close(ratios.a,.2); close(ratios.b,.8)
  assert(not stopped)

  -- A resize arrives during focus retries that will never settle. The
  -- other column must reflow without waiting for another notification.
  focus='a'; changed(); drain()
  close(ratios.a,.8); close(ratios.b,.8)
  frame, missing, focus = 50, bad, bad..'2'
  changed(); emit('terminal.size_changed'); drain()
  close(ratios[bad],.8); close(ratios[bad=='a' and 'b' or 'a'],.78)
  assert(not stopped and status()=='Paused: inconsistent terminal sizes')
  missing=nil; resized()
  close(ratios[bad],.22)
  assert(status()=='Active: managing this tab')
  -- The next view is readable before its notification. No second resize.
  frame=86; focus='a'; changed(); drain(); focus='b'; changed(); drain(); resized()
  close(ratios.a,.8); close(ratios.b,.8)
  frame=50; revision=revision+1
  resized(); emit('session_view_changed',{revision=revision}); drain()
  close(ratios.a,.78); close(ratios.b,.78)
  frame=86; resized()
  local size, calls = fake.call, 0
  fake.call=function(...)
    calls=calls+1
    if calls==1 then return nil,'transient size error' end
    return size(...)
  end
  frame=50; resized()
  assert(calls>1 and calls<16 and not stopped)
  close(ratios.a,.78); close(ratios.b,.78)
  assert(status()=='Active: managing this tab')
  fake.call=size
  frame=86; resized()
  fake.call=function(method,arg)
    if not missing then
      missing=arg.block_id:sub(1,1)
      return nil,'transient error followed by invalid rows'
    end
    return size(method,arg)
  end
  frame=50; resized()
  close(ratios[missing],.8); close(ratios[missing=='a' and 'b' or 'a'],.78)
  assert(status()=='Paused: waiting for terminal sizes')
  missing, fake.call=nil,size
  -- One claimed divider is already at its manual baseline, one needs a write.
  fake.args.journal, fake.args.generation=os.tmpname(),'mixed'
  frame, ratios.a, ratios.b, focus = 86,.63,.63,'a'
  start(); drain(); focus='b'; changed(); drain()
  ratios.b=.57; changed(); drain()
  focus='b2'; changed(); drain(); focus='b'; changed(); drain()
  fake.args.control=stop_file; write_stop(); emit('client_connected'); drain()
  assert(stopped==0 and not io.open(fake.args.journal))
  close(ratios.a,.63); close(ratios.b,.57)
  fake.args.journal=nil
  -- First enable can exhaust all focus retries before selecting any pane.
  stopped, focus, missing, ratios[bad]=nil,bad,bad,.5
  fake.args.control='/dev/null/not-a-file'
  start(); drain(); close(ratios[bad],.5)
  assert(status()=='Paused: inconsistent terminal sizes')
  -- The new focus can arrive before the delayed notification, too.
  focus=bad..'2'; revision=revision+1
  missing=nil; resized(); close(ratios[bad],.2)
  assert(status()=='Active: managing this tab')
  assert(os.remove(fake.args.status))
end
print('PASS: independent reflow during successful focus and exhausted size retries')
