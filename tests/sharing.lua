-- Offline lifecycle simulation: no real session writes or app disconnects.
package.path = 'lua/?.lua;' .. package.path
local writes = {}
local app = {client_id='mac',info={kind='app'}}
local clients = {app,{client_id='runner',info={kind='cli'}}}
local focus, ratio, revision, stopped = 'a', .63, 1, nil
local split_id = 's'
-- Ownership variants: 'none', 'partial' (one pane), 'stale' (old app) or the current app.
local unowned, swapped = false, false
local function view()
  -- A relaunched app owns the terminals it reattaches.
  local owner = unowned ~= 'none' and unowned ~= true and app.client_id or nil
  if unowned == 'stale' then owner = 'mac' end -- still owned by the old app
  local terminal = {creator_name='com.superlogical.terminal',owner=owner}
  local second = unowned == 'partial' and {creator_name='com.superlogical.terminal'} or terminal
  local first, last = 'a', 'b'
  if swapped then first, last = 'b', 'a' end
  local split = {split_id=split_id,ratio=ratio,direction='vertical',before={block_id=first},after={block_id=last}}
  local layer = {kind='tiled',layer_id='l',blocks={terminal,second},layout={split=split}}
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
local keep = ' To discard the saved layout, choose Parfocal: Status → Keep current layout, then Toggle Accordion again.'
local function blocked(detail) return 'Stopped: recovery blocked: last observed: '..detail..keep end
local function retryable(detail) return 'Stopped: recovery retryable: last observed: '..detail end
local function recover(change, expected)
  stopped, focus, ratio, writes = nil,'a',.63,{}
  local record={version=1,session='test',window='tab',app='mac',layer='l',generation='old',
    original=view().windows[1].layers[1].layout,applied={[split_id]=.8}}
  ratio=.8
  change(record)
  local data=assert(rex.json.encode(record))
  journal.replace(path,data)
  start(); drain()
  if expected then
    assert(stopped==1 and #writes==0 and ratio==.8,expected)
    local f=assert(io.open(path)); assert(f:read('*a')==data); f:close()
    expect_status(expected)
  else
    assert(stopped==0 and #writes==1 and ratio==.63 and not io.open(path))
  end
end
recover(function(r) r.original=nil end,blocked('invalid original layout or divider ratio.'))
recover(function(r) r.original.split.ratio=1 end,blocked('invalid original layout or divider ratio.'))
recover(function(r) r.applied=nil end,blocked('missing or invalid applied divider map.'))
recover(function(r) r.applied='bad' end,blocked('missing or invalid applied divider map.'))
recover(function(r) r.applied[split_id]=0 end,blocked('invalid applied divider ratio.'))
recover(function(r) r.applied.unknown=.4 end,blocked('unknown applied divider.'))
recover(function(r) r.layer='' end,blocked('missing or empty layer binding.'))
recover(function(r) r.app='' end,blocked('missing or empty app binding.'))
recover(function(r) r.app='other' end,blocked('a different Rex app is connected, and this record predates app-relaunch recovery.'))
recover(function() end)
do
  stopped, focus, writes = nil, 'a', {}
  local record = {version=1, session='test', window='tab', app='mac', layer='l', generation='old',
    original=view().windows[1].layers[1].layout, applied={[split_id]=.8}}
  ratio = .8000000005
  journal.replace(path, assert(rex.json.encode(record)))
  start(); drain()
  assert(stopped == 0 and #writes == 0 and ratio == .8000000005 and not io.open(path))
end
-- A string would make "false" truthy; refuse it before any snapshot or write.
do
  local view_fn, on_fn, after_fn, touched = fake.session.view, fake.on, fake.after, 0
  fake.session.view = function(...) touched = touched + 1; return view_fn(...) end
  fake.on = function(...) touched = touched + 1; return on_fn(...) end
  fake.after = function(...) touched = touched + 1; return after_fn(...) end
  for _, value in ipairs({'false', 'true', 0}) do
    fake.args.recover, writes = value, {}
    local ok, err = pcall(start)
    assert(not ok and tostring(err):match('recover must be a boolean') and #writes==0 and touched==0)
  end
  fake.session.view, fake.on, fake.after = view_fn, on_fn, after_fn
end
fake.args.recover = true
print('PASS: invalid journals preserved, app change explained, previous generation recovered, non-boolean recover refused')

-- A relaunched Mac app has a new client ID. Recovery may adopt it only as the
-- sole connected local same-uid macOS app that owns the terminals, from a
-- record whose own peer was local, with the old ID gone and every ratio exact.
local other = blocked('a different Rex app is connected.')
local legacy = blocked('a different Rex app is connected, and this record predates app-relaunch recovery.')
local moved = blocked('the saved layout and confirmed ratios no longer match.')
local notready = retryable('the relaunched Rex app is not connected or does not own every pane. Toggle again once it settles.')
local shared = retryable('another app client is still listed for this session. Wait about a minute for a relaunched app to drop its old client, then toggle again from this tab.')
local shared_active = retryable('another Rex app is still connected to this session. End sharing there, then toggle again from this tab.')
local shared_other = retryable('another client is still listed for this session. Close or disconnect it, then toggle again from this tab.')
local oldlisted = retryable('the old Rex app client is still listed for this session. Wait about a minute for it to drop, then toggle again from this tab.')
local oldconnected = retryable('the old Rex app client is still connected for this session. Disconnect it or quit that app, then toggle again from this tab.')
local unconfirmed = retryable('could not check the Rex client list. Toggle again once the server responds.')
local unix = {kind='peer', transport='unix', uid=501, platform='macos'}
local server_clients
fake.call = function(method)
  assert(method == 'client.list')
  return {clients=server_clients}
end
local function adoption(case)
  stopped, focus, writes, ratio, unowned, swapped = nil, 'a', {}, .63, case.unowned or false, false
  fake.args.recover, fake.args.uid = true, case.uid == nil and 501 or case.uid or nil
  app.client_id, app.connection_state = 'relaunched', case.state or 'connected'
  app.principal = {kind='peer', transport=case.transport or 'unix', uid=501, pid=7}
  app.info.platform = case.platform or 'macos'
  server_clients = {{client_id='relaunched', connection_state='connected'}}
  if case.old_connected then server_clients[2] = {client_id='mac', connection_state='connected'} end
  if case.old_lost then server_clients[2] = {client_id='mac', connection_state='lost'} end
  local record = case.record or {version=1, session='test', window='tab', app='mac', layer='l',
    generation='old', peer=case.peer == nil and unix or case.peer or nil,
    original=view().windows[1].layers[1].layout, applied={[split_id]=.8}}
  ratio, swapped = case.live or .8, case.swapped or false
  local data = assert(rex.json.encode(record))
  journal.replace(path, data)
  -- Count attempts on entry: a failed assertion inside the mock is caught by
  -- the controller and must not look like "no write attempted".
  local resize, save, attempts = fake.session.resize_pane, journal.save, 0
  fake.session.resize_pane = function(op)
    attempts = attempts + 1
    local saved = journal.load(fake.args)
    assert(saved.app == 'relaunched' and saved.peer.uid == 501 and saved.peer.kind == 'peer', case[1])
    if case.retry_edit then
      -- A drag lands instead of our write and Rex replies with a stale revision.
      ratio, revision = .8000000005, revision + 2
      return {revision=revision}
    end
    return resize(op)
  end
  if case.save_fails then journal.save = function() error('disk full', 0) end end
  if case.at_preflight then
    -- Change the world after admission (the rebind checkpoint), before preflight.
    local fired = false
    journal.save = function(...)
      save(...)
      if not fired then fired = true; case.at_preflight() end
    end
  end
  if case.shared == 'ordered' then
    clients[1] = {client_id='mac', info={kind='app'}, connection_state='lost'}
    clients[3] = app
  elseif case.shared == 'other' then
    clients[3] = {client_id='guest', info={kind='editor'}}
  elseif case.shared then
    clients[3] = {client_id='old', info={kind='app'},
      connection_state=case.shared == 'active' and 'connected' or 'lost'}
  end
  local saved_call = fake.call
  if case.list_unavailable then fake.call = function() error('client.list unavailable') end end
  start(); drain()
  if case.shared then clients[1], clients[3] = app, nil end
  fake.call = saved_call
  fake.session.resize_pane, journal.save = resize, save
  if case.why then
    assert(stopped == 1 and attempts == (case.retry_edit and 1 or 0) and #writes == 0, case[1])
    if case.at_preflight or case.retry_edit then
      -- Rebound to the adopted app before the write, then refused the change.
      local saved = journal.load(fake.args)
      assert(saved.app == 'relaunched' and saved.adopted == true and saved.applied[split_id] == .8, case[1])
    else
      local f = assert(io.open(path)); assert(f:read('*a') == data, case[1]); f:close()
    end
    expect_status(case.why)
  else
    assert(stopped == 0 and attempts == 1 and #writes == 1 and ratio == .63 and not io.open(path), case[1])
  end
  if case.again then
    -- The next Toggle reloads the rebound record under the same ID. The
    -- condition that blocked the first attempt must still block, with no
    -- resize attempt, and the record must stay pending.
    local before = ratio
    stopped, writes, attempts = nil, {}, 0
    fake.session.resize_pane = function(op) attempts = attempts + 1; return resize(op) end
    start(); drain()
    fake.session.resize_pane = resize
    assert(stopped == 1 and attempts == 0 and ratio == before, case[1])
    local kept = journal.load(fake.args)
    assert(kept.adopted == true and kept.app == 'relaunched' and kept.peer.uid == 501
      and kept.peer.transport == 'unix' and kept.applied[split_id] == .8, case[1])
    expect_status(case.again)
  end
  app.client_id, app.connection_state, unowned = 'relaunched', 'connected', false
  if case.again and case.at_preflight then
    -- Once the app settles, the next Toggle recovers and clears the record.
    stopped, writes = nil, {}
    start(); drain()
    assert(stopped == 0 and #writes == 1 and ratio == .63 and not io.open(path), case[1])
  end
end
for _, case in ipairs({
    {'recorded local peer'},
    {'legacy record', peer=false, why=legacy},
    {'moved divider', live=.7, why=moved},
    {'sub-epsilon edit', live=.8000000005, why=moved},
    {'other uid', uid=502, why=other}, {'no wrapper uid', uid=false, why=other},
    {'tcp app', transport='tcp', why=other}, {'iOS app', platform='ios', why=other},
    {'lost candidate', state='lost', why=notready}, {'unowned terminals', unowned='none', why=notready},
    {'old app client still listed', shared=true, why=shared},
    {'another app still connected', shared='active', why=shared_active},
    {'lost app listed before connected app', shared='ordered', why=shared},
    {'another non-app client is listed', shared='other', why=shared_other},
    {'partially unowned terminals', unowned='partial', why=notready},
    {'terminals still owned by the old app', unowned='stale', why=notready},
    {'reordered children, same split ID', swapped=true, why=moved},
    {'old app still connected', old_connected=true, why=oldconnected},
    {'old app list unavailable', list_unavailable=true, why=unconfirmed},
    {'old app lost but still listed', old_lost=true, why=oldlisted},
    {'candidate swapped at write preflight', at_preflight=function() app.client_id = 'impostor' end, why=other},
    {'adopted app lost at write preflight', at_preflight=function() app.connection_state = 'lost' end,
      why=notready, again=notready},
    {'adopted app disowns a pane at preflight', at_preflight=function() unowned = 'partial' end,
      why=notready, again=notready},
    {'sub-epsilon edit before a stale retry', retry_edit=true, why=moved, again=moved},
    {'checkpoint fails', save_fails=true, why=blocked('disk full.')},
    {'remote recorded peer', peer={kind='peer', transport='tcp', uid=501, platform='macos'}, why=other},
    {'foreign recorded peer', peer={kind='peer', transport='unix', uid=0, platform='macos'}, why=other}}) do
  adoption(case)
end

-- A normal enable records its peer explicitly, even for a remote app, so a
-- remote binding can never be mistaken for a pre-peer record.
local function enable(principal)
  app.client_id, app.connection_state = 'mac', 'connected'
  app.principal, app.info.platform = principal, principal and 'macos' or nil
  fake.args.recover, fake.args.uid, unowned = false, 501, false
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  os.remove(path)
  fake.args.control = '/dev/null/not-a-file'
  start(); drain()
  assert(#writes == 1)
  return journal.load(fake.args)
end
local bound = enable({kind='peer', transport='unix', uid=501})
assert(bound.app == 'mac' and bound.peer.kind == 'peer' and bound.peer.transport == 'unix'
  and bound.peer.uid == 501 and bound.peer.platform == 'macos')
fake.args.control = '/dev/null'; event('client_connected', {})
assert(stopped == 0 and ratio == .63 and not io.open(path))
-- A record produced by a real remote run stays ineligible for adoption.
bound = enable({kind='peer', transport='tcp'})
assert(bound.peer.transport == 'tcp' and bound.peer.uid == nil)
local f = assert(io.open(path)); local remote = assert(rex.json.decode(f:read('*a'))); f:close()
adoption({'record from a remote run', record=remote, why=other})
-- Normal running never adopts: a replaced app ends the binding untouched.
enable({kind='peer', transport='unix', uid=501})
app.client_id = 'relaunched'
focus, revision = 'b', revision + 1
event('session_view_changed', {revision=revision})
assert(stopped == 1 and #writes == 1 and ratio == .8)
os.remove(path)
app.client_id, app.connection_state, app.principal, app.info.platform = 'mac', nil, nil, nil
fake.args.uid, fake.args.recover, fake.call = nil, true, nil
print('PASS: relaunched local app adopted only with an unchanged layout, same uid, macOS and local socket; peer recorded')
assert(os.remove(status))
print('PASS: fatal recovery restores only unchanged owned dividers')
