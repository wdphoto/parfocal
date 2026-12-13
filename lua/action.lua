-- Pass absolute paths; never interpolate action arguments into shell source.
return function(root, cli)
  assert(root:sub(1,1) == '/' and cli:sub(1,1) == '/')
  rex.action{
    name='parfocal_toggle', title='Parfocal: Toggle Accordion',
    run=function(ctx)
      assert(not ctx.server, 'Parfocal requires a local session')
      local v = assert(rex.session.view{session_id=assert(ctx.session_id)})
      for _, w in ipairs(v.windows) do
        if w.window_id == v.active_window_id then
          assert(not ctx.block_id or ctx.block_id == w.focused_block_id, 'focus changed')
          local h = assert(rex.exec.start({'/bin/sh',root..'/toggle.sh',cli,root,
            v.session_id,w.window_id}, {detach=true}))
          local r, err = h:wait(.25)
          if not r then assert(err == 'timeout',err)
          else assert(r.ok,r.stderr) end
          return
        end
      end
      error('no active tab')
    end,
  }
end
