-- game_bestiary: windows for the server's !bestiary command. game_textwindow hands the text dialogs here.
--   list text:   "Bestiary list" / "discovered|total|points|totalPoints" / "name|kills|level|maxLevel|nextKills" ...
--   detail text: "Bestiary - Name (ID n)", blank, "Key: value" lines, ..., free text (elements, loot, footer)
local listWindow, detailWindow
local monsters = {}
local button

function init()
  g_ui.importStyle('bestiary')
  connect(g_game, { onGameEnd = destroyWindows })
  -- front = true: the first of the right buttons, where it is always visible even when many buttons share the top bar
  button = modules.client_topmenu.addRightGameButton('bestiaryButton', tr('Bestiary'), '/images/topbuttons/bestiary', function()
    if g_game.isOnline() then g_game.talk('!bestiary') end
  end, true)
end

function terminate()
  disconnect(g_game, { onGameEnd = destroyWindows })
  if button then button:destroy() button = nil end
  destroyWindows()
end

function destroyWindows()
  if listWindow then listWindow:destroy() listWindow = nil end
  if detailWindow then detailWindow:destroy() detailWindow = nil end
  monsters = {}
end

function hideList() if listWindow then listWindow:hide() end end
function hideDetail() if detailWindow then detailWindow:hide() end end

local function splitLines(text)
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do table.insert(lines, line) end
  return lines
end

local function show(window)
  window:show()
  window:raise()
  window:focus()
end

-- Called by game_textwindow. Returns true when the text was consumed.
function handleText(itemId, text)
  if not text then return false end
  local handler
  if text:find('^Bestiary list\n') then
    handler = showList
  elseif text:find('^Bestiary %- .- %(ID %d+%)') then
    handler = showDetail
  else
    return false
  end
  local ok, err = pcall(handler, text)
  if not ok then
    g_logger.error('[game_bestiary] ' .. tostring(err))
    return false
  end
  return true
end

-- list ---------------------------------------------------------------------------------------------------------

-- "lookType,head,body,legs,feet,addons,itemClientId" -> the outfit table of UICreature (nil when there is no sprite)
function parseOutfit(text)
  local t = {}
  for n in tostring(text or ''):gmatch("%d+") do table.insert(t, tonumber(n)) end
  if #t < 7 then return nil end
  if t[1] > 0 then return { type = t[1], head = t[2], body = t[3], legs = t[4], feet = t[5], addons = t[6] } end
  if t[7] > 0 then return { type = 0, auxType = t[7] } end
  return nil
end

function setSprite(widget, outfit)
  if outfit then
    widget:setOutfit(outfit)
    widget:setVisible(true)
  else
    widget:setVisible(false)
  end
end


local function formatNumber(n)
  return tostring(n):reverse():gsub("(%d%d%d)", "%1."):reverse():gsub("^%.", "")
end

function showList(text)
  local lines = splitLines(text)
  local discovered, total, points, totalPoints = (lines[2] or ''):match("^(%d+)|(%d+)|(%d+)|(%d+)")
  monsters = {}
  for i = 3, #lines do
    local name, kills, level, maxLevel, nextKills, sprite = lines[i]:match("^(.-)|(%d+)|(%d+)|(%d+)|(%d+)|?(.*)$")
    if name then
      table.insert(monsters, { name = name, kills = tonumber(kills), level = tonumber(level),
                               maxLevel = tonumber(maxLevel), nextKills = tonumber(nextKills), outfit = parseOutfit(sprite) })
    end
  end
  table.sort(monsters, function(a, b) return a.name:lower() < b.name:lower() end)

  if not listWindow then
    listWindow = g_ui.createWidget('BestiaryListWindow', rootWidget)
    listWindow.search.onTextChange = refreshList
    listWindow.helpButton.onClick = function()
      if g_game.isOnline() then g_game.talk('!bestiary help') end
    end
  end

  discovered, total = tonumber(discovered) or #monsters, tonumber(total) or #monsters
  listWindow.summary:setText(string.format('Discovered %d / %d   |   Bestiary points %s / %s', discovered, total, points or '?', totalPoints or '?'))
  listWindow.discoveredBar:setPercent(total > 0 and math.floor(discovered * 100 / total) or 0)
  listWindow.discoveredBar:setText(discovered .. ' / ' .. total .. ' monsters')
  refreshList()
  show(listWindow)
