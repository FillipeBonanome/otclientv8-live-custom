-- game_spellinfo: window for the server's !spell <name> command. game_textwindow hands the text dialog here.
-- Text: name, blank, "Key: value" lines (and plain notes), blank, description, then optionally a blank line and
--   "Glyphs:" / "Glifos:", "A) name: description", "B) name: description", "Your glyph: B" / "Seu glifo: B" (or a "no glyph" sentence), notes.
-- The properties that start with "Your" / "Seu" / "Sua" (the damage or healing of the player) are shown highlighted.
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

local function parse(text)
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do table.insert(lines, line) end
  local spell = { name = lines[1] or '', words = '', yours = nil, props = {}, notes = {}, description = '', glyphs = {}, owned = nil, footer = {} }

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

  -- glyphs and everything after
  local inGlyphs = false
  for j = i + 1, #lines do
    local line = lines[j]
    if line == 'Glyphs:' or line == 'Glifos:' then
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
    info = parse(text)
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
end
