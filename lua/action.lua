-- Pass absolute paths; never interpolate action arguments into shell source.
return function(root, cli)
  assert(root:sub(1,1) == '/' and cli:sub(1,1) == '/')
  local function command(ctx)
    assert(not ctx.server, 'Parfocal requires a local session')
    local v = assert(rex.session.view{session_id=assert(ctx.session_id)})
    for _, w in ipairs(v.windows) do
      if w.window_id == v.active_window_id then
        assert(not ctx.block_id or ctx.block_id == w.focused_block_id, 'focus changed')
        return {'/bin/sh',root..'/toggle.sh',cli,root,v.session_id,w.window_id}
      end
    end
    error('no active tab')
  end

  local function status(argv)
    argv[7] = 'status'
    local r = assert(rex.exec(argv))
    assert(r.ok, r.stderr)
    return r.stdout:match('^([^\n]+)\n?([^\n]*)')
  end

  rex.action{
    name='parfocal_toggle', title='Parfocal: Toggle Accordion', category='Parfocal',
    description='Start or stop the accordion in this tab', keywords='pane resize',
    run=function(ctx)
      local argv = command(ctx)
      local h = assert(rex.exec.start(argv, {detach=true}))
      local r, err = h:wait(.25)
      if not r then assert(err == 'timeout',err)
      else assert(r.ok,r.stderr) end
      return status(argv)
    end,
  }
  rex.action{
    name='parfocal_status', title='Parfocal: Status', category='Parfocal',
    description='Show the controller state and last reason for this tab',
    keywords='paused stopped accordion',
    run=function(ctx)
      local title, subtitle = status(command(ctx))
      rex.ui.pick{items={{id='status',title=title,subtitle=subtitle}}}
    end,
  }
end
