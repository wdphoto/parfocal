-- The shell protocol is private to this adapter. Never join arguments into source.
return function(root, cli)
  assert(root:sub(1,1) == '/' and cli:sub(1,1) == '/', 'expected absolute module and Rex paths')
  local function command(tab, option, token)
    return {'/bin/sh', root..'/toggle.sh', cli, root, tab.session, tab.window, option, token}
  end

  local exec_timeout = 5

  local function request(tab, op, token)
    local result = assert(rex.exec(command(tab, op, token), {timeout=exec_timeout}))
    if result.timed_out then
      error('Parfocal command timed out; check Parfocal: Status', 0)
    end
    assert(result.ok, result.stderr ~= '' and result.stderr or 'Parfocal command failed')
    return result.stdout
  end

  local function status(tab)
    -- Lines: title, detail, optional recovery token, then ignored metadata.
    -- Legacy two-line output still parses for older wrappers.
    local output = request(tab, 'status')
    local title, detail, token = output:match('^([^\n]*)\n([^\n]*)\n([^\n]*)')
    if not title then
      title, detail, token = output:match('^([^\n]+)\n?([^\n]*)\n?([^\n]*)')
    end
    assert(title and title ~= '', 'empty Parfocal status')
    return title, detail or '', token or ''
  end

  -- A starting wrapper stays alive as the listener, so a timeout is normal.
  -- A request to a running listener exits once it is claimed or withdrawn.
  -- A send can spend up to two 2 s probe locks, a 2 s wake and the wrapper's
  -- claim poll; keep this above that so the palette reports the final result.
  local start_wait, send_wait = .25, 8

  local function toggle(tab, chrome, column)
    local option = chrome and 'chrome_rows='..chrome
    local argv = nil
    if column then
      local request = string.format('column=%.0f:%s', assert(tab.revision), assert(tab.focus))
      argv = command(tab, request, option)
    else
      argv = command(tab, option)
    end
    local op, collected, pending = nil, {}, ''
    local handle = assert(rex.exec.start(argv, {detach=true, stdout=function(data)
      collected[#collected+1] = data
      pending = pending .. data
      while true do
        local newline = pending:find('\n', 1, true)
        if not newline then break end
        local line = pending:sub(1, newline - 1)
        if line:sub(-1) == '\r' then line = line:sub(1, -2) end
        local found = line:match('^op=(%a+)$')
        if found then op = found end
        pending = pending:sub(newline + 1)
      end
    end}))
    local result, err, waited = nil, nil, 0
    -- Wait for the wrapper's operation marker after it holds the probes. If
    -- it exits first, its result is the error. The marker can arrive during
    -- the same wait call as output from a stopped/claimed wrapper.
    while not result and not op and waited < send_wait do
      result, err = handle:wait(.05)
      waited = waited + .05
      if result then break end
      if err ~= 'timeout' then break end
    end
    if not result then
      local budget = op == 'start' and start_wait or (send_wait - waited)
      if budget < 0 then budget = 0 end
      result, err = handle:wait(budget)
    end
    if not result then
      assert(err == 'timeout', err)
      -- Status describes the tab, not this request. Never present it as delivery.
      if op == 'request' then
        if column then return 'Column request still pending; check Parfocal: Status' end
        return 'Stop request still pending; check Parfocal: Status'
      elseif op == nil and waited >= send_wait then
        return 'Toggle request timed out; check Parfocal: Status'
      end
    elseif not result.ok then
      error(result.stderr, 0)
    else
      local stdout = table.concat(collected)
      if stdout == '' and result.stdout then stdout = result.stdout end
      stdout = stdout:gsub('^op=%a+\n?', ''):gsub('%s+$', '')
      if stdout ~= '' then
        -- The wrapper prints an explicit transitional result for a delivered
        -- stop, instead of racing the controller's asynchronous status update.
        return stdout
      end
    end
    return (status(tab))
  end

  local function keep(tab, token)
    assert(token and token ~= '', 'missing recovery token')
    request(tab, 'keep', token)
  end

  return {toggle=toggle, status=status, keep=keep}
end
