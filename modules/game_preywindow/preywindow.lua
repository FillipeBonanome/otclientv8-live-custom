-- game_preywindow: window of the prey bonus (!prey). The server answers opcode 109 (and sends it by itself when an OTClient player uses !prey):
--   "PREY", "N|enabled|duration", "S|strength|label|bonus|price", "T|type|label|text" and, with an active prey,
--   "P|monster|type|bonus|strength|secondsLeft|level|lookType|head|body|legs|feet|addons|itemClientId"
local OPCODE = 109
local STRENGTH_STARS = { weak = 1, strong = 2, ultimate = 3 }
local TYPE_COLORS = { experience = '#ffd45a', loot = '#7fe07f', damage = '#ff7070', defense = '#70a8ff' }
local TYPE_EFFECTS = {
  experience = 'More experience from every %s you defeat.',
  loot = 'Better loot from every %s you defeat.',
  damage = 'Your attacks and spells hurt %s more.',
  defense = '%s hurts you less.',
}

local window, button, tickEvent
local data
local expires      -- g_clock.millis() when the prey ends

function init()
  g_ui.importStyle('preywindow')
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, { onGameEnd = destroyWindow })
  button = modules.client_topmenu.addRightGameButton('preyWindowButton', tr('Prey'), '/images/topbuttons/preybonus', request)
end

function terminate()
  disconnect(g_game, { onGameEnd = destroyWindow })
  ProtocolGame.unregisterExtendedOpcode(OPCODE)
  if button then button:destroy() button = nil end
  destroyWindow()
end

function destroyWindow()
  stopTick()
  if window then window:destroy() window = nil end
  data = nil
end

function hide()
  stopTick()
  if window then window:hide() end
end

function request()
  if not g_game.isOnline() then return end
  local protocol = g_game.getProtocolGame()
  if protocol and g_game.getFeature(GameExtendedOpcode) then protocol:sendExtendedOpcode(OPCODE, 'status') end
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

local function formatNumber(n)
  return tostring(n):reverse():gsub("(%d%d%d)", "%1."):reverse():gsub("^%.", "")
end

function onOpcode(protocol, opcode, buffer)
  local ok, err = pcall(function()
    local d = { duration = 7200, strengths = {}, types = {}, enabled = true }
    for line in (tostring(buffer) .. "\n"):gmatch("(.-)\r?\n") do
      local p = split(line)
      if p[1] == 'N' then
        d.enabled, d.duration = p[2] == '1', tonumber(p[3]) or 7200
      elseif p[1] == 'S' then
        table.insert(d.strengths, { name = p[2], label = p[3], bonus = tonumber(p[4]) or 0, price = tonumber(p[5]) or 0 })
      elseif p[1] == 'T' then
        table.insert(d.types, { name = p[2], label = p[3], text = p[4] })
      elseif p[1] == 'P' then
        local lookType, itemClientId = tonumber(p[8]) or 0, tonumber(p[14]) or 0
        local outfit
        if lookType > 0 then
          outfit = { type = lookType, head = tonumber(p[9]) or 0, body = tonumber(p[10]) or 0, legs = tonumber(p[11]) or 0,
                     feet = tonumber(p[12]) or 0, addons = tonumber(p[13]) or 0 }
        elseif itemClientId > 0 then
          outfit = { type = 0, auxType = itemClientId }
        end
        d.prey = { monster = p[2], type = p[3], bonus = tonumber(p[4]) or 0, strength = p[5] or '', left = tonumber(p[6]) or 0,
                   level = tonumber(p[7]) or 0, outfit = outfit }
      end
    end
    data = d
    expires = d.prey and (g_clock.millis() + d.prey.left * 1000) or nil
    render()
  end)
  if not ok then g_logger.error('[game_preywindow] ' .. tostring(err)) end
end

-- window ---------------------------------------------------------------------------------------------------------

function stopTick()
  if tickEvent then removeEvent(tickEvent) tickEvent = nil end
end

