-- One record per session/window, serialized by the inherited toggle guard.
local geometry = require('parfocal.geometry')
local M = {}

local function read(path)
  local file = assert(io.open(path, 'r'))
  local data = file:read('*a')
  file:close()
  return assert(rex.json.decode(data))
end

function M.load(args)
  local record = read(args.journal)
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
  local tmp = path..'.tmp'
  local file = assert(io.open(tmp,'w'))
  local written, err = file:write(json)
  assert(file:close())
  assert(written,err)
  assert(os.rename(tmp,path))
end

return M
