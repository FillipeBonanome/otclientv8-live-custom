-- game_attributes: dynamic window for the server's !attributes command.
-- The server still sends the data as a text dialog (item 1982); game_textwindow hands that text
-- to handleText() here, which parses the "[Section]" / "Key: Value" lines and builds the window.

local DIALOG_ITEM_ID = 1982
local window
local sections = {}   -- ordered list of { name = "...", rows = { {name=, value=}, ... } }
local collapsed = {}  -- section name -> true
local lastText

local button

function init()
  g_ui.importStyle('attributes')
  connect(g_game, { onGameEnd = destroyWindow })
  button = modules.client_topmenu.addRightGameButton('attributesButton', tr('Attributes'), '/images/topbuttons/attributes', function()
    if g_game.isOnline() then g_game.talk('!attributes') end
  end)
end

function terminate()
  disconnect(g_game, { onGameEnd = destroyWindow })
  if button then button:destroy() button = nil end
  destroyWindow()
end

function destroyWindow()
  if window then
    window:destroy()
    window = nil
  end
  sections = {}
  lastText = nil
end

function hide()
  if window then window:hide() end
end

-- Called by game_textwindow. Returns true when the text was consumed.
function handleText(itemId, text)
  if not text or not text:find('^%s*%[General%]') then
    return false
  end
  local ok, err = pcall(function()
    parse(text)
    ensureWindow()
    refreshHeader()
    refreshList()
    window:show()
    window:raise()
    window:focus()
  end)
  if not ok then
    g_logger.error('[game_attributes] ' .. tostring(err))
    return false -- fall back to the normal text dialog
  end
  return true
end

function parse(text)
  sections = {}
  local current
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do
    local section = line:match("^%[(.+)%]$")
    if section then
      current = { name = section, rows = {} }
      table.insert(sections, current)
    elseif current and line ~= "" then
      local k, v = line:match("^(.-):%s*(.*)$")
      if k then
        table.insert(current.rows, { name = k, value = v })
      end
    end
  end
end

local function getValue(sectionName, key)
  for _, s in ipairs(sections) do
    if s.name == sectionName then
      for _, r in ipairs(s.rows) do
        if r.name == key then return r.value end
      end
    end
  end
end

local function setBar(bar, label, value)
  local cur, max = tostring(value or ''):match("(%d+)%s*/%s*(%d+)")
  cur, max = tonumber(cur), tonumber(max)
  if cur and max and max > 0 then
    bar:setPercent(math.floor(cur * 100 / max))
    bar:setText(label .. ": " .. cur .. " / " .. max)
  else
    bar:setPercent(0)
    bar:setText(label)
  end
end

function refreshHeader()
  local name = getValue('General', 'Name') or ''
  local voc = getValue('General', 'Vocation') or ''
  local level = getValue('General', 'Level') or '?'
  window.title:setText(string.format('%s - %s - Level %s', name, voc, level))
  setBar(window.hpBar, 'Health', getValue('Status', 'Health'))
  setBar(window.mpBar, 'Mana', getValue('Status', 'Mana'))

  local exp = getValue('General', 'Experience') or ''
  local total, toNext = exp:match("^(%d+)%s*%((%d+) to next level%)")
  window.expBar:setPercent(0)
  window.expBar:setText(total and ('Experience: ' .. total .. '  (' .. toNext .. ' to next level)') or ('Experience: ' .. exp))
end

-- value colouring: none/0 gray, positive bonuses green, resistances/amplifications handled by sign
local function valueColor(sectionName, value)
  if value == 'none' or value == '0' or value:match('^[+x]?0%.?0*%%?$') then
    return '#707070'
  end
  if value:match('^%-') then return '#ff6060' end
  if sectionName:find('Bonuses') or sectionName:find('Elemental') or sectionName:find('Rates') then
    if value:find('%d') then return '#60e060' end
  end
  return 'white'
end

local function isEmpty(value)
  return value == 'none' or value:match('^[+x]?0%.?0*%%?$') ~= nil
end

function refreshList()
  if not window then return end
  local list = window.list
  list:destroyChildren()

  local filter = window.search:getText():lower()
  local hideEmpty = window.hideEmpty:isChecked()

  for _, s in ipairs(sections) do
    local rows = {}
    for _, r in ipairs(s.rows) do
      local matches = filter == '' or r.name:lower():find(filter, 1, true) or s.name:lower():find(filter, 1, true)
      if matches and not (hideEmpty and isEmpty(r.value)) then
        table.insert(rows, r)
      end
    end
    if #rows > 0 then
      local isCollapsed = collapsed[s.name] and filter == ''
      local header = g_ui.createWidget('AttrSection', list)
      header:setText((isCollapsed and '[+] ' or '[-] ') .. s.name .. '  (' .. #rows .. ')')
      header.onClick = function()
        collapsed[s.name] = not collapsed[s.name] or nil
        refreshList()
      end
      if not isCollapsed then
        for _, r in ipairs(rows) do
          local row = g_ui.createWidget('AttrRow', list)
          row:getChildById('name'):setText(r.name)
          local v = row:getChildById('value')
          v:setText(r.value)
          v:setColor(valueColor(s.name, r.value))
        end
      end
    end
  end
end

function ensureWindow()
  if window then return end
  window = g_ui.createWidget('AttributesWindow', rootWidget)
  window.search.onTextChange = refreshList
  window.hideEmpty.onCheckChange = refreshList
  window.refreshButton.onClick = function()
    if g_game.isOnline() then g_game.talk('!attributes') end
  end
end
