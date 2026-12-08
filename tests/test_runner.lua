local F = require('tests.fixtures')
local T = require('tests.support')
local Runner = require('autobattle.runner')
local test, equal = T.test, T.equal

local function started(snapshot)
    local adapter = F.adapter(snapshot or F.flush_draw())
    local runner = Runner.new(adapter, function() return 0 end)
    assert(runner:start(), 'Runner did not start')
    return runner, adapter
end

local function advance(runner, frames, until_state)
    for _ = 1, frames do
        runner:update(0.1)
        if until_state and runner.state == until_state then return end
    end
end

local function previewing()
    local runner, adapter = started()
    advance(runner, 10, 'PREVIEW')
    equal(runner.state, 'PREVIEW')
    return runner, adapter
end

local function waiting()
    local runner, adapter = started()
    advance(runner, 30, 'WAIT_RESULT')
    equal(runner.state, 'WAIT_RESULT')
    equal(adapter.calls, 1)
    return runner, adapter
end

test('Start is refused without a blind', function()
    local adapter = F.adapter(F.flush_draw())
    local runner = Runner.new(adapter, function() return 0 end)
    adapter.token = nil
    equal(runner:start(), false)
    equal(runner.enabled, false)
    adapter.token, adapter.ended_value = 'run:1', true
    equal(runner:start(), false)
    equal(runner.state, 'OFF')
end)

test('Hand must be stable before planning', function()
    local runner, adapter = started()
    runner:update(0.1)
    equal(runner.state, 'WAIT_READY')
    adapter.data = F.flush_draw()
    adapter.data.revision = 'changed'
    runner:update(0.1)
    equal(runner.state, 'WAIT_READY')
    advance(runner, 5, 'PREVIEW')
    equal(runner.state, 'PREVIEW')
end)

test('Preview shows the planned cards', function()
    local runner, adapter = previewing()
    equal(adapter.previews, 1)
    equal(adapter.previewed, runner.decision)
    equal(adapter.calls, 0)
end)

test('Only one action while old state persists', function()
    local runner, adapter = waiting()
    advance(runner, 40)
    equal(adapter.calls, 1)
end)

test('Busy is set before callback', function()
    local runner, adapter = started()
    adapter.on_execute = function() equal(runner.state, 'WAIT_RESULT') end
    advance(runner, 15)
    equal(adapter.calls, 1)
end)

test('Accepted action keeps the selection', function()
    local _, adapter = waiting()
    equal(adapter.clears, 0)
end)

test('Fast completion without observed intermediate state', function()
    local runner, adapter = waiting()
    adapter.counts.hands = 1
    runner:update(0.1)
    equal(runner.state, 'WAIT_READY')
end)

test('Discard counter confirms the result', function()
    local runner, adapter = waiting()
    adapter.counts.discards = 1
    runner:update(0.1)
    equal(runner.state, 'WAIT_READY')
end)

test('Counter alone does not permit action during animation', function()
    local runner, adapter = waiting()
    adapter.counts.hands = 1
    adapter.ready_value = false
    advance(runner, 15)
    equal(adapter.calls, 1)
    equal(runner.state, 'WAIT_RESULT')
end)

test('Next action follows a confirmed result', function()
    local runner, adapter = waiting()
    adapter.counts.hands = 1
    advance(runner, 30, 'WAIT_RESULT')
    equal(adapter.calls, 2)
end)

test('Stop cancels future actions', function()
    local runner, adapter = waiting()
    runner:stop()
    adapter.counts.hands = 1
    advance(runner, 20)
    equal(adapter.calls, 1)
    equal(runner.state, 'OFF')
end)

test('Stop during preview clears the selection', function()
    local runner, adapter = previewing()
    runner:stop()
    equal(adapter.clears, 1)
    equal(runner.decision, nil)
    advance(runner, 20)
    equal(adapter.calls, 0)
end)

test('Pause during preview clears the selection', function()
    local runner, adapter = previewing()
    runner:pause('Manual input')
    equal(runner.state, 'PAUSED')
    equal(adapter.clears, 1)
    equal(runner.enabled, false)
end)

test('Changed run cancels controller', function()
    local runner, adapter = waiting()
    adapter.token = 'new'
    runner:update(0.1)
    equal(runner.state, 'OFF')
end)

test('Blind end stops controller', function()
    local runner, adapter = waiting()
    adapter.ended_value = true
    runner:update(0.1)
    equal(runner.state, 'OFF')
    equal(runner.enabled, false)
end)

