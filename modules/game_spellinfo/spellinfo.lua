-- game_spellinfo: window for the server's !spell <name> command. game_textwindow hands the text dialog here.
-- Text: name, blank, "Key: value" lines (and plain notes), blank, description, then optionally a blank line and
--   "Glyphs:" / "Glifos:", "A) name: description", "B) name: description", "Your glyph: B" / "Seu glifo: B" (or a "no glyph" sentence), notes.
-- The properties that start with "Your" / "Seu" / "Sua" (the damage or healing of the player) are shown highlighted.
-- Spells with a skill tree add, at the end: "Tree:" / "Arvore:", one line per node
--   N|id|tier|glyph|flags|rank|max|cost|state|icon|reason|name|description
-- and "Points: n" / "Pontos: n". The window then has a "Skill tree" button that opens the game_spelltree module, which also
-- receives the refreshed text after a node is bought (it asks for it with !spell and this module forwards it).
local window
local info          -- parsed spell
local selectedGlyph

function init()
  g_ui.importStyle('spellinfo')
  connect(g_game, { onGameEnd = destroyWindow })
end

function terminate()
  disconnect(g_game, { onGameEnd = destroyWindow })
  destroyWindow()
end

function destroyWindow()
  if window then window:destroy() window = nil end
  info = nil
end

function hide()
  if window then window:hide() end
end

local function parseNode(line)
  local parts = {}
  for piece in (line .. '|'):gmatch('(.-)|') do table.insert(parts, piece) end
  if parts[1] ~= 'N' or #parts < 13 then return nil end
  local description = {}
  for k = 13, #parts do table.insert(description, parts[k]) end
  return {
    id = parts[2], tier = tonumber(parts[3]) or 1,
    glyph = parts[4] ~= '-' and parts[4] or nil,
    keystone = parts[5]:find('K', 1, true) ~= nil,
    rank = tonumber(parts[6]) or 0, max = tonumber(parts[7]) or 1, cost = tonumber(parts[8]) or 0,
    state = parts[9], icon = parts[10], reason = parts[11], name = parts[12], description = table.concat(description, '|')
  }
end

local function parse(text)
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do table.insert(lines, line) end
  local spell = { name = lines[1] or '', words = '', yours = nil, props = {}, notes = {}, description = '', glyphs = {}, owned = nil, footer = {}, nodes = {}, points = 0 }

  local i = 3
  while i <= #lines and lines[i] ~= '' do
    local k, v = lines[i]:match("^(.-):%s*(.*)$")
    if k then
      if k == 'Words' or k == 'Palavras' then
        spell.words = v
      elseif k:find('^Your ') or k:find('^Seu ') or k:find('^Sua ') then
        spell.yours = k .. ': ' .. v
      else
        table.insert(spell.props, { k, v })
      end
    else
      table.insert(spell.notes, lines[i])
    end
    i = i + 1
  end

  -- description: the lines until the next blank line
  i = i + 1
  local desc = {}
  while i <= #lines and lines[i] ~= '' do
    table.insert(desc, lines[i])
    i = i + 1
  end
  spell.description = table.concat(desc, ' ')

  -- glyphs, the tree and everything after
  local inGlyphs, inTree = false, false
  for j = i + 1, #lines do
    local line = lines[j]
    if line == 'Tree:' or line == 'Arvore:' then
      inTree, inGlyphs = true, false
    elseif inTree then
      local node = parseNode(line)
      if node then
        table.insert(spell.nodes, node)
      else
        local points = line:match("^Points: (%d+)") or line:match("^Pontos: (%d+)")
        if points then spell.points = tonumber(points) end
      end
    elseif line == 'Glyphs:' or line == 'Glifos:' then
      inGlyphs = true
    elseif inGlyphs and line ~= '' then
      local letter, name, text = line:match("^([AB])%) (.-): (.*)$")
      if letter then
        spell.glyphs[letter] = { name = name, description = text }
      else
        local mine = line:match("^Your glyph: ([AB])") or line:match("^Seu glifo: ([AB])")
        if mine then spell.owned = mine else table.insert(spell.footer, line) end
      end
    elseif line ~= '' then
      table.insert(spell.footer, line)
    end
  end
  return spell
end

