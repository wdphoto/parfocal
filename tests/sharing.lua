-- Offline lifecycle simulation: no real session writes or app disconnects.
package.path = 'lua/?.lua;' .. package.path
local writes = {}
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
  args={sid='test',wid='tab',discover=true,minimum_rows=0,control='/dev/null/not-a-file'},
  session={view=view,list_clients=function() return {clients=clients} end,
    resize_pane=function(op)
      assert(#clients == 2 and not stopped)
      ratio,revision = op.ratio, revision+1
      writes[#writes+1] = ratio
      return {revision=revision}
    end},
  stop=function(code) stopped=code end,
}
local start, emit, drain = require('fake-rex')(fake)
start()
local function event(key,ev) emit(key,ev); drain() end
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
  fake.args.journal, fake.args.generation = os.tmpname(), 'clean-stop'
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
  assert(not io.open(fake.args.journal), 'clean disable left a journal: '..scenario)
  fake.args.journal = nil
end
print('PASS: manual ratio survives disable, refocus and replacement split IDs')

-- A bottom pane in an equal three-way split measures 1 - 2/3, one ULP
-- above 1/3. Balancing the stack must clear the old expansion preference.
do
  local resize = fake.session.resize_pane
  local inner = .5
  stopped, focus, ratio, writes = nil, 'c', 2/3, {}
  fake.args.control = '/dev/null/not-a-file'
  fake.session.view = function()
    local v = view()
    local layer = v.windows[1].layers[1]
    layer.blocks[3] = layer.blocks[1]
    local split = layer.layout.split
    split.before = {split={split_id='ab',ratio=inner,direction='vertical',
      before={block_id='a'},after={block_id='b'}}}
    split.after = {block_id='c'}
    return v
  end
  fake.session.resize_pane = function(op)
    if op.after_block_id == 'c' then ratio = op.ratio
    else inner = op.ratio end
    revision = revision + 1
    return {revision=revision}
  end
  start()
  drain()
  assert(math.abs(ratio-.2)<1e-8)
  ratio = 2/3
  changed()
  focus = 'a'
  changed()
  assert(math.abs(ratio*inner-.8)<1e-8, 'equal thirds must clear preference')
  fake.args.control = '/dev/null'
  event('client_connected',{})
  assert(stopped == 0 and math.abs(ratio-2/3)<1e-8 and inner == .5)
  fake.session.view, fake.session.resize_pane = view, resize
end
print('PASS: equal thirds reset manual sizing and preserve the balanced baseline')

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

local status = os.tmpname()
fake.args.status, fake.args.wrapper = status, 'fixture'
local function expect_status(prefix)
  local file = assert(io.open(status))
  local message = file:read('*a')
  file:close()
  assert(message:sub(1,#prefix) == prefix and message:find('wrapper pid fixture'), message)
end

for _, mode in ipairs({'nonterminal','nested'}) do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  fake.args.control = '/dev/null/not-a-file'
  start()
  drain()
  fake.session.view = function()
    local v = view()
    local layer = v.windows[1].layers[1]
    if mode == 'nonterminal' then
      layer.blocks[1].creator_name = 'editor'
    else
      layer.layout.split.after = {split={split_id='nested',direction='horizontal',
        ratio=.5,before={block_id='b'},after={block_id='c'}}}
    end
    return v
  end
  focus = 'b'
  changed()
  changed()
  assert(not stopped and #writes == 1, mode)
  expect_status(mode == 'nested' and 'Paused: unsupported' or 'Paused: non-terminal')
  fake.session.view = view
  changed()
  assert(#writes == 2 and math.abs(ratio-.2)<1e-8, mode)
  expect_status('Active:')
  fake.args.control='/dev/null'
  event('client_connected',{})
  assert(stopped == 0 and ratio == .63)
  expect_status('Stopped: disabled')
end
print('PASS: non-terminal and nested layouts pause and resume')

for _, edited in ipairs({false,true}) do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  fake.args.control = '/dev/null/not-a-file'
  start()
  drain()
  local failures = 0
  fake.session.view = function()
    failures = failures + 1
    if failures <= 4 then return nil, 'injected failure' end
    if edited then ratio = .47 end
    return view()
  end
  changed()
  assert(stopped == 1 and ratio == (edited and .47 or .63))
  expect_status('Stopped:')
  assert(#writes == (edited and 1 or 2))
  fake.session.view = view
end
stopped, focus, ratio, writes = nil, 'a', .63, {}
fake.args.control = '/dev/null/not-a-file'
start()
drain()
local list_clients, attempts = fake.session.list_clients, 0
fake.session.list_clients = function()
  attempts = attempts + 1
  if attempts == 1 then return nil, 'transient client lookup' end
  return list_clients()
end
event('client_connected',{client_id='reader'})
assert(attempts == 2 and not stopped and #writes == 1 and ratio == .8)
fake.session.list_clients = list_clients
focus = 'b'
changed()
assert(not stopped and #writes == 2 and math.abs(ratio-.2)<1e-8)
fake.args.control = '/dev/null'
event('client_connected',{})
assert(stopped == 0 and ratio == .63)
print('PASS: transient client lookup retries without stopping or losing focus')
local journal = require('parfocal.journal')
-- Exercise the actual writer used for both Status and recovery records.
do
  local path = os.tmpname()
  local args = {journal=path,sid='test',wid='tab'}
  journal.replace(path, '{broken')
  assert(not pcall(journal.load,args))
  local open, rename = io.open, os.rename
  for _, fault in ipairs({'short','write','close','rename'}) do
    io.open = function(name,mode)
      local f = assert(open(name,mode))
      if name ~= path..'.tmp' or mode ~= 'w' then return f end
      return {
        write=function(_,data)
          if fault=='write' then return nil,'write failed' end
          return f:write(fault=='short' and data:sub(1,2) or data)
        end,
        close=function()
          assert(f:close())
          if fault=='close' then return nil,'close failed' end
          return true
        end,
      }
    end
    if fault=='rename' then os.rename=function() return nil,'rename failed' end end
    local ok = pcall(journal.replace,path,'replacement')
    io.open, os.rename = open, rename
    local file = assert(open(path))
    assert(not ok and file:read('*a')=='{broken',fault)
    assert(file:close())
  end
  assert(os.remove(path..'.tmp'))
  assert(os.remove(path))
  assert(not pcall(journal.load,args))
end
local save, resize = journal.save, fake.session.resize_pane
for _, stale in ipairs({true,false}) do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  fake.args.control = '/dev/null/not-a-file'
  fake.args.journal, fake.args.generation = os.tmpname(), 'fixture'
  local function owned()
    local file = assert(io.open(fake.args.journal))
    local data = file:read('*a')
    file:close()
    return assert(rex.json.decode(data)).applied[split_id]
  end
  if stale then
    fake.session.resize_pane = function(op)
      ratio = op.ratio
      return {revision=revision}
    end
  end
  start()
  drain()
  if not stale then
    assert(owned() == .8)
    local saves = 0
    journal.save = function(...)
      saves = saves + 1
      if saves == 1 then error('temporary journal error') end
      return save(...)
    end
    ratio = .61
    changed()
    assert(saves == 2)
    journal.save = save
  end
  assert(not stopped and not owned())
  fake.args.control = '/dev/null'
  event('client_connected',{})
  assert(stopped == 0 and ratio == (stale and .8 or .61))
  fake.session.resize_pane = resize
end
print('PASS: stale resize cannot claim ownership; failed release persists on retry')
stopped, focus, ratio, writes = nil, 'a', .63, {}
fake.args.control, fake.args.journal = '/dev/null/not-a-file', os.tmpname()
start(); drain()
assert(ratio == .8)
local remove = os.remove
os.remove = function(path)
  if path==fake.args.journal then return nil, 'remove failed' end
  return remove(path)
end
fake.args.control = '/dev/null'
event('client_connected',{})
os.remove = remove
assert(stopped==1 and ratio==.63)
expect_status('Stopped: recovery pending')
assert(not next(journal.load(fake.args).applied))
assert(remove(fake.args.journal))
print('PASS: incomplete records rejected; failed removal reports pending recovery')
for _, case in ipairs({
    {'tiled',nil,'multiple tiled layers'}, {'unknown',nil,'unsupported layer type'},
    {'floating','visible','Hide floating layers'}, {'floating','minimized',nil}}) do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  fake.args.control, fake.args.journal='/dev/null/not-a-file',nil
  fake.session.view=function()
    local v=view()
    v.windows[1].layers[2]={kind=case[1],state=case[2]}
    return v
  end
  start(); drain()
  expect_status(case[3] and 'Paused: '..case[3] or 'Active:')
  assert(#writes==(case[3] and 0 or 1))
  fake.args.control='/dev/null'; event('client_connected',{})
end
fake.session.view=view
print('PASS: distinct layer pauses and minimized float support')

local path=os.tmpname()
fake.args.journal, fake.args.recover, fake.args.generation=path,true,'new'
local function recover(change, why)
  stopped, focus, ratio, writes = nil,'a',.63,{}
  local record={version=1,session='test',window='tab',app='mac',layer='l',generation='old',
    original=view().windows[1].layers[1].layout,applied={[split_id]=.8}}
  ratio=.8
  change(record)
  local data=assert(rex.json.encode(record))
  journal.replace(path,data)
  start(); drain()
  if why then
    assert(stopped==1 and #writes==0 and ratio==.8,why)
    local f=assert(io.open(path)); assert(f:read('*a')==data); f:close()
    expect_status('Stopped: recovery blocked: '..why)
  else
    assert(stopped==0 and #writes==1 and ratio==.63 and not io.open(path))
  end
end
recover(function(r) r.original=nil end,'invalid original')
recover(function(r) r.original.split.ratio=1 end,'invalid original')
recover(function(r) r.applied=nil end,'missing or invalid applied')
recover(function(r) r.applied='bad' end,'missing or invalid applied')
recover(function(r) r.applied[split_id]=0 end,'invalid applied divider ratio')
recover(function(r) r.applied.unknown=.4 end,'unknown applied divider')
recover(function(r) r.layer='' end,'missing or empty layer')
recover(function(r) r.app='' end,'missing or empty app')
recover(function(r) r.app='other' end,'a different Rex app is connected. To discard the saved layout, choose Parfocal: Status → Keep current layout, then Toggle Accordion again.')
recover(function() end)
print('PASS: invalid journals preserved, app change explained, previous generation recovered')
assert(os.remove(status))
print('PASS: fatal recovery restores only unchanged owned dividers')
