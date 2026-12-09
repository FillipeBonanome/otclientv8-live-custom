-- game_spelltree: skill tree of one spell. Round nodes with an icon; the selected node shows its description in a panel on the right
-- of the screen, with the button that adds a point. The data comes from the server's !spell text, parsed by game_spellinfo
-- (see the format there): game_spellinfo.open() hands it here and, after a purchase, the refreshed text comes back through update().
-- Images: data/images/game/spelltree (made by tools/spelltree-icons/make_icons.py in the server folder).
local window, detail, listWindow, button
local pendingOpen -- name of the spell whose tree was asked from the list: the next !spell text for it opens the tree
local data        -- parsed spell {name, nodes, glyphs, owned, points, footer}
local selected    -- {kind = 'node', id = ...} | {kind = 'glyph', letter = 'A' | 'B'}

local IMG = '/images/game/spelltree/'
local TREE_W = 440
local ICON_TINT = { owned = '#ffffff', partial = '#ffffff', available = '#f0e0b0', locked = '#707070', pending = '#6a5050' }
local STATUS = { owned = 'Learned', available = 'Available', locked = 'Locked', pending = 'Coming soon' }

-- positions (centre of the nodes)
local TIER_Y = { [1] = 30, [2] = 102 }
local GLYPH_Y = 184
local BRANCH_FIRST_Y, BRANCH_STEP = 264, 72
local BRANCH_X = { A = 150, B = 290 }

function init()
  g_ui.importStyle('spelltree')
  connect(g_game, { onGameEnd = destroyWindows })
  button = modules.client_topmenu.addRightGameButton('spellTreeButton', tr('Skill tree'), '/images/topbuttons/skilltree', function()
    if g_game.isOnline() then g_game.talk('!trees') end
  end)
end

function terminate()
  disconnect(g_game, { onGameEnd = destroyWindows })
  if button then button:destroy() button = nil end
  destroyWindows()
end

function destroyWindows()
  if window then window:destroy() window = nil end
  detail = nil -- child of the tree window, destroyed with it
  if listWindow then listWindow:destroy() listWindow = nil end
  data, selected, pendingOpen = nil, nil, nil
end

function closeList()
  if listWindow then listWindow:hide() end
end

function close()
  if window then window:hide() end
end

-- game_spellinfo asks: should the text of !spell <name> come here (the tree is open for that spell)?
function wants(name)
  if pendingOpen == name then return true end
  return window ~= nil and window:isVisible() and data ~= nil and data.name == name
end

local function ensureWindows()
  if window then return end
  window = g_ui.createWidget('SpellTreeWindow', rootWidget)
  detail = g_ui.createWidget('SpellTreeDetail', window)
  window.infoButton.onClick = function()
    local name = data and data.name
    close()
    if name and g_game.isOnline() then g_game.talk('!spell ' .. name) end
  end
  window.resetButton.onClick = resetTree
  window.listButton.onClick = function()
    close()
    if g_game.isOnline() then g_game.talk('!trees') end
  end
  detail.buyButton.onClick = buySelected
end

function open(info)
  ensureWindows()
  if not data or data.name ~= info.name then selected = nil end
  data = info
  render()
  window:show()
  window:raise()
  window:focus()
end

function update(info)
  if pendingOpen == info.name then
    pendingOpen = nil
    open(info)
    return
  end
  if not window then return end
  data = info
  render()
end

local function refresh()
  if data and g_game.isOnline() then g_game.talk('!spell ' .. data.name) end
end

function buySelected()
  if not data or not selected or selected.kind ~= 'node' then return end
  g_game.talk('!tree buy ' .. data.name .. ' ' .. selected.id)
  scheduleEvent(refresh, 300)
end

function resetTree()
  if not data then return end
  g_game.talk('!tree reset ' .. data.name)
  scheduleEvent(refresh, 300)
end

-- --- drawing ---------------------------------------------------------------------------------------------------

local function place(widget, x, y)
  widget:addAnchor(AnchorTop, 'parent', AnchorTop)
  widget:addAnchor(AnchorLeft, 'parent', AnchorLeft)
  widget:setMarginTop(math.floor(y))
  widget:setMarginLeft(math.floor(x))
end

