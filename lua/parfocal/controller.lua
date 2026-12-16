local geometry = require('parfocal.geometry')
local policy = require('parfocal.policy')
-- Status files use the same atomic replace even without a journal path.
local files = require('parfocal.journal')

-- Each call owns one independent controller, including its timers and bindings.
return function(rex, validate)
  local args = rex.args
  local sid, wid = assert(args.sid), assert(args.wid)
  -- Rex passes recover=false as a boolean. A string would make "false" truthy.
  assert(args.recover == nil or type(args.recover) == 'boolean', 'recover must be a boolean')
  local recovery = args.recover == true
  -- The wrapper's own uid. Without it, recovery never adopts a relaunched app.
  local uid = args.uid
  assert(uid == nil or (type(uid) == 'number' and uid >= 0 and uid == math.floor(uid)), 'invalid uid')
  local discover = not validate
  local chrome = args.chrome_rows and assert(tonumber(args.chrome_rows))
  assert(not chrome or (chrome >= 0 and chrome <= 12 and chrome == math.floor(chrome)),
    'invalid chrome_rows')
  local minimum = assert(tonumber(args.minimum_rows or (args.control and policy.minimum_rows) or 0))
  assert(minimum >= 0 and minimum == math.floor(minimum))
  -- Demo overrides can opt into dense sizing from four panes.
  local dense = args.dense_rows and assert(tonumber(args.dense_rows))
  assert(not dense or (dense >= 1 and dense == math.floor(dense)))
  local seconds = tonumber(args.seconds)
  local share = assert(tonumber(args.share or policy.share))
  local delay = assert(tonumber(args.delay_ms or policy.delay_ms)) / 1000
  assert(share > 0.5 and share <= 0.95 and delay >= 0 and delay <= 0.1)
  assert((seconds and seconds > 0 and seconds <= 120) or
    (discover and not seconds and type(args.control) == 'string'))
  assert(assert(rex.session.view{}).session_id == sid, 'listener session mismatch')
  local original, layer_id, app_id, app_peer
  -- Recovery rebound the record to a relaunched app. Persisted, so every later
  -- recovery keeps rechecking eligibility and exact ratios.
  local adopted = false
  local selected, applied, heights, manual = {}, {}, {}, {}
  local preferences = {}
  -- nil means whole-tab mode. An empty set must never mean "all".
  local columns = args.column and not recovery and {} or nil
  local request = columns and args.column
  local retiring -- keep a partial restore separate from normal focus retries
  local function active()
    if not columns then return 'managing this tab' end
    local n = 0
    for _ in pairs(columns) do n = n+1 end
    return 'managing '..n..' selected column'..(n == 1 and '' or 's')
  end
  local seen, pending, stopped = -1, nil, false
  local suspended = false
  local reads, writes, events = 0, 0, 0

  local function log(message)
    -- Detached controllers keep failure diagnostics, not a permanent activity log.
    if args.control and not stopped then return end
    print(message)
    io.flush()
  end

  -- Expected pauses return a reason; a changed identity must end the binding.
  -- Never infer ownership from an intended write. A crash between the Rex
  -- acknowledgment and rename leaves the new ratio unconfirmed: keep it.
  local journal = args.journal and files
  local recorded, dirty = recovery, false
  local function checkpoint()
    if not journal then return end
    dirty = true
    journal.save(args, original, layer_id, app_id, applied, app_peer, adopted)
    recorded, dirty = true, false
  end

  local last_status
  local function publish(state, reason)
    if not args.status then return end
    local message = state..': '..tostring(reason):gsub('%c', ' '):sub(1,300)
    if message == last_status then return end
    files.replace(args.status, message..'\nlast observed '..os.date('%Y-%m-%d %H:%M:%S')
      ..' | revision '..tostring(seen)..' | wrapper pid '..tostring(args.wrapper)..'\n')
    last_status = message
  end

  local function snapshot()
    local view = assert(rex.session.view{session_id=sid})
    reads = reads + 1
    assert(view.session_id == sid and view.revision >= seen, 'unexpected session or stale view')
    seen = view.revision
    local window
    for _, w in ipairs(view.windows or {}) do
      if w.window_id == wid then window = w end
    end
    if not window then return nil, 'target window gone', true end
    if view.active_window_id ~= wid or window.tiled_zoomed_block_id or window.zoomed_block_id then
      return nil, view.active_window_id ~= wid and 'inactive tab' or 'zoomed pane'
    end
    -- Rex keeps minimized floats in the window even when only tiles are visible.
    -- Never index or resize their blocks. Visible floats still suspend writes.
    local layer
    for _, candidate in ipairs(window.layers or {}) do
      if candidate.kind == 'tiled' then
        if layer then return nil, 'multiple tiled layers' end
        layer = candidate
      elseif candidate.kind ~= 'floating' then
        return nil, 'unsupported layer type'
      elseif candidate.state ~= 'minimized' then
        return nil, 'Hide floating layers before enabling Parfocal'
      end
    end
    if not layer then return nil, 'Parfocal requires a tiled layer' end
    local root = layer.layout
    if original and layer.layer_id ~= layer_id then return nil, 'layer changed', true end
    local index, why = geometry.index(root)
    if not index then return nil, why end
    if validate then validate(index) end
    local focus = window.focused_block_id
    if not index.by_id[focus] then return nil, 'focus outside layout' end
    if original then
      -- restore validates the complete ordered split topology, including IDs.
      if not discover then assert(geometry.restore(root, original, focus)) end
    end
    local owner, unowned = nil, false
    for _, b in ipairs(layer.blocks) do
      if b.creator_name ~= 'com.superlogical.terminal' then return nil, 'non-terminal block' end
      if owner and b.owner and owner ~= b.owner then
        return nil, 'mixed owners'
      end
      owner = owner or b.owner
      unowned = unowned or not b.owner
    end
    return {root=root, focus=focus, layer=layer.layer_id, owner=owner, unowned=unowned, index=index}
  end

  -- Record every binding's peer explicitly, so a remote binding can never
  -- pass as a record that predates peers. Only a Unix socket proves the uid.
  -- The uid identifies the OS user, not the app: same-uid code can already
  -- drive this Rex server directly, so it is not a boundary we can defend.
  local function peer_of(client)
    local principal = client.principal or {}
    return {kind=tostring(principal.kind or 'none'), transport=tostring(principal.transport or 'none'),
      uid=type(principal.uid) == 'number' and principal.uid or nil, platform=client.info.platform}
  end
  local function local_mac(peer)
    return uid ~= nil and type(peer) == 'table' and peer.kind == 'peer' and peer.transport == 'unix'
      and peer.uid == uid and peer.platform == 'macos'
  end
  -- Unknown counts as present: adoption fails closed if the list is unavailable.
  local function connection_state(id)
    local ok, result = pcall(rex.call, 'client.list', {})
    if not ok or type(result) ~= 'table' or type(result.clients) ~= 'table' then return 'unknown' end
    for _, c in ipairs(result.clients) do
      if c.client_id == id and c.connection_state ~= 'disconnected' then
        return c.connection_state == 'connected' and 'connected' or 'lost'
      end
    end
    return 'absent'
  end

  -- Success returns app, peer, adopt. Failure returns false, reason, fatal.
  -- Only the first check of a one-shot recovery update may propose adoption.
  local function check_clients(state, may_adopt)
    local owner = state.owner
    local result = assert(rex.session.list_clients{session_id=sid})
    local app, peer, record
    local apps, other_app = {}, false
    for _, c in ipairs(result.clients or {}) do
      local kind = c.info and c.info.kind
      if kind ~= 'cli' then
        if kind == 'app' then
          apps[#apps + 1] = c
        else
          other_app = true
        end
      end
    end
    if other_app or #apps > 1 then
      if other_app then return false, 'shared other client' end
      local connected = 0
      for _, c in ipairs(apps) do
        if c.connection_state == 'connected' then connected = connected + 1 end
      end
      return false, connected > 1 and 'shared session active' or 'shared session'
    end
    if #apps == 1 then
      app, peer, record = assert(apps[1].client_id), peer_of(apps[1]), apps[1]
    end
    local adopt = original and app and app ~= app_id and true or false
    -- A relaunched Mac app gets a new client ID. Only the first check of a
    -- one-shot recovery may propose it, the recorded binding must have been
    -- local the same way, and the old ID must be gone from the server.
    if adopt and not (may_adopt and recovery and local_mac(app_peer)) then
      return false, 'client changed', true
    end
    if adopt then
      local old = connection_state(app_id)
      if old == 'connected' then return false, 'old app still connected', true end
      if old == 'lost' then return false, 'old app still listed', true end
      if old == 'unknown' then return false, 'client list unavailable', true end
    end
    -- Proposed or already adopted, the app must stay the sole, connected,
    -- local same-uid macOS app that owns every terminal, at every check.
    if app and (adopt or adopted) then
      if not local_mac(peer) then return false, 'client changed', true end
      if not (record.connection_state == 'connected' and owner == app
          and not state.unowned) then
        return false, 'adopted app not ready', true
      end
    end
    if (discover and not app) or (owner and owner ~= app) then
      return false, 'waiting for local owner'
    end
    return app, peer, adopt
  end

  local function target_share(col, owner)
    local preferred, floor = policy.sizing(col.count, discover, share, minimum, dense)
    preferred = preferences[col.ids[1]] or preferred
    if floor == 0 or col.count == 1 then return preferred end
    if not owner then return nil, 'unsettled' end
    local rows = {}
    for _, id in ipairs(col.ids) do
      local size, err = rex.call('com.superlogical.terminal.size',
        {session_id=sid, block_id=id, args={}})
      if not size then
        -- A close may invalidate a leaf between the view and the size read.
        -- Do not consume the newer revision: its event will rebuild the plan.
        local view = assert(rex.session.view{session_id=sid})
        if view.revision > seen then return nil, 'stale' end
        error(tostring(err))
      end
      if size.owner ~= owner or not size.rows or size.rows <= 0 then return nil, 'unsettled' end
      rows[id] = size.rows
    end
    local total = geometry.measure(col, rows, chrome)
    -- Compact Mac headers can cost nearer three rows; still validate
    -- every leaf against the same split tree before accepting the sample.
    if not chrome and not total and floor <= policy.dense_rows and col.count >= policy.dense_count then
      total = geometry.measure(col, rows, policy.compact_chrome)
    end
    -- Rex clamps the two new leaves when splitting an already small pane.
    if not total and discover and col.count >= policy.dense_count then
      total = geometry.measure(col, rows, chrome or policy.chrome, policy.dense_tolerance)
      if not chrome and not total then
        total = geometry.measure(col, rows, policy.compact_chrome, policy.dense_tolerance)
      end
    end
    if not total then return nil, 'unsettled' end
    return geometry.adaptive(preferred, total, col.count, floor, chrome), nil, total
  end

  local function restoration(state, only)
    local plan = {}
    for _, col in ipairs(only and {only} or state.index.columns) do
      local ops = assert(geometry.restore(state.root, original, col.ids[1]))
      for _, op in ipairs(ops) do
        if applied[op.split_id] then plan[#plan+1] = op end
      end
    end
    return plan
  end

  -- Rebase on a fresh snapshot after a compatible topology change. Carry
  -- original ratios only for surviving vertical splits we still control.
  local function mark_manual(index, id)
    local col = index.column_of_split[id]
    if not col then return end
    local key = col.ids[1]
    manual[key] = true
    -- Use the previous selection even if the drag and click were coalesced.
    if discover and selected[key] then
      local fraction = geometry.edited_share(col, selected[key], id)
      if fraction then
        -- At or below an even split the selected pane would no longer expand.
        -- Complementary ratios (e.g. 1 - 2/3) can round above equality.
        preferences[key] = fraction > 1/col.count + 1e-9 and fraction or nil
      end
    end
  end

  local function reconcile(state, released)
    if not original then return end
    local previous = assert(geometry.index(original))
    local old = previous.splits
    if geometry.restore(state.root, original, state.focus) then
      -- Track repeated manual edits, even during a pause or before first focus.
      for id, split in pairs(state.index.splits) do
        if not applied[id] and old[id].ratio ~= split.ratio then
          old[id].ratio = split.ratio
          mark_manual(state.index, id)
        end
      end
      return
    end
    -- A key alone cannot authorize a replacement stack. Drop its claims
    -- before rebasing, even if Rex reused some vertical divider IDs.
    if columns then
      for key in pairs(columns) do
        local before, after = previous.by_id[key], state.index.by_id[key]
        if not after or after.ids[1] ~= key or
            not geometry.restore(after.root, before.root, key) then
          columns[key] = nil
          if retiring == key then retiring = nil end
          for id, col in pairs(previous.column_of_split) do
            if col == before then applied[id], released[id] = nil, nil end
          end
        end
      end
    end
    local function copy(node)
      local split = node.split
      if not split then return {block_id=node.block_id}, 1 end
      local id = split.split_id
      local before, left = copy(split.before)
      local after, right = copy(split.after)
      -- Rex can rebalance a surviving divider on split (e.g. 4/5). Keep
      -- the baseline, not ownership: only a subsequent write can reclaim it.
      local balanced = math.abs(split.ratio - left/(left+right)) < 1e-9
      local keep = (applied[id] or (released[id] and balanced)) and old[id]
        and previous.column_of_split[id] and state.index.column_of_split[id]
      return {split={split_id=id, direction=split.direction,
        ratio=keep and old[id].ratio or split.ratio,
        before=before, after=after}}, left+right
    end
    for key in pairs(preferences) do
      if not selected[key] then preferences[key] = nil end
    end
    for key in pairs(selected) do
      local before, after = previous.by_id[key], state.index.by_id[key]
      if not before or not after or after.ids[1] ~= key or
          not geometry.restore(after.root, before.root, key) then
        selected[key], heights[key], manual[key] = nil, nil, nil
        preferences[key] = nil
      end
    end
    original = copy(state.root)
  end

  local function pause(reason, fatal)
    if fatal or not discover then return 'fatal', reason end
    suspended = true
    publish('Paused', reason)
    return 'suspended', reason
  end

  local function update(disable, reflow, recovering)
    local toggle = not disable and not reflow and request
    if toggle then request = nil end
    if dirty then checkpoint() end
    local start, previous_revision = os.clock(), seen
    local state, unavailable, fatal = snapshot()
    -- A size callback can read a newer focus before its view notification.
    -- Leave that revision for the normal focus handler.
    if reflow and seen ~= previous_revision then seen = previous_revision; return 'stale' end
    if not state then
      if not discover and original and not fatal then return end
      return pause(unavailable, fatal)
    end
    local app, peer, adopt = check_clients(state, recovering)
    if app == false then return pause(peer, adopt) end
    if adopt or adopted then
      -- The client ID alone cannot prove continuity. Require the saved ordered
      -- topology and every confirmed ratio bit for bit (Rex round-trips the
      -- doubles we write), again on any retry. Matching values still cannot
      -- rule out an edit that was later undone exactly.
      local same = geometry.restore(state.root, original, state.focus) and true
      for id, ratio in pairs(applied) do
        local split = state.index.splits[id]
        if not split or split.ratio ~= ratio then same = false end
      end
      if not same then return 'fatal', 'relaunched app and layout changed' end
      if adopt then
        app_id, app_peer, adopted = app, peer, true
        checkpoint()
        log('adopted relaunched local app '..app)
      end
    end
    suspended = false
    if disable and not original then return end
    if recovering and not geometry.restore(state.root, original, state.focus) then
      return 'fatal', 'topology changed'
    end
    local released = {}
    -- Recovery from disk compares bit for bit: Rex round-trips the doubles we
    -- write, so any difference is someone else's edit, never ours to restore.
    local tolerance = recovering and recovery and 0 or 1e-9
    for id, ratio in pairs(applied) do
      local split = state.index.splits[id]
      if not state.index.column_of_split[id] or math.abs(split.ratio - ratio) > tolerance then
        released[id] = true
        applied[id] = nil
        mark_manual(state.index, id)
      end
    end
    local before = original
    if discover and not recovering then reconcile(state, released) end
    -- A manual release or topology rebase can be the last event before a crash.
    if recorded and (next(released) or original ~= before) then checkpoint() end
    if toggle and retiring then return 'rejected', 'column restore in progress' end
    if toggle then
      local revision, block = toggle:match('^(%d+):(.+)$')
      local focused = state.index.by_id[state.focus]
      if tonumber(revision) ~= seen or block ~= state.focus then
        return 'rejected', 'focus or layout changed; retry column toggle'
      end
      if focused.count < 2 then return 'rejected', 'focus a vertical stack' end
      local key = focused.ids[1]
      if columns[key] then retiring = key else columns[key] = true end
    end
    if columns and not next(columns) then return 'empty', 'selected stack changed' end
    if reflow and retiring then return end
    local removing = not disable and retiring and state.index.by_id[retiring]
    local target = removing and retiring or (reflow and selected[reflow] or state.focus)
    local col = state.index.by_id[target]
    local key = col.ids[1]
    if columns and not disable and not columns[key] then return end
    if reflow then
      if not selected[reflow] or key ~= reflow or manual[key] or not heights[key] then return end
    elseif not disable and not removing and selected[key] == target then return end
    if not original then
      original, layer_id, app_id, app_peer = state.root, state.layer, app, peer
    end
    local plan, measured
    if disable or removing then
      plan = restoration(state, removing)
    else
      local wanted, reason, total = target_share(col, state.owner)
      if not wanted then
        -- Remember a too-short stack so the next larger frame can expand it.
        if total and not reason then selected[key], heights[key] = target, total end
        return reason
      end
      -- Rounding can shift the sum by a row or two after our own writes.
      if reflow and (not total or math.abs(total - heights[key]) <= policy.reflow_delta) then return end
      plan = assert(geometry.plan(col.root, target, wanted))
      measured = total
    end

    -- Each write can race with focus, a drag or a topology change. Only
    -- continue if the next snapshot matches the preceding write revision.
    if #plan > 0 and not recorded then checkpoint() end
    local expected = seen
    for _, op in ipairs(plan) do
      local current, reason, lost = snapshot()
      if not current then return pause(reason, lost) end
      if seen ~= expected then
        if reflow then seen = expected end
        return 'stale'
      end
      local client, problem, replaced = check_clients(current, false)
      if client == false then return pause(problem, replaced) end
      assert(current.owner == state.owner and current.focus == state.focus)
      -- op.previous was copied from a live snapshot, not computed or decoded.
      -- Any difference means someone else moved the divider: fail closed.
      assert(current.index.splits[op.split_id].ratio == op.previous, 'divider changed')
      if not reflow then selected[key] = nil end
      local result = assert(rex.session.resize_pane{session_id=sid, direction=op.direction,
        before_block_id=op.before_block_id, after_block_id=op.after_block_id, ratio=op.ratio})
      -- A stale/no-op reply cannot establish ownership of the requested ratio.
      if result.revision ~= expected + 1 then return 'stale' end
      if disable or removing then applied[op.split_id] = nil else applied[op.split_id] = op.ratio end
      writes = writes + 1
      checkpoint()
      log(string.format('%s %.8f revision=%s work_ms=%.3f', (disable or removing) and 'restore' or 'resize',
        op.ratio, result.revision, (os.clock()-start)*1000))
      expected = result.revision
      seen = expected
    end
    if disable then
      -- At this verified snapshot every remaining claim was already at
      -- baseline. Errors, pauses and stale replies returned before here.
      applied = {}
      return
    end
    if removing then
      -- Also release already-satisfied claims (no restore op required).
      for id, column in pairs(state.index.column_of_split) do
        if column == removing then applied[id] = nil end
      end
      selected[key], heights[key], manual[key], preferences[key] = nil, nil, nil, nil
      columns[key], retiring = nil, nil
      if recorded then checkpoint() end
      if not next(columns) then return 'empty', 'last column disabled' end
      -- A restore retry may have consumed another selected stack's focus.
      if state.index.by_id[state.focus] ~= removing then return 'refocus' end
      return
    end
    selected[key], heights[key], manual[key] = target, measured, nil
  end

  local function finish(code, reason, recover)
    if stopped then return end
    stopped = true
    if recover and original and next(applied) then
      local ok, result, detail = pcall(update, true, nil, true)
      if ok and result == 'stale' then ok, result, detail = pcall(update, true, nil, true) end
      if not ok or result then
        reason = reason..'; restore skipped: '..tostring(detail or result)
      end
    end
    if recorded and not next(applied) and not recovery then
      local removed, why = os.remove(args.journal)
      if not removed then code, reason = 1, 'recovery pending: '..tostring(why) end
    end
    local saved, err = pcall(publish, 'Stopped', reason)
    if not saved then log('status failed: '..tostring(err)) end
    log(string.format('stop events=%d reads=%d writes=%d reason=%s', events, reads, writes, reason))
    rex.stop(code)
  end

  -- Recovery is a one-shot operation. Do not register the normal handlers
  -- or allow an unsafe/malformed journal to fall through into a fresh enable.
  if recovery then
    rex.after(.001, function()
      local ok, err = pcall(function()
        local saved = journal.load(args)
        original, layer_id, app_id, app_peer = saved.original, saved.layer, saved.app, saved.peer
        adopted = saved.adopted == true
        applied = saved.applied
        local result, why = update(true, nil, true)
        if result == 'stale' then result, why = update(true, nil, true) end
        if result then error(why or result, 0) end
        assert(os.remove(args.journal))
      end)
      if ok then finish(0, 'recovered '..writes..' confirmed dividers; kept other ratios')
      else
        local reason = tostring(err)
        local keep = ' To discard the saved layout, choose Parfocal: Status → Keep current layout, then Toggle Accordion again.'
        local category, detail
        if reason == 'shared session' then
          category = 'recovery retryable'
          detail = 'last observed: another app client is still listed for this session. Wait about a minute for a relaunched app to drop its old client, then toggle again from this tab.'
        elseif reason == 'shared session active' then
          category = 'recovery retryable'
          detail = 'last observed: another Rex app is still connected to this session. End sharing there, then toggle again from this tab.'
        elseif reason == 'shared other client' then
          category = 'recovery retryable'
          detail = 'last observed: another client is still listed for this session. Close or disconnect it, then toggle again from this tab.'
        elseif reason == 'old app still listed' then
          category = 'recovery retryable'
          detail = 'last observed: the old Rex app client is still listed for this session. Wait about a minute for it to drop, then toggle again from this tab.'
        elseif reason == 'old app still connected' then
          category = 'recovery retryable'
          detail = 'last observed: the old Rex app client is still connected for this session. Disconnect it or quit that app, then toggle again from this tab.'
        elseif reason == 'adopted app not ready' then
          category = 'recovery retryable'
          detail = 'last observed: the relaunched Rex app is not connected or does not own every pane. Toggle again once it settles.'
        elseif reason == 'waiting for local owner' then
          category = 'recovery retryable'
          detail = 'last observed: no local Rex app owns this tab yet. Toggle again once it settles.'
        elseif reason == 'client changed' and not app_peer then
          category = 'recovery blocked'
          detail = 'last observed: a different Rex app is connected, and this record predates app-relaunch recovery.'..keep
        elseif reason == 'client changed' then
          category = 'recovery blocked'
          detail = 'last observed: a different Rex app is connected.'..keep
        elseif reason == 'client list unavailable' then
          category = 'recovery retryable'
          detail = 'last observed: could not check the Rex client list. Toggle again once the server responds.'
        elseif reason == 'relaunched app and layout changed' then
          category = 'recovery blocked'
          detail = 'last observed: the saved layout and confirmed ratios no longer match.'..keep
        else
          category = 'recovery blocked'
          detail = 'last observed: '..reason..'.'..keep
        end
        finish(1, category..': '..detail)
      end
    end)
    return
  end

  -- Include event and timer code in the failure boundary, not just layout work.
  local function guarded(fn)
    return function(...)
      if stopped then return end
      local ok, err = pcall(fn, ...)
      if not ok then finish(1, tostring(err), true) end
    end
  end
  local function after(wait, fn) return rex.after(wait, guarded(fn)) end
  local function on(name, fn) rex.on(name, guarded(fn)) end

  local retries, retrying_reflow = 0, false
  local reflow_due, reflow_columns, waiting_for_focus
  local function run(disable, reflow, in_batch)
    local ok, result, detail = pcall(update, disable, reflow)
    if disable then
      if ok and result == 'stale' then ok, result, detail = pcall(update, true) end
      if not ok or result == 'fatal' or result == 'stale' then
        return finish(1, tostring(detail or result), true)
      end
      return finish(0, detail and ('restore skipped: '..detail) or 'disabled')
    end
    if result == 'fatal' then return finish(1, detail, true) end
    if result == 'empty' then return finish(0, detail) end
    if columns and not next(columns) and not request then
      return finish(1, detail or tostring(result))
    end
    if result == 'refocus' then return run(false) end
    if result == 'rejected' then
      -- The rejected request may have read a newer focus ahead of its event.
      -- Re-evaluate that focus, never the stale toggle.
      local outcome = run(false)
      if not outcome and not stopped then publish('Active', active()..'; '..detail) end
      return outcome
    end
    if not ok or result == 'stale' or result == 'unsettled' then
      -- A newer view owns focus work. Don't consume it with a size retry.
      if reflow and ok then
        if not in_batch and result == 'unsettled' then
          -- A retry can return an invalid measurement instead of an API
          -- error. Finish the other stacks, retaining the size pause.
          return reflow_columns(waiting_for_focus, reflow)
        end
        -- Leave a frame change pending for the matching view notification.
        reflow_due = result == 'stale'
        return result
      end
      retries = retries + 1
      if retries <= (result == 'unsettled' and policy.size_retries or policy.retries) then
        local wait = result == 'unsettled' and math.min(policy.max_size_delay,
          policy.size_delay * 2^(retries-1)) or policy.retry_delay
        -- A retry of one stack does not complete the rest of its batch.
        if reflow then reflow_due = true end
        retrying_reflow = reflow ~= nil
        pending = after(wait, function()
          pending, retrying_reflow = nil, false
          run(false, reflow)
        end)
        return 'retry'
      end
      retries = 0
      if result == 'unsettled' then
        waiting_for_focus = true
        publish('Paused', 'inconsistent terminal sizes')
        log('skip inconsistent terminal sizes')
        -- The failed focus work doesn't own a queued frame notification.
        -- Reflow visited stacks with a fresh view, keeping the focus pause.
        if reflow_due then reflow_columns(true) end
        return result
      end
      return finish(1, ok and 'unstable layout' or tostring(result), true)
    end
    retries = 0
    if not reflow then waiting_for_focus = false end
    if reflow_due and not result then return reflow_columns(waiting_for_focus) end
    if result then reflow_due = false end
    if not result and not in_batch then publish('Active', active()) end
    return result
  end

  -- Window resizes do not advance session.view.revision. Coalesce terminal
  -- notifications separately so they cannot cancel or delay focus work.
  local resize_timer
  reflow_columns = function(focus_unsettled, unavailable)
    reflow_due = false
    local keys, unsettled = {}, unavailable ~= nil
    for key in pairs(selected) do
      if key ~= unavailable then keys[#keys+1] = key end
    end
    -- Stable order keeps writes, revisions and logs reproducible.
    table.sort(keys)
    for _, key in ipairs(keys) do
      local result = run(false, key, true)
      if stopped then return end
      if result == 'unsettled' then unsettled = true
      elseif result then return result end
    end
    if focus_unsettled then return end
    if unsettled then publish('Paused', 'waiting for terminal sizes')
    elseif #keys > 0 then publish('Active', active()) end
  end
  if discover then
    on('terminal.size_changed', function(ctx)
      if stopped or ctx.session_id ~= sid or not original then return end
      if resize_timer then resize_timer:cancel() end
      resize_timer = after(policy.reflow_delay, function()
        resize_timer = nil
        -- Remember only the notification, never a plan or a snapshot.
        if pending then reflow_due = true; return end
        if waiting_for_focus then
          reflow_due = true
          return run(false)
        end
        reflow_columns()
      end)
    end)
  end

  local queued = 0
  on('session_view_changed', function(ctx, ev)
    if stopped or ctx.session_id ~= sid then return end
    events = events + 1
    if ev.revision <= seen then return end
    -- Wait for the last focus in a burst, not a succession of intermediate
    -- layouts that may reach the terminal out of order.
    if pending then
      -- A retry for an old column must not swallow a newer focus event.
      if not discover or (retries > 0 and not retrying_reflow) then return end
      retries, retrying_reflow = 0, false
      pending:cancel()
      pending = nil
    end
    if delay == 0 then run(false); return end
    queued = queued + 1
    local quiet = discover and queued >= policy.burst_count and math.max(delay, policy.burst_delay) or delay
    pending = after(quiet, function() pending = nil; queued = 0; run(false) end)
  end)
  if seconds then after(seconds, function() run(true) end) end
  local function control()
    if not args.control then return end
    local file = io.open(args.control, 'r')
    if file then file:close(); run(true); return true end
    if columns and not request then
      local path = args.control..'.column'
      -- Claim before reading: a timed-out sender may withdraw its request
      -- and a later invocation can publish another under the same name.
      local claimed = path..'.claimed'
      if os.rename(path, claimed) then
        local file = assert(io.open(claimed, 'r'))
        request = assert(file:read())
        file:close()
        assert(os.remove(claimed))
        if pending then pending:cancel(); pending = nil end
        retries, retrying_reflow = 0, false
        run(false)
        return true
      end
    end
  end
  if args.control then
    on('client_connected', function(ctx)
      if ctx.session_id == sid and not control() and not pending then
        -- Use the same bounded API retries and focus handling as a view event.
        run(false)
      end
    end)
    on('client_disconnected', function(ctx, event)
      if ctx.session_id ~= sid or stopped then return end
      if event.client_id == app_id then
        finish(0, 'original app disconnected; restore unsafe')
      elseif not control() and suspended and not pending then
        pending = after(policy.disconnect_delay, function() pending = nil; run(false) end)
      end
    end)
  end
  -- Start inside the event loop so startup failures can use the same stop path.
  after(0.001, function() if not control() then run(false) end end)
end
