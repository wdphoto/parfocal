-- One record per session/window, serialized by the inherited toggle guard.
local geometry = require('parfocal.geometry')
local M = {}

local function codec(runtime)
  if type(runtime) ~= 'table' then error('journal requires a Rex runtime or JSON codec', 0) end
  local json = runtime.json or runtime
  if type(json) ~= 'table' or type(json.decode) ~= 'function' or type(json.encode) ~= 'function' then
    error('invalid journal JSON codec', 0)
  end
  return json
end

local function storage_error(message)
  error({transient=true, kind='storage', message=message}, 0)
end

local function read(path)
  local file, open_err = io.open(path, 'r')
  if not file then
    storage_error('could not read recovery record: '..tostring(open_err))
  end
  local data, err = file:read('*a')
  local closed, close_err = file:close()
  if not data then
    storage_error('could not read recovery record: '..tostring(err))
  end
  if not closed then
    storage_error('could not close recovery record: '..tostring(close_err))
  end
  return data
end

function M.load(args, runtime)
  local function require_field(ok, message)
    if not ok then error(message, 0) end
  end
  local ok, record = pcall(codec(runtime).decode, read(args.journal))
  require_field(ok and type(record)=='table', 'invalid recovery JSON')
  require_field(record.version == 1 and record.session == args.sid and record.window == args.wid,
    'journal identity mismatch')
  require_field(type(record.generation) == 'string' and record.generation ~= '',
    'missing or empty journal generation')
  for _, key in ipairs({'layer','app'}) do
    require_field(type(record[key])=='string' and record[key]~='', 'missing or empty '..key..' binding')
  end
  require_field(record.app:match('^client:[%w%-]+$') ~= nil, 'invalid app binding')
  local index = geometry.index(record.original)
  require_field(index, 'invalid original layout or divider ratio')
  -- Records before 0.0.12 have no peer. They recover only with the same app.
  local peer = record.peer
  require_field(peer == nil or (type(peer)=='table' and type(peer.kind)=='string'
    and type(peer.transport)=='string' and (peer.uid == nil or type(peer.uid)=='number')
    and (peer.platform == nil or type(peer.platform)=='string')), 'invalid app peer')
  require_field(record.adopted == nil or (record.adopted == true and peer ~= nil),
    'invalid adopted binding')
  require_field(type(record.applied)=='table', 'missing or invalid applied divider map')
  for id, ratio in pairs(record.applied) do
    require_field(index.column_of_split[id], 'unknown applied divider')
    require_field(type(ratio)=='number' and ratio>0 and ratio<1, 'invalid applied divider ratio')
  end
  return record
end

function M.save(args, original, layer, app, applied, peer, adopted, runtime)
  local path = args.journal
  local json = assert(codec(runtime).encode{version=1, session=args.sid, window=args.wid,
    generation=assert(args.generation), original=original, layer=layer, app=app, peer=peer,
    adopted=adopted or nil, applied=applied})
  M.replace(path, json)
end

-- Keep the previous complete record on any failure, including a short write
-- reported as successful by the stream. Both paths are under the tab guard.
-- Lua has no fsync: this survives process crashes, not power loss. Loading a
-- damaged record fails closed and asks the user to Keep the current layout.
function M.replace(path, data, label)
  label = label or 'recovery record'
  local tmp = path..'.tmp'
  local file, open_err = io.open(tmp,'w')
  if not file then
    storage_error('could not write '..label..': '..tostring(open_err))
  end
  local written, write_err = file:write(data)
  local closed, close_err = file:close()
  if not written then
    storage_error('could not write '..label..': '..tostring(write_err))
  end
  if not closed then
    storage_error('could not write '..label..': '..tostring(close_err))
  end
  if read(tmp) ~= data then
    storage_error('could not write '..label..': incomplete write: '..tmp)
  end
  local renamed, rename_err = os.rename(tmp, path)
  if not renamed then
    storage_error('could not write '..label..': '..tostring(rename_err))
  end
end

return M
