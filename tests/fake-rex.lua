-- Deterministic events and cancellable timers for offline controller tests.
return function(fake)
  local handlers, timers = {}, {}
  function fake.on(name, fn) handlers[name] = fn end
  function fake.after(_, fn)
    local timer = {fn=fn, cancel=function(self) self.cancelled=true end}
    timers[#timers+1] = timer
    return timer
  end
  local function start() require('parfocal.controller')(fake) end
  local function emit(name, event)
    handlers[name]({session_id=fake.args.sid},event or {})
  end
  local function drain()
    for _=1,50 do
      local timer = table.remove(timers,1)
      if not timer then return end
      if not timer.cancelled then timer.fn() end
    end
    error('controller did not settle')
  end
  return start, emit, drain
end