end

function refreshList()
  if not listWindow then return end
  local list = listWindow.list
  list:destroyChildren()
  local filter = listWindow.search:getText():lower()
  for _, m in ipairs(monsters) do
    if filter == '' or m.name:lower():find(filter, 1, true) then
      local row = g_ui.createWidget('BestiaryRow', list)
      row:getChildById('name'):setText(m.name)
      setSprite(row:getChildById('sprite'), m.outfit)
      local stats = row:getChildById('stats')
      local nextText = m.nextKills > 0 and (m.kills .. ' / ' .. m.nextKills) or (formatNumber(m.kills) .. ' (max)')
      stats:setText('Level ' .. m.level .. '/' .. m.maxLevel .. '   |   Kills ' .. nextText)
      if m.level >= m.maxLevel then
        row:getChildById('name'):setColor('#ffd45a')
      end
      row.onClick = function()
        hideList()
        if g_game.isOnline() then g_game.talk('!bestiary ' .. m.name) end
      end
    end
  end
end

-- detail -------------------------------------------------------------------------------------------------------

local function setBar(bar, label, cur, max)
  cur, max = tonumber(cur), tonumber(max)
  if cur and max and max > 0 then
    bar:setPercent(math.min(100, math.floor(cur * 100 / max)))
  else
    bar:setPercent(cur and 100 or 0)
  end
  bar:setText(label)
end

function showDetail(text)
  local lines = splitLines(text)
  local name = lines[1]:match("^Bestiary %- (.-) %(ID")
  local props, body = {}, {}
  local sprite
  local bodyStarted = false
  for i = 2, #lines do
    local line = lines[i]
    if bodyStarted then
      table.insert(body, line)
    elseif line ~= '' then
      local k, v = line:match("^(%S[^:]-): (.+)$")
      if k == 'Sprite' then
        sprite = parseOutfit(v)
      elseif k then
        table.insert(props, { k, v })
      else
        bodyStarted = true
        table.insert(body, line)
      end
    end
  end

  if not detailWindow then
    detailWindow = g_ui.createWidget('BestiaryDetailWindow', rootWidget)
    detailWindow.listButton.onClick = function()
      hideDetail()
      if g_game.isOnline() then g_game.talk('!bestiary') end
    end
  end

  detailWindow.title:setText(name or '')
  setSprite(detailWindow.sprite, sprite)
  detailWindow:setText(name or 'Bestiary')

  local shown = {}
  detailWindow.killsBar:setPercent(0)
  detailWindow.killsBar:setText('Kills')
  detailWindow.levelBar:setPercent(0)
  detailWindow.levelBar:setText('Knowledge level')
  for _, p in ipairs(props) do
    if p[1] == 'Kills' then
      local k, m = p[2]:match("%[(%d+)/(%S+)%]")
      setBar(detailWindow.killsBar, 'Kills: ' .. (k or '?') .. ' / ' .. (m or '?'), k, tonumber(m) or k)
    elseif p[1] == 'Knowledge level' then
      local c, m = p[2]:match("^(%d+)/(%d+)")
      setBar(detailWindow.levelBar, 'Knowledge level: ' .. p[2], c, m)
    else
      table.insert(shown, p)
    end
  end

  local panel = detailWindow.props
  panel:destroyChildren()
  for _, p in ipairs(shown) do
    local row = g_ui.createWidget('BestiaryPropRow', panel)
    row:getChildById('name'):setText(p[1])
    row:getChildById('value'):setText(p[2])
    if p[2]:find('???', 1, true) then row:getChildById('value'):setColor('#707070') end
  end
  panel:setHeight(#shown * 16 + 4)

  while #body > 0 and body[#body] == '' do table.remove(body) end
  detailWindow.body:setText(table.concat(body, '\n'))
  detailWindow.body:setEditable(false)
  detailWindow.body:setCursorVisible(false)
  show(detailWindow)
end
