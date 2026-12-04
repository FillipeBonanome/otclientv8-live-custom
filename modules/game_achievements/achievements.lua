-- game_achievements: achievements window. Data comes from the server by extended opcode 101 (see
-- data/creaturescripts/scripts/extendedopcode.lua and Achievements::getClientData):
--   request "overview"            -> O / T|points|unlocked|total / C|category|unlocked|total / S|category|sub|unlocked|total|mine / N|name|current|goal|points|category
--   request "list|Category|Sub"   -> L|category|sub / name|description|points|current|goal|unlocked|hidden|reward|date|mine  (one line each)
--   pushed by the server          -> U|name   (an achievement was unlocked: the window refreshes itself)
local OPCODE = 101

local window, button
local overview             -- parsed "overview" answer
local lists = {}           -- "Category|Sub" -> parsed list
local selection = { kind = 'overview' }
local expanded = {}        -- category -> true when its vocation rows are shown
local filter = 'all'       -- all | done | pending

function init()
  g_ui.importStyle('achievements')
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, { onGameEnd = destroyWindow })
  button = modules.client_topmenu.addRightGameButton('achievementsButton', tr('Achievements'), '/images/topbuttons/achievements', toggle)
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
  selection = { kind = 'overview' }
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

local function format(n)
  return tostring(n):reverse():gsub("(%d%d%d)", "%1."):reverse():gsub("^%.", "")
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
  window = g_ui.createWidget('AchievementsWindow', rootWidget)
  window.search.onTextChange = function() renderContent() end
  window.refreshButton.onClick = refreshAll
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
  if selection.kind == 'list' then request('list|' .. selection.category .. '|' .. selection.sub) end
end

-- answers --------------------------------------------------------------------------------------------------------

function onOpcode(protocol, opcode, buffer)
  buffer = tostring(buffer)
  local first = buffer:sub(1, 2)
  if first == 'U|' then
    -- an achievement was unlocked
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
  if not ok then g_logger.error('[game_achievements] ' .. tostring(err)) end
end

function parseOverview(buffer)
  local data = { categories = {}, subs = {}, nearest = {}, points = 0, unlocked = 0, total = 0 }
  for _, line in ipairs(lines(buffer)) do
    local p = split(line, '|')
    if p[1] == 'T' then
      data.points, data.unlocked, data.total = tonumber(p[2]) or 0, tonumber(p[3]) or 0, tonumber(p[4]) or 0
    elseif p[1] == 'C' then
      table.insert(data.categories, { name = p[2], unlocked = tonumber(p[3]) or 0, total = tonumber(p[4]) or 0 })
    elseif p[1] == 'S' then
      data.subs[p[2]] = data.subs[p[2]] or {}
      table.insert(data.subs[p[2]], { name = p[3], unlocked = tonumber(p[4]) or 0, total = tonumber(p[5]) or 0, mine = p[6] == '1' })
    elseif p[1] == 'N' then
      table.insert(data.nearest, { name = p[2], current = tonumber(p[3]) or 0, goal = tonumber(p[4]) or 1,
                                   points = tonumber(p[5]) or 0, category = p[6] or '' })
    end
  end
  -- the vocation of the player first
  for _, subs in pairs(data.subs) do
    table.sort(subs, function(a, b)
      if a.mine ~= b.mine then return a.mine end
      return a.name < b.name
    end)
  end
  overview = data
  if window then
    renderHeader()
    renderTree()
    if selection.kind == 'overview' then renderContent() end
  end
end

function parseList(buffer)
  local all = lines(buffer)
  local head = split(all[1], '|')
  local list = { category = head[2] or '', sub = head[3] or '', items = {}, truncated = false }
  for i = 2, #all do
    if all[i] == 'TRUNC' then
      list.truncated = true
    else
      local p = split(all[i], '|')
      table.insert(list.items, { name = p[1], description = p[2] or '', points = tonumber(p[3]) or 0, current = tonumber(p[4]) or 0,
                                 goal = tonumber(p[5]) or 0, done = p[6] == '1', hidden = p[7] == '1', reward = p[8] or '',
                                 date = p[9] or '', mine = p[10] ~= '0', order = i })
    end
  end
  lists[list.category .. '|' .. list.sub] = list
  if window and selection.kind == 'list' and selection.category == list.category and selection.sub == list.sub then
    renderContent()
  end
end

-- header and tree --------------------------------------------------------------------------------------------------

function renderHeader()
  if not overview then return end
  window.summary:setText(string.format('%d / %d achievements   |   %s points', overview.unlocked, overview.total, format(overview.points)))
  window.totalBar:setPercent(overview.total > 0 and math.floor(overview.unlocked * 100 / overview.total) or 0)
  window.totalBar:setText(string.format('%d%% completed', overview.total > 0 and math.floor(overview.unlocked * 100 / overview.total) or 0))
end

local function selectEntry(newSelection)
  selection = newSelection
  renderTree()
  if selection.kind == 'overview' then
    renderContent()
  else
    local key = selection.category .. '|' .. selection.sub
    if lists[key] then renderContent() else
      window.content:destroyChildren()
      request('list|' .. selection.category .. '|' .. selection.sub)
    end
  end
end

local function addTreeRow(name, count, isSelected, onClick, color, indent)
  local row = g_ui.createWidget('AchTreeRow', window.tree)
  local label = row:getChildById('name')
  label:setText((indent and '    ' or '') .. name)
  if color then label:setColor(color) end
  row:getChildById('count'):setText(count or '')
  row:setOn(isSelected)
  row.onClick = onClick
end

