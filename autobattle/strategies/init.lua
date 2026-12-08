local best_hand = require('autobattle.strategies.best_hand')
local build_flush = require('autobattle.strategies.build_flush')
return {list = {best_hand, build_flush}, by_id = {best_hand = best_hand, build_flush = build_flush}}
