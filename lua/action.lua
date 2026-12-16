-- Register the palette UI. Only the adapter knows how to run a controller.
local macos = require('parfocal.platform.macos')

return function(root, cli, options)
  local chrome = options and options.chrome_rows
  if chrome ~= nil then
    assert(type(chrome) == 'number' and chrome >= 0 and chrome <= 12 and chrome == math.floor(chrome),
      'chrome_rows must be an integer from 0 through 12')
  end
  local runtime = macos(root, cli)

  local function target(ctx)
    assert(not ctx.server, 'Parfocal requires a local session')
    assert(type(ctx.session_id)=='string' and ctx.session_id~='', 'no local session')
    local v = assert(rex.session.view{session_id=ctx.session_id})
    assert(v.session_id == ctx.session_id, 'session changed')
    assert(type(v.active_window_id)=='string' and v.active_window_id~='', 'no active tab')
    for _, w in ipairs(v.windows or {}) do
      if w.window_id == v.active_window_id then
        assert(not ctx.block_id or ctx.block_id == w.focused_block_id, 'focus changed')
        return {session=v.session_id, window=w.window_id, focus=w.focused_block_id, revision=v.revision}
      end
    end
    error('no active tab')
  end

  rex.action{
    name='parfocal_toggle', title='Parfocal: Toggle Accordion', category='Parfocal',
    description='Start or stop the accordion in this tab', keywords='pane resize',
    run=function(ctx) return runtime.toggle(target(ctx), chrome) end,
  }
  rex.action{
    name='parfocal_toggle_column', title='Parfocal: Toggle Focused Column', category='Parfocal',
    description='Start or stop the accordion only in this stack', keywords='pane resize',
    run=function(ctx) return runtime.toggle(target(ctx), chrome, true) end,
  }
  rex.action{
    name='parfocal_status', title='Parfocal: Status', category='Parfocal',
    description='Show the controller state and last reason for this tab',
    keywords='paused stopped accordion',
    run=function(ctx)
      local tab = target(ctx)
      local title, subtitle, token = runtime.status(tab)
      local items = {{id='status', title=title, subtitle=subtitle}}
      if token and token ~= '' then
        items[2] = {id='keep', title='Keep current layout',
          subtitle='Discard the recovery record without moving any dividers'}
      end
      if rex.ui.pick{title='Parfocal: Status', items=items} == 'keep' then
        local current = target(ctx)
        assert(tab.session == current.session and tab.window == current.window, 'tab changed')
        runtime.keep(tab, token)
        return 'Kept current layout'
      end
    end,
  }
end