function renderTree()
  if not window or not overview then return end
  window.tree:destroyChildren()
  addTreeRow('Overview', nil, selection.kind == 'overview', function() selectEntry({ kind = 'overview' }) end, '#ffd45a')
  for _, c in ipairs(overview.categories) do
    local subs = overview.subs[c.name]
    local isSelected = selection.kind == 'list' and selection.category == c.name and (not subs or selection.sub == '')
    local prefix = subs and (expanded[c.name] and '[-] ' or '[+] ') or ''
    addTreeRow(prefix .. c.name, c.unlocked .. '/' .. c.total, isSelected, function()
      if subs then
        expanded[c.name] = not expanded[c.name] or nil
        if expanded[c.name] then
          selectEntry({ kind = 'list', category = c.name, sub = subs[1].name })
        else
          renderTree()
        end
      else
        selectEntry({ kind = 'list', category = c.name, sub = '' })
      end
    end, c.unlocked == c.total and '#ffd45a' or nil)
    if subs and expanded[c.name] then
      for _, s in ipairs(subs) do
        addTreeRow(s.name, s.unlocked .. '/' .. s.total, selection.kind == 'list' and selection.category == c.name and selection.sub == s.name,
          function() selectEntry({ kind = 'list', category = c.name, sub = s.name }) end,
          s.mine and '#8fd0ff' or (s.unlocked == s.total and '#ffd45a' or nil), true)
      end
    end
  end
end

-- content ----------------------------------------------------------------------------------------------------------

local function addCard(item)
  local card = g_ui.createWidget('AchCard', window.content)
  local title, points, desc, bar, footer = card.title, card.points, card.description, card.progress, card.footer
  title:setText(item.name)
  desc:setText(item.description)
  desc:setTooltip(item.description)
  points:setText(item.points > 0 and ('+' .. item.points .. ' pts') or '')
  if item.hidden then
    title:setColor('#808080')
    bar:setPercent(0)
    bar:setText('?')
    footer:setText('Unlock it to reveal the name and description.')
  elseif item.done then
    title:setColor('#ffd45a')
    bar:setBackgroundColor('#c8a030')
    bar:setPercent(100)
    bar:setText('Completed')
    footer:setText((item.reward ~= '' and ('Reward: ' .. item.reward .. '   ') or '') .. (item.date ~= '' and ('Unlocked ' .. item.date) or ''))
  else
    local pct = item.goal > 0 and math.floor(item.current * 100 / item.goal) or 0
    bar:setPercent(pct)
    bar:setText(item.goal > 1 and (format(item.current) .. ' / ' .. format(item.goal) .. '  (' .. pct .. '%)') or 'Pending')
    if not item.mine then
      title:setColor('#909090')
      bar:setBackgroundColor('#555555')
      footer:setText('For another vocation')
    else
      footer:setText(item.reward ~= '' and ('Reward: ' .. item.reward) or '')
    end
  end
end

local function matches(item, text)
  if filter == 'done' and not item.done then return false end
  if filter == 'pending' and item.done then return false end
  if text ~= '' and not (item.name:lower():find(text, 1, true) or item.description:lower():find(text, 1, true)) then return false end
  return true
end

local function ratio(item)
  return item.goal > 0 and item.current / item.goal or 0
end

function renderContent()
  if not window then return end
  local content = window.content
  content:destroyChildren()
  local text = window.search:getText():lower()

  if selection.kind == 'overview' then
    if not overview then return end
    local header = g_ui.createWidget('AchHeader', content)
    header:setText('Progress by category')
    for _, c in ipairs(overview.categories) do
      local bar = g_ui.createWidget('AchBar', content)
      local pct = c.total > 0 and math.floor(c.unlocked * 100 / c.total) or 0
      bar:setPercent(pct)
      bar:setText(string.format('%s: %d / %d  (%d%%)', c.name, c.unlocked, c.total, pct))
      if c.unlocked == c.total then bar:setBackgroundColor('#c8a030') end
      bar.onClick = function()
        local subs = overview.subs[c.name]
        if subs then expanded[c.name] = true end
        selectEntry({ kind = 'list', category = c.name, sub = subs and subs[1].name or '' })
      end
    end
    if #overview.nearest > 0 then
      local nearHeader = g_ui.createWidget('AchHeader', content)
      nearHeader:setText('Closest to completion')
      for _, n in ipairs(overview.nearest) do
        if text == '' or n.name:lower():find(text, 1, true) then
          addCard({ name = n.name, description = n.category, points = n.points, current = n.current, goal = n.goal,
                    done = false, hidden = false, reward = '', date = '', mine = true })
        end
      end
    end
    return
  end

  local list = lists[selection.category .. '|' .. selection.sub]
  if not list then return end
  local items = {}
  for _, item in ipairs(list.items) do
    if matches(item, text) then table.insert(items, item) end
  end
  -- in progress first (closest on top), then pending, then the completed ones
  table.sort(items, function(a, b)
    local function group(i) return i.done and 3 or ((ratio(i) > 0 and i.mine) and 1 or 2) end
    local ga, gb = group(a), group(b)
    if ga ~= gb then return ga < gb end
    if ga == 1 and ratio(a) ~= ratio(b) then return ratio(a) > ratio(b) end
    return a.order < b.order
  end)
  local done = 0
  for _, item in ipairs(list.items) do if item.done then done = done + 1 end end
  local header = g_ui.createWidget('AchHeader', content)
  header:setText(string.format('%s%s   -   %d / %d completed', list.category, list.sub ~= '' and (' / ' .. list.sub) or '', done, #list.items))
  for _, item in ipairs(items) do addCard(item) end
  if #items == 0 then
    local empty = g_ui.createWidget('AchHeader', content)
    empty:setText('Nothing to show with this filter.')
  end
  if list.truncated then
    local more = g_ui.createWidget('AchHeader', content)
    more:setText('List too long: choose a sub category to see the rest.')
  end
end