-- connectors: thin (LINE_THICKNESS px) but in a bright gold, so they stand out; the ones of learned nodes are green
local LINE_THICKNESS = 2
local function addLine(parent, x, y, width, height, lit)
  if width <= 2 then x = x - (LINE_THICKNESS - width) / 2 width = LINE_THICKNESS end
  if height <= 2 then y = y - (LINE_THICKNESS - height) / 2 height = LINE_THICKNESS end
  local line = g_ui.createWidget('TreeLine', parent)
  place(line, x, y)
  line:setSize({ width = width, height = height })
  line:setBackgroundColor(lit and '#6fe06f' or '#e0c070')
end

local function nodeSize(node) return node.keystone and 56 or 48 end

local function selectNode(id)
  selected = { kind = 'node', id = id }
  render()
end

local function selectGlyph(letter)
  selected = { kind = 'glyph', letter = letter }
  render()
end

-- faint ring that shows while the mouse is over a node
local function addHoverRing(parent, cx, cy, size)
  local ring = g_ui.createWidget('TreeRing', parent)
  ring:setSize({ width = size + 12, height = size + 12 })
  place(ring, cx - (size + 12) / 2, cy - (size + 12) / 2)
  ring:setImageSource(IMG .. 'ring_' .. size)
  ring:setOpacity(0.45)
  ring:setVisible(false)
  return ring
end

local function addCircle(parent, node, cx, cy)
  local size = nodeSize(node)
  local widget = g_ui.createWidget('TreeCircle', parent)
  widget:setSize({ width = size, height = size })
  place(widget, cx - size / 2, cy - size / 2)
  widget:setImageSource(IMG .. (node.keystone and 'key_' or 'node_') .. node.state)
  local icon = widget:getChildById('icon')
  icon:setImageSource(IMG .. 'icon_' .. (node.icon or 'star'))
  icon:setImageColor(ICON_TINT[node.state] or '#ffffff')
  widget:getChildById('rank'):setText(node.max > 1 and node.state ~= 'pending' and (node.rank .. '/' .. node.max) or '')
  widget.onClick = function() selectNode(node.id) end
  local hover = addHoverRing(parent, cx, cy, size)
  widget.onHoverChange = function(_, hovered) hover:setVisible(hovered) end
  return widget
end

local function addRing(parent, cx, cy, size)
  local ring = g_ui.createWidget('TreeRing', parent)
  ring:setSize({ width = size + 12, height = size + 12 })
  place(ring, cx - (size + 12) / 2, cy - (size + 12) / 2)
  ring:setImageSource(IMG .. 'ring_' .. size)
end

-- the glyph node: two coloured halves until a glyph is chosen, then one full circle of that colour
local function addGlyph(parent, cx, cy)
  local owned = data.owned
  local hover = addHoverRing(parent, cx, cy, 64)
  local function half(letter, x, width, full)
    local widget = g_ui.createWidget('TreeHalf', parent)
    widget:setSize({ width = width, height = 64 })
    place(widget, x, cy - 32)
    widget:setImageSource(IMG .. 'glyph_' .. letter:lower() .. (full and '_full' or '_half'))
    widget:getChildById('letter'):setText(letter)
    widget.onClick = function() selectGlyph(letter) end
    widget.onHoverChange = function(_, hovered) hover:setVisible(hovered) end
  end

  if owned then
    half(owned, cx - 32, 64, true)
  else
    half('A', cx - 32, 32, false)
    half('B', cx, 32, false)
  end
end

local function describeNode(node)
  local status = STATUS[node.state] or node.state
  if node.state == 'partial' then status = 'Rank ' .. node.rank .. '/' .. node.max end
  if node.state ~= 'owned' and node.state ~= 'pending' then status = status .. '  -  ' .. node.cost .. ' pts' end
  return status
end

