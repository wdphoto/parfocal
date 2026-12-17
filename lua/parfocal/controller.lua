local geometry = require('parfocal.geometry')
local policy = require('parfocal.policy')
-- Status files use the same atomic replace even without a journal path.
local files = require('parfocal.journal')

-- Internal result codes. Human wording lives only in status messages.
local R = {
  STALE='stale', FATAL='fatal', SUSPENDED='suspended', REJECTED='rejected',
  EMPTY='empty', REFOCUS='refocus', UNSETTLED='unsettled', RETRY='retry',
}
-- One controller update mode replaces separate disable/reflow/recovering flags.
local MODE = {
  FOCUS='focus', REFLOW='reflow', DISABLE='disable', RESTORE='restore', RECOVER='recover',
}

-- Expected API and disk failures are retried; Lua/programming errors fail fast.
local function transient(err, kind)
  if type(err) == 'table' and err.transient then
    error({transient=true, kind=err.kind or kind or 'api', message=err.message}, 0)
  end
  error({transient=true, kind=kind or 'api', message=tostring(err)}, 0)
end
local function is_transient(err)
  return type(err) == 'table' and err.transient == true
end
local function error_text(err)
  return type(err) == 'table' and err.message or tostring(err)
end

-- Stable internal reason codes; human wording is looked up here only.
local REASON_TEXT = {
  window_gone='target window gone',
  inactive_tab='inactive tab',
  zoomed_pane='zoomed pane',
  multiple_tiled_layers='multiple tiled layers',
  unsupported_layer='unsupported layer type',
  floating_visible='Hide floating layers before enabling Parfocal',
  no_tiled_layer='Parfocal requires a tiled layer',
  layer_changed='layer changed',
  unsupported_layout='unsupported or invalid layout',
  incomplete_blocks='incomplete block metadata',
  incomplete_layer='incomplete layer identity',
  focus_outside_layout='focus outside layout',
  non_terminal='non-terminal block',
  mixed_owners='mixed owners',
  shared_other_client='shared other client',
  shared_session_active='shared session active',
  shared_session='shared session',
  client_changed='client changed',
  old_app_connected='old app still connected',
  old_app_listed='old app still listed',
  client_list_unavailable='client list unavailable',
  adopted_app_not_ready='adopted app not ready',
  waiting_for_local_owner='waiting for local owner',
  relaunch_layout_changed='relaunched app and layout changed',
  topology_changed='topology changed',
  lost_client='connection lost',
}
local function reason_text(reason)
  return REASON_TEXT[reason] or reason
end

