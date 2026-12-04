-- game_damagestats: damage statistics of the session. The server (extendedopcode.lua) answers every request with
--   "elapsedSeconds|healed|dealt0,...,dealt11|received0,...,received11"   (index = bit of the server's CombatType_t)
-- Only the OTClient can use it: standard Tibia clients never send or receive extended opcodes.
local OPCODE = 100
local REFRESH_MS = 1000

-- index (bit of CombatType_t) -> name, colour. Index 7 is "healing" and never receives damage.
local ELEMENTS = {
  [0] = { 'Physical', '#a0a0a0' }, [1] = { 'Energy', '#b050e0' }, [2] = { 'Earth', '#40a040' },
  [3] = { 'Fire', '#e07020' }, [4] = { 'Other', '#707070' }, [5] = { 'Life drain', '#c04040' },
  [6] = { 'Mana drain', '#4060d0' }, [8] = { 'Drown', '#3080b0' }, [9] = { 'Ice', '#60b8d8' },
  [10] = { 'Holy', '#d8c860' }, [11] = { 'Death', '#803030' },
}

local window, button, refreshEvent
local data
local rowWidgets = {} -- the section headers and bars of the last refresh

function init()
  g_ui.importStyle('damagestats')
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, { onGameStart = onGameStart, onGameEnd = onGameEnd })
  button = modules.client_topmenu.addRightGameToggleButton('damageStatsButton', tr('Damage Statistics'), '/images/topbuttons/damagestats', toggle)
  button:setOn(false)
  window = g_ui.loadUI('damagestats', modules.game_interface.getRightPanel())
  window.contentsPanel.resetButton.onClick = function() request('reset') end
  window:setup()
  button:setOn(window:isVisible())
  if window:isVisible() then startRefresh() end
end

function terminate()
  disconnect(g_game, { onGameStart = onGameStart, onGameEnd = onGameEnd })
  ProtocolGame.unregisterExtendedOpcode(OPCODE)
  stopRefresh()
  if window then window:destroy() window = nil end
  if button then button:destroy() button = nil end
end

function onGameStart()
  if window and window:isVisible() then startRefresh() end
end

function onGameEnd()
  stopRefresh()
  data = nil
end

function stopRefresh()
  if refreshEvent then removeEvent(refreshEvent) refreshEvent = nil end
end

function onMiniWindowClose()
  stopRefresh()
  if button then button:setOn(false) end
end

function request(text)
  local protocol = g_game.getProtocolGame()
  if protocol and g_game.getFeature(GameExtendedOpcode) then
    protocol:sendExtendedOpcode(OPCODE, text or '')
  end
end

local function loop()
  refreshEvent = nil
  if not window or not window:isVisible() or not g_game.isOnline() then return end
  request()
  refreshEvent = scheduleEvent(loop, REFRESH_MS)
end

function startRefresh()
  stopRefresh()
  if g_game.isOnline() then loop() end
end

function toggle()
  if button:isOn() then
    window:close()
    button:setOn(false)
  else
    window:open()
    button:setOn(true)
    if not g_game.getFeature(GameExtendedOpcode) then
      window.contentsPanel.summary:setText('This server connection does not support extended opcodes.')
    end
    startRefresh()
  end
end

local function parseList(text)
  local t = {}
  for n in (text or ''):gmatch("[^,]+") do table.insert(t, tonumber(n) or 0) end
  return t -- t[i + 1] is the slot i
end

function onOpcode(protocol, opcode, buffer)
  local elapsed, healed, dealt, received = tostring(buffer):match("^(%d+)|(%d+)|([%d,]+)|([%d,]+)$")
  if not elapsed then return end
  data = { elapsed = tonumber(elapsed), healed = tonumber(healed), dealt = parseList(dealt), received = parseList(received) }
  refresh()
end

local function format(n)
  return tostring(n):reverse():gsub("(%d%d%d)", "%1."):reverse():gsub("^%.", "")
end

local function formatTime(seconds)
  return string.format('%d:%02d:%02d', math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
end

local function total(t)
  local sum = 0
  for _, v in ipairs(t) do sum = sum + v end
  return sum
end

local function addWidget(style, parent)
  local w = g_ui.createWidget(style, parent)
  table.insert(rowWidgets, w)
  return w
end

local function addSection(list, title, values, totalValue)
  local header = addWidget('DamageSection', list)
  header:setText(title)
  local rows = {}
  for slot = 0, 11 do
    local v = values[slot + 1] or 0
    if v > 0 and ELEMENTS[slot] then table.insert(rows, { slot = slot, value = v }) end
  end
  table.sort(rows, function(a, b) return a.value > b.value end)
  if #rows == 0 then
    local bar = addWidget('DamageBar', list)
    bar:setPercent(0)
    bar:setText('No data yet')
    return
  end
  for _, r in ipairs(rows) do
    local bar = addWidget('DamageBar', list)
    local pct = totalValue > 0 and r.value * 100 / totalValue or 0
    bar:setBackgroundColor(ELEMENTS[r.slot][2])
    bar:setPercent(math.floor(pct))
    bar:setText(string.format('%s: %s  (%.1f%%)', ELEMENTS[r.slot][1], format(r.value), pct))
  end
end

function refresh()
  if not window or not data then return end
  local contents = window.contentsPanel
  local dealt, received = total(data.dealt), total(data.received)
  local secs = math.max(1, data.elapsed)
  contents.summary:setText(string.format('Session: %s' .. string.char(10) .. 'DPS %.1f | Taken/s %.1f | Heal/s %.1f',
    formatTime(data.elapsed), dealt / secs, received / secs, data.healed / secs))

  -- keep the scroll position while the rows are rebuilt every second
  local scrollBar = window:getChildById('miniwindowScrollBar')
  local scroll = scrollBar and scrollBar:getValue() or 0
  for _, w in ipairs(rowWidgets) do w:destroy() end
  rowWidgets = {}
  addSection(contents, 'Damage dealt - ' .. format(dealt), data.dealt, dealt)
  addSection(contents, 'Damage received - ' .. format(received), data.received, received)
  local header = addWidget('DamageSection', contents)
  header:setText('Healing - ' .. format(data.healed))
  if scrollBar then scrollBar:setValue(scroll) end
end
