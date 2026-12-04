-- game_vocations: window for the server's !vocations command (game_textwindow hands the text dialog here).
-- Text: "Vocation list", then "id|name|promotedName|premium|current|description|promotedDescription" per base vocation.
-- the axes of the radar chart, clockwise from the top (the order of the ratings sent by the server)
local AXES = { 'Facilidade', 'Dano Single', 'Dano em Area', 'Sobrevivencia', 'Mobilidade', 'Suporte' }
local RADAR_SIZE = 190
local radarCache = {} -- vocation id -> base64 png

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
      local id, name, promoted, premium, current, desc, promotedDesc, ratings, locked = line:match("^(%d+)|(.-)|(.-)|(%d)|(%d)|(.-)|(.-)|([%d,]*)|(%d)$")
      if not id then
        id, name, promoted, premium, current, desc, promotedDesc, ratings = line:match("^(%d+)|(.-)|(.-)|(%d)|(%d)|(.-)|(.-)|([%d,]*)$")
      end
      if not id then
        id, name, promoted, premium, current, desc, promotedDesc = line:match("^(%d+)|(.-)|(.-)|(%d)|(%d)|(.-)|(.*)$")
      end
      if id then
        local scores = {}
        for n in (ratings or ''):gmatch("%d+") do table.insert(scores, tonumber(n)) end
        table.insert(vocations, { id = tonumber(id), name = name, promoted = promoted, premium = premium == '1',
                                  current = current == '1', locked = locked == '1', description = desc, promotedDescription = promotedDesc,
                                  ratings = #scores == #AXES and scores or nil })
      end
    end
  end
end

-- draws the radar of the vocation and puts the six labels around it
function showRadar(v)
  local panel = window.radarPanel
  local radar = panel.radar
  if not v.ratings then
    radar:setImageSource('')
    for i = 1, #AXES do panel:getChildById('axis' .. i):setText('') end
    return
  end

  if radar.setImageSourceBase64 then
    if not radarCache[v.id] then
      local ok, png = pcall(Radar.render, v.ratings, { size = RADAR_SIZE, max = 10, rings = 5 })
      if ok then radarCache[v.id] = base64.encode(png) else g_logger.error('[game_vocations] radar: ' .. tostring(png)) end
    end
    if radarCache[v.id] then radar:setImageSourceBase64(radarCache[v.id]) end
  end

  -- labels: the radar image is centered in the panel (190 x 240 area), each label sits just outside its axis
  local cx, cy = panel:getWidth() / 2, panel:getHeight() / 2
  if panel:getWidth() <= 1 then cx, cy = 170, 120 end
  local imageX, imageY = cx - RADAR_SIZE / 2, cy - RADAR_SIZE / 2
  for i, name in ipairs(AXES) do
    local label = panel:getChildById('axis' .. i)
    local text = name .. ' ' .. v.ratings[i]
    label:setText(text)
    local x, y = Radar.axisPoint(i, #AXES, 10, 10, RADAR_SIZE, 6)
    x, y = imageX + x, imageY + y
    local width = #text * 6
    local lx, ly
    if i == 1 then lx, ly = x - width / 2, y - 18
    elseif i == 4 then lx, ly = x - width / 2, y + 6
    elseif x > cx then lx, ly = x + 8, y - 6
    else lx, ly = x - 8 - width, y - 6 end
    label:setMarginLeft(math.max(0, math.floor(lx)))
    label:setMarginTop(math.max(0, math.floor(ly)))
  end
end

local function selectVocation(index)
  selected = index
  local v = vocations[index]
  if not v then return end
  window.title:setText(v.name)
  local sub, text
  if v.locked then
    sub = 'Locked'
    text = 'This vocation is still a secret. Only its ratings are known; discover how to unlock it.'
  else
    sub = v.premium and 'Premium' or 'Free'
    if v.promoted ~= '' then sub = sub .. '   |   Promotion: ' .. v.promoted end
    text = v.description
    if v.promoted ~= '' and v.promotedDescription ~= '' then
      text = text .. "\n\n" .. v.promoted .. ":\n" .. v.promotedDescription
    end
  end
  window.subtitle:setText(sub)
  window.description:setText(text)
  window.description:setEditable(false)
  window.description:setCursorVisible(false)
  window.detailsButton:setEnabled(not v.locked)
  showRadar(v)
  for i, row in ipairs(window.list:getChildren()) do
    row:setOn(i == index)
    row:setBorderWidth(i == index and 1 or 0)
    row:setBorderColor('#8ab4ff')
    if i == index then window.list:ensureChildVisible(row) end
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
      if v.locked then
        row:getChildById('name'):setColor('#808080')
      elseif v.current then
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
    -- the labels need the final size of the panel: place them again once the layout is done
    scheduleEvent(function()
      if window and vocations[selected] then showRadar(vocations[selected]) end
    end, 50)
  end)
  if not ok then
    g_logger.error('[game_vocations] ' .. tostring(err))
    return false
  end
  return true
end
