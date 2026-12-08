local Adapter = require('autobattle.adapter')
local Runner = require('autobattle.runner')
local UI = require('autobattle.ui')
local log = require('autobattle.log')
local M = {}

local MANUAL_INPUT = 'Manual input. Press Start to resume'

function M.install()
    if _G.BALATRO_AUTOBATTLE then return _G.BALATRO_AUTOBATTLE end
    assert(Game and Game.update and love and love.draw and G and G.FUNCS, 'Load autobattle at the end of main.lua')
    local adapter = Adapter.new(function() return G end)
    local runner = Runner.new(adapter, function() return love.timer.getTime() end, log.write)
    local ui = UI.new(runner, function() return G end)

    local game_update = Game.update
    Game.update = function(self, dt)
        game_update(self, dt)
        local ok, err = xpcall(function() runner:update(dt) end, debug.traceback)
        if not ok then runner:fail(err) end
    end

    local draw = love.draw
    love.draw = function(...)
        draw(...)
        ui:draw()
    end

    local pressed, released, swallowed = love.mousepressed, love.mousereleased, {}
    love.mousepressed = function(x, y, button, ...)
        if ui:press(x, y, button) then
            swallowed[button] = true
            return
        end
        if runner.enabled then runner:pause(MANUAL_INPUT) end
        if pressed then return pressed(x, y, button, ...) end
    end
    love.mousereleased = function(x, y, button, ...)
        if swallowed[button] then
            swallowed[button] = nil
            return
        end
        if released then return released(x, y, button, ...) end
    end

    local keypressed = love.keypressed
    love.keypressed = function(key, scancode, isrepeat)
        if ui:visible() and (key == 'f7' or key == 'f8') then
            if not isrepeat then
                if key == 'f7' then ui:cycle() else ui:toggle() end
            end
            return
        end
        if runner.enabled then runner:pause(MANUAL_INPUT) end
        if keypressed then return keypressed(key, scancode, isrepeat) end
    end

    for _, name in ipairs({'play_cards_from_highlighted', 'discard_cards_from_highlighted'}) do
        local original = assert(G.FUNCS[name], 'Missing game action: ' .. name)
        G.FUNCS[name] = function(element, by_blind, ...)
            if runner.enabled and not adapter.issuing and not by_blind then runner:pause('Manual action') end
            return original(element, by_blind, ...)
        end
    end

    for _, name in ipairs({'start_run', 'delete_run'}) do
        local original = assert(Game[name], 'Missing game method: ' .. name)
        Game[name] = function(self, ...)
            runner:stop('Choose a strategy and press Start')
            return original(self, ...)
        end
    end

    _G.BALATRO_AUTOBATTLE = {runner = runner, adapter = adapter, ui = ui}
    log.write('loaded', 'best_hand, build_flush')
    return _G.BALATRO_AUTOBATTLE
end

return M
