-- Deterministic events and cancellable timers for offline controller tests.
-- Timers run on a virtual clock in due-time order (creation order on ties).
return function(fake)
  local handlers, timers, sequence, now = {}, {}, 0, 0
  function fake.on(name, fn) handlers[name] = fn end
  function fake.after(wait, fn)
    sequence = sequence + 1
    local timer = {due=now+(tonumber(wait) or 0), seq=sequence, fn=fn,
      cancel=function(self) self.cancelled=true end}
    timers[#timers+1] = timer
    return timer
  end
  local function start() require('parfocal.controller')(fake) end
  local function emit(name, event)
    handlers[name]({session_id=fake.args.sid},event or {})
  end
  local function drain()
    for _=1,500 do
      local pick, keep = nil, {}
      for _, timer in ipairs(timers) do
        if not timer.cancelled then
          keep[#keep+1] = timer
          if not pick or timer.due < pick.due or
              (timer.due == pick.due and timer.seq < pick.seq) then
            pick = timer
          end
        end
      end
      timers = keep
      if not pick then return end
      for i, timer in ipairs(timers) do
        if timer == pick then table.remove(timers, i); break end
      end
      now = pick.due
      pick.fn()
    end
    error('controller did not settle')
  end
  return start, emit, drain
end
