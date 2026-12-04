-- game_autoloot: autoloot window. Data comes from the server by extended opcode 105 (Autoloot::getClientData); every action is the same text
-- command as !autoloot, sent through the opcode (the server answers with the full state):
--   "A" / "M|max|max" / "R|rarity,rarity|current" / "U|0 or 1" / "T|key|label|0 or 1" / "I|id|clientId|name" (list) / "X|id|clientId|name" (ignored) / "TRUNC"
local OPCODE = 105

local window, button
local data
local page = 'items'
local updating = false   -- true while the widgets are filled from the data (their change events must not send commands)
local confirmClear

function init()
  g_ui.importStyle('autoloot')
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, { onGameEnd = destroyWindow })
  button = modules.client_topmenu.addRightGameButton('autolootButton', tr('Autoloot'), '/images/topbuttons/autoloot', toggle)
end

function terminate()
  disconnect(g_game, { onGameEnd = destroyWindow })
  ProtocolGame.unregisterExtendedOpcode(OPCODE)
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

local function request(text)
  local protocol = g_game.getProtocolGame()
  if protocol and g_game.getFeature(GameExtendedOpcode) then protocol:sendExtendedOpcode(OPCODE, text) end
end

-- the id of an item dragged from a container, the inventory or the map. It is the id the client knows (the sprite id): the server
-- reads it with the prefix "c:" ("add c:2148") and converts it to its own id.
local function draggedItemId(widget)
  local item = widget and widget.currentDragThing
  if item and item:isItem() then return item:getId() end
  return nil
end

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
  request('overview')
end

function ensureWindow()
  if window then return end
  window = g_ui.createWidget('AutolootWindow', rootWidget)
  local pages = window.pages
  window.tabItems.onClick = function() showPage('items') end
  window.tabFilters.onClick = function() showPage('filters') end
  window.tabIgnored.onClick = function() showPage('ignored') end

  local items = pages.pageItems
  items.itemsDrop.onDrop = function(self, widget, mousePos)
    local id = draggedItemId(widget)
    if id then request('add c:' .. id) end
    return id ~= nil
  end
  local function addTyped()
    local text = items.itemsInput:getText():match("^%s*(.-)%s*$")
    if text ~= '' then
      request('add ' .. text)
      items.itemsInput:setText('')
    end
  end
  items.itemsAdd.onClick = addTyped
  items.itemsSearch.onTextChange = function() renderItems() end

  local ignored = pages.pageIgnored
  ignored.ignoreDrop.onDrop = function(self, widget, mousePos)
    local id = draggedItemId(widget)
    if id then request('ignore add c:' .. id) end
    return id ~= nil
  end
  ignored.ignoreAdd.onClick = function()
    local text = ignored.ignoreInput:getText():match("^%s*(.-)%s*$")
    if text ~= '' then
      request('ignore add ' .. text)
      ignored.ignoreInput:setText('')
    end
  end

  local filters = pages.pageFilters
  filters.rarityCombo.onOptionChange = function(combo, text, optionData)
    if updating then return end
    request('rarity ' .. (optionData or 'off'))
  end
  filters.uniqueCheck.onCheckChange = function(widget, checked)
    if updating then return end
    request('unique ' .. (checked and 'on' or 'off'))
  end

  window.clearButton.onClick = function(btn)
    if confirmClear then
      confirmClear = false
      btn:setText(tr('Clear list'))
      request('clear')
    else
      confirmClear = true
      btn:setText('Confirm?')
      scheduleEvent(function()
        if btn and not btn:isDestroyed() then
          confirmClear = false
          btn:setText(tr('Clear list'))
        end
      end, 3000)
    end
  end
  window.filtersButton.onClick = function() request('filters clear') end
  showPage('items')
end

function showPage(name)
  page = name
  local pages = window.pages
  pages.pageItems:setVisible(name == 'items')
  pages.pageFilters:setVisible(name == 'filters')
  pages.pageIgnored:setVisible(name == 'ignored')
  window.tabItems:setColor(name == 'items' and '#ffd45a' or 'white')
  window.tabFilters:setColor(name == 'filters' and '#ffd45a' or 'white')
  window.tabIgnored:setColor(name == 'ignored' and '#ffd45a' or 'white')
