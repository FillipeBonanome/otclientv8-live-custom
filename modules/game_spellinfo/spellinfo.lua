-- game_spellinfo: window for the server's !spell <name> command. game_textwindow hands the text dialog here.
-- Text format: name, blank, "Key: value" lines (and plain notes), blank, description, [blank, "Glyphs:"/"Glifos:", glyph lines]
local window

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
end

function hide()
  if window then window:hide() end
end

local function parse(text)
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do table.insert(lines, line) end
  local info = { name = lines[1] or '', props = {}, notes = {}, body = {} }
  local i = 3
  while i <= #lines and lines[i] ~= '' do
    local k, v = lines[i]:match("^(.-):%s*(.*)$")
    if k then table.insert(info.props, { k, v }) else table.insert(info.notes, lines[i]) end
    i = i + 1
  end
  for j = i + 1, #lines do table.insert(info.body, lines[j]) end
  return info
end

-- Called by game_textwindow. Returns true when the text was consumed.
function handleText(itemId, text)
  if not text or not text:find('\n\n', 1, true)
     or not (text:find('\nVocations: ', 1, true) or text:find('\nVocacoes: ', 1, true)) then
    return false
  end
  local ok, err = pcall(function()
    local info = parse(text)
    ensureWindow()
    window.title:setText(info.name)
    window:setText(info.name)

    local props = window.props
    props:destroyChildren()
    local rows = 0
    for _, p in ipairs(info.props) do
      local row = g_ui.createWidget('SpellPropRow', props)
      row:getChildById('name'):setText(p[1])
      row:getChildById('value'):setText(p[2])
      rows = rows + 1
    end
    for _, n in ipairs(info.notes) do
      local row = g_ui.createWidget('SpellPropRow', props)
      row:getChildById('name'):setText(n)
      row:getChildById('name'):setColor('#e0b050')
      rows = rows + 1
    end
    props:setHeight(rows * 16 + 4)

    local body = table.concat(info.body, '\n')
    window.description:setText(body)
    window.description:setEditable(false)
    window.description:setCursorVisible(false)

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

function ensureWindow()
  if window then return end
  window = g_ui.createWidget('SpellInfoWindow', rootWidget)
  window.listButton.onClick = function()
    hide()
    if g_game.isOnline() then g_game.talk('!spells') end
  end
end
