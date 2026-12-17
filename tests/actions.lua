-- Run in the temporary config directory created by tests/install.py.
-- Fake only the Rex boundary. No real action, UI or process is invoked.
local root, cli = '/tmp/module $(test)', '/tmp/Rex Server/rex'
local actions, calls, pick = {}, {}, nil
local window, focus, absent = 'w', 'b', false
local ctx = {session_id='s', block_id=focus}
local output = 'Active: managing this tab\nrevision 42\n'
local waits, exited, call_ok = {}, nil, true
local start_output = nil
local op_kind = 'request'
local fragment = false
local function check(argv)
  calls[#calls+1] = argv
  for i, value in ipairs({'/bin/sh',root..'/toggle.sh',cli,root,'s','w'}) do
    assert(argv[i] == value, 'bad argv at '..i)
  end
end

rex = {
  action=function(def) actions[def.name] = def.run end,
  session={view=function()
    if absent then return {session_id='s',active_window_id=window} end
    return {session_id='s', revision=8000003552, active_window_id=window,
      windows={{window_id=window, focused_block_id=focus}}}
  end},
  ui={pick=function(opts)
    assert(type(opts.title) == 'string' and opts.title:match('%S'), 'rex.ui.pick: title is required')
    return pick(opts.items)
  end},
  exec=setmetatable({
    start=function(argv, opts)
      check(argv)
      assert(opts.detach)
      if start_output then output = start_output end
      local cb = opts.stdout
      if cb then
        if fragment then cb('op=st'); cb('art\n') else cb('op='..op_kind..'\n') end
      end
      return {wait=function(_, timeout)
        waits[#waits+1] = timeout
        if exited then
          if cb and exited.stdout then cb(exited.stdout) end
          return exited
        end
        return nil, 'timeout'
      end}
    end,
  }, {__call=function(_, argv, opts)
    check(argv)
    assert(opts and opts.timeout == 5, 'rex.exec timeout')
    if not call_ok then return {ok=false, stderr='Controller or journal changed; check Status again'} end
    return {ok=true, stdout=output}
  end}),
}

local register = require('parfocal.action')
assert(not pcall(register, root, cli, {chrome_rows=13}))
assert(not pcall(register, root, 'rex'))
register(root, cli)
op_kind = 'start'
output = 'Off: no controller\n\n\nstate=off category=none code=off\n'
start_output = 'Active: managing this tab\nlast observed 2026-12-16 00:00:00 | revision 42 | wrapper pid 1\n\nstate=active category=none code=active\n'
assert(actions.parfocal_toggle(ctx) == 'Active: managing this tab')
assert(#calls == 2 and #calls[1] == 6 and calls[2][7] == 'status')
assert(waits[1] == .25)
start_output = nil
output = 'Off: no controller\n\n\nstate=off category=none code=off\n'
register(root, cli, {chrome_rows=0})
op_kind = 'start'
actions.parfocal_toggle(ctx)
assert(calls[3][7] == 'chrome_rows=0' and #calls[3] == 7 and calls[4][7] == 'status')
assert(waits[2] == .25)
assert(not pcall(actions.parfocal_toggle, {session_id='s', server='remote'}))
assert(not pcall(actions.parfocal_toggle, {session_id='other'}))
assert(not pcall(actions.parfocal_toggle, {session_id='s', block_id='other'}))
absent=true
local ok, reason=pcall(actions.parfocal_toggle,ctx)
assert(not ok and reason:find('no active tab',1,true))
absent=false
window=''
assert(not pcall(actions.parfocal_toggle,ctx))
window='w'
assert(not pcall(actions.parfocal_toggle,{session_id=''}))
assert(#calls == 4)
output = 'Active: managing this tab\nrevision 42\n'

local base = #calls
pick = function(items) assert(#items == 1 and items[1].subtitle == 'revision 42') end
actions.parfocal_status(ctx)
assert(#calls == base + 1)

local retry_line = 'Stopped: recovery retryable: last observed: another app client is still listed for this session. Wait about a minute for a relaunched app to drop its old client, then toggle again from this tab.'
output = 'Stopped: recovery retryable; see details\n'..retry_line..'\nopaque token\n'
pick = function(items)
  assert(items[1].title == 'Stopped: recovery retryable; see details')
  assert(items[1].subtitle == retry_line)
  assert(items[2].id == 'keep' and items[2].title == 'Keep current layout')
end
actions.parfocal_status(ctx)

local blocked_line = 'Stopped: recovery blocked: last observed: the saved layout and confirmed ratios no longer match. To discard the saved layout, choose Parfocal: Status → Keep current layout, then Toggle Accordion again.'
output = 'Stopped: recovery blocked; see details\n'..blocked_line..'\nopaque token\n'
pick = function(items)
  assert(items[1].title == 'Stopped: recovery blocked; see details')
  assert(items[1].subtitle == blocked_line)
  assert(items[2].id == 'keep')
end
actions.parfocal_status(ctx)

output = 'Stopped: unexpected exit; check log and layout\nlast observed 2026-12-16 00:00:00 | revision 1 | wrapper pid 2\n'
pick = function(items)
  assert(#items == 1 and items[1].title == 'Stopped: unexpected exit; check log and layout')
  assert(items[1].subtitle:find('last observed', 1, true))
end
actions.parfocal_status(ctx)

output = 'Stopped: recovery blocked; see details\n'..blocked_line..'\nopaque token\n'
pick = function(items)
  assert(items[2].id == 'keep')
  window = 'other'
  return 'keep'
end
local ok, err = pcall(actions.parfocal_status, ctx)
assert(not ok and tostring(err):find('tab changed', 1, true))
window = 'w'
call_ok = false
pick = function() return 'keep' end
local ok, err = pcall(actions.parfocal_status, ctx)
assert(not ok and tostring(err):find('Controller or journal changed', 1, true))
call_ok = true
pick = function() return 'keep' end
local before_keep = #calls
assert(actions.parfocal_status(ctx) == 'Kept current layout')
assert(#calls == before_keep + 2 and calls[before_keep + 2][7] == 'keep'
  and calls[before_keep + 2][8] == 'opaque token')
assert(#waits == 2 and waits[1] == .25 and waits[2] == .25)
-- A stopped tab: the column request starts a listener, which keeps running.
op_kind = 'start'
base = #calls
output = 'Off: no controller\n'
assert(actions.parfocal_toggle_column(ctx) == 'Off: no controller')
assert(calls[base+1][7]=='column=8000003552:b' and calls[base+1][8]=='chrome_rows=0' and calls[base+2][7]=='status')
assert(waits[3] == .25)
-- A running listener: a timeout is not delivery, and Status is not proof.
op_kind = 'request'
base = #calls
output = 'Active: managing 1 selected column\nrevision 43\n'
assert(actions.parfocal_toggle_column(ctx) == 'Column request still pending; check Parfocal: Status')
assert(waits[4] == 8 and #calls == base + 1)
exited = {ok=false, stderr='Column request not confirmed; check Parfocal: Status\n'}
local ok, err = pcall(actions.parfocal_toggle_column, ctx)
assert(not ok and tostring(err):find('not confirmed', 1, true))
exited = {ok=true}
assert(actions.parfocal_toggle_column(ctx) == 'Active: managing 1 selected column')
assert(not pcall(actions.parfocal_toggle_column, {session_id='s',block_id='other'}))
-- The wrapper's operation marker, not the status title, sets the wait budget.
-- The marker may arrive split across stdout callback chunks.
op_kind = 'start'
fragment = true
output = 'Idle: title is no longer parsed\n\n\nstate=active category=none code=none\n'
exited = nil
assert(actions.parfocal_toggle_column(ctx) == 'Idle: title is no longer parsed')
assert(waits[#waits] == .25)
fragment = false
op_kind = 'request'
assert(actions.parfocal_toggle_column(ctx) == 'Column request still pending; check Parfocal: Status')
assert(waits[#waits] == 8)
-- A delivered stop prints its transitional result instead of racing Status.
op_kind = 'request'
output = 'Active: managing 1 selected column\nrevision 45\nopaque token\nstate=active category=none code=none\n'
exited = {ok=true, stdout='Stopping: stop requested; check Parfocal: Status\n'}
assert(actions.parfocal_toggle(ctx) == 'Stopping: stop requested; check Parfocal: Status')
print('PASS: palette targets, Mac arguments, local-only toggle, column delivery and guarded Keep')