test('Menu does not consume action timeout', function()
    local runner, adapter = waiting()
    adapter.suspended_value = true
    advance(runner, 150)
    equal(runner.state, 'WAIT_RESULT')
    equal(adapter.calls, 1)
end)

test('Menu cancels an unsent plan', function()
    local runner, adapter = previewing()
    adapter.suspended_value = true
    runner:update(0.1)
    equal(runner.state, 'WAIT_READY')
    equal(adapter.clears, 1)
    advance(runner, 20)
    equal(adapter.calls, 0)
    adapter.suspended_value = false
    advance(runner, 20, 'WAIT_RESULT')
    equal(adapter.calls, 1)
end)

test('Timeout pauses without retry', function()
    local runner, adapter = waiting()
    advance(runner, 120)
    equal(runner.state, 'PAUSED')
    equal(adapter.calls, 1)
end)

test('Long animations do not trigger the idle timeout', function()
    local runner, adapter = waiting()
    adapter.ready_value = false
    advance(runner, 600)
    equal(runner.state, 'WAIT_RESULT')
    equal(adapter.calls, 1)
    adapter.ready_value = true
    adapter.counts.hands = adapter.counts.hands + 1
    runner:update(0.1)
    equal(runner.state, 'WAIT_READY')
end)

test('Change strategy cancels preview', function()
    local runner, adapter = previewing()
    runner:set_strategy('build_flush')
    equal(runner.state, 'WAIT_READY')
    equal(adapter.clears, 1)
    advance(runner, 20)
    equal(adapter.last.kind, 'discard')
    equal(adapter.calls, 1)
end)

test('Strategy change waits for the running action', function()
    local runner, adapter = waiting()
    runner:set_strategy('build_flush')
    equal(runner.state, 'WAIT_RESULT')
    adapter.counts.hands = 1
    advance(runner, 30, 'WAIT_RESULT')
    equal(adapter.calls, 2)
    equal(adapter.last.kind, 'discard')
end)

test('Stale plan never sent', function()
    local runner, adapter = previewing()
    adapter.data = F.flush_draw()
    adapter.data.revision = 'new'
    runner:update(0.1)
    equal(adapter.calls, 0)
    equal(runner.state, 'WAIT_READY')
    equal(adapter.clears, 1)
end)

test('Stale answer from the adapter leads to a new plan', function()
    local runner, adapter = started()
    adapter.result = 'stale'
    advance(runner, 10, 'PREVIEW')
    advance(runner, 5, 'WAIT_READY')
    equal(adapter.calls, 1)
    equal(runner.state, 'WAIT_READY')
    equal(runner.enabled, true)
    adapter.result = nil
    advance(runner, 30, 'WAIT_RESULT')
    equal(adapter.calls, 2)
end)

test('Rejected action pauses with the reason', function()
    local runner, adapter = started()
    adapter.result = 'rejected'
    advance(runner, 30)
    equal(adapter.calls, 1)
    equal(runner.state, 'PAUSED')
    equal(runner.reason, 'Rejected by fixture')
end)

test('Pause decision is not sent', function()
    local snapshot = F.flush_draw()
    snapshot.hand[1] = {id = snapshot.hand[1].id, visible = false}
    local runner, adapter = started(snapshot)
    advance(runner, 20)
    equal(runner.state, 'PAUSED')
    equal(adapter.calls, 0)
    equal(adapter.previews, 0)
end)

test('Failure switches to the error state', function()
    local runner, adapter = previewing()
    runner:fail('boom')
    equal(runner.state, 'ERROR')
    equal(runner.enabled, false)
    equal(adapter.clears, 0)
    advance(runner, 20)
    equal(adapter.calls, 0)
end)

test('Log keeps strategy, cards, estimate and result', function()
    local adapter, lines = F.adapter(F.flush_draw()), {}
    local runner = Runner.new(adapter, function() return 0 end, function(event, detail)
        lines[#lines + 1] = event .. ' ' .. tostring(detail)
    end)
    runner:start()
    advance(runner, 30, 'WAIT_RESULT')
    equal(lines[1], 'start best_hand')
    local ids = table.concat(adapter.last.card_ids, ',')
    equal(lines[2], 'plan best_hand play [' .. ids .. '] ~60 Pair: best base estimate')
    equal(lines[3], 'sent play')
end)
