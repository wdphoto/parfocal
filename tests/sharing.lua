-- Offline lifecycle simulation: no real session writes or app disconnects.
package.path = 'lua/?.lua;' .. package.path
local handlers, timers, writes = {}, {}, {}
local app = {client_id='mac',info={kind='app'}}
local clients = {app,{client_id='runner',info={kind='cli'}}}
local focus, ratio, revision, stopped = 'a', .63, 1, nil
local split_id = 's'
local function view()
  local terminal = {creator_name='com.superlogical.terminal',owner='mac'}
  local split = {split_id=split_id,ratio=ratio,direction='vertical',before={block_id='a'},after={block_id='b'}}
  local layer = {kind='tiled',layer_id='l',blocks={terminal,terminal},layout={split=split}}
  return {session_id='test',active_window_id='tab',revision=revision,
    windows={{window_id='tab',focused_block_id=focus,layers={layer}}}}
end
local fake = {
  args={sid='test',wid='tab',discover=true,control='/dev/null/not-a-file'},
  session={view=view,list_clients=function() return {clients=clients} end,
    resize_pane=function(op)
      assert(#clients == 2 and not stopped)
      ratio,revision = op.ratio, revision+1
      writes[#writes+1] = ratio
      return {revision=revision}
    end},
  on=function(key,fn) handlers[key]=fn end,
  after=function(_,fn) timers[#timers+1]=fn; return {} end,
  stop=function(code) stopped=code end,
}
local function start()
  local controller = assert(loadfile('lua/accordion.lua'))
  setfenv(controller,setmetatable({rex=fake},{__index=_G}))()
end
start()
local function drain() while #timers>0 do table.remove(timers,1)() end end
local function event(key,ev) handlers[key]({session_id='test'},ev); drain() end
drain()
assert(#writes==1 and ratio==.8)
clients[3]={client_id='guest',info={kind='app'}}
event('client_connected',{client_id='guest'})
focus,revision='b',revision+1
event('session_view_changed',{revision=revision})
assert(#writes==1 and not stopped)
clients[3]=nil
event('client_disconnected',{client_id='guest'})
assert(#writes==2 and math.abs(ratio-.2)<1e-8)
event('client_disconnected',{client_id='mac'})
assert(stopped==0 and #writes==2)
print('PASS: simulated shared session suspends, resumes, stops on owner departure')

local function changed()
  revision = revision + 1
  event('session_view_changed',{revision=revision})
end
for _, scenario in ipairs({'refocus','replace','manual'}) do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  fake.args.control = '/dev/null/not-a-file'
  start()
  drain()
  assert(#writes==1 and ratio==.8)
  ratio = .61
  changed()
  ratio = .57
  changed()
  assert(#writes==1 and ratio==.57)
  if scenario=='refocus' then
    focus='b'
    changed()
    assert(#writes==2 and math.abs(ratio-.43)<1e-8)
    focus='a'
    changed()
    assert(math.abs(ratio-.57)<1e-8)
  elseif scenario=='replace' then
    split_id, ratio = 'replacement', .49
  end
  fake.args.control = '/dev/null'
  event('client_connected',{})
  assert(stopped==0 and ratio==(scenario=='replace' and .49 or .57),scenario)
end
print('PASS: manual ratio survives disable, refocus and replacement split IDs')

for _, edited in ipairs({false,true}) do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  fake.args.control = '/dev/null/not-a-file'
  start()
  drain()
  assert(#writes==1 and ratio==.8)
  local reads = 0
  fake.session.view = function()
    reads = reads+1
    if reads==2 then
      revision = revision+1
      if edited then ratio = .44 end
    end
    return view()
  end
  fake.args.control = '/dev/null'
  event('client_connected',{})
  fake.session.view = view
  assert(stopped==0 and reads>=3)
  assert(ratio==(edited and .44 or .63) and #writes==(edited and 1 or 2))
end
print('PASS: stale disable revalidates ownership and skips concurrent edits')
