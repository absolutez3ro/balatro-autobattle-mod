local F = require('tests.fixtures')
local T = require('tests.support')
local test, equal, plan = T.test, T.equal, T.plan

local function fake_graphics(calls, width, height)
    local font = {getHeight = function() return 15 end}
    local graphics = {
        getWidth = function() return width end,
        getHeight = function() return height end,
        newFont = function() return font end,
        getFont = function() return font end,
    }
    return setmetatable(graphics, {__index = function(_, name)
        return function(...) calls[#calls + 1] = {name, ...} end
    end})
end

local function installed(width, height)
    G = F.game(F.flush_draw())
    local forwarded = {update = 0, draw = 0, press = 0, release = 0, key = 0, run = 0, graphics = {}}
    Game = {
        update = function() forwarded.update = forwarded.update + 1 end,
        start_run = function() forwarded.run = forwarded.run + 1 end,
        delete_run = function() end,
    }
    love = {
        timer = {getTime = function() return 0 end},
        graphics = fake_graphics(forwarded.graphics, width or 1536, height or 864),
        draw = function() forwarded.draw = forwarded.draw + 1 end,
        mousepressed = function() forwarded.press = forwarded.press + 1 end,
        mousereleased = function() forwarded.release = forwarded.release + 1 end,
        keypressed = function() forwarded.key = forwarded.key + 1 end,
    }
    _G.BALATRO_AUTOBATTLE = nil
    require('autobattle.log').write = function() end
    return require('autobattle.init').install(), forwarded
end

local function centre(rect)
    return rect.x + rect.w / 2, rect.y + rect.h / 2
end

local function click(x, y)
    love.mousepressed(x, y, 1)
    love.mousereleased(x, y, 1)
end

local function printed(calls, text)
    for _, call in ipairs(calls) do
        if (call[1] == 'print' or call[1] == 'printf') and call[2] == text then return true end
    end
    return false
end

test('Installation is idempotent and preserves game update', function()
    local mod, forwarded = installed()
    equal(require('autobattle.init').install(), mod)
    Game:update(0.1)
    equal(forwarded.update, 1)
end)

test('F7 selects strategy and F8 toggles without key repeats', function()
    local mod, forwarded = installed()
    love.keypressed('f7', 'f7', false)
    equal(mod.runner.strategy_id, 'build_flush')
    love.keypressed('f7', 'f7', true)
    equal(mod.runner.strategy_id, 'build_flush')
    love.keypressed('f8', 'f8', false)
    equal(mod.runner.enabled, true)
    love.keypressed('f8', 'f8', true)
    equal(mod.runner.enabled, true)
    love.keypressed('f8', 'f8', false)
    equal(mod.runner.enabled, false)
    equal(forwarded.key, 0)
end)

test('Hotkeys belong to the game outside a run', function()
    local mod, forwarded = installed()
    G.STAGE = 2
    love.keypressed('f8', 'f8', false)
    love.keypressed('f7', 'f7', false)
    equal(forwarded.key, 2)
    equal(mod.runner.enabled, false)
    equal(mod.runner.strategy_id, 'best_hand')
end)

test('Panel consumes its own press and release', function()
    local mod, forwarded = installed()
    click(centre(mod.ui:layout().toggle))
    equal(mod.runner.enabled, true)
    click(centre(mod.ui:layout().toggle))
    equal(mod.runner.enabled, false)
    equal(forwarded.press, 0)
    equal(forwarded.release, 0)
end)

test('Strategy button cycles through strategies', function()
    local mod, forwarded = installed()
    click(centre(mod.ui:layout().strategy))
    equal(mod.runner.strategy_id, 'build_flush')
    click(centre(mod.ui:layout().strategy))
    equal(mod.runner.strategy_id, 'best_hand')
    equal(forwarded.press, 0)
end)

test('Panel background keeps the click away from the game', function()
    local mod, forwarded = installed()
    local panel = mod.ui:layout().panel
    click(panel.x + 4, panel.y + 4)
    equal(mod.runner.enabled, false)
    equal(mod.runner.strategy_id, 'best_hand')
    equal(forwarded.press, 0)
    love.mousepressed(panel.x + 4, panel.y + 4, 2)
    equal(forwarded.press, 0)
end)

test('Release after a press outside the panel reaches the game', function()
    local mod, forwarded = installed()
    local x, y = centre(mod.ui:layout().toggle)
    love.mousepressed(10, 10, 1)
    love.mousereleased(x, y, 1)
    equal(forwarded.press, 1)
    equal(forwarded.release, 1)
    equal(mod.runner.enabled, false)
end)

test('Panel is hidden outside a run', function()
    local mod, forwarded = installed()
    G.STAGE = 2
    click(centre(mod.ui:layout().toggle))
    equal(mod.runner.enabled, false)
    equal(forwarded.press, 1)
    love.draw()
    equal(forwarded.draw, 1)
    equal(#forwarded.graphics, 0)
end)

test('Panel is drawn over the game frame', function()
    local mod, forwarded = installed()
    love.draw()
    equal(forwarded.draw, 1)
    assert(printed(forwarded.graphics, 'AUTOBATTLE'), 'Title is missing')
    assert(printed(forwarded.graphics, 'Best hand [F7]'), 'Strategy is missing')
    assert(printed(forwarded.graphics, 'Start [F8]'), 'Start button is missing')
    assert(printed(forwarded.graphics, 'Off'), 'Status is missing')
    mod.runner:start()
    forwarded.graphics = {}
    love.graphics = fake_graphics(forwarded.graphics, 1536, 864)
    love.draw()
    assert(printed(forwarded.graphics, 'Stop [F8]'), 'Stop button is missing')
    assert(printed(forwarded.graphics, 'Waiting for hand'), 'Status is missing')
end)

test('Panel scales with the window and stays inside it', function()
    for _, size in ipairs({{1536, 864}, {3072, 1728}, {1280, 720}, {640, 360}}) do
        local mod = installed(size[1], size[2])
        local layout = mod.ui:layout()
        local panel = layout.panel
        assert(panel.x >= 0 and panel.x + panel.w <= size[1], 'Panel leaves the window horizontally')
        assert(panel.y >= 0 and panel.y + panel.h <= size[2], 'Panel leaves the window vertically')
        for _, rect in ipairs({layout.strategy, layout.toggle}) do
            assert(rect.x >= panel.x and rect.x + rect.w <= panel.x + panel.w, 'Button leaves the panel')
            assert(rect.y >= panel.y and rect.y + rect.h <= panel.y + panel.h, 'Button leaves the panel')
        end
        assert(layout.strategy.x + layout.strategy.w < layout.toggle.x, 'Buttons overlap')
    end
    equal(installed(3072, 1728).ui:layout().scale, 2)
end)

test('Manual mouse and keyboard input pause and pass through', function()
    local mod, forwarded = installed()
    mod.runner:start()
    love.mousepressed(200, 300, 1)
    equal(mod.runner.state, 'PAUSED')
    equal(forwarded.press, 1)
    mod.runner:start()
    love.keypressed('escape', 'escape', false)
    equal(mod.runner.state, 'PAUSED')
    equal(forwarded.key, 1)
end)

test('Starting another run stops autobattle and preserves callback', function()
    local mod, forwarded = installed()
    mod.runner:start()
    Game:start_run({})
    equal(mod.runner.state, 'OFF')
    equal(forwarded.run, 1)
end)

test('Manual action pauses but automatic action does not', function()
    local mod = installed()
    mod.runner:start()
    G.FUNCS.play_cards_from_highlighted(G.buttons:get_UIE_by_ID('play_button'))
    equal(mod.runner.state, 'PAUSED')
    equal(G.commands, 1)
    mod.runner:start()
    equal(mod.adapter:execute(plan(mod.adapter:snapshot())), 'accepted')
    equal(mod.runner.enabled, true)
    equal(G.commands, 2)
end)

test('Discard made by the boss is not a manual action', function()
    local mod = installed()
    mod.runner:start()
    G.FUNCS.discard_cards_from_highlighted(nil, true)
    equal(mod.runner.enabled, true)
    equal(G.commands, 1)
    G.FUNCS.discard_cards_from_highlighted(G.buttons:get_UIE_by_ID('discard_button'))
    equal(mod.runner.state, 'PAUSED')
    equal(G.commands, 2)
end)

test('Runtime exception disables automation', function()
    local mod, forwarded = installed()
    mod.runner:start()
    mod.adapter.ready = function() error('Expected test failure') end
    Game:update(0.1)
    equal(mod.runner.state, 'ERROR')
    equal(mod.runner.enabled, false)
    Game:update(0.1)
    equal(forwarded.update, 2)
end)

test('Runner drives the real adapter through the whole cycle', function()
    local mod = installed()
    local play = G.FUNCS.play_cards_from_highlighted
    G.FUNCS.play_cards_from_highlighted = function(button)
        play(button)
        G.GAME.STOP_USE = 1
    end
    mod.runner:start()
    for _ = 1, 20 do Game:update(0.1) end
    equal(mod.runner.state, 'WAIT_RESULT')
    equal(G.commands, 1)
    equal(#G.hand.highlighted, 2)
    G.GAME.STOP_USE = 0
    G.GAME.current_round.hands_played = 1
    G.hand.highlighted = {}
    Game:update(0.1)
    equal(mod.runner.state, 'WAIT_READY')
    G.STATE = G.STATES.NEW_ROUND
    Game:update(0.1)
    equal(mod.runner.state, 'OFF')
    equal(mod.runner.reason, 'Blind finished')
end)
