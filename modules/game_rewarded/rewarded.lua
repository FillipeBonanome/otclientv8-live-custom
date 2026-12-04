-- game_rewarded: window of the rewarded creatures (!rewarded / !premiadas). The server answers opcode 106 (and sends it by itself when an
-- OTClient player uses the command) with:
--   "REWARDED", "C|category|bonus|count" and "M|category|name|level|lookType|head|body|legs|feet|addons|itemClientId" per creature
local OPCODE = 106

local window, button

function init()
  g_ui.importStyle('rewarded')
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, { onGameEnd = destroyWindow })
  button = modules.client_topmenu.addRightGameButton('rewardedButton', tr('Rewarded Creatures'), '/images/topbuttons/rewarded', request)
end

function terminate()
  disconnect(g_game, { onGameEnd = destroyWindow })
  ProtocolGame.unregisterExtendedOpcode(OPCODE)
  if button then button:destroy() button = nil end
  destroyWindow()
end

function destroyWindow()
  if window then window:destroy() window = nil end
end

function hide()
  if window then window:hide() end
end

function request()
  if not g_game.isOnline() then return end
  local protocol = g_game.getProtocolGame()
  if protocol and g_game.getFeature(GameExtendedOpcode) then protocol:sendExtendedOpcode(OPCODE, 'list') end
end

local function split(text)
  local parts, init = {}, 1
  while true do
    local from = text:find('|', init, true)
    if not from then table.insert(parts, text:sub(init)) break end
    table.insert(parts, text:sub(init, from - 1))
    init = from + 1
  end
  return parts
end

function onOpcode(protocol, opcode, buffer)
  local ok, err = pcall(function()
    local data = { exp = { bonus = 0, monsters = {} }, loot = { bonus = 0, monsters = {} } }
    local keys = { experience = 'exp', loot = 'loot' }
    for line in (tostring(buffer) .. "\n"):gmatch("(.-)\r?\n") do
      local p = split(line)
      local target = keys[p[2] or '']
      if p[1] == 'C' and target then
        data[target].bonus = tonumber(p[3]) or 0
      elseif p[1] == 'M' and target then
        local outfit
        local lookType, itemClientId = tonumber(p[5]) or 0, tonumber(p[11]) or 0
        if lookType > 0 then
          outfit = { type = lookType, head = tonumber(p[6]) or 0, body = tonumber(p[7]) or 0, legs = tonumber(p[8]) or 0,
                     feet = tonumber(p[9]) or 0, addons = tonumber(p[10]) or 0 }
        elseif itemClientId > 0 then
          outfit = { type = 0, auxType = itemClientId }
        end
        table.insert(data[target].monsters, { name = p[3] or '?', level = tonumber(p[4]) or 0, outfit = outfit })
      end
    end
    render(data)
  end)
  if not ok then g_logger.error('[game_rewarded] ' .. tostring(err)) end
end

local function fill(list, title, label, group)
  title:setText(string.format('%s  (+%d%%, %d creatures)', label, group.bonus, #group.monsters))
  list:destroyChildren()
  for _, monster in ipairs(group.monsters) do
    local row = g_ui.createWidget('RewardedRow', list)
    row:getChildById('name'):setText(monster.name)
    row:getChildById('level'):setText('Level ' .. monster.level)
    local sprite = row:getChildById('sprite')
    if monster.outfit then
      sprite:setOutfit(monster.outfit)
    else
      sprite:setVisible(false)
    end
  end
end

function render(data)
  if not window then
    window = g_ui.createWidget('RewardedWindow', rootWidget)
    window.refreshButton.onClick = request
  end
  fill(window.expList, window.expTitle, 'Experience', data.exp)
  fill(window.lootList, window.lootTitle, 'Loot', data.loot)
  window:show()
  window:raise()
  window:focus()
end
