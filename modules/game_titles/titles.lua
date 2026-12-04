-- game_titles: titles window. Data comes from the server by extended opcode 102 (see data/creaturescripts/scripts/extendedopcode.lua
-- and Titles::getClientData):
--   request "overview"       -> O / T|owned|total|wornId|wornName|wornBuff / C|category|owned|total
--   request "list|Category"  -> L|category / id|name|requirement|buff|current|goal|owned|hidden|equipped   (one line each)
--   request "equip|id" or "remove" (only inside a protection zone) -> answers with the overview
--   pushed by the server     -> U|name   (a title was unlocked: the window refreshes itself)
local OPCODE = 102

local window, button
local overview
local lists = {}
local selected = 'Level'
local filter = 'all'

function init()
  g_ui.importStyle('titles')
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, { onGameEnd = destroyWindow })
  button = modules.client_topmenu.addRightGameButton('titlesButton', tr('Titles'), '/images/topbuttons/titles', toggle)
end

function terminate()
  disconnect(g_game, { onGameEnd = destroyWindow })
  ProtocolGame.unregisterExtendedOpcode(OPCODE)
  if button then button:destroy() button = nil end
  destroyWindow()
end

function destroyWindow()
  if window then window:destroy() window = nil end
  overview, lists = nil, {}
end

function hide()
  if window then window:hide() end
end

local function request(text)
  local protocol = g_game.getProtocolGame()
  if protocol and g_game.getFeature(GameExtendedOpcode) then protocol:sendExtendedOpcode(OPCODE, text) end
end

local function split(text, separator)
  local parts, init = {}, 1
  while true do
    local from = text:find(separator, init, true)
    if not from then
      table.insert(parts, text:sub(init))
      break
    end
    table.insert(parts, text:sub(init, from - 1))
    init = from + #separator
  end
  return parts
end

local function lines(text)
  local t = {}
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do
    if line ~= '' then table.insert(t, line) end
  end
  return t
end

-- window ---------------------------------------------------------------------------------------------------------

function toggle()
  if not g_game.isOnline() then return end
  if window and window:isVisible() then
    hide()
    return
  end
  ensureWindow()
  window:show()
  window:raise()
  window:focus()
  refreshAll()
end

function ensureWindow()
  if window then return end
  window = g_ui.createWidget('TitlesWindow', rootWidget)
  window.search.onTextChange = function() renderContent() end
  window.refreshButton.onClick = refreshAll
  window.worn.removeButton.onClick = function() request('remove') end
  local function setFilter(name)
    filter = name
    updateFilterButtons()
    renderContent()
  end
  window.filterAll.onClick = function() setFilter('all') end
  window.filterDone.onClick = function() setFilter('done') end
  window.filterPending.onClick = function() setFilter('pending') end
  updateFilterButtons()
end

function updateFilterButtons()
  window.filterAll:setColor(filter == 'all' and '#ffd45a' or 'white')
  window.filterDone:setColor(filter == 'done' and '#ffd45a' or 'white')
  window.filterPending:setColor(filter == 'pending' and '#ffd45a' or 'white')
end

function refreshAll()
  lists = {}
  request('overview')
  request('list|' .. selected)
end

-- answers --------------------------------------------------------------------------------------------------------

function onOpcode(protocol, opcode, buffer)
  buffer = tostring(buffer)
  if buffer:sub(1, 2) == 'U|' then
    if window and window:isVisible() then refreshAll() end
    return
  end
  local ok, err = pcall(function()
    if buffer:sub(1, 1) == 'O' then
      parseOverview(buffer)
    elseif buffer:sub(1, 2) == 'L|' then
      parseList(buffer)
    end
  end)
  if not ok then g_logger.error('[game_titles] ' .. tostring(err)) end
end

function parseOverview(buffer)
  local data = { categories = {}, owned = 0, total = 0, wornId = '', wornName = '', wornBuff = '' }
  for _, line in ipairs(lines(buffer)) do
    local p = split(line, '|')
    if p[1] == 'T' then
      data.owned, data.total = tonumber(p[2]) or 0, tonumber(p[3]) or 0
      data.wornId, data.wornName, data.wornBuff = p[4] or '', p[5] or '', p[6] or ''
    elseif p[1] == 'C' then
      table.insert(data.categories, { name = p[2], owned = tonumber(p[3]) or 0, total = tonumber(p[4]) or 0 })
    end
  end
  overview = data
  if window then
    renderHeader()
    renderTree()
    renderContent() -- the Wear buttons depend on the worn title
  end
end