-- Each call owns one independent controller, including its timers and bindings.
return function(rex, validate)
  local args = rex.args
  local sid, wid = assert(args.sid), assert(args.wid)
  -- Rex passes recover=false as a boolean. A string would make "false" truthy.
  assert(args.recover == nil or type(args.recover) == 'boolean', 'recover must be a boolean')
  local from_journal = args.recover == true
  -- The wrapper's own uid. Without it, recovery never adopts a relaunched app.
  local uid = args.uid
  assert(uid == nil or (type(uid) == 'number' and uid >= 0 and uid == math.floor(uid)), 'invalid uid')
  local live = not validate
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
    (live and not seconds and type(args.control) == 'string'))
  local original, layer_id, app_id, app_peer
  -- Recovery rebound the record to a relaunched app. Persisted, so every later
  -- recovery keeps rechecking eligibility and exact ratios.
  local adopted = false
  local selected, applied, heights, manual = {}, {}, {}, {}
  local manual_focus = {}
  local suppress_manual_focus = false
  local preferences = {}
  -- nil means whole-tab mode. An empty set must never mean "all".
  local columns = args.column and not from_journal and {} or nil
  local request = columns and args.column
  local request_notice, request_notice_published = nil, false
  local retiring -- keep a partial restore separate from normal focus retries
  local function active()
    if not columns then return 'managing this tab' end
    local n = 0
    for _ in pairs(columns) do n = n+1 end
    return 'managing '..n..' selected column'..(n == 1 and '' or 's')
  end
  local seen, pending, stopped = -1, nil, false
  local session_verified = false
  local last_focus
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
  local recorded, dirty = from_journal, false
  local function checkpoint()
    if not journal then return end
    dirty = true
    local ok, err = pcall(journal.save, args, original, layer_id, app_id, applied, app_peer, adopted, rex)
    if not ok then
      if type(err) == 'table' and err.transient then transient(err)
      else error(err, 0) end
    end
    recorded, dirty = true, false
  end

  -- Keep the status file machine-readable on line 1 so callers never parse
  -- human wording. Human text follows on line 2, observation on line 3.
  local function clip_utf8(text, max)
    if #text <= max then return text end
    local cut = max
    while cut > 0 do
      local byte = text:byte(cut + 1)
      if not byte or byte < 0x80 or byte >= 0xC0 then break end
      cut = cut - 1
    end
    return text:sub(1, cut)
  end

  local last_status
  local function publish(state, reason, category, code)
    if not args.status then return end
    local message = state..': '..tostring(reason):gsub('%c', ' ')
    if #message > 600 then message = clip_utf8(message, 600) end
    category = category or (state == 'Stopped' and 'stopped' or 'none')
    code = code or 'none'
    if message == last_status then return end
    files.replace(args.status, 'state='..state:lower()..' category='..category..' code='..code..'\n'
      ..message..'\nlast observed '..os.date('%Y-%m-%d %H:%M:%S')
      ..' | revision '..tostring(seen)..' | wrapper pid '..tostring(args.wrapper)..'\n', 'status file')
    last_status = message
  end

  local function snapshot()
    local view, verr = rex.session.view{session_id=sid}
    if not view then transient(verr or 'session view unavailable') end
    reads = reads + 1
    if view.session_id ~= sid then error('unexpected session identity', 0) end
    if view.revision < seen then transient('stale view revision') end
    seen = view.revision
    local window
    for _, w in ipairs(view.windows or {}) do
      if w.window_id == wid then window = w end
    end
    if not window then return nil, 'window_gone', true end
    if view.active_window_id ~= wid or window.tiled_zoomed_block_id or window.zoomed_block_id then
      return nil, view.active_window_id ~= wid and 'inactive_tab' or 'zoomed_pane'
    end
    -- Rex keeps minimized floats in the window even when only tiles are visible.
    -- Never index or resize their blocks. Visible floats still suspend writes.
    local layer
    for _, candidate in ipairs(window.layers or {}) do
      if candidate.kind == 'tiled' then
        if layer then return nil, 'multiple_tiled_layers' end
        layer = candidate
      elseif candidate.kind ~= 'floating' then
        return nil, 'unsupported_layer'
      elseif candidate.state ~= 'minimized' then
        return nil, 'floating_visible'
      end
    end
    if not layer then return nil, 'no_tiled_layer' end
    if type(layer.layer_id) ~= 'string' or layer.layer_id == '' then
      return nil, 'incomplete_layer'
    end
    local root = layer.layout
    if original and layer.layer_id ~= layer_id then return nil, 'layer_changed', true end
    local index = geometry.index(root)
    if not index then return nil, 'unsupported_layout' end
    if validate then validate(index) end
    local focus = window.focused_block_id
    if not index.by_id[focus] then return nil, 'focus_outside_layout' end
    if original then
      -- restore validates the complete ordered split topology, including IDs.
      if not live then assert(geometry.restore(root, original, focus)) end
    end
    -- Every layout leaf must have a matching terminal block record.
    local owned_blocks = {}
    for _, b in ipairs(layer.blocks or {}) do
      if not b.block_id then return nil, 'incomplete_blocks' end
      owned_blocks[b.block_id] = true
    end
    for id in pairs(index.by_id) do
      if not owned_blocks[id] then return nil, 'incomplete_blocks' end
    end
    local owner, unowned = nil, false
    for _, b in ipairs(layer.blocks) do
      if b.creator_name ~= 'com.superlogical.terminal' then return nil, 'non_terminal' end
      if owner and b.owner and owner ~= b.owner then
        return nil, 'mixed_owners'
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
    -- rex.call returns nil, err on failure; an unavailable list stays unknown.
    local result = rex.call('client.list', {})
    if type(result) ~= 'table' or type(result.clients) ~= 'table' then return 'unknown' end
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
    local result, cerr = rex.session.list_clients{session_id=sid}
    if not result then transient(cerr or 'client list unavailable') end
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
      if other_app then return false, 'shared_other_client' end
      local connected = 0
      for _, c in ipairs(apps) do
        if c.connection_state ~= 'lost' and c.connection_state ~= 'disconnected' then
          connected = connected + 1
        end
      end
      return false, connected > 1 and 'shared_session_active' or 'shared_session'
    end
    if #apps == 1 then
      app, peer, record = assert(apps[1].client_id), peer_of(apps[1]), apps[1]
    end
    local adopt = original and app and app ~= app_id and true or false
    -- A relaunched Mac app gets a new client ID. Only the first check of a
    -- one-shot recovery may propose it, the recorded binding must have been
    -- local the same way, and the old ID must be gone from the server.
    if adopt and not (may_adopt and from_journal and local_mac(app_peer)) then
      return false, 'client_changed', true
    end
    if adopt then
      local old = connection_state(app_id)
      if old == 'connected' then return false, 'old_app_connected', true end
      if old == 'lost' then return false, 'old_app_listed', true end
      if old == 'unknown' then return false, 'client_list_unavailable', true end
    end
    -- Proposed or already adopted, the app must stay the sole, connected,
    -- local same-uid macOS app that owns every terminal, at every check.
    if app and (adopt or adopted) then
      if not local_mac(peer) then return false, 'client_changed', true end
      if not (record.connection_state == 'connected' and owner == app
          and not state.unowned) then
        return false, 'adopted_app_not_ready', true
      end
    elseif app and (record.connection_state == 'lost'
        or record.connection_state == 'disconnected') then
      return false, 'lost_client'
    end
    if live and not app then return false, 'waiting_for_local_owner' end
    if owner and owner ~= app then
      if adopt or adopted then return false, 'adopted_app_not_ready', true end
      return false, 'waiting_for_local_owner'
    end
    if app and state.unowned then
      if adopt or adopted then return false, 'adopted_app_not_ready', true end
      return false, 'waiting_for_local_owner'
    end
    return app, peer, adopt
  end

  local function target_share(col, owner)
    local preferred, floor = policy.sizing(col.count, live, share, minimum, dense)
    preferred = preferences[col.ids[1]] or preferred
    if floor == 0 or col.count == 1 then return preferred end
    if not owner then return nil, R.UNSETTLED end
    local rows = {}
    for _, id in ipairs(col.ids) do
      local size, err = rex.call('com.superlogical.terminal.size',
        {session_id=sid, block_id=id, args={}})
      if not size then
        -- A close may invalidate a leaf between the view and the size read.
        -- Do not consume the newer revision: its event will rebuild the plan.
        local view, verr = rex.session.view{session_id=sid}
        if not view then transient(verr or 'session view unavailable') end
        if view.revision > seen then return nil, R.STALE end
        transient(err or 'size unavailable')
      end
      if size.owner ~= owner or not size.rows or size.rows <= 0 then return nil, R.UNSETTLED end
      rows[id] = size.rows
    end
    -- Use the same chrome overhead that validated the sample for adaptive
    -- neighbour floors; compact headers and dense tolerance can differ.
    local overhead = chrome or policy.chrome
    local total = geometry.measure(col, rows, chrome)
    -- Compact Mac headers can cost nearer three rows; still validate
    -- every leaf against the same split tree before accepting the sample.
    if not chrome and not total and floor <= policy.dense_rows and col.count >= policy.dense_count then
      total = geometry.measure(col, rows, policy.compact_chrome)
      if total then overhead = policy.compact_chrome end
    end
    -- Rex clamps the two new leaves when splitting an already small pane.
    if not total and live and col.count >= policy.dense_count then
      total = geometry.measure(col, rows, overhead, policy.dense_tolerance)
      if not chrome and not total then
        total = geometry.measure(col, rows, policy.compact_chrome, policy.dense_tolerance)
        if total then overhead = policy.compact_chrome end
      end
    end
    if not total then return nil, R.UNSETTLED end
    return geometry.adaptive(preferred, total, col.count, floor, overhead), nil, total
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
  local function mark_manual(index, id, focus, force)
    local col = index.column_of_split[id]
    if not col then return end
    local key = col.ids[1]
    manual[key] = true
    if focus and (suppress_manual_focus or force) then manual_focus[key] = focus end
    -- Use the previous selection even if the drag and click were coalesced.
    if live and selected[key] then
      local fraction = geometry.edited_share(col, selected[key], id)
      if fraction then
        -- At or below an even split the selected pane would no longer expand.
        -- Complementary ratios (e.g. 1 - 2/3) can round above equality.
        preferences[key] = fraction > 1/col.count + 1e-9 and fraction or nil
      end
    end
  end

  local function node_leaves(node, out)
    if node.split then
      node_leaves(node.split.before, out)
      node_leaves(node.split.after, out)
    elseif node.block_id then
      out[#out+1] = node.block_id
    end
  end

  local function leaf_set(node)
    local set, list = {}, {}
    node_leaves(node, list)
    for _, id in ipairs(list) do set[id] = true end
    return set
  end

  local function all_in(node, allowed)
    local leaves = {}
    node_leaves(node, leaves)
    for _, id in ipairs(leaves) do
      if not allowed[id] then return false end
    end
    return true
  end

  -- Whether new_node is old_node plus only new leaves, or old_node minus
  -- only removed leaves, preserving surviving split IDs, directions and order.
  local function structure_compatible(old_node, new_node, added, removed)
    local os, ns = old_node.split, new_node.split
    if not os and not ns then return old_node.block_id == new_node.block_id end
    if not os then
      if not next(added) or next(removed) then return false end
      local leaves = {}
      node_leaves(new_node, leaves)
      local found = false
      for _, id in ipairs(leaves) do
        if id == old_node.block_id then found = true
        elseif not added[id] then return false end
      end
      return found
    end
    if not ns then
      if not next(removed) or next(added) then return false end
      local leaves = {}
      node_leaves(old_node, leaves)
      local found = false
      for _, id in ipairs(leaves) do
        if id == new_node.block_id then found = true
        elseif not removed[id] then return false end
      end
      return found
    end
    if next(added) and next(removed) then return false end
    if os.split_id == ns.split_id then
      if os.direction ~= ns.direction then return false end
      return structure_compatible(os.before, ns.before, added, removed) and
        structure_compatible(os.after, ns.after, added, removed)
    end
    if next(added) and not next(removed) then
      return (structure_compatible(old_node, ns.before, added, removed) and
          all_in(ns.after, added))
        or (structure_compatible(old_node, ns.after, added, removed) and
          all_in(ns.before, added))
    end
    if next(removed) and not next(added) then
      return (structure_compatible(os.before, new_node, added, removed) and
          all_in(os.after, removed))
        or (structure_compatible(os.after, new_node, added, removed) and
          all_in(os.before, removed))
    end
    return false
  end

  local function reconcile(state, released)
    if not original then return end
    local previous = assert(geometry.index(original))
    local old = previous.splits
    -- Fast path: exact ordered topology still matches. Adopt manual ratios
    -- before any membership analysis so unchanged stacks stay linear.
    if geometry.restore(state.root, original, state.focus) then
      -- Track repeated manual edits, even during a pause or before first focus.
      -- old[id] is the live split table in `original` (geometry.index keeps a
      -- reference), so this deliberately adopts the manual ratio as baseline.
      for id, split in pairs(state.index.splits) do
        if not applied[id] and old[id].ratio ~= split.ratio then
          old[id].ratio = split.ratio
          mark_manual(state.index, id, state.focus)
        end
      end
      return
    end
    -- Compare additions/removals against the entire previous and current
    -- layouts; a pane moved from elsewhere is not a new addition.
    local old_blocks, new_blocks = leaf_set(original), leaf_set(state.root)
    local global_added, global_removed = {}, {}
    for block in pairs(new_blocks) do
      if not old_blocks[block] then global_added[block] = true end
    end
    for block in pairs(old_blocks) do
      if not new_blocks[block] then global_removed[block] = true end
    end
    local owned_ids, seen_ids = {}, {}
    for id in pairs(applied) do
      if not seen_ids[id] then seen_ids[id] = true; owned_ids[#owned_ids + 1] = id end
    end
    for id in pairs(released) do
      if not seen_ids[id] then seen_ids[id] = true; owned_ids[#owned_ids + 1] = id end
    end
    for _, id in ipairs(owned_ids) do
      local before, after = previous.splits[id], state.index.splits[id]
      if before and after and previous.column_of_split[id] and state.index.column_of_split[id] then
        local old_node, new_node = {split=before}, {split=after}
        local same = structure_compatible(old_node, new_node, {}, {})
        if not same then
          local old_set, new_set = leaf_set(old_node), leaf_set(new_node)
          local local_added, local_removed, moved = {}, {}, false
          for block in pairs(new_set) do
            if not old_set[block] then
              if global_added[block] then local_added[block] = true else moved = true end
            end
          end
          for block in pairs(old_set) do
            if not new_set[block] then
              if global_removed[block] then local_removed[block] = true else moved = true end
            end
          end
          local compatible = not moved and not (next(local_added) and next(local_removed)) and
            structure_compatible(old_node, new_node, local_added, local_removed)
          if not compatible then
            -- Compare against the last confirmed ratio, not the old baseline.
            local had_claim = applied[id] ~= nil
            local manual_changed = had_claim and applied[id] ~= after.ratio
              or (not had_claim and before.ratio ~= after.ratio)
            released[id] = true
            applied[id] = nil
            mark_manual(state.index, id, manual_changed and state.focus or nil)
          end
        end
      end
    end
    -- Unowned dividers can also be dragged while another column changes
    -- topology. Their sides are unchanged, so adopt the manual ratio and
    -- suppress same-focus expansion exactly as the unchanged-topology path.
    for id, before in pairs(previous.splits) do
      local after = state.index.splits[id]
      if after and not seen_ids[id] and before.ratio ~= after.ratio
          and previous.column_of_split[id] and state.index.column_of_split[id] then
        mark_manual(state.index, id, state.focus)
      end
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
      -- Preserve the old baseline only while ownership survives; a released
      -- divider always adopts the observed ratio (balanced or not).
      local keep = applied[id] ~= nil and old[id] ~= nil
      keep = keep and previous.column_of_split[id] and state.index.column_of_split[id]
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

  local function status_note(text)
    if request_notice then return text..'; '..request_notice end
    if request then return text..'; column request pending' end
    return text
  end

  local function status_code(default)
    if request_notice then return 'request_rejected' end
    if request then return 'request_pending' end
    return default
  end

  local function pause(reason, fatal)
    if fatal or not live then return R.FATAL, reason end
    suspended = true
    publish('Paused', status_note(reason_text(reason)), 'none', status_code(reason))
    return R.SUSPENDED, reason
  end

  -- Observe one fresh, safe view and settle the app binding. Returns a table
  -- with state/app/peer, or nil plus an optional result code and detail.
  local function observe(mode, previous_revision)
    if not session_verified then
      -- The implicit session is the one this detached script attached to;
      -- explicit session_id lookups cannot detect a mismatched attachment.
      local implicit, ierr = rex.session.view{}
      if not implicit then transient(ierr or 'session view unavailable') end
      if implicit.session_id ~= sid then error('listener session mismatch', 0) end
      session_verified = true
    end
    local state, unavailable, fatal = snapshot()
    -- A size callback can read a newer focus before its view notification.
    -- Leave that revision for the normal focus handler.
    if mode == MODE.REFLOW and seen ~= previous_revision then
      seen = previous_revision
      return nil, R.STALE
    end
    if not state then
      if not live and original and not fatal then return nil end
      local result, reason = pause(unavailable, fatal)
      return nil, result, reason
    end
    local recovering = mode == MODE.RESTORE or mode == MODE.RECOVER
    local app, peer, adopt = check_clients(state, recovering)
    if app == false then
      local result, reason = pause(peer, adopt)
      return nil, result, reason
    end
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
      if not same then return nil, R.FATAL, 'relaunch_layout_changed' end
      if adopt then
        app_id, app_peer, adopted = app, peer, true
        checkpoint()
        log('adopted relaunched local app '..app)
      end
    end
    suspended = false
    return {state=state, app=app, peer=peer}
  end

  -- Release claims that no longer match the view and rebase compatible
  -- topology changes onto a new original baseline.
  local function release_and_rebase(state, mode)
    local recovering = mode == MODE.RESTORE or mode == MODE.RECOVER
    local released = {}
    -- Confirmed ownership compares bit for bit in every mode: Rex round-trips
    -- the doubles we write, so any difference is someone else's edit.
    for id, ratio in pairs(applied) do
      local split = state.index.splits[id]
      if not state.index.column_of_split[id] or split.ratio ~= ratio then
        released[id] = true
        applied[id] = nil
        mark_manual(state.index, id, state.focus)
      end
    end
    local before = original
    if live and not recovering then reconcile(state, released) end
    -- A manual release or topology rebase can be the last event before a crash.
    if recorded and (next(released) or original ~= before) then checkpoint() end
    return released
  end

  -- A claimed column request selects or retires one stack. It is consumed
  -- here, after all pause checks; an earlier pause leaves it pending.
  local function consume_toggle(state, toggle)
    request_notice, request_notice_published = nil, false
    if retiring then
      request = nil
      return R.REJECTED, 'column restore in progress'
    end
    request = nil
    local revision, block = toggle:match('^(%d+):(.+)$')
    local focused = state.index.by_id[state.focus]
    if tonumber(revision) ~= seen or block ~= state.focus then
      return R.REJECTED, 'focus or layout changed; retry column toggle'
    end
    if focused.count < 2 then return R.REJECTED, 'focus a vertical stack' end
    local key = focused.ids[1]
    manual_focus[key] = nil
    if columns[key] then retiring = key else columns[key] = true end
  end

  local function original_ratio(id)
    if not original then return nil end
    local index = geometry.index(original)
    local split = index and index.splits[id]
    return split and split.ratio
  end

  -- Revalidate and write one plan serially. Any pause/stale/error stops the
  -- remaining plan rather than replaying it against a newer view.
  local function apply_plan(state, plan, opts)
    if #plan > 0 and not recorded then checkpoint() end
    local expected = seen
    for _, op in ipairs(plan) do
      local current, reason, lost = snapshot()
      if not current then
        local result, detail = pause(reason, lost)
        return nil, result, detail
      end
      if seen ~= expected then
        if opts.adopted_recovery then
          local same = geometry.restore(current.root, original, current.focus) and true
          for id, ratio in pairs(applied) do
            local split = current.index.splits[id]
            if not split or split.ratio ~= ratio then same = false end
          end
          if same then return nil, R.STALE end
          return nil, R.FATAL, 'relaunch_layout_changed'
        end
        -- Release any observed manual changes before retrying; never apply
        -- the stale plan against this newer view.
        local changed_ids = {}
        for id, ratio in pairs(applied) do
          local split = current.index.splits[id]
          if not current.index.column_of_split[id] or not split or split.ratio ~= ratio then
            changed_ids[#changed_ids+1] = id
          end
        end
        if #changed_ids > 0 then
          local same_focus = current.focus == state.focus
          for _, id in ipairs(changed_ids) do
            local split = current.index.splits[id]
            local at_baseline = split and split.ratio == original_ratio(id)
            applied[id] = nil
            mark_manual(current.index, id, same_focus and current.focus or nil,
              same_focus and at_baseline)
          end
          if recorded then checkpoint() end
        end
        if opts.reflow then seen = expected end
        return nil, R.STALE
      end
      local client, problem, replaced = check_clients(current, false)
      if client == false then
        local result, detail = pause(problem, replaced)
        return nil, result, detail
      end
      if current.owner ~= state.owner or current.focus ~= state.focus then
        return nil, R.STALE
      end
      -- op.previous was copied from a live snapshot, not computed or decoded.
      -- Any difference means someone else moved the divider: release the
      -- claim we observed and discard, never replay.
      -- Also confirm the split is still a stack divider, not a structural bar.
      local split = current.index.splits[op.split_id]
      if not split or split.direction ~= 'vertical'
          or not current.index.column_of_split[op.split_id] then
        return nil, R.STALE
      end
      if split.ratio ~= op.previous then
        if opts.adopted_recovery then return nil, R.FATAL, 'relaunch_layout_changed' end
        if applied[op.split_id] then
          applied[op.split_id] = nil
          mark_manual(current.index, op.split_id, current.focus,
            split.ratio == original_ratio(op.split_id))
          if recorded then checkpoint() end
        end
        return nil, R.STALE
      end
      if not opts.reflow then selected[opts.key] = nil end
      local result, rerr = rex.session.resize_pane{session_id=sid, direction=op.direction,
        before_block_id=op.before_block_id, after_block_id=op.after_block_id, ratio=op.ratio}
      if not result then transient(rerr or 'resize unavailable') end
      -- A stale/no-op reply cannot establish ownership of the requested ratio.
      if result.revision ~= expected + 1 then return nil, R.STALE end
      if opts.disable or opts.removing then
        applied[op.split_id] = nil
      else
        applied[op.split_id] = op.ratio
      end
      writes = writes + 1
      checkpoint()
      log(string.format('%s %.8f revision=%s cpu_ms=%.3f', (opts.disable or opts.removing) and 'restore' or 'resize',
        op.ratio, result.revision, (os.clock()-opts.cpu_start)*1000))
      expected = result.revision
      seen = expected
    end
    return true
  end

  local function update(mode, reflow)
    local disable = mode == MODE.DISABLE or mode == MODE.RESTORE or mode == MODE.RECOVER
    local recovering = mode == MODE.RESTORE or mode == MODE.RECOVER
    -- Consume a claimed column request only when it reaches the toggle block.
    -- Pauses before that keep it pending, revalidated against a fresh view.
    local toggle = mode == MODE.FOCUS and request or nil
    if dirty then checkpoint() end
    -- os.clock is process CPU time; logs label it cpu_ms, not wall latency.
    local start, previous_revision = os.clock(), seen
    local observed, result, detail = observe(mode, previous_revision)
    if not observed then
      if result then return result, detail end
      return nil
    end
    local state = observed.state
    local app, peer = observed.app, observed.peer
    local previous_focus = last_focus
    if previous_focus and previous_focus ~= state.focus and request_notice_published then
      request_notice, request_notice_published = nil, false
    end
    last_focus = state.focus
    suppress_manual_focus = previous_focus == nil or previous_focus == state.focus
    for key, focus in pairs(manual_focus) do
      if state.focus ~= focus then manual_focus[key] = nil end
    end
    if disable and not original then return nil end
    if recovering and not geometry.restore(state.root, original, state.focus) then
      return R.FATAL, 'topology_changed'
    end
    release_and_rebase(state, mode)
    if toggle then
      local rejected, why = consume_toggle(state, toggle)
      if rejected then return rejected, why end
    end
    if columns and not next(columns) then return R.EMPTY, 'selected stack changed' end
    if reflow and retiring then return nil end
    local removing = not disable and retiring and state.index.by_id[retiring]
    local target = removing and retiring or (reflow and selected[reflow] or state.focus)
    local col = state.index.by_id[target]
    local key = col.ids[1]
    if columns and not disable and not columns[key] then return nil end
    if reflow then
      if not selected[reflow] or key ~= reflow or manual[key] or not heights[key] then return nil end
    elseif not disable and not removing then
      if selected[key] == target then return nil end
      if manual_focus[key] == target then
        selected[key], heights[key] = nil, nil
        return nil
      end
    end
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
      if reflow and (not total or math.abs(total - heights[key]) <= policy.reflow_delta) then return nil end
      plan = assert(geometry.plan(col.root, target, wanted))
      measured = total
    end
    local ok, apply_result, apply_detail = apply_plan(state, plan, {
      disable=disable, removing=removing, reflow=reflow, key=key, cpu_start=start,
      adopted_recovery=from_journal and adopted})
    if not ok then return apply_result, apply_detail end
    if disable then
      -- At this verified snapshot every remaining claim was already at
      -- baseline. Errors, pauses and stale replies returned before here.
      applied = {}
      return nil
    end
    if removing then
      -- Also release already-satisfied claims (no restore op required).
      for id, column in pairs(state.index.column_of_split) do
        if column == removing then applied[id] = nil end
      end
      selected[key], heights[key], manual[key], preferences[key] = nil, nil, nil, nil
      columns[key], retiring = nil, nil
      if recorded then checkpoint() end
      if not next(columns) then return R.EMPTY, 'last column disabled' end
      -- A restore retry may have consumed another selected stack's focus.
      if state.index.by_id[state.focus] ~= removing then return R.REFOCUS end
      return nil
    end
    selected[key], heights[key], manual[key] = target, measured, nil
  end

  local function finish(code, reason, restore_plan, category, status_code)
    if stopped then return end
    stopped = true
    request_notice, request_notice_published = nil, false
    if request then reason = reason..'; column request discarded' end
    reason = reason_text(reason)
    if restore_plan and original and next(applied) then
      local ok, result, detail = pcall(update, MODE.RESTORE)
      if ok and result == R.STALE then ok, result, detail = pcall(update, MODE.RESTORE) end
      if not ok or result then
        reason = reason..'; restore skipped: '..reason_text(error_text(detail or result))
      end
    end
    if recorded and not next(applied) and not from_journal then
      local removed, why = os.remove(args.journal)
      if not removed then
        code, reason, category, status_code = 1, 'recovery pending: '..tostring(why), 'stopped', 'recovery_pending'
      end
    end
    local saved, err = pcall(publish, 'Stopped', reason,
      category or (code == 0 and 'disabled' or 'stopped'),
      status_code or (code == 0 and 'disabled' or 'error'))
    if not saved then log('status failed: '..error_text(err)) end
    log(string.format('stop events=%d reads=%d writes=%d reason=%s', events, reads, writes, reason))
    rex.stop(code)
  end

  -- Recovery is a one-shot operation. Do not register the normal handlers
  -- or allow an unsafe/malformed journal to fall through into a fresh enable.
  if from_journal then
    rex.after(.001, function()
      local ok, err = pcall(function()
        local saved = journal.load(args, rex)
        original, layer_id, app_id, app_peer = saved.original, saved.layer, saved.app, saved.peer
        adopted = saved.adopted == true
        applied = saved.applied
        local result, why = update(MODE.RECOVER)
        if result == R.STALE then result, why = update(MODE.RECOVER) end
        if result then error(why or result, 0) end
        local removed, rerr = os.remove(args.journal)
        if not removed then
          error({transient=true, kind='storage',
            message='could not remove recovery record: '..tostring(rerr)}, 0)
        end
      end)
      if ok then finish(0, 'recovered '..writes..' confirmed dividers; kept other ratios')
      else
        local reason = error_text(err)
        local keep = ' To discard the saved layout, choose Parfocal: Status → Keep current layout, then Toggle Accordion again.'
        -- Recovery failure table: one place owns category, code and wording.
        -- Transient states stay retryable; structural mismatches stay blocked.
        local failures = {
          shared_session = {category='retryable', code='shared_session',
            detail='another app client is still listed for this session. Wait about a minute for a relaunched app to drop its old client, then toggle again from this tab.'},
          shared_session_active = {category='retryable', code='shared_session_active',
            detail='another Rex app is still connected to this session. End sharing there, then toggle again from this tab.'},
          shared_other_client = {category='retryable', code='shared_other_client',
            detail='another client is still listed for this session. Close or disconnect it, then toggle again from this tab.'},
          old_app_listed = {category='retryable', code='old_app_listed',
            detail='the old Rex app client is still listed for this session. Wait about a minute for it to drop, then toggle again from this tab.'},
          old_app_connected = {category='retryable', code='old_app_connected',
            detail='the old Rex app client is still connected for this session. Disconnect it or quit that app, then toggle again from this tab.'},
          adopted_app_not_ready = {category='retryable', code='adopted_app_not_ready',
            detail='the relaunched Rex app is not connected or does not own every pane. Toggle again once it settles.'},
          waiting_for_local_owner = {category='retryable', code='waiting_for_local_owner',
            detail='no local Rex app owns this tab yet. Toggle again once it settles.'},
          lost_client = {category='retryable', code='lost_client',
            detail='the Rex app connection is temporarily lost. Wait for it to reconnect, then toggle again from this tab.'},
          client_list_unavailable = {category='retryable', code='client_list_unavailable',
            detail='could not check the Rex client list. Toggle again once the server responds.'},
          zoomed_pane = {category='retryable', code='zoomed_pane',
            detail='the pane is zoomed. Unzoom it, then toggle again from this tab.'},
          inactive_tab = {category='retryable', code='inactive_tab',
            detail='this tab is not active. Open it, then toggle again from this tab.'},
          floating_visible = {category='retryable', code='floating_visible',
            detail='a floating layer is visible. Hide floating layers, then toggle again from this tab.'},
          focus_outside_layout = {category='retryable', code='focus_outside_layout',
            detail='focus is outside the tiled layout. Focus a pane, then toggle again from this tab.'},
          multiple_tiled_layers = {category='retryable', code='multiple_tiled_layers',
            detail='this tab has more than one tiled layer. Close or merge extra tiled layers, then toggle again from this tab.'},
          no_tiled_layer = {category='retryable', code='no_tiled_layer',
            detail='this tab has no tiled layer. Open a tiled layout, then toggle again from this tab.'},
          mixed_owners = {category='retryable', code='mixed_owners',
            detail='terminals in this tab have different owners. Wait for ownership to settle, then toggle again from this tab.'},
          stale = {category='retryable', code='stale_retry',
            detail='the layout changed while recovery was checking it. Wait for the layout to settle, then toggle again from this tab.'},
          relaunch_layout_changed = {category='blocked', code='layout_changed', keep=true,
            detail='the saved layout and confirmed ratios no longer match.'},
          unsupported_layer = {category='blocked', code='unsupported_layer', keep=true,
            detail='this tab contains an unsupported layer type.'},
          unsupported_layout = {category='blocked', code='unsupported_layout', keep=true,
            detail='the layout is outside the supported stack arrangement.'},
          incomplete_blocks = {category='retryable', code='incomplete_blocks',
            detail='the block records are incomplete. Wait for the view to settle, then toggle again from this tab.'},
          incomplete_layer = {category='retryable', code='incomplete_layer',
            detail='the layer identity is missing. Wait for the view to settle, then toggle again from this tab.'},
          non_terminal = {category='blocked', code='non_terminal', keep=true,
            detail='the tab contains a non-terminal block.'},
          window_gone = {category='blocked', code='window_gone', keep=true,
            detail='the target window is gone.'},
          layer_changed = {category='blocked', code='layer_changed', keep=true,
            detail='the tiled layer changed.'},
          topology_changed = {category='blocked', code='topology_changed', keep=true,
            detail='the saved topology no longer matches.'},
        }
        local meta_category, code, detail, keep_suffix
        if is_transient(err) and err.kind == 'storage' then
          meta_category, code = 'retryable', 'storage_error'
          local lower = reason:lower()
          if lower:find('no such file', 1, true) or lower:find('not found', 1, true) then
            detail = 'the recovery record is no longer present. Toggle again from this tab.'
          else
            detail = clip_utf8(reason, 150)
              ..'. Fix disk permissions or free space, then toggle again from this tab.'
          end
        elseif is_transient(err) then
          meta_category, code = 'retryable', 'transient_error'
          detail = 'a temporary Rex API error occurred ('..clip_utf8(reason, 120)
            ..'). Toggle again once the server responds.'
        elseif reason == 'client_changed' then
          meta_category = 'blocked'
          code = app_peer and 'different_app' or 'legacy_app'
          detail = app_peer and 'a different Rex app is connected.'
            or 'a different Rex app is connected, and this record predates app-relaunch recovery.'
          keep_suffix = keep
        elseif failures[reason] then
          local entry = failures[reason]
          meta_category, code, detail = entry.category, entry.code, entry.detail
          if entry.keep then keep_suffix = keep end
        else
          meta_category, code = 'blocked', 'unexpected'
          detail = clip_utf8(reason, 160)..'.'
          keep_suffix = keep
        end
        finish(1, 'recovery '..meta_category..': last observed: '..detail..(keep_suffix or ''),
          false, meta_category, code)
      end
    end)
    return
  end

  -- Include event and timer code in the failure boundary, not just layout work.
  local function guarded(fn)
    return function(...)
      if stopped then return end
      local ok, err = pcall(fn, ...)
      if not ok then finish(1, error_text(err), true) end
    end
  end
  local function after(wait, fn) return rex.after(wait, guarded(fn)) end
  local function on(name, fn) rex.on(name, guarded(fn)) end

  -- Scheduler state:
  --   pending        one debounce/retry timer; cancellation replaces it.
  --   retries        consecutive stale/unsettled transient attempts (<= policy.retries/size_retries).
  --   reflow_due     a size/frame notification is waiting for a fresh view or retry.
  --   waiting_for_focus  initial sizing exhausted; focus pause until next focus/view.
  --   retrying_reflow    a retry belongs to a reflow batch, not focus work.
  --   suspended      view/owner paused; size events resume via recheck or status_note.
  local retries, retrying_reflow = 0, false
  local reflow_due, reflow_columns, waiting_for_focus
  local function publish_active(detail)
    local notice = detail or request_notice
    local text = active()
    local code = 'active'
    if request then notice = notice or 'column request pending'; code = 'request_pending' end
    if request_notice then code = 'request_rejected'; request_notice_published = true end
    if notice then text = text..'; '..notice end
    publish('Active', text, 'none', code)
  end
  local function run(disable, reflow, in_batch)
    if not disable and reflow and request then
      -- A pending column request revalidates before unrelated reflow work.
      local first = run(false)
      if stopped or first then return first end
    end
    local ok, result, detail = pcall(update, disable and MODE.DISABLE or (reflow and MODE.REFLOW or MODE.FOCUS), reflow)
    if disable then
      if ok and result == R.STALE then ok, result, detail = pcall(update, MODE.DISABLE) end
      if not ok or result == R.FATAL or result == R.STALE then
        return finish(1, error_text(detail or result), true)
      end
      return finish(0, detail and ('restore skipped: '..reason_text(detail)) or 'disabled')
    end
    -- Only expected API/disk failures retry. A programming error stops at once.
    if not ok then
      if not is_transient(result) then return finish(1, error_text(result), true) end
      detail = error_text(result)
    end
    if ok and result == R.FATAL then return finish(1, detail, true) end
    if result == R.EMPTY then return finish(0, detail) end
    if columns and not next(columns) and not request then
      return finish(1, detail or tostring(result))
    end
    if result == R.REFOCUS then return run(false) end
    if result == R.REJECTED then
      -- The rejected request may have read a newer focus ahead of its event.
      -- Re-evaluate that focus, never the stale toggle, and keep the
      -- rejection detail through any unrelated API retries.
      request_notice, request_notice_published = detail, false
      return run(false)
    end
    if not ok or result == R.STALE or result == R.UNSETTLED then
      -- A newer view owns focus work. Don't consume it with a size retry.
      if reflow and ok then
        if not in_batch and result == R.UNSETTLED then
          -- A retry can return an invalid measurement instead of an API
          -- error. Finish the other stacks, retaining the size pause.
          return reflow_columns(waiting_for_focus, reflow)
        end
        -- Leave a frame change pending for the matching view notification.
        reflow_due = result == R.STALE
        return result
      end
      retries = retries + 1
      if retries <= (ok and result == R.UNSETTLED and policy.size_retries or policy.retries) then
        local wait = (ok and result == R.UNSETTLED) and math.min(policy.max_size_delay,
          policy.size_delay * 2^(retries-1)) or policy.retry_delay
        -- A retry of one stack does not complete the rest of its batch.
        if reflow then reflow_due = true end
        retrying_reflow = reflow ~= nil
        pending = after(wait, function()
          pending, retrying_reflow = nil, false
          run(false, reflow)
        end)
        return R.RETRY
      end
      retries = 0
      if ok and result == R.UNSETTLED then
        waiting_for_focus = true
        publish('Paused', status_note('inconsistent terminal sizes'), 'none', status_code('inconsistent_sizes'))
        log('skip inconsistent terminal sizes')
        -- The failed focus work doesn't own a queued frame notification.
        -- Reflow visited stacks with a fresh view, keeping the focus pause.
        if reflow_due then reflow_columns(true) end
        return result
      end
      return finish(1, detail or 'unstable layout', true)
    end
    retries = 0
    if not reflow then waiting_for_focus = false end
    if reflow_due and not result then return reflow_columns(waiting_for_focus) end
    if result == R.SUSPENDED and reflow then reflow_due = true end
    if result and result ~= R.SUSPENDED then reflow_due = false end
    if not result and not in_batch then publish_active() end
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
      if result == R.UNSETTLED then unsettled = true
      elseif result then return result end
    end
    if focus_unsettled then
      if request_notice or request then
        publish('Paused', status_note('inconsistent terminal sizes'), 'none',
          status_code('inconsistent_sizes'))
      end
      return
    end
    if unsettled then
      publish('Paused', status_note('waiting for terminal sizes'), 'none', status_code('waiting_sizes'))
    else
      publish_active()
    end
  end
  if live then
    on('terminal.size_changed', function(ctx)
      if stopped or ctx.session_id ~= sid then return end
      if resize_timer then resize_timer:cancel() end
      resize_timer = after(policy.reflow_delay, function()
        resize_timer = nil
        -- Remember only the notification, never a plan or a snapshot.
        if pending then reflow_due = true; return end
        if request then reflow_due = true; return run(false) end
        if not original or suspended or (columns and not next(selected)) then
          reflow_due = true
          return run(false)
        end
        if waiting_for_focus then
          reflow_due = true
          return run(false)
        end
        reflow_columns()
      end)
    end)
    local function recheck(ctx)
      if stopped or ctx.session_id ~= sid or pending then return end
      run(false)
    end
    on('block_owner_changed', recheck)
    on('client_connection_changed', recheck)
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
      if not live or (retries > 0 and not retrying_reflow) then return end
      retries, retrying_reflow = 0, false
      pending:cancel()
      pending = nil
    end
    if delay == 0 then run(false); return end
    queued = queued + 1
    local quiet = live and queued >= policy.burst_count and math.max(delay, policy.burst_delay) or delay
    pending = after(quiet, function() pending = nil; queued = 0; run(false) end)
  end)
  if seconds then after(seconds, function() run(true) end) end
  local function control()
    if not args.control then return end
    -- Claim the stop marker atomically before running. A sender that gives up
    -- after its wake failure can unlink only what is still unclaimed.
    local stop_claimed = args.control..'.claimed'
    local renamed, rename_err = os.rename(args.control, stop_claimed)
    if renamed then
      os.remove(stop_claimed)
      run(true)
      return true
    elseif rename_err then
      local msg = tostring(rename_err):lower()
      -- ENOTDIR means the configured control parent is intentionally absent.
      if not msg:find('no such file', 1, true) and not msg:find('not a directory', 1, true) then
        error('could not claim stop marker: '..tostring(rename_err), 0)
      end
    end
    if columns and not request then
      local path = args.control..'.column'
      -- Claim before reading: a timed-out sender may withdraw its request
      -- and a later invocation can publish another under the same name.
      local claimed = path..'.claimed'
      if os.rename(path, claimed) then
        local file = assert(io.open(claimed, 'r'))
        request = assert(file:read())
        request_notice, request_notice_published = nil, false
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