local function renderDetail()
  local circle = detail:getChildById('preview')
  local icon = circle:getChildById('icon')
  local buy = detail.buyButton
  buy:setVisible(false)
  detail:getChildById('reason'):setText('')

  if not selected then
    circle:setImageSource('')
    icon:setImageSource('')
    circle:getChildById('rank'):setText('')
    detail:getChildById('name'):setText('Select a node')
    detail:getChildById('status'):setText('')
    detail:getChildById('description'):setText('Click a node of the tree to see what it does and to add a point.')
    return
  end

  if selected.kind == 'glyph' then
    local glyph = data.glyphs[selected.letter]
    circle:setImageSource(IMG .. 'glyph_' .. selected.letter:lower() .. '_full')
    icon:setImageSource('')
    circle:getChildById('rank'):setText('')
    detail:getChildById('name'):setText('Glyph ' .. selected.letter .. (glyph and (': ' .. glyph.name) or ''))
    detail:getChildById('status'):setText(data.owned == selected.letter and 'Your glyph' or (data.owned and 'Not chosen' or 'Choose one of the two'))
    detail:getChildById('description'):setText(glyph and glyph.description or 'Not available yet.')
    detail:getChildById('reason'):setText('Glyphs are carved by the glyph master of your vocation. The first one needs 3 nodes of the tree. The branch below depends on it.')
    return
  end

  for _, node in ipairs(data.nodes) do
    if node.id == selected.id then
      circle:setImageSource(IMG .. (node.keystone and 'key_' or 'node_') .. node.state)
      circle:getChildById('rank'):setText('')
      icon:setImageSource(IMG .. 'icon_' .. (node.icon or 'star'))
      icon:setImageColor(ICON_TINT[node.state] or '#ffffff')
      detail:getChildById('name'):setText(node.name)
      detail:getChildById('status'):setText(describeNode(node))
      detail:getChildById('description'):setText(node.description)
      detail:getChildById('reason'):setText(node.state == 'locked' and node.reason or '')
      buy:setVisible(node.state == 'available' or node.state == 'partial')
    end
  end
end

