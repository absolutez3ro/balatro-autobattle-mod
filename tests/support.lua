local planner = require('autobattle.planner')
local M = {passed = 0, failed = 0}

function M.test(name, fn)
    local ok, err = xpcall(fn, debug.traceback)
    if ok then
        M.passed = M.passed + 1
    else
        M.failed = M.failed + 1
        print('FAIL ' .. name .. '\n' .. err)
    end
end

function M.equal(actual, expected)
    assert(actual == expected, 'Expected ' .. tostring(expected) .. ', got ' .. tostring(actual))
end

function M.plan(snapshot, strategy)
    local job = planner.create(snapshot, strategy or 'best_hand')
    for _ = 1, 2000 do
        local decision, done = planner.step(job, function() return 0 end, 1, 31)
        if done then return decision end
    end
    error('Search did not terminate')
end

return M
