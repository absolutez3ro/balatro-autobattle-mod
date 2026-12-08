local strategies = require('autobattle.strategies.init')
local UI = {}
UI.__index = UI

local STATUS = {OFF = 'Off', WAIT_READY = 'Waiting for hand', PLANNING = 'Choosing cards',
    PREVIEW = 'Next action', WAIT_RESULT = 'Waiting for result', PAUSED = 'Paused', ERROR = 'Error'}
local BASE_HEIGHT = 864
local WIDTH, HEIGHT, MARGIN, PADDING = 264, 152, 12, 12
local TOGGLE_WIDTH = 92

local function inside(rect, x, y)
    return x >= rect.x and x <= rect.x + rect.w and y >= rect.y and y <= rect.y + rect.h
end

function UI.new(runner, get_game)
    return setmetatable({runner = runner, get_game = get_game, fonts = {}}, UI)
end

function UI:visible()
    local g = self.get_game()
    return g and g.STAGE == g.STAGES.RUN
end

function UI:layout()
    local screen_w, screen_h = love.graphics.getWidth(), love.graphics.getHeight()
    local scale = math.max(0.6, math.min(2.5, screen_h / BASE_HEIGHT))
    local w, h = WIDTH * scale, HEIGHT * scale
    local x, y = screen_w - w - MARGIN * scale, screen_h * 0.3
    local row_y, row_h, toggle_w = y + 34 * scale, 30 * scale, TOGGLE_WIDTH * scale
    return {
        scale = scale,
        panel = {x = x, y = y, w = w, h = h},
        strategy = {x = x + 10 * scale, y = row_y, w = w - toggle_w - 26 * scale, h = row_h},
        toggle = {x = x + w - toggle_w - 10 * scale, y = row_y, w = toggle_w, h = row_h},
    }
end

function UI:toggle()
    if self.runner.enabled then self.runner:stop('Stopped by player') else self.runner:start() end
end

function UI:cycle()
    local index = 1
    for i, strategy in ipairs(strategies.list) do
        if strategy.id == self.runner.strategy_id then index = i; break end
    end
    self.runner:set_strategy(strategies.list[index % #strategies.list + 1].id)
end

function UI:press(x, y, button)
    if not self:visible() then return false end
    local layout = self:layout()
    if not inside(layout.panel, x, y) then return false end
    if button == 1 then
        if inside(layout.strategy, x, y) then self:cycle()
        elseif inside(layout.toggle, x, y) then self:toggle() end
    end
    return true
end

function UI:status()
    local runner = self.runner
    local text = STATUS[runner.state] or runner.state
    if runner.decision and runner.decision.estimated_score then
        text = text .. ' | est. ' .. math.floor(runner.decision.estimated_score)
    end
    return text
end

function UI:font(size)
    size = math.floor(size + 0.5)
    self.fonts[size] = self.fonts[size] or love.graphics.newFont(size)
    return self.fonts[size]
end

function UI:button(rect, colour, label, scale)
    local graphics = love.graphics
    graphics.setColor(colour[1], colour[2], colour[3], 1)
    graphics.rectangle('fill', rect.x, rect.y, rect.w, rect.h, 5 * scale, 5 * scale)
    graphics.setColor(1, 1, 1, 1)
    graphics.printf(label, rect.x, rect.y + (rect.h - graphics.getFont():getHeight()) / 2, rect.w, 'center')
end

function UI:draw()
    if not self:visible() then return end
    local graphics, runner, layout = love.graphics, self.runner, self:layout()
    local scale, panel = layout.scale, layout.panel
    local left, radius = panel.x + PADDING * scale, 9 * scale
    graphics.push('all')
    graphics.origin()
    graphics.setScissor()
    graphics.setShader()
    graphics.setColor(0.055, 0.075, 0.095, 0.94)
    graphics.rectangle('fill', panel.x, panel.y, panel.w, panel.h, radius, radius)
    graphics.setColor(0.23, 0.42, 0.52, 1)
    graphics.rectangle('line', panel.x, panel.y, panel.w, panel.h, radius, radius)
    graphics.setFont(self:font(15 * scale))
    graphics.setColor(0.9, 0.95, 1, 1)
    graphics.print('AUTOBATTLE', left, panel.y + 10 * scale)
    graphics.setFont(self:font(13 * scale))
    self:button(layout.strategy, {0.15, 0.27, 0.36}, strategies.by_id[runner.strategy_id].name .. ' [F7]', scale)
    if runner.enabled then
        self:button(layout.toggle, {0.63, 0.2, 0.3}, 'Stop [F8]', scale)
    else
        self:button(layout.toggle, {0.12, 0.48, 0.3}, 'Start [F8]', scale)
    end
    graphics.setColor(0.65, 0.84, 0.9, 1)
    graphics.print(self:status(), left, panel.y + 73 * scale)
    graphics.setColor(0.88, 0.9, 0.92, 1)
    graphics.printf(runner.reason, left, panel.y + 94 * scale, panel.w - 2 * PADDING * scale, 'left')
    graphics.pop()
end

return UI
