-- Tab-scoped production runner and timed discovery demos.
assert(rex.args.discover == true, 'strict fixtures use tests/fixture.lua')
require('parfocal.controller')(rex)
