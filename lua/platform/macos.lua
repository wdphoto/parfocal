-- The shell protocol is private to this adapter. Never join arguments into source.
return function(root, cli)
  assert(root:sub(1,1) == '/' and cli:sub(1,1) == '/', 'expected absolute module and Rex paths')
  local function command(tab, option, token)
    return {'/bin/sh', root..'/toggle.sh', cli, root, tab.session, tab.window, option, token}
  end

  local function request(tab, op, token)
    local result = assert(rex.exec(command(tab, op, token)))
    assert(result.ok, result.stderr)
    return result.stdout
  end

  local function status(tab)
    -- The optional third line identifies the exact pending recovery record.
    local output = request(tab, 'status')
    local title, detail, token = output:match('^([^\n]+)\n?([^\n]*)\n?([^\n]*)')
    assert(title, 'empty Parfocal status')
    return title, detail, token
  end

  local function toggle(tab, chrome, column)
    local option = chrome and 'chrome_rows='..chrome
    local argv
    if column then
      local request = string.format('column=%.0f:%s', assert(tab.revision), assert(tab.focus))
      argv = command(tab, request, option)
    else
      argv = command(tab, option)
    end
    local handle = assert(rex.exec.start(argv, {detach=true}))
    local result, err = handle:wait(.25)
    if not result then assert(err == 'timeout', err)
    elseif not result.ok then error(result.stderr, 0) end
    local title = status(tab)
    return title
  end

  local function keep(tab, token)
    assert(token and token ~= '', 'missing recovery token')
    request(tab, 'keep', token)
  end

  return {toggle=toggle, status=status, keep=keep}
end
