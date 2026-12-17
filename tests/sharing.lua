-- Offline lifecycle simulation: no real session writes or app disconnects.
package.path = 'lua/?.lua;' .. package.path
local writes = {}
local app = {client_id='client:mac',info={kind='app'}}
local clients = {app,{client_id='runner',info={kind='cli'}}}
local focus, ratio, revision, stopped = 'a', .63, 1, nil
local split_id = 's'
-- Ownership variants: 'none', 'partial' (one pane), 'stale' (old app) or the current app.
local unowned, swapped = false, false
local function view()
  -- A relaunched app owns the terminals it reattaches.
  local owner = unowned ~= 'none' and unowned ~= true and app.client_id or nil
  if unowned == 'stale' then owner = 'client:mac' end -- still owned by the old app
  local terminal = {block_id='a', creator_name='com.superlogical.terminal',owner=owner}
  local second = unowned == 'partial' and {block_id='b', creator_name='com.superlogical.terminal'} or terminal
  if second == terminal then second = {block_id='b', creator_name=terminal.creator_name, owner=owner} end
  local first, last = 'a', 'b'
  if swapped then first, last = 'b', 'a' end
  local split = {split_id=split_id,ratio=ratio,direction='vertical',before={block_id=first},after={block_id=last}}
  local layer = {kind='tiled',layer_id='l',blocks={terminal,second},layout={split=split}}
  return {session_id='test',active_window_id='tab',revision=revision,
    windows={{window_id='tab',focused_block_id=focus,layers={layer}}}}
