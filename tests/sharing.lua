-- Offline lifecycle simulation: no real session writes or app disconnects.
package.path = 'lua/?.lua;' .. package.path
local handlers, timers, writes = {}, {}, {}
local app = {client_id='mac',info={kind='app'}}
local clients = {app,{client_id='runner',info={kind='cli'}}}
local focus, ratio, revision, stopped = 'a', .63, 1, nil
local function view()
  local terminal = {creator_name='com.superlogical.terminal',owner='mac'}
  local split = {split_id='s',ratio=ratio,direction='vertical',before={block_id='a'},after={block_id='b'}}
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
local controller = assert(loadfile('lua/accordion.lua'))
setfenv(controller,setmetatable({rex=fake},{__index=_G}))()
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