end

-- answers --------------------------------------------------------------------------------------------------------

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
    local d = { max = 0, rarities = {}, rarity = '', unique = false, attrs = {}, items = {}, ignored = {}, truncated = false }
    for line in (tostring(buffer) .. "\n"):gmatch("(.-)\r?\n") do
      local p = split(line)
      if p[1] == 'M' then
        d.max = tonumber(p[2]) or 0
      elseif p[1] == 'R' then
        -- the server lists them as "Uncommon, Rare, Epic": the spaces after the commas must go, or the option would not match the current one
        for name in (p[2] or ''):gmatch("[^,]+") do table.insert(d.rarities, (name:gsub("^%s+", ""):gsub("%s+$", ""))) end
        d.rarity = p[3] or ''
      elseif p[1] == 'U' then
        d.unique = p[2] == '1'
      elseif p[1] == 'T' then
        table.insert(d.attrs, { key = p[2], label = p[3] or p[2], on = p[4] == '1' })
      elseif p[1] == 'I' then
        table.insert(d.items, { id = tonumber(p[2]) or 0, clientId = tonumber(p[3]) or 0, name = p[4] or '?' })
      elseif p[1] == 'X' then
        table.insert(d.ignored, { id = tonumber(p[2]) or 0, clientId = tonumber(p[3]) or 0, name = p[4] or '?' })
      elseif p[1] == 'TRUNC' then
        d.truncated = true
      end
    end
    local byName = function(a, b) return a.name:lower() < b.name:lower() end
    table.sort(d.items, byName)
    table.sort(d.ignored, byName)
    data = d
    if window then render() end
  end)
  if not ok then g_logger.error('[game_autoloot] ' .. tostring(err)) end
end

-- rendering --------------------------------------------------------------------------------------------------------

local function fillList(list, entries, filter, removeCommand)
  list:destroyChildren()
  for _, entry in ipairs(entries) do
    if filter == '' or entry.name:lower():find(filter, 1, true) or tostring(entry.id) == filter then
      local row = g_ui.createWidget('AutolootRow', list)
      row:getChildById('icon'):setItemId(entry.clientId) -- the sprite id of the client, not the id of the server
      row:getChildById('name'):setText(entry.name)
      row:getChildById('itemId'):setText('[' .. entry.id .. ']')
      row:getChildById('removeButton').onClick = function() request(removeCommand .. ' ' .. entry.id) end
    end
  end
end

function renderItems()
  if not window or not data then return end
  local items = window.pages.pageItems
  fillList(items.itemsList, data.items, items.itemsSearch:getText():lower(), 'remove')
end

function render()
  if not window or not data then return end
  updating = true
  local rarity = data.rarity ~= '' and (data.rarity .. ' or better') or 'off'
  window.summary:setText(string.format('%d / %d items   |   rarity filter: %s   |   unique: %s   |   %d attributes',
    #data.items, data.max, rarity, data.unique and 'on' or 'off', (function() local n = 0 for _, a in ipairs(data.attrs) do if a.on then n = n + 1 end end return n end)()))

  renderItems()
  fillList(window.pages.pageIgnored.ignoreList, data.ignored, '', 'ignore remove')

  local filters = window.pages.pageFilters
  filters.rarityCombo:clearOptions()
  filters.rarityCombo:addOption('Off', 'off')
  for _, name in ipairs(data.rarities) do filters.rarityCombo:addOption(name .. ' or better', name) end
  filters.rarityCombo:setCurrentOption(data.rarity ~= '' and (data.rarity .. ' or better') or 'Off')
  filters.uniqueCheck:setChecked(data.unique)

  filters.attrList:destroyChildren()
  for _, attr in ipairs(data.attrs) do
    local check = g_ui.createWidget('AutolootAttribute', filters.attrList)
    check:setText(attr.label)
    check:setChecked(attr.on)
    check.onCheckChange = function(widget, checked)
      if updating then return end
      request('attribute ' .. (checked and 'add ' or 'remove ') .. attr.key)
    end
  end
  updating = false
end
