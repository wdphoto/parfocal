-- Simulate the Kaiju tab and native size events; no real window interaction.
package.path = 'lua/?.lua;' .. package.path
local handlers, timers = {}, {}
local revision, focus, frame = 1, 'top', 86
local band, width, stack = .825, .5, .5
local stopped, writes = nil, 0
local function leaf(id) return {block_id=id} end
local function split(id, direction, ratio, a, b)
  return {split={split_id=id,direction=direction,ratio=ratio,before=a,after=b}}
end
local terminal = {creator_name='com.superlogical.terminal',owner='mac'}
local function view()
  local columns = split('columns','horizontal',width,leaf('left'),
    split('right','vertical',stack,leaf('top'),leaf('bottom')))
  local layer = {kind='tiled',layer_id='layer',blocks={terminal,terminal,terminal,terminal},
    layout=split('band','vertical',band,columns,leaf('bar'))}
  return {session_id='fixture',revision=revision,active_window_id='tab',
    windows={{window_id='tab',focused_block_id=focus,layers={layer}}}}
end
local function round(value) return math.floor(value + .5) end
local fake = {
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
  on=function(key,fn) handlers[key]=fn end,
  after=function(_,fn)
    local timer = {fn=fn, cancel=function(self) self.cancelled=true end}
    timers[#timers+1]=timer
    return timer
  end,
  stop=function(code) stopped=code end,
}
local controller = assert(loadfile('lua/accordion.lua'))
setfenv(controller,setmetatable({rex=fake},{__index=_G}))()
local function drain()
  for _=1,20 do
    local timer = table.remove(timers,1)
    if not timer then return end
    if not timer.cancelled then timer.fn() end
  end
  error('controller did not settle')
end
local function emit(name, event)
  handlers[name]({session_id='fixture'},event or {})
end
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
fake.args.control='/dev/null'
emit('client_connected'); drain()
assert(stopped==0 and writes==6 and stack==.5 and band==.69 and width==.58)
print('PASS: bottom bar focus, coalesced frame reflow, manual width and bar, selective restoration')
