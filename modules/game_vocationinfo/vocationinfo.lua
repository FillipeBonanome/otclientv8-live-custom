-- game_vocationinfo: window for the server's !vocation command. game_textwindow hands the text dialog here.
-- Text: "Vocation: Name", "Premium needed: yes/no", blank, description, blank, then "Section:" headers with indented
-- "Key: value" lines and top level "Key: value" lines.
local window

function init()
  g_ui.importStyle('vocationinfo')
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
  local info = { name = lines[1]:match("^Vocation: (.+)$"), premium = (lines[2] or ''):match("^Premium needed: (.+)$"),
                 description = lines[4] or '', rows = {} }
  local section
  for i = 5, #lines do
    local line = lines[i]
    local header = line:match("^(%S[^:]-):$")
    local indented, v = line:match("^%s+(.-): (.+)$")
    local k, tv = line:match("^(%S[^:]-): (.+)$")
    if header then
      section = header
    elseif indented then
      table.insert(info.rows, { (section and (section .. ' - ') or '') .. indented, v })
    elseif k then
      section = nil
      table.insert(info.rows, { k, tv })
    end
  end
  return info
end

-- Called by game_textwindow. Returns true when the text was consumed.
function handleText(itemId, text)
  if not text or not text:find('^Vocation: ') or not text:find('\nPer level:', 1, true) then return false end
  local ok, err = pcall(function()
    local info = parse(text)
    if not window then
      window = g_ui.createWidget('VocationInfoWindow', rootWidget)
      window.listButton.onClick = function()
        hide()
        if g_game.isOnline() then g_game.talk('!vocations') end
      end
    end
    window.title:setText(info.name or '')
    window:setText(info.name or 'Vocation')
    window.premium:setText(info.premium == 'yes' and 'Premium account needed' or 'Free account')
    window.description:setText(info.description)
    window.description:setEditable(false)
    window.description:setCursorVisible(false)

    window.props:destroyChildren()
    for _, r in ipairs(info.rows) do
      local row = g_ui.createWidget('VocationPropRow', window.props)
      row:getChildById('name'):setText(r[1])
      row:getChildById('value'):setText(r[2])
    end
    window.props:setHeight(#info.rows * 16 + 4)

    window:show()
    window:raise()
    window:focus()
  end)
  if not ok then
    g_logger.error('[game_vocationinfo] ' .. tostring(err))
    return false
  end
  return true
end
