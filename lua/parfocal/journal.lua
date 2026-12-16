-- One record per session/window, serialized by the inherited toggle guard.
local geometry = require('parfocal.geometry')
local M = {}

local function read(path)
  local file = assert(io.open(path, 'r'))
  local data, err = file:read('*a')
  assert(file:close())
  assert(data, err)
  return data
end

function M.load(args)
  local function require_field(ok, message)
    if not ok then error(message, 0) end
  end
  local ok, record = pcall(rex.json.decode, read(args.journal))
  require_field(ok and type(record)=='table', 'invalid recovery JSON')
  require_field(record.version == 1 and record.session == args.sid and record.window == args.wid,
    'journal identity mismatch')
  for _, key in ipairs({'layer','app'}) do
    require_field(type(record[key])=='string' and record[key]~='', 'missing or empty '..key..' binding')
  end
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

function M.save(args, original, layer, app, applied, peer, adopted)
  local path = args.journal
  local json = assert(rex.json.encode{version=1, session=args.sid, window=args.wid,
    generation=assert(args.generation), original=original, layer=layer, app=app, peer=peer,
    adopted=adopted or nil, applied=applied})
  M.replace(path, json)
end

-- Keep the previous complete record on any failure, including a short write
-- reported as successful by the stream. Both paths are under the tab guard.
function M.replace(path, data)
  local tmp = path..'.tmp'
  local file = assert(io.open(tmp,'w'))
  local written, err = file:write(data)
  assert(file:close())
  assert(written,err)
  assert(read(tmp) == data, 'incomplete write: '..tmp)
  assert(os.rename(tmp,path))
end

return M
