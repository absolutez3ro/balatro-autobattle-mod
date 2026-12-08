package.path = './?.lua;./?/init.lua;' .. package.path
local T = require('tests.support')

for _, name in ipairs({'test_evaluator', 'test_strategies', 'test_runner', 'test_adapter', 'test_init'}) do
    require('tests.' .. name)
end

print(string.format('Tests: %d passed, %d failed', T.passed, T.failed))
assert(T.failed == 0, 'Test suite failed')