local function formatLeft(ms)
  local seconds = math.max(0, math.ceil(ms / 1000))
  return string.format('%dh %02dmin %02ds left', math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
end

function tick()
  tickEvent = nil
  if not window or not window:isVisible() or not data or not data.prey or not expires then return end
  local left = expires - g_clock.millis()
  local card = window.card
  if left <= 0 then
    request() -- the prey ended: ask for the new state
    return
  end
  card.time:setText(formatLeft(left))
  local pct = math.max(0, math.min(100, math.floor(left * 100 / (data.duration * 1000))))
  card.timeBar:setPercent(pct)
  card.timeBar:setBackgroundColor(pct > 50 and '#3fa34d' or (pct > 20 and '#c8a030' or '#c04040'))
  tickEvent = scheduleEvent(tick, 1000)
end

local function fillStars(panel, count, total)
  panel:destroyChildren()
  panel:setWidth(total * 11 - 2)
  for i = 1, total do g_ui.createWidget(i <= count and 'PreyStar' or 'PreyStarOff', panel) end
end

function render()
  if not data then return end
  if not window then
    window = g_ui.createWidget('PreyWindow', rootWidget)
    window.refreshButton.onClick = request
  end
  stopTick()
  local card = window.card
  local prey = data.prey

  if not data.enabled then
    card.monster:setText('Prey is disabled')
  elseif prey then
    local color = TYPE_COLORS[prey.type] or 'white'
    local typeLabel = prey.type
    for _, t in ipairs(data.types) do if t.name == prey.type then typeLabel = t.label end end
    card.monster:setText(prey.monster)
    card.level:setText(prey.level > 0 and ('Level ' .. prey.level) or '')
    card.bonus:setText('+' .. prey.bonus .. '% ' .. typeLabel)
    card.bonus:setColor(color)
    card.effect:setText(string.format(TYPE_EFFECTS[prey.type] or '%s', prey.monster))
    if prey.outfit then
      card.sprite:setOutfit(prey.outfit)
      card.sprite:setVisible(true)
    else
      card.sprite:setVisible(false)
    end
    fillStars(card.stars, STRENGTH_STARS[prey.strength] or 0, 3)
    card.stars:setVisible(true)
    card.time:setVisible(true)
    card.timeBar:setVisible(true)
    tick()
  end

  if not prey then
    card.monster:setText(data.enabled and 'No active prey' or 'Prey is disabled')
    card.level:setText('')
    card.bonus:setText('')
    card.effect:setText('')
    card.sprite:setVisible(false)
    card.stars:setVisible(false)
    card.time:setVisible(false)
    card.timeBar:setVisible(false)
  end

  window.hint:setText(prey and 'You can swap this prey for free at the Huntmaster Kael (say "clear"), then buy another one.'
    or 'Talk to the Huntmaster Kael to choose a creature, the kind of bonus and its strength.')

  -- the bonuses that can be bought
  local info = window.info
  info:destroyChildren()
  local header = g_ui.createWidget('PreyHeader', info)
  header:setText('Strengths (each prey lasts ' .. math.floor(data.duration / 3600) .. 'h ' .. math.floor(data.duration / 60) % 60 .. 'min)')
  for _, s in ipairs(data.strengths) do
    local row = g_ui.createWidget('PreyOptionRow', info)
    fillStars(row:getChildById('stars'), STRENGTH_STARS[s.name] or 1, 3)
    row:getChildById('name'):setText(s.label)
    row:getChildById('bonus'):setText('+' .. s.bonus .. '%')
    row:getChildById('price'):setText(formatNumber(s.price) .. ' gold')
  end
  local header2 = g_ui.createWidget('PreyHeader', info)
  header2:setText('Kinds of bonus')
  header2:setMarginTop(8)
  for _, t in ipairs(data.types) do
    local label = g_ui.createWidget('Label', info)
    label:setText(t.label .. ': ' .. t.text .. ' the chosen creature')
    label:setColor(TYPE_COLORS[t.name] or 'white')
    label:setMarginTop(4)
    label:setMarginLeft(6)
  end

  window:show()
  window:raise()
  window:focus()
end