end
local fake = {
  json=rex.json,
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
local stop_file = os.tmpname()
os.remove(stop_file)
local function write_stop()
  local file = assert(io.open(stop_file,'w')); assert(file:close())
end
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
event('client_disconnected',{client_id='client:mac'})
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
  fake.args.control = stop_file
  write_stop()
  event('client_connected',{})
  assert(stopped==0 and ratio==(scenario=='replace' and .49 or .57),scenario)
  assert(not io.open(fake.args.journal), 'clean disable left a journal: '..scenario)
  fake.args.journal = nil
end
print('PASS: manual ratio survives disable, refocus and replacement split IDs')
-- A sub-epsilon manual edit releases ownership in live disable too.
do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  fake.args.control = '/dev/null/not-a-file'
  start(); drain()
  assert(ratio == .8 and #writes == 1)
  ratio = .8000000005
  changed()
  fake.args.control = stop_file; write_stop(); event('client_connected', {})
  assert(stopped == 0 and ratio == .8000000005 and #writes == 1,
    string.format('sub-epsilon edit overwritten: %g writes=%d', ratio, writes))
end
print('PASS: sub-epsilon manual edit releases ownership exactly')
-- Swapping panes preserves split IDs; ownership must release before disable.
do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  fake.args.control = '/dev/null/not-a-file'
  start(); drain()
  assert(ratio == .8 and #writes == 1)
  swapped = true
  revision = revision + 1
  event('session_view_changed', {revision=revision})
  assert(not stopped)
  local after_swap = ratio
  assert(after_swap ~= .63)
  fake.args.control = stop_file; write_stop(); event('client_connected', {})
  assert(stopped == 0 and ratio ~= .63 and ratio == .8,
    string.format('swapped split was restored to the old baseline: %g writes=%d', ratio, #writes))
  swapped = false
end
print('PASS: pane swap releases divider ownership before disable')
-- A swap combined with a balanced manual edit adopts the .5 baseline.
do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  fake.args.control = '/dev/null/not-a-file'
  start(); drain()
  assert(ratio == .8 and #writes == 1)
  swapped = true
  ratio = .5
  revision = revision + 1
  event('session_view_changed', {revision=revision})
  assert(not stopped)
  fake.args.control = stop_file; write_stop(); event('client_connected', {})
  assert(stopped == 0 and ratio == .5,
    string.format('balanced swap restored obsolete baseline: %g', ratio))
  swapped = false
end
print('PASS: balanced swap plus manual edit adopts the observed baseline')
-- A compatible pane addition preserves the original baseline for the survivor.
do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  fake.args.control = '/dev/null/not-a-file'
  start(); drain()
  assert(ratio == .8 and #writes == 1)
  local base_view = fake.session.view
  fake.session.view = function()
    local v = base_view()
    local layer = v.windows[1].layers[1]
    layer.blocks[3] = {block_id='c', creator_name='com.superlogical.terminal', owner=layer.blocks[1].owner}
    layer.layout.split.after = {split={split_id='inner', direction='vertical',
      ratio=.5, before={block_id='b'}, after={block_id='c'}}}
    return v
  end
  revision = revision + 1
  event('session_view_changed', {revision=revision})
  assert(not stopped)
  fake.args.control = stop_file; write_stop(); event('client_connected', {})
  assert(stopped == 0 and ratio == .63,
    string.format('compatible addition lost baseline: %g', ratio))
  fake.session.view = base_view
end
print('PASS: compatible pane addition preserves the original baseline')
-- A coalesced balanced manual edit with a compatible addition is adopted.
do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  fake.args.control = '/dev/null/not-a-file'
  start(); drain()
  assert(ratio == .8 and #writes == 1)
  local base_view = fake.session.view
  ratio = 1/3
  fake.session.view = function()
    local v = base_view()
    local layer = v.windows[1].layers[1]
    layer.blocks[3] = {block_id='c', creator_name='com.superlogical.terminal', owner=layer.blocks[1].owner}
    layer.layout.split.after = {split={split_id='inner', direction='vertical',
      ratio=.5, before={block_id='b'}, after={block_id='c'}}}
    return v
  end
  revision = revision + 1
  event('session_view_changed', {revision=revision})
  assert(not stopped and ratio == 1/3 and #writes == 1,
    string.format('manual edit overwritten during rebase: %g writes=%d', ratio, #writes))
  fake.args.control = stop_file; write_stop(); event('client_connected', {})
  assert(stopped == 0 and ratio == 1/3,
    string.format('balanced manual edit was overwritten: %g', ratio))
  fake.session.view = base_view
end
print('PASS: compatible addition with balanced manual edit adopts the observed ratio')
-- Startup ownership arriving later is retried by a size notification.
do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  unowned = true
  fake.args.control = '/dev/null/not-a-file'
  start(); drain()
  assert(#writes == 0 and ratio == .63 and stopped == nil)
  unowned = false
  emit('terminal.size_changed'); drain()
  assert(#writes == 1 and ratio == .8 and stopped == nil,
    string.format('ownership retry failed: %g writes=%d', ratio, #writes))
end
print('PASS: startup ownership retry via size notification')
-- Ownership loss at the first write preflight also resumes on a size event.
do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  fake.args.control = '/dev/null/not-a-file'
  local base_view = fake.session.view
  local calls = 0
  fake.session.view = function()
    calls = calls + 1
    local v = base_view()
    if calls == 3 then
      for _, b in ipairs(v.windows[1].layers[1].blocks) do b.owner = nil end
    end
    return v
  end
  start(); drain()
  assert(#writes == 0 and ratio == .63 and stopped == nil)
  fake.session.view = base_view
  emit('terminal.size_changed'); drain()
  assert(#writes == 1 and ratio == .8 and stopped == nil,
    string.format('preflight ownership retry failed: %g writes=%d', ratio, #writes))
end
print('PASS: preflight ownership retry via size notification')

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
    layer.blocks[3] = {block_id='c', creator_name=layer.blocks[1].creator_name, owner=layer.blocks[1].owner}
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
  fake.args.control = stop_file
  write_stop()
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
  fake.args.control = stop_file
  write_stop()
  event('client_connected',{})
  fake.session.view = view
  assert(stopped==0 and reads>=3)
  assert(ratio==(edited and .44 or .63) and #writes==(edited and 1 or 2))
end
print('PASS: stale disable revalidates ownership and skips concurrent edits')

local status = os.tmpname()
fake.args.status, fake.args.wrapper = status, 'fixture'
local function status_text()
  local file = assert(io.open(status))
  local data = file:read('*a')
  file:close()
  return data
end
local function expect_status(prefix)
  local data = status_text()
  -- New files put metadata on line 1 and the human message on line 2.
  local human = data:match('^state=[^\n]*\n([^\n]*)') or data:match('^([^\n]*)')
  assert(human:sub(1,#prefix) == prefix and data:find('last observed'), data)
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
  fake.args.control = stop_file
  write_stop()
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
fake.args.control = stop_file
write_stop()
event('client_connected',{})
assert(stopped == 0 and ratio == .63)
print('PASS: transient client lookup retries without stopping or losing focus')
-- A programming/internal error (not an API nil,err failure) stops immediately.
do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  fake.args.control, fake.args.journal = '/dev/null/not-a-file', nil
  local calls = 0
  local base_view = fake.session.view
  start()
  fake.session.view = function()
    calls = calls + 1
    local v = base_view()
    v.session_id = 'other'
    return v
  end
  drain()
  assert(stopped == 1 and calls == 1 and #writes == 0, 'programming error must not retry')
  fake.session.view = base_view
end
local journal = require('parfocal.journal')
-- A long malformed-record reason keeps the Keep instruction and valid UTF-8.
do
  local long_path = os.tmpname()
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  fake.args.control, fake.args.journal = '/dev/null/not-a-file', long_path
  fake.args.recover, fake.args.generation = true, 'test'
  local record = {version=1, session='test', window='tab', app='client:mac', layer='l',
    generation='old', original=view().windows[1].layers[1].layout, applied={[split_id]=.8}}
  ratio = .8
  journal.replace(long_path, assert(rex.json.encode(record)))
  local long = string.rep('x', 159)..'é'..string.rep('y', 50)
  local load_fn = journal.load
  journal.load = function() error(long, 0) end
  start(); drain()
  journal.load = load_fn
  fake.args.recover = false
  local data = status_text()
  local human = data:match('^state=[^\n]*\n([^\n]*)')
  assert(human and #human <= 600 and human:find('Keep current layout', 1, true), human)
  assert(data:find('^state=stopped category=blocked code=unexpected\n', 1), data)
  fake.args.journal = nil
  os.remove(long_path)
end
-- Exercise the actual writer used for both Status and recovery records.
do
  local path = os.tmpname()
  local args = {journal=path,sid='test',wid='tab'}
  journal.replace(path, '{broken')
  assert(not pcall(journal.load, args, rex))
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
  assert(not pcall(journal.load, args, rex))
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
      if saves == 1 then error({transient=true, kind='storage', message='could not write recovery record: temporary journal error'}, 0) end
      return save(...)
    end
    ratio = .61
    changed()
    assert(saves == 2)
    journal.save = save
  end
  assert(not stopped and not owned())
  fake.args.control = stop_file
  write_stop()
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
fake.args.control = stop_file
write_stop()
event('client_connected',{})
os.remove = remove
assert(stopped==1 and ratio==.63)
expect_status('Stopped: recovery pending')
assert(not next(journal.load(fake.args, rex).applied))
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
  fake.args.control=stop_file; write_stop(); event('client_connected',{})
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
  local record={version=1,session='test',window='tab',app='client:mac',layer='l',generation='old',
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
recover(function(r) r.generation=nil end,blocked('missing or empty journal generation.'))
recover(function(r) r.generation='' end,blocked('missing or empty journal generation.'))
recover(function(r) r.app='different' end,blocked('invalid app binding.'))
recover(function(r) r.app='client:other' end,blocked('a different Rex app is connected, and this record predates app-relaunch recovery.'))
recover(function() end)
-- Transient views are retryable recovery waits, not blocked records to keep.
local function transient(code, detail, mutate)
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  local record = {version=1, session='test', window='tab', app='client:mac', layer='l',
    generation='old', original=view().windows[1].layers[1].layout, applied={[split_id]=.8}}
  ratio = .8
  journal.replace(path, assert(rex.json.encode(record)))
  local base_view = fake.session.view
  fake.session.view = function()
    local v = base_view()
    mutate(v)
    return v
  end
  start(); drain()
  assert(stopped == 1 and #writes == 0 and ratio == .8, code)
  local data = status_text()
  assert(data:find('^state=stopped category=retryable code='..code..'\n', 1), data)
  assert(data:find('Stopped: recovery retryable: last observed: '..detail, 1, true), data)
  assert(io.open(path), 'transient recovery must keep the journal')
  fake.session.view = base_view
end
transient('zoomed_pane', 'the pane is zoomed. Unzoom it, then toggle again from this tab.',
  function(v) v.windows[1].tiled_zoomed_block_id = 'a' end)
transient('inactive_tab', 'this tab is not active. Open it, then toggle again from this tab.',
  function(v) v.active_window_id = 'other' end)
transient('floating_visible', 'a floating layer is visible. Hide floating layers, then toggle again from this tab.',
  function(v) table.insert(v.windows[1].layers, {kind='floating', state='visible'}) end)
transient('focus_outside_layout', 'focus is outside the tiled layout. Focus a pane, then toggle again from this tab.',
  function(v) v.windows[1].focused_block_id = 'missing' end)
transient('multiple_tiled_layers',
  'this tab has more than one tiled layer. Close or merge extra tiled layers, then toggle again from this tab.',
  function(v) table.insert(v.windows[1].layers, {kind='tiled', layer_id='extra'}) end)
transient('incomplete_layer',
  'the layer identity is missing. Wait for the view to settle, then toggle again from this tab.',
  function(v) v.windows[1].layers[1].layer_id = nil end)
-- A temporary API failure during recovery is retryable, not blocked.
do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  local record = {version=1, session='test', window='tab', app='client:mac', layer='l',
    generation='old', original=view().windows[1].layers[1].layout, applied={[split_id]=.8}}
  ratio = .8
  journal.replace(path, assert(rex.json.encode(record)))
  local base_view = fake.session.view
  local calls = 0
  fake.session.view = function()
    calls = calls + 1
    if calls == 1 then return nil, 'temporary view failure' end
    return base_view()
  end
  start(); drain()
  local data = status_text()
  assert(stopped == 1 and #writes == 0 and data:find(
    '^state=stopped category=retryable code=transient_error\n', 1), data)
  assert(data:find('a temporary Rex API error occurred (temporary view failure)', 1, true), data)
  assert(io.open(path), 'transient recovery keeps the journal')
  fake.session.view = base_view
end
-- Two consecutive stale preflights are a retryable race, not blocked recovery.
do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  local record = {version=1, session='test', window='tab', app='client:mac', layer='l',
    generation='old', original=view().windows[1].layers[1].layout, applied={[split_id]=.8}}
  ratio = .8
  journal.replace(path, assert(rex.json.encode(record)))
  local resize = fake.session.resize_pane
  fake.session.resize_pane = function() return {revision=revision + 5} end
  start(); drain()
  fake.session.resize_pane = resize
  local data = status_text()
  assert(stopped == 1 and #writes == 0, 'stale recovery must stop')
  assert(data:find('^state=stopped category=retryable code=stale_retry\n', 1), data)
  assert(data:find('the layout changed while recovery was checking it', 1, true), data)
  assert(io.open(path), 'stale recovery keeps the journal')
end
-- Same-app recovery also refuses writes when terminals lose their owner.
do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  local record = {version=1, session='test', window='tab', app='client:mac', layer='l',
    generation='old', original=view().windows[1].layers[1].layout, applied={[split_id]=.8}}
  ratio = .8
  journal.replace(path, assert(rex.json.encode(record)))
  local base_view = fake.session.view
  local calls = 0
  fake.session.view = function()
    calls = calls + 1
    local v = base_view()
    if calls >= 3 then
      for _, layer in ipairs(v.windows[1].layers) do
        if layer.kind == 'tiled' then
          for _, b in ipairs(layer.blocks) do b.owner = nil end
        end
      end
    end
    return v
  end
  start(); drain()
  fake.session.view = base_view
  local data = status_text()
  assert(stopped == 1 and #writes == 0, 'owner loss at preflight must not write')
  assert(data:find('category=retryable code=waiting_for_local_owner', 1), data)
  assert(io.open(path), 'owner loss keeps the recovery record')
  os.remove(path)
end
-- A same-app client that becomes lost at preflight is a retryable pause.
do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  local record = {version=1, session='test', window='tab', app='client:mac', layer='l',
    generation='old', original=view().windows[1].layers[1].layout, applied={[split_id]=.8}}
  ratio = .8
  journal.replace(path, assert(rex.json.encode(record)))
  local base_clients = fake.session.list_clients
  local calls = 0
  fake.session.list_clients = function()
    calls = calls + 1
    if calls == 2 then
      return {clients={{client_id='client:mac', info={kind='app'}, connection_state='lost'}}}
    end
    return base_clients()
  end
  start(); drain()
  fake.session.list_clients = base_clients
  local data = status_text()
  assert(stopped == 1 and #writes == 0, 'lost client preflight must not write')
  assert(data:find('category=retryable code=lost_client', 1), data)
  assert(io.open(path), 'lost client recovery keeps the journal')
  os.remove(path)
end
-- Empty or incomplete block records cannot authorize recovery writes.
for _, mode in ipairs({'empty', 'incomplete'}) do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  local record = {version=1, session='test', window='tab', app='client:mac', layer='l',
    generation='old', original=view().windows[1].layers[1].layout, applied={[split_id]=.8}}
  ratio = .8
  journal.replace(path, assert(rex.json.encode(record)))
  local base_view = fake.session.view
  fake.session.view = function()
    local v = base_view()
    local blocks = v.windows[1].layers[1].blocks
    if mode == 'empty' then
      v.windows[1].layers[1].blocks = {}
    else
      blocks[2].block_id = nil
    end
    return v
  end
  start(); drain()
  fake.session.view = base_view
  local data = status_text()
  assert(stopped == 1 and #writes == 0, mode..' block coverage must fail closed')
  assert(data:find('category=retryable code=incomplete_blocks', 1), data)
  assert(io.open(path), mode..' coverage failure keeps journal')
  os.remove(path)
end
-- Missing journal read and removal failure are storage retryables.
do
  local missing = os.tmpname(); os.remove(missing)
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  fake.args.journal = missing
  start(); drain()
  fake.args.journal = path
  local data = status_text()
  assert(stopped == 1 and data:find('^state=stopped category=retryable code=storage_error\n', 1), data)
  assert(data:find('recovery record is no longer present', 1, true), data)
end
do
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  local record = {version=1, session='test', window='tab', app='client:mac', layer='l',
    generation='old', original=view().windows[1].layers[1].layout, applied={[split_id]=.8}}
  ratio = .8
  journal.replace(path, assert(rex.json.encode(record)))
  local remove = os.remove
  os.remove = function(target)
    if target == path then return nil, 'permission denied' end
    return remove(target)
  end
  start(); drain()
  os.remove = remove
  local data = status_text()
  assert(stopped == 1 and data:find('code=storage_error', 1) and
    data:find('could not remove recovery record', 1, true), data)
  assert(io.open(path))
  os.remove(path)
end
do
  stopped, focus, writes = nil, 'a', {}
  local record = {version=1, session='test', window='tab', app='client:mac', layer='l', generation='old',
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
  app.client_id, app.connection_state = 'client:relaunched', case.state or 'connected'
  app.principal = {kind='peer', transport=case.transport or 'unix', uid=501, pid=7}
  app.info.platform = case.platform or 'macos'
  server_clients = {{client_id='client:relaunched', connection_state='connected'}}
  if case.old_connected then server_clients[2] = {client_id='client:mac', connection_state='connected'} end
  if case.old_lost then server_clients[2] = {client_id='client:mac', connection_state='lost'} end
  local record = case.record or {version=1, session='test', window='tab', app='client:mac', layer='l',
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
    local saved = journal.load(fake.args, rex)
    assert(saved.app == 'client:relaunched' and saved.peer.uid == 501 and saved.peer.kind == 'peer', case[1])
    if case.retry_edit then
      -- A drag lands instead of our write and Rex replies with a stale revision.
      ratio, revision = .8000000005, revision + 2
      return {revision=revision}
    end
    return resize(op)
  end
  if case.save_fails then journal.save = function() error({transient=true, kind='storage', message='could not write recovery record: disk full'}, 0) end end
  if case.at_preflight then
    -- Change the world after admission (the rebind checkpoint), before preflight.
    local fired = false
    journal.save = function(...)
      save(...)
      if not fired then fired = true; case.at_preflight() end
    end
  end
  if case.shared == 'ordered' then
    clients[1] = {client_id='client:mac', info={kind='app'}, connection_state='lost'}
    clients[3] = app
  elseif case.shared == 'other' then
    clients[3] = {client_id='guest', info={kind='editor'}}
  elseif case.shared then
    clients[3] = {client_id='old', info={kind='app'},
      connection_state=case.shared == 'active' and 'connected' or 'lost'}
  end
  local saved_call = fake.call
  if case.list_unavailable then fake.call = function() return nil, 'client.list unavailable' end end
  start(); drain()
  if case.shared then clients[1], clients[3] = app, nil end
  fake.call = saved_call
  fake.session.resize_pane, journal.save = resize, save
  if case.why then
    assert(stopped == 1 and attempts == (case.retry_edit and 1 or 0) and #writes == 0, case[1])
    if case.at_preflight or case.retry_edit then
      -- Rebound to the adopted app before the write, then refused the change.
      local saved = journal.load(fake.args, rex)
      assert(saved.app == 'client:relaunched' and saved.adopted == true and saved.applied[split_id] == .8, case[1])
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
    local kept = journal.load(fake.args, rex)
    assert(kept.adopted == true and kept.app == 'client:relaunched' and kept.peer.uid == 501
      and kept.peer.transport == 'unix' and kept.applied[split_id] == .8, case[1])
    expect_status(case.again)
  end
  app.client_id, app.connection_state, unowned = 'client:relaunched', 'connected', false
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
    {'checkpoint fails', save_fails=true, why=retryable('could not write recovery record: disk full. Fix disk permissions or free space, then toggle again from this tab.')},
    {'remote recorded peer', peer={kind='peer', transport='tcp', uid=501, platform='macos'}, why=other},
    {'foreign recorded peer', peer={kind='peer', transport='unix', uid=0, platform='macos'}, why=other}}) do
  adoption(case)
end

-- A normal enable records its peer explicitly, even for a remote app, so a
-- remote binding can never be mistaken for a pre-peer record.
local function enable(principal)
  app.client_id, app.connection_state = 'client:mac', 'connected'
  app.principal, app.info.platform = principal, principal and 'macos' or nil
  fake.args.recover, fake.args.uid, unowned = false, 501, false
  stopped, focus, ratio, writes = nil, 'a', .63, {}
  os.remove(path)
  fake.args.control = '/dev/null/not-a-file'
  start(); drain()
  assert(#writes == 1)
  return journal.load(fake.args, rex)
end
local bound = enable({kind='peer', transport='unix', uid=501})
assert(bound.app == 'client:mac' and bound.peer.kind == 'peer' and bound.peer.transport == 'unix'
  and bound.peer.uid == 501 and bound.peer.platform == 'macos')
fake.args.control = stop_file; write_stop(); event('client_connected', {})
assert(stopped == 0 and ratio == .63 and not io.open(path))
-- A record produced by a real remote run stays ineligible for adoption.
bound = enable({kind='peer', transport='tcp'})
assert(bound.peer.transport == 'tcp' and bound.peer.uid == nil)
local f = assert(io.open(path)); local remote = assert(rex.json.decode(f:read('*a'))); f:close()
adoption({'record from a remote run', record=remote, why=other})
-- Normal running never adopts: a replaced app ends the binding untouched.
enable({kind='peer', transport='unix', uid=501})
app.client_id = 'client:relaunched'
focus, revision = 'b', revision + 1
event('session_view_changed', {revision=revision})
assert(stopped == 1 and #writes == 1 and ratio == .8)
os.remove(path)
app.client_id, app.connection_state, app.principal, app.info.platform = 'client:mac', nil, nil, nil
fake.args.uid, fake.args.recover, fake.call = nil, true, nil
print('PASS: relaunched local app adopted only with an unchanged layout, same uid, macOS and local socket; peer recorded')
assert(os.remove(status))
print('PASS: fatal recovery restores only unchanged owned dividers')
