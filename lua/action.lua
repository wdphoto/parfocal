-- Pass absolute paths; never interpolate action arguments into shell source.
return function(root, cli, options)
  local chrome = options and options.chrome_rows
  if chrome ~= nil then
    assert(type(chrome) == 'number' and chrome >= 0 and chrome <= 12 and chrome == math.floor(chrome),
      'chrome_rows must be an integer from 0 through 12')
  end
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
    return r.stdout:match('^([^\n]+)\n?([^\n]*)\n?([^\n]*)')
  end

  rex.action{
    name='parfocal_toggle', title='Parfocal: Toggle Accordion', category='Parfocal',
    description='Start or stop the accordion in this tab', keywords='pane resize',
    run=function(ctx)
      local argv = command(ctx)
      if chrome ~= nil then argv[7] = 'chrome_rows='..chrome end
      local h = assert(rex.exec.start(argv, {detach=true}))
      local r, err = h:wait(.25)
      if not r then assert(err == 'timeout',err)
      else assert(r.ok,r.stderr) end
      local title = status(argv)
      return title
    end,
  }
  rex.action{
    name='parfocal_status', title='Parfocal: Status', category='Parfocal',
    description='Show the controller state and last reason for this tab',
    keywords='paused stopped accordion',
    run=function(ctx)
      local argv = command(ctx)
      local title, subtitle, token = status(argv)
      local items = {{id='status',title=title,subtitle=subtitle}}
      if token and token ~= '' then
        items[2] = {id='keep',title='Keep current layout',
          subtitle='Discard the recovery record without moving any dividers'}
      end
      if rex.ui.pick{items=items} == 'keep' then
        local current = command(ctx)
        assert(argv[5] == current[5] and argv[6] == current[6], 'tab changed')
        argv[7], argv[8] = 'keep', token
        local r = assert(rex.exec(argv))
        assert(r.ok, r.stderr)
        return 'Kept current layout'
      end
    end,
  }
end
