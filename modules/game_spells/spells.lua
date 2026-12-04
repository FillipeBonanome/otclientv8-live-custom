-- game_spells: window for the server's !spells command. game_textwindow hands the text dialog here.
-- Line format: "words - name | lvl N | ml N | mana X[ (bloqueada)]"
local window
local title = ''
local spells = {}

local button

function init()
  g_ui.importStyle('spells')
  connect(g_game, { onGameEnd = destroyWindow })
  button = modules.client_topmenu.addRightGameButton('spellsButton', tr('Spells'), '/images/topbuttons/spells', function()
    if g_game.isOnline() then g_game.talk('!spells') end
  end)
end

function terminate()
  disconnect(g_game, { onGameEnd = destroyWindow })
  if button then button:destroy() button = nil end
  destroyWindow()
end

function destroyWindow()
  if window then window:destroy() window = nil end
  spells = {}
end

function hide()
  if window then window:hide() end
end

local function parse(text)
  spells = {}
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do table.insert(lines, line) end
  title = lines[1] or ''
  for _, line in ipairs(lines) do
    local words, name, lvl, ml, mana, locked = line:match("^(.-) %- (.-) | lvl (%d+) | ml (%d+) | mana (%S+)(.*)$")
    if words then
      table.insert(spells, {
        words = words, name = name, level = tonumber(lvl), ml = tonumber(ml),
        mana = mana, locked = locked ~= nil and locked:find('%(') ~= nil
      })
    end
  end
end

-- Called by game_textwindow. Returns true when the text was consumed.
function handleText(itemId, text)
  if not text or not text:find('^%s*Magias de ') then return false end
  local ok, err = pcall(function()
    parse(text)
    ensureWindow()
    window.title:setText(title)
    refreshList()
    window:show()
    window:raise()
    window:focus()
  end)
  if not ok then
    g_logger.error('[game_spells] ' .. tostring(err))
    return false
  end
  return true
end

function refreshList()
  if not window then return end
  local list = window.list
  list:destroyChildren()
  local filter = window.search:getText():lower()
  local hideLocked = window.hideLocked:isChecked()
  for _, s in ipairs(spells) do
    local matches = filter == '' or s.name:lower():find(filter, 1, true) or s.words:lower():find(filter, 1, true)
    if matches and not (hideLocked and s.locked) then
      local row = g_ui.createWidget('SpellRow', list)
      row:getChildById('name'):setText(s.name)
      row:getChildById('words'):setText(s.words)
      local stats = row:getChildById('stats')
      stats:setText('Lvl ' .. s.level .. '  |  ML ' .. s.ml .. '  |  Mana ' .. s.mana)
      if s.locked then
        row:getChildById('name'):setColor('#ff7070')
        stats:setColor('#ff7070')
        row:setTooltip('Locked - click for details')
      end
      row.onClick = function()
        hide()
        if g_game.isOnline() then g_game.talk('!spell ' .. s.name) end
      end
    end
  end
end

function ensureWindow()
  if window then return end
  window = g_ui.createWidget('SpellsWindow', rootWidget)
  window.search.onTextChange = refreshList
  window.hideLocked.onCheckChange = refreshList
end
