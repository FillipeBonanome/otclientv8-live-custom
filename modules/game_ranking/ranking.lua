-- game_ranking: window for the server's !rank command (game_textwindow hands the text dialog here).
--   "Highscore for <skill>" / blank / "Rank Level - Player Name" / "1.  <value>  -  <name>" ... / blank / "Last updated on:" / <date>
--   "Achievement ranking (account points)" / blank / "1. <name> - <n> points[  <- you]" ... / blank / "Your account: <n> points (position <p>)."
local BOARDS = {
  { key = 'level', label = 'Level', command = 'level' },
  { key = 'magic', label = 'Magic Level', command = 'magic' },
  { key = 'fist', label = 'Fist Fighting', command = 'fist' },
  { key = 'club', label = 'Club Fighting', command = 'club' },
  { key = 'sword', label = 'Sword Fighting', command = 'sword' },
  { key = 'axe', label = 'Axe Fighting', command = 'axe' },
  { key = 'distance', label = 'Distance Fighting', command = 'distance' },
  { key = 'shield', label = 'Shielding', command = 'shield' },
  { key = 'fish', label = 'Fishing', command = 'fish' },
  { key = 'achievements', label = 'Achievements', command = 'achievements' },
}
local MEDALS = { '#d8b030', '#b8b8c8', '#b87333' } -- gold, silver, bronze

local window, button
local data = {}          -- board key -> parsed board
local selected = 'level'
local pending            -- board key of the last request (fallback when the title is not recognised)

function init()
  g_ui.importStyle('ranking')
  connect(g_game, { onGameEnd = destroyWindow })
  button = modules.client_topmenu.addRightGameButton('rankingButton', tr('Ranking'), '/images/topbuttons/ranking', function()
    requestBoard(selected)
  end)
end

function terminate()
  disconnect(g_game, { onGameEnd = destroyWindow })
  if button then button:destroy() button = nil end
  destroyWindow()
end

function destroyWindow()
  if window then window:destroy() window = nil end
  data = {}
end

function hide()
  if window then window:hide() end
end

function requestBoard(key)
  local board
  for _, b in ipairs(BOARDS) do if b.key == key then board = b end end
  if not board or not g_game.isOnline() then return end
  pending = key
  g_game.talk('!rank ' .. board.command)
end

local function boardKeyFromTitle(title)
  title = title:lower()
  if title:find('magic') then return 'magic' end
  if title:find('fist') then return 'fist' end
  if title:find('club') then return 'club' end
  if title:find('sword') then return 'sword' end
  if title:find('axe') then return 'axe' end
  if title:find('distance') then return 'distance' end
  if title:find('shield') then return 'shield' end
  if title:find('fish') then return 'fish' end
  if title:find('level') then return 'level' end
  return nil
end

local function parseHighscore(text)
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do table.insert(lines, line) end
  local title = lines[1]:match("^Highscore for (.+)$") or ''
  local board = { entries = {}, valueLabel = 'Level', updated = '' }
  for i, line in ipairs(lines) do
    local position, value, name = line:match("^(%d+)%.%s+(%d+)%s+%-%s+(.+)$")
    if position then
      table.insert(board.entries, { position = tonumber(position), value = tonumber(value), name = name:match("^(.-)%s*$") })
    elseif line:find('Last updated on', 1, true) then
      board.updated = (lines[i + 1] or ''):match("^%s*(.-)%s*$")
    end
  end
  return boardKeyFromTitle(title), board
end

local function parseAchievements(text)
  local board = { entries = {}, valueLabel = 'points', updated = '' }
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do
    local position, name, points, you = line:match("^(%d+)%. (.-) %- (%d+) points(.*)$")
    if position then
      table.insert(board.entries, { position = tonumber(position), value = tonumber(points), name = name, own = you ~= nil and you:find('you', 1, true) ~= nil })
    elseif line:find('^Your account:') then
      board.footer = line
    end
  end
  return 'achievements', board
end

-- Called by game_textwindow. Returns true when the text was consumed.
function handleText(itemId, text)
  if not text then return false end
  local parser
  if text:find('^Highscore for ') then
    parser = parseHighscore
  elseif text:find('^Achievement ranking') then
    parser = parseAchievements
  else
    return false
  end
  local ok, err = pcall(function()
    local key, board = parser(text)
    key = key or pending or selected
    data[key] = board
    selected = key
    ensureWindow()
    render()
    window:show()
    window:raise()
    window:focus()
  end)
  if not ok then
    g_logger.error('[game_ranking] ' .. tostring(err))
    return false
  end
  return true
end

function ensureWindow()
  if window then return end
  window = g_ui.createWidget('RankingWindow', rootWidget)
  window.refreshButton.onClick = function() requestBoard(selected) end
  for _, board in ipairs(BOARDS) do
    local row = g_ui.createWidget('RankBoardRow', window.boards)
    row:getChildById('name'):setText(board.label)
    row.boardKey = board.key
    row.onClick = function()
      selected = board.key
      renderBoards()
      if data[board.key] then render() else requestBoard(board.key) end
    end
  end
end

function renderBoards()
  for _, row in ipairs(window.boards:getChildren()) do
    row:setOn(row.boardKey == selected)
  end
end

local function format(n)
  return tostring(n):reverse():gsub("(%d%d%d)", "%1."):reverse():gsub("^%.", "")
end

function render()
  if not window then return end
  renderBoards()
  local board = data[selected]
  local label
  for _, b in ipairs(BOARDS) do if b.key == selected then label = b.label end end
  window.title:setText(label or '')
  window.list:destroyChildren()
  if not board then return end

  local localPlayer = g_game.getLocalPlayer()
  local myName = localPlayer and localPlayer:getName():lower() or ''
  local top = board.entries[1] and board.entries[1].value or 1
  for _, e in ipairs(board.entries) do
    local row = g_ui.createWidget('RankRow', window.list)
    local own = e.own or e.name:lower() == myName
    row:getChildById('position'):setText('#' .. e.position)
    row:getChildById('name'):setText(e.name)
    row:getChildById('value'):setText(format(e.value) .. (board.valueLabel == 'points' and ' pts' or ''))
    local bar = row:getChildById('bar')
    bar:setPercent(top > 0 and math.max(4, math.floor(e.value * 100 / top)) or 0)
    bar:setBackgroundColor(own and '#3fa34d' or MEDALS[e.position] and (MEDALS[e.position]) or '#3a5a8a')
    if own then row:getChildById('name'):setColor('#ffffff') end
    if e.position <= 3 and not own then row:getChildById('position'):setColor('#101010') row:getChildById('name'):setColor('#101010') row:getChildById('value'):setColor('#101010') end
  end
  if #board.entries == 0 then
    window.subtitle:setText('Nobody in this ranking yet.')
  else
    window.subtitle:setText(selected == 'achievements' and 'Account points (each account shows its highest level character)' or ('Top ' .. #board.entries))
  end
  window.footer:setText(board.footer or (board.updated ~= '' and ('Last updated: ' .. board.updated) or ''))
end
