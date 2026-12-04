-- game_vocations: window for the server's !vocations command (game_textwindow hands the text dialog here).
-- Text: "Vocation list", then "id|name|promotedName|premium|current|description|promotedDescription" per base vocation.
local window, button
local vocations = {}
local selected

function init()
  g_ui.importStyle('vocations')
  connect(g_game, { onGameEnd = destroyWindow })
  button = modules.client_topmenu.addRightGameButton('vocationsButton', tr('Vocations'), '/images/topbuttons/vocations', function()
    if g_game.isOnline() then g_game.talk('!vocations') end
  end)
end

function terminate()
  disconnect(g_game, { onGameEnd = destroyWindow })
  if button then button:destroy() button = nil end
  destroyWindow()
end

function destroyWindow()
  if window then window:destroy() window = nil end
  vocations, selected = {}, nil
end

function hide()
  if window then window:hide() end
end

local function parse(text)
  vocations = {}
  local first = true
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do
    if first then
      first = false
    else
      local id, name, promoted, premium, current, desc, promotedDesc = line:match("^(%d+)|(.-)|(.-)|(%d)|(%d)|(.-)|(.*)$")
      if id then
        table.insert(vocations, { id = tonumber(id), name = name, promoted = promoted, premium = premium == '1',
                                  current = current == '1', description = desc, promotedDescription = promotedDesc })
      end
    end
  end
end

local function selectVocation(index)
  selected = index
  local v = vocations[index]
  if not v then return end
  window.title:setText(v.name)
  local sub = v.premium and 'Premium' or 'Free'
  if v.promoted ~= '' then sub = sub .. '   |   Promotion: ' .. v.promoted end
  window.subtitle:setText(sub)
  local text = v.description
  if v.promoted ~= '' and v.promotedDescription ~= '' then
    text = text .. "\n\n" .. v.promoted .. ":\n" .. v.promotedDescription
  end
  window.description:setText(text)
  window.description:setEditable(false)
  window.description:setCursorVisible(false)
  window.detailsButton:setEnabled(true)
  for i, row in ipairs(window.list:getChildren()) do
    row:setBackgroundColor(i == index and '#ffffff33' or 'alpha')
  end
end

-- Called by game_textwindow. Returns true when the text was consumed.
function handleText(itemId, text)
  if not text or not text:find('^Vocation list\n') then return false end
  local ok, err = pcall(function()
    parse(text)
    if not window then
      window = g_ui.createWidget('VocationsWindow', rootWidget)
      window.detailsButton.onClick = function()
        local v = vocations[selected]
        if v then
          hide()
          if g_game.isOnline() then g_game.talk('!vocation ' .. v.name) end
        end
      end
      window.mineButton.onClick = function()
        hide()
        if g_game.isOnline() then g_game.talk('!vocation') end
      end
    end
    window.list:destroyChildren()
    local current
    for i, v in ipairs(vocations) do
      local row = g_ui.createWidget('VocationRow', window.list)
      row:getChildById('name'):setText(v.name)
      if v.current then
        row:getChildById('tag'):setText('(you)')
        row:getChildById('name'):setColor('#ffd45a')
        current = i
      end
      row.onClick = function() selectVocation(i) end
    end
    selectVocation(selected and vocations[selected] and selected or current or 1)
    window:show()
    window:raise()
    window:focus()
  end)
  if not ok then
    g_logger.error('[game_vocations] ' .. tostring(err))
    return false
  end
  return true
end
