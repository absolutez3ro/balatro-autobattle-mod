local planner = require('autobattle.planner')
local registry = require('autobattle.strategies.init')
local Runner = {}
Runner.__index = Runner

local STABLE_SECONDS = 0.15
local PREVIEW_SECONDS = 0.4
local RESULT_TIMEOUT = 10
local MAX_FRAME_SECONDS = 0.1
local EVENTS = {OFF = 'stop', PAUSED = 'pause', ERROR = 'error'}

local function describe(decision)
    local text = decision.strategy_id .. ' ' .. decision.kind .. ' [' .. table.concat(decision.card_ids, ',') .. ']'
    if decision.estimated_score then text = text .. ' ~' .. decision.estimated_score end
    return text .. ' ' .. decision.reason
end

function Runner.new(adapter, clock, logger)
    return setmetatable({adapter = adapter, clock = clock, logger = logger or function() end,
        state = 'OFF', strategy_id = 'best_hand', reason = 'Choose a strategy and press Start',
        enabled = false, previewing = false, stable_time = 0, preview_time = 0, wait_time = 0}, Runner)
end

function Runner:drop_plan()
    if self.previewing then self.adapter:clear_selection() end
    self.job, self.decision, self.snapshot, self.last_revision = nil, nil, nil, nil
    self.previewing, self.stable_time = false, 0
end

function Runner:replan()
    self:drop_plan()
    self.state = 'WAIT_READY'
end

function Runner:halt(state, reason, detail)
    self:drop_plan()
    self.enabled, self.state, self.reason = false, state, reason
    self.logger(EVENTS[state], detail or reason)
end

function Runner:stop(reason)
    self:halt('OFF', reason or 'Stopped')
end

function Runner:pause(reason)
    self:halt('PAUSED', reason)
end

function Runner:fail(err)
    self.previewing = false
    self:halt('ERROR', 'Autobattle error. See autobattle.log', tostring(err))
end

function Runner:start()
    if self.enabled then return true end
    local context = self.adapter:context()
    if not context or self.adapter:ended() then
        self.reason = 'Select a blind first'
        return false
    end
    self:drop_plan()
    self.enabled, self.state, self.context = true, 'WAIT_READY', context
    self.reason, self.preview_time, self.wait_time = 'Waiting for a playable hand', 0, 0
    self.logger('start', self.strategy_id)
    return true
end

function Runner:set_strategy(id)
    assert(registry.by_id[id], 'Unknown strategy')
    self.strategy_id = id
    if self.enabled and self.state ~= 'WAIT_RESULT' then self:replan() end
    self.logger('strategy', id)
end

function Runner:await_result(dt)
    local progress, ready = self.adapter:progress(), self.adapter:ready()
    self.wait_time = ready and (self.wait_time + dt) or 0
    if ready and (progress.hands > self.before.hands or progress.discards > self.before.discards) then
        self.logger('complete', self.decision.kind)
        self:replan()
    elseif self.wait_time > RESULT_TIMEOUT then
        self:pause('No progress. Check the game and restart')
    end
end

function Runner:send()
    local decision = self.decision
    self.before = self.adapter:progress()
    self.state, self.wait_time = 'WAIT_RESULT', 0
    local result, reason = self.adapter:execute(decision)
    if result == 'accepted' then
        self.previewing = false
        self.logger('sent', decision.kind)
    elseif result == 'stale' then
        self:replan()
    else
        self:pause(reason)
    end
end

function Runner:update(dt)
    if not self.enabled then return end
    if self.adapter:context() ~= self.context or self.adapter:ended() then
        self:stop('Blind finished')
        return
    end
    if self.adapter:suspended() then
        if self.state ~= 'WAIT_RESULT' then self:replan() end
        return
    end
    dt = math.min(dt, MAX_FRAME_SECONDS)
    if self.state == 'WAIT_RESULT' then
        self:await_result(dt)
        return
    end
    if not self.adapter:ready() then
        self:replan()
        return
    end
    local snapshot = self.adapter:snapshot()
    if self.snapshot and self.snapshot.revision ~= snapshot.revision then self:replan() end
    if self.state == 'WAIT_READY' then
        if self.last_revision ~= snapshot.revision then
            self.last_revision, self.stable_time = snapshot.revision, 0
        end
        self.stable_time = self.stable_time + dt
        self.reason = 'Waiting for a stable hand'
        if self.stable_time < STABLE_SECONDS then return end
        self.snapshot, self.job = snapshot, planner.create(snapshot, self.strategy_id)
        self.state, self.reason = 'PLANNING', 'Comparing available hands'
    end
    if self.state == 'PLANNING' then
        local decision, done = planner.step(self.job, self.clock)
        if not done then return end
        self.job, self.decision = nil, decision
        if decision.kind == 'pause' then
            self:pause(decision.reason)
            return
        end
        self.adapter:preview(decision)
        self.previewing = true
        self.state, self.reason, self.preview_time = 'PREVIEW', decision.reason, 0
        self.logger('plan', describe(decision))
        return
    end
    if self.state == 'PREVIEW' then
        self.preview_time = self.preview_time + dt
        if self.preview_time >= PREVIEW_SECONDS then self:send() end
    end
end

return Runner
