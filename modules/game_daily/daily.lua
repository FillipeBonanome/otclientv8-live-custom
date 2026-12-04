-- game_daily: window for the server's !daily command. game_textwindow hands the text dialog here.
local window
local data

local button

function init()
  g_ui.importStyle('daily')
  connect(g_game, { onGameEnd = destroyWindow })
  button = modules.client_topmenu.addRightGameButton('dailyButton', tr('Daily Contracts'), '/images/topbuttons/daily', function()
    if g_game.isOnline() then g_game.talk('!daily') end
  end)
end

function terminate()
  disconnect(g_game, { onGameEnd = destroyWindow })
  if button then button:destroy() button = nil end
  destroyWindow()
end

function destroyWindow()
  if window then window:destroy() window = nil end
  data = nil
end

function hide()
  if window then window:hide() end
end

local function parse(text)
  local d = { cats = {}, intro = '', footer = '' }
  local current
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do table.insert(lines, line) end
  d.intro = lines[3] or ''
  for _, line in ipairs(lines) do
    local name, done, max = line:match("^%[(.-)%] done today: (%d+)/(%d+)")
    if name then
      current = { name = name, done = tonumber(done), max = tonumber(max), finished = false }
      table.insert(d.cats, current)
    elseif current then
      local m, lv = line:match("^%s+Monster: (.-) %(level (%d+)%)")
      if m then current.monster, current.level = m, lv end
      local k, r = line:match("^%s+Progress: (%d+)/(%d+)")
      if k then current.kills, current.required = tonumber(k), tonumber(r) end
      local rw = line:match("^%s+Reward: (.*)$")
      if rw then current.reward = rw end
      if line:find("All contracts of today are finished", 1, true) then current.finished = true end
    end
    local left, maxr = line:match("Rerolls left today: (%d+)/(%d+)")
    if left then d.rerolls = left .. '/' .. maxr end
    local when, at = line:match("New contracts in (.-) %(reset at (.-)%)")
    if when then d.reset, d.resetAt = when, at end
  end
  return d
end

-- Called by game_textwindow. Returns true when the text was consumed.
function handleText(itemId, text)
  if not text or not text:find('Daily contracts', 1, true) or not text:find('] done today:', 1, true) then return false end
  local ok, err = pcall(function()
    data = parse(text)
    ensureWindow()
    refresh()
    window:show()
    window:raise()
    window:focus()
  end)
  if not ok then
    g_logger.error('[game_daily] ' .. tostring(err))
    return false
  end
  return true
end

local function requestRefresh()
  if g_game.isOnline() then g_game.talk('!daily') end
end

function refresh()
  window.intro:setText(data.intro)
  window.cards:destroyChildren()
  for _, c in ipairs(data.cats) do
    local card = g_ui.createWidget('DailyCard', window.cards)
    card.title:setText(c.name)
    card.done:setText('Done today: ' .. c.done .. '/' .. c.max)
    if c.finished or not c.monster then
      card.monster:setText('All contracts of today are finished')
      card.monster:setColor('#60e060')
      card.progress:setPercent(100)
      card.progress:setText('Completed')
      card.reward:setText('')
      card.reroll:setEnabled(false)
    else
      card.monster:setText(c.monster .. '  (level ' .. c.level .. ')')
      local pct = c.required > 0 and math.floor(c.kills * 100 / c.required) or 0
      card.progress:setPercent(pct)
      card.progress:setText(c.kills .. ' / ' .. c.required .. '  (' .. (c.required - c.kills) .. ' left)')
      card.reward:setText('Reward: ' .. (c.reward or '?'))
      card.reroll:setTooltip('Change the monster of this contract (progress is lost)')
      local key = c.name:lower()
      card.reroll.onClick = function(btn)
        if btn.confirming then
          btn.confirming = false
          if g_game.isOnline() then g_game.talk('!resetdaily ' .. key) end
          scheduleEvent(requestRefresh, 700)
        else
          btn.confirming = true
          btn:setText('Confirm?')
          scheduleEvent(function()
            if btn and not btn:isDestroyed() then
              btn.confirming = false
              btn:setText('Reroll')
            end
          end, 3000)
        end
      end
    end
  end
  local parts = {}
  if data.rerolls then table.insert(parts, 'Rerolls left today: ' .. data.rerolls) end
  if data.reset then table.insert(parts, 'New contracts in ' .. data.reset .. (data.resetAt and (' (reset at ' .. data.resetAt .. ')') or '')) end
  window.footer:setText(table.concat(parts, '\n'))
end

function ensureWindow()
  if window then return end
  window = g_ui.createWidget('DailyWindow', rootWidget)
  window.refreshButton.onClick = requestRefresh
end
