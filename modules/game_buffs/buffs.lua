-- game_buffs: mini window with the active buffs of the player. The server (extendedopcode.lua) answers opcode 103 with
--   "BUFFS|n" and one line per buff "name|stacks|secondsLeft|durationSeconds|description"
-- The window asks again every POLL_MS and counts the time down by itself in between. The !buffs text dialog also opens it.
local OPCODE = 103
local POLL_MS = 2000
local TICK_MS = 500

local window, button, tickEvent
local buffs = {}        -- parsed buffs: name, stacks, expires (g_clock.millis), duration (ms), description
local rowWidgets = {}
local lastPoll = 0

function init()
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, { onGameStart = onGameStart, onGameEnd = onGameEnd })
  button = modules.client_topmenu.addRightGameToggleButton('buffsButton', tr('Buffs'), '/images/topbuttons/buffs', toggle)
  button:setOn(false)
  window = g_ui.loadUI('buffs', modules.game_interface.getRightPanel())
  window:setup()
  button:setOn(window:isVisible())
  if window:isVisible() then start() end
end

function terminate()
  disconnect(g_game, { onGameStart = onGameStart, onGameEnd = onGameEnd })
  ProtocolGame.unregisterExtendedOpcode(OPCODE)
  stop()
  if window then window:destroy() window = nil end
  if button then button:destroy() button = nil end
end

function onGameStart()
  if window and window:isVisible() then start() end
end

function onGameEnd()
  stop()
  buffs = {}
  render()
end

function onMiniWindowClose()
  stop()
  if button then button:setOn(false) end
end

function toggle()
  if button:isOn() then
    window:close()
    button:setOn(false)
  else
    window:open()
    button:setOn(true)
    start()
  end
end

-- Called by game_textwindow for the "!buffs" dialog: open the window instead.
function handleText(itemId, text)
  if not text or not text:find('^Active buffs') then return false end
  if window then
    window:open()
    button:setOn(true)
    start()
  end
  return true
end

function stop()
  if tickEvent then removeEvent(tickEvent) tickEvent = nil end
end

function start()
  stop()
  lastPoll = 0
  tick()
end

local function request()
  local protocol = g_game.getProtocolGame()
  if protocol and g_game.getFeature(GameExtendedOpcode) then protocol:sendExtendedOpcode(OPCODE, '') end
end

function tick()
  tickEvent = nil
  if not window or not window:isVisible() or not g_game.isOnline() then return end
  local now = g_clock.millis()
  if now - lastPoll >= POLL_MS then
    lastPoll = now
    request()
  end
  updateRows()
  tickEvent = scheduleEvent(tick, TICK_MS)
end

-- answers --------------------------------------------------------------------------------------------------------

function onOpcode(protocol, opcode, buffer)
  local ok, err = pcall(function()
    local list = {}
    local now = g_clock.millis()
    local first = true
    for line in (tostring(buffer) .. "\n"):gmatch("(.-)\r?\n") do
      if first then
        first = false
      elseif line ~= '' then
        local name, stacks, left, duration, description = line:match("^(.-)|(%d+)|(%d+)|(%d+)|(.*)$")
        if name then
          table.insert(list, { name = name, stacks = tonumber(stacks), expires = now + tonumber(left) * 1000,
                               duration = math.max(1, tonumber(duration)) * 1000, description = description })
        end
      end
    end
    buffs = list
    render()
  end)
  if not ok then g_logger.error('[game_buffs] ' .. tostring(err)) end
end

-- rows -----------------------------------------------------------------------------------------------------------

local function formatTime(ms)
  local seconds = math.max(0, math.ceil(ms / 1000))
  if seconds >= 3600 then
    return string.format('%d:%02d:%02d', math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
  end
  return string.format('%d:%02d', math.floor(seconds / 60), seconds % 60)
end

function render()
  if not window then return end
  local contents = window.contentsPanel
  for _, w in ipairs(rowWidgets) do w:destroy() end
  rowWidgets = {}
  contents:getChildById('empty'):setVisible(#buffs == 0)
  for _, buff in ipairs(buffs) do
    local row = g_ui.createWidget('BuffRow', contents)
    row.buff = buff
    row:getChildById('name'):setText(buff.name .. (buff.stacks > 1 and (' x' .. buff.stacks) or ''))
    if buff.description ~= '' then row:setTooltip(buff.description) end
    table.insert(rowWidgets, row)
  end
  updateRows()
end

function updateRows()
  local now = g_clock.millis()
  for _, row in ipairs(rowWidgets) do
    local buff = row.buff
    local left = buff.expires - now
    local pct = math.max(0, math.min(100, math.floor(left * 100 / buff.duration)))
    row:getChildById('time'):setText(formatTime(left))
    local bar = row:getChildById('bar')
    bar:setPercent(pct)
    bar:setBackgroundColor(pct > 50 and '#3fa34d' or (pct > 20 and '#c8a030' or '#c04040'))
  end
end
