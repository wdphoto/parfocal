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
  local record = assert(rex.json.decode(read(args.journal)))
  assert(record.version == 1 and record.session == args.sid and record.window == args.wid,
    'journal identity mismatch')
  assert(type(record.layer)=='string' and type(record.app)=='string', 'missing journal binding')
  local index = assert(geometry.index(record.original))
  for id, ratio in pairs(record.applied) do
    assert(index.column_of_split[id] and type(ratio)=='number' and ratio>0 and ratio<1,
      'invalid journal divider')
  end
  return record
end

function M.save(args, original, layer, app, applied)
  local path = args.journal
  local json = assert(rex.json.encode{version=1, session=args.sid, window=args.wid,
    generation=assert(args.generation), original=original, layer=layer, app=app, applied=applied})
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