-- Called by game_textwindow. Returns true when the text was consumed.
function handleText(itemId, text)
  if not text or not text:find('\n\n', 1, true)
     or not (text:find('\nVocations: ', 1, true) or text:find('\nVocacoes: ', 1, true)) then
    return false
  end
  local ok, err = pcall(function()
    local parsed = parse(text)

    -- the skill tree window asked for this text (after learning a node): it takes it and this window stays closed
    local tree = modules.game_spelltree
    if tree and #parsed.nodes > 0 and tree.wants(parsed.name) then
      tree.update(parsed)
      return
    end

    info = parsed
    ensureWindow()
    render()
    window:show()
    window:raise()
    window:focus()
  end)
  if not ok then
    g_logger.error('[game_spellinfo] ' .. tostring(err))
    return false
  end
  return true
end

local NODE_DEFAULT = { background = '#2a2a2a', border = '#606060' }
local NODE_OWNED = { background = '#2f6f3a', border = '#7fe07f' }

local function paintNode(node, glyph, letter)
  node:getChildById('letter'):setText('Glyph ' .. letter)
  node:getChildById('name'):setText(glyph and glyph.name or 'Not available yet')
  local style = (info.owned == letter) and NODE_OWNED or NODE_DEFAULT
  node:setBackgroundColor(style.background)
  node:setBorderColor(selectedGlyph == letter and '#ffd45a' or style.border)
  node:setBorderWidth(2)
  node:getChildById('name'):setColor(glyph and 'white' or '#707070')
end

local function renderGlyphs()
  local panel = window.glyphPanel
  local tree = panel.tree
  paintNode(tree.nodeA, info.glyphs.A, 'A')
  paintNode(tree.nodeB, info.glyphs.B, 'B')
  tree.lineA:setBackgroundColor(info.owned == 'A' and '#7fe07f' or '#707070')
  tree.lineB:setBackgroundColor(info.owned == 'B' and '#7fe07f' or '#707070')

  local glyph = selectedGlyph and info.glyphs[selectedGlyph]
  local text = ''
  if glyph then
    text = glyph.name .. (info.owned == selectedGlyph and '   (your glyph)' or '') .. "\n" .. glyph.description
  else
    text = 'Click a glyph to see what it changes.'
  end
  panel.glyphDescription:setText(text)
  panel.glyphDescription:setEditable(false)
  panel.glyphDescription:setCursorVisible(false)
end

function selectGlyph(letter)
  selectedGlyph = letter
  renderGlyphs()
end

function render()
  window.title:setText(info.name)
  window:setText(info.name)
  window.words:setText(info.words)
  window.yours:setText(info.yours or '')
  window.yours:setVisible(info.yours ~= nil)
  window.yours:setHeight(info.yours and 22 or 0)
  window.yours:setMarginTop(info.yours and 8 or 0)

  window.props:destroyChildren()
  local rows = 0
  for _, p in ipairs(info.props) do
    local row = g_ui.createWidget('SpellPropRow', window.props)
    row:getChildById('name'):setText(p[1])
    row:getChildById('value'):setText(p[2])
    rows = rows + 1
  end
  for _, n in ipairs(info.notes) do
    local row = g_ui.createWidget('SpellPropRow', window.props)
    row:getChildById('name'):setText(n)
    row:getChildById('name'):setColor('#e0b050')
    rows = rows + 1
  end
  window.props:setHeight(rows * 16 + 4)

  window.description:setText(info.description)
  window.description:setEditable(false)
  window.description:setCursorVisible(false)

  window.treeButton:setVisible(#info.nodes > 0)

  local hasGlyphs = info.glyphs.A ~= nil or info.glyphs.B ~= nil
  local panel = window.glyphPanel
  panel:setVisible(hasGlyphs)
  panel:setHeight(hasGlyphs and 290 or 0)
  if hasGlyphs then
    panel.tree.spellNode:getChildById('letter'):setText('')
    panel.tree.spellNode:getChildById('name'):setText(info.name)
    panel.tree.spellNode:getChildById('name'):setMargin(2)
    panel.glyphFooter:setText(table.concat(info.footer, ' '))
    selectedGlyph = info.owned or 'A'
    panel.tree.nodeA.onClick = function() selectGlyph('A') end
    panel.tree.nodeB.onClick = function() selectGlyph('B') end
    renderGlyphs()
  end
end

function ensureWindow()
  if window then return end
  window = g_ui.createWidget('SpellInfoWindow', rootWidget)
  window.listButton.onClick = function()
    hide()
    if g_game.isOnline() then g_game.talk('!spells') end
  end
  window.treeButton.onClick = function()
    if info and modules.game_spelltree then
      hide()
      modules.game_spelltree.open(info)
    end
  end
end