function render()
  window:setText(data.name .. ' - Skill tree')
  window.title:setText(data.name)
  window.points:setText('Free points: ' .. data.points)

  local tree = window.tree
  tree:destroyChildren()

  local rows = { [1] = {}, [2] = {}, A = {}, B = {} }
  for _, node in ipairs(data.nodes) do
    if node.glyph then table.insert(rows[node.glyph], node)
    elseif rows[node.tier] then table.insert(rows[node.tier], node) end
  end

  -- positions of every node: {node, cx, cy}
  local placed = {}
  for _, tier in ipairs({ 1, 2 }) do
    local count = #rows[tier]
    for index, node in ipairs(rows[tier]) do
      table.insert(placed, { node = node, cx = TREE_W * index / (count + 1), cy = TIER_Y[tier], tier = tier, index = index })
    end
  end
  for _, letter in ipairs({ 'A', 'B' }) do
    for index, node in ipairs(rows[letter]) do
      table.insert(placed, { node = node, cx = BRANCH_X[letter], cy = BRANCH_FIRST_Y + (index - 1) * BRANCH_STEP, letter = letter, index = index })
    end
  end

  -- connectors first (the circles are drawn on top)
  local center = TREE_W / 2
  for _, p in ipairs(placed) do
    if p.tier == 1 then
      addLine(tree, p.cx - 1, p.cy + 24, 2, TIER_Y[2] - TIER_Y[1] - 48, p.node.state == 'owned')
    elseif p.tier == 2 then
      addLine(tree, p.cx - 1, p.cy + 24, 2, 10, p.node.state == 'owned')
    end
  end
  if #rows[2] > 0 then
    local first, last = placed[#rows[1] + 1], placed[#rows[1] + #rows[2]]
    addLine(tree, first.cx - 1, TIER_Y[2] + 34, last.cx - first.cx + 2, 2, false)
  end
  addLine(tree, center - 1, TIER_Y[2] + 34, 2, GLYPH_Y - 32 - (TIER_Y[2] + 34), data.owned ~= nil)
  addLine(tree, center - 1, GLYPH_Y + 32, 2, 10, data.owned ~= nil)
  addLine(tree, BRANCH_X.A - 1, GLYPH_Y + 42, BRANCH_X.B - BRANCH_X.A + 2, 2, false)
  for _, letter in ipairs({ 'A', 'B' }) do
    local lit = data.owned == letter
    local fromY = GLYPH_Y + 42
    for index, node in ipairs(rows[letter]) do
      local top = BRANCH_FIRST_Y + (index - 1) * BRANCH_STEP - nodeSize(node) / 2
      addLine(tree, BRANCH_X[letter] - 1, fromY, 2, top - fromY, lit)
      lit = node.state == 'owned'
      fromY = BRANCH_FIRST_Y + (index - 1) * BRANCH_STEP + nodeSize(node) / 2
    end
  end

  for _, p in ipairs(placed) do addCircle(tree, p.node, p.cx, p.cy) end
  addGlyph(tree, center, GLYPH_Y)

  if selected then
    if selected.kind == 'glyph' then
      addRing(tree, center, GLYPH_Y, 64)
    else
      for _, p in ipairs(placed) do
        if p.node.id == selected.id then addRing(tree, p.cx, p.cy, nodeSize(p.node)) end
      end
    end
  end

  renderDetail()
end

-- --- list of the spells with a tree (cards) --------------------------------------------------------------------------
-- Text of the server's !trees: "Skill trees - <vocation> (<n>)", blank, "T|name|level|learned|total|glyphLetter|glyphName|icon|spent" lines,
-- then "Points: n". game_textwindow hands it here.
local list = { title = '', points = 0, trees = {} }

local function parseList(text)
  list = { title = '', points = 0, trees = {} }
  local first = true
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do
    if first then
      list.title = line
      first = false
    elseif line:sub(1, 2) == 'T|' then
      local parts = {}
      for piece in (line .. '|'):gmatch('(.-)|') do table.insert(parts, piece) end
      if #parts >= 9 then
        table.insert(list.trees, {
          name = parts[2], level = tonumber(parts[3]) or 0, learned = tonumber(parts[4]) or 0, total = tonumber(parts[5]) or 0,
          letter = parts[6] ~= '-' and parts[6] or nil, glyph = parts[7] ~= '-' and parts[7] or nil, icon = parts[8], spent = tonumber(parts[9]) or 0
        })
      end
    else
      local points = line:match("^Points: (%d+)")
      if points then list.points = tonumber(points) end
    end
  end
end

local function openFromCard(tree)
  pendingOpen = tree.name
  closeList()
  if g_game.isOnline() then g_game.talk('!spell ' .. tree.name) end
end

local function renderList()
  listWindow.title:setText(list.title)
  listWindow.points:setText('Free points: ' .. list.points)
  local cards = listWindow.cards
  cards:destroyChildren()
  listWindow.empty:setVisible(#list.trees == 0)
  listWindow.empty:setText('No spell of your vocation has a skill tree yet.')

  local playerLevel = g_game.getLocalPlayer() and g_game.getLocalPlayer():getLevel() or 0
  for _, tree in ipairs(list.trees) do
    local card = g_ui.createWidget('TreeCard', cards)
    local locked = playerLevel < tree.level
    local state = locked and 'locked' or (tree.learned >= tree.total and tree.total > 0 and 'owned' or (tree.learned > 0 and 'partial' or 'available'))
    local circle = card:getChildById('circle')
    circle:setImageSource(IMG .. 'node_' .. state)
    local icon = circle:getChildById('icon')
    icon:setImageSource(IMG .. 'icon_' .. (tree.icon or 'star'))
    icon:setImageColor(ICON_TINT[state] or '#ffffff')
    circle:getChildById('rank'):setText('')
    card:getChildById('name'):setText(tree.name)
    card:getChildById('name'):setColor(locked and '#808080' or 'white')
    card:getChildById('progress'):setText(tree.learned .. '/' .. tree.total .. ' nodes')
    if locked then
      card:getChildById('glyph'):setText('Needs level ' .. tree.level)
      card:getChildById('glyph'):setColor('#a06060')
    else
      card:getChildById('glyph'):setText(tree.letter and ('Glyph ' .. tree.letter .. ': ' .. tree.glyph) or 'No glyph yet')
      card:getChildById('glyph'):setColor(tree.letter and '#d9a05a' or '#808080')
    end
    card.onClick = function() openFromCard(tree) end
  end
end

-- Called by game_textwindow. Returns true when the text was consumed.
function handleText(itemId, text)
  if not text or not text:find('^Skill trees') then return false end
  local ok, err = pcall(function()
    parseList(text)
    if not listWindow then
      listWindow = g_ui.createWidget('SpellTreeListWindow', rootWidget)
    end
    renderList()
    listWindow:show()
    listWindow:raise()
    listWindow:focus()
  end)
  if not ok then
    g_logger.error('[game_spelltree] ' .. tostring(err))
    return false
  end
  return true
end