function parseList(buffer)
  local all = lines(buffer)
  local category = split(all[1], '|')[2] or ''
  local items = {}
  for i = 2, #all do
    local p = split(all[i], '|')
    table.insert(items, { id = p[1], name = p[2] or '', requirement = p[3] or '', buff = p[4] or '', current = tonumber(p[5]) or 0,
                          goal = tonumber(p[6]) or 0, owned = p[7] == '1', hidden = p[8] == '1', order = i })
  end
  lists[category] = items
  if window and category == selected then renderContent() end
end

-- header and tree --------------------------------------------------------------------------------------------------

function renderHeader()
  if not overview then return end
  window.summary:setText(string.format('%d / %d titles unlocked', overview.owned, overview.total))
  local worn = window.worn
  if overview.wornId ~= '' then
    worn.wornTitle:setText('Wearing: ' .. overview.wornName)
    worn.wornBuff:setText(overview.wornBuff)
    worn.removeButton:setEnabled(true)
  else
    worn.wornTitle:setText('No title worn')
    worn.wornBuff:setText('Choose one of your unlocked titles below.')
    worn.removeButton:setEnabled(false)
  end
end

function renderTree()
  if not window or not overview then return end
  window.tree:destroyChildren()
  for _, c in ipairs(overview.categories) do
    local row = g_ui.createWidget('TitleTreeRow', window.tree)
    row:getChildById('name'):setText(c.name)
    row:getChildById('count'):setText(c.owned .. '/' .. c.total)
    row:setOn(c.name == selected)
    if c.owned == c.total then row:getChildById('name'):setColor('#ffd45a') end
    row.onClick = function()
      selected = c.name
      renderTree()
      if lists[c.name] then renderContent() else
        window.content:destroyChildren()
        request('list|' .. c.name)
      end
    end
  end
end

-- content ----------------------------------------------------------------------------------------------------------

local function ratio(item)
  return item.goal > 0 and item.current / item.goal or 0
end

local function addCard(item)
  local card = g_ui.createWidget('TitleCard', window.content)
  local isWorn = overview and overview.wornId == item.id and item.owned
  card.title:setText(item.name)
  card.buff:setText(item.buff)
  card.requirement:setText(item.requirement)
  card.requirement:setTooltip(item.requirement)
  if item.hidden then
    card.title:setColor('#808080')
    card.buff:setText('')
    card.progress:setPercent(0)
    card.progress:setText('?')
    card.wearButton:setVisible(false)
  elseif item.owned then
    card.title:setColor(isWorn and '#7fe07f' or '#ffd45a')
    card.progress:setBackgroundColor('#c8a030')
    card.progress:setPercent(100)
    card.progress:setText(isWorn and 'Worn' or 'Unlocked')
    card.wearButton:setText(isWorn and 'Worn' or 'Wear')
    card.wearButton:setEnabled(not isWorn)
    card.wearButton.onClick = function() request('equip|' .. item.id) end
  else
    local pct = math.floor(ratio(item) * 100)
    card.progress:setPercent(pct)
    card.progress:setText(item.goal > 1 and (item.current .. ' / ' .. item.goal .. '  (' .. pct .. '%)') or 'Locked')
    card.title:setColor('#c8c8c8')
    card.wearButton:setVisible(false)
  end
end

function renderContent()
  if not window then return end
  local content = window.content
  content:destroyChildren()
  local list = lists[selected]
  if not list then return end
  local text = window.search:getText():lower()
  local items = {}
  for _, item in ipairs(list) do
    local ok = true
    if filter == 'done' and not item.owned then ok = false end
    if filter == 'pending' and item.owned then ok = false end
    if ok and text ~= '' and not (item.name:lower():find(text, 1, true) or item.requirement:lower():find(text, 1, true)
                                  or item.buff:lower():find(text, 1, true)) then ok = false end
    if ok then table.insert(items, item) end
  end
  -- unlocked first, then the ones closest to the goal
  table.sort(items, function(a, b)
    if a.owned ~= b.owned then return a.owned end
    if not a.owned and ratio(a) ~= ratio(b) then return ratio(a) > ratio(b) end
    return a.order < b.order
  end)
  local owned = 0
  for _, item in ipairs(list) do if item.owned then owned = owned + 1 end end
  local header = g_ui.createWidget('TitleHeader', content)
  header:setText(string.format('%s   -   %d / %d unlocked', selected, owned, #list))
  for _, item in ipairs(items) do addCard(item) end
  if #items == 0 then
    g_ui.createWidget('TitleHeader', content):setText('Nothing to show with this filter.')
  end
end
