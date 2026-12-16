-- Run in the temporary config directory created by tests/install.py.
-- Fake only the Rex boundary. No real action, UI or process is invoked.
local root, cli = '/tmp/module $(test)', '/tmp/Rex Server/rex'
local actions, calls, pick = {}, {}, nil
local window, focus, absent = 'w', 'b', false
local ctx = {session_id='s', block_id=focus}
local output = 'Active: managing this tab\nrevision 42\n'
local waits, exited = {}, nil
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
      return {wait=function(_, timeout)
        waits[#waits+1] = timeout
        if exited then return exited end
        return nil, 'timeout'
      end}
    end,
  }, {__call=function(_, argv)
    check(argv)
    return {ok=true, stdout=output}
  end}),
}

local register = require('parfocal.action')
assert(not pcall(register, root, cli, {chrome_rows=13}))
assert(not pcall(register, root, 'rex'))
register(root, cli)
assert(actions.parfocal_toggle(ctx) == 'Active: managing this tab')
assert(#calls == 2 and #calls[1] == 6 and calls[2][7] == 'status')
register(root, cli, {chrome_rows=0})
actions.parfocal_toggle(ctx)
assert(calls[3][7] == 'chrome_rows=0' and #calls[4] == 7)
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

pick = function(items) assert(#items == 1 and items[1].subtitle == 'revision 42') end
actions.parfocal_status(ctx)
assert(#calls == 5)
output = 'Stopped: recovery pending\nlast state\nopaque token\n'
pick = function(items)
  assert(items[2].id == 'keep')
  window = 'other'
  return 'keep'
end
local ok, err = pcall(actions.parfocal_status, ctx)
assert(not ok and tostring(err):find('tab changed', 1, true))
assert(#calls == 6 and calls[6][7] == 'status')
window = 'w'
pick = function() return 'keep' end
assert(actions.parfocal_status(ctx) == 'Kept current layout')
assert(#calls == 8 and calls[8][7] == 'keep' and calls[8][8] == 'opaque token')
assert(#waits == 2 and waits[1] == .25 and waits[2] == .25)
-- A stopped tab: the column request starts a listener, which keeps running.
output = 'Off: no controller\n'
assert(actions.parfocal_toggle_column(ctx) == 'Off: no controller')
assert(calls[9][7]=='status' and calls[10][7]=='column=8000003552:b' and calls[10][8]=='chrome_rows=0')
assert(waits[3] == .25 and calls[11][7] == 'status')
-- A running listener: a timeout is not delivery, and Status is not proof.
output = 'Active: managing 1 selected column\nrevision 43\n'
assert(actions.parfocal_toggle_column(ctx) == 'Column request still pending; check Parfocal: Status')
assert(waits[4] == 2 and #calls == 13)
exited = {ok=false, stderr='Column request not confirmed; check Parfocal: Status\n'}
local ok, err = pcall(actions.parfocal_toggle_column, ctx)
assert(not ok and tostring(err):find('not confirmed', 1, true))
exited = {ok=true}
assert(actions.parfocal_toggle_column(ctx) == 'Active: managing 1 selected column')
assert(not pcall(actions.parfocal_toggle_column, {session_id='s',block_id='other'}))
print('PASS: palette targets, Mac arguments, local-only toggle, column delivery and guarded Keep')
