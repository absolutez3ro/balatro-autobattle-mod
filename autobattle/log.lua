local M = {}
function M.write(event, detail)
    local line = '[autobattle] ' .. event .. (detail and (' | ' .. detail) or '')
    print(line)
    if love and love.filesystem then
        local info = love.filesystem.getInfo('autobattle.log')
        if info and info.size > 1048576 then love.filesystem.write('autobattle.log', '') end
        love.filesystem.append('autobattle.log', line .. '\n')
    end
end
return M
