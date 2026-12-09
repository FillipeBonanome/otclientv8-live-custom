-- game_bestiary: windows for the server's !bestiary command. game_textwindow hands the text dialogs here.
--   list text:   "Bestiary list" / "discovered|total|points|totalPoints" / "name|kills|level|maxLevel|nextKills" ...
--   detail text: "Bestiary - Name (ID n)", blank, "Key: value" lines, ..., free text (elements, loot, footer)
local OPCODE = 107
local listWindow, detailWindow, sheetWindow
local button
local overview            -- {discovered, total, points, totalPoints, categories = {{name, found, total}}}
local lists = {}          -- category -> { items = {...}, truncated }
local selectedCategory
local filter = 'all'      -- all | found | unknown
local currentPage         -- categories | monsters

function init()
  g_ui.importStyle('bestiary')
  -- flat gray silhouette of the creatures that were not discovered yet
  pcall(function() g_shaders.createOutfitShader('outfit_gray', '/shaders/outfit_default_vertex', '/shaders/outfit_gray_fragment') end)
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  registerSheet()
  connect(g_game, { onGameEnd = destroyWindows })
  button = modules.client_topmenu.addRightGameButton('bestiaryButton', tr('Bestiary'), '/images/topbuttons/bestiary', function()
    if g_game.isOnline() then g_game.talk('!bestiary') end
  end)
end

function terminate()
  disconnect(g_game, { onGameEnd = destroyWindows })
  ProtocolGame.unregisterExtendedOpcode(OPCODE)
  unregisterSheet()
  if button then button:destroy() button = nil end
  destroyWindows()
end

function destroyWindows()
  if listWindow then listWindow:destroy() listWindow = nil end
  if detailWindow then detailWindow:destroy() detailWindow = nil end
  if sheetWindow then sheetWindow:destroy() sheetWindow = nil end
  overview, lists, selectedCategory = nil, {}, nil
end

function hideList() if listWindow then listWindow:hide() end end
function hideDetail() if detailWindow then detailWindow:hide() end end

local function splitLines(text)
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do table.insert(lines, line) end
  return lines
end

local function show(window)
  window:show()
  window:raise()
  window:focus()
end

-- Called by game_textwindow. Returns true when the text was consumed.
function handleText(itemId, text)
  if not text then return false end
  local handler
  if text:find('^Bestiary %- .- %(ID %d+%)') then
    handler = showDetail
  elseif text:find('^Bestiary list\n') then
    -- a server that still sends the list as text: ask for the data of the window instead
    request('overview')
    return true
  else
    return false
  end
  local ok, err = pcall(handler, text)
  if not ok then
    g_logger.error('[game_bestiary] ' .. tostring(err))
    return false
  end
  return true
end

-- list ---------------------------------------------------------------------------------------------------------

-- "lookType,head,body,legs,feet,addons,itemClientId" -> the outfit table of UICreature (nil when there is no sprite)
function parseOutfit(text)
  local t = {}
  for n in tostring(text or ''):gmatch("%d+") do table.insert(t, tonumber(n)) end
  if #t < 7 then return nil end
  if t[1] > 0 then return { type = t[1], head = t[2], body = t[3], legs = t[4], feet = t[5], addons = t[6] } end
  if t[7] > 0 then return { type = 0, auxType = t[7] } end
  return nil
end

function setSprite(widget, outfit)
  if outfit then
    widget:setOutfit(outfit)
    widget:setVisible(true)
  else
    widget:setVisible(false)
  end
end


local function formatNumber(n)
  return tostring(n):reverse():gsub("(%d%d%d)", "%1."):reverse():gsub("^%.", "")
end

function request(text)
  local protocol = g_game.getProtocolGame()
  if protocol and g_game.getFeature(GameExtendedOpcode) then protocol:sendExtendedOpcode(OPCODE, text) end
end

local function split(text)
  local parts, init = {}, 1
  while true do
    local from = text:find('|', init, true)
    if not from then table.insert(parts, text:sub(init)) break end
    table.insert(parts, text:sub(init, from - 1))
    init = from + 1
  end
  return parts
end

-- answers of the server: "O" overview, "L|Category" list of the cards of one category
function onOpcode(protocol, opcode, buffer)
  local ok, err = pcall(function()
    local lines = splitLines(tostring(buffer))
    if lines[1] == 'O' then
      local o = { discovered = 0, total = 0, points = 0, totalPoints = 0, categories = {} }
      for i = 2, #lines do
        local p = split(lines[i])
        if p[1] == 'T' then
          o.discovered, o.total, o.points, o.totalPoints = tonumber(p[2]) or 0, tonumber(p[3]) or 0, tonumber(p[4]) or 0, tonumber(p[5]) or 0
        elseif p[1] == 'C' then
          table.insert(o.categories, { name = p[2], found = tonumber(p[3]) or 0, total = tonumber(p[4]) or 0, outfit = parseOutfit(p[5]) })
        end
      end
      overview = o
      lists = {}
      showOverview()
    elseif lines[1] and lines[1]:sub(1, 2) == 'L|' then
      local header = split(lines[1])
      local category = header[2] or ''
      local page, pages = tonumber(header[3]), tonumber(header[4])
      -- a long category (the Bosses) comes in pages: "L|Name|page|pages"; the first page starts the list, the next ones are added to it
      local list = { items = {}, truncated = false }
      if page and page > 0 and lists[category] and lists[category].loading then list = lists[category] end
      for i = 2, #lines do
        if lines[i] == 'TRUNC' then
          list.truncated = true
        else
          local p = split(lines[i])
          if p[1] and tonumber(p[1]) then
            table.insert(list.items, { id = tonumber(p[1]), found = p[2] == '1', name = p[3] or '???', kills = tonumber(p[4]) or 0,
                                       level = tonumber(p[5]) or 0, maxLevel = tonumber(p[6]) or 0, nextKills = tonumber(p[7]) or 0,
                                       outfit = parseOutfit(p[8]) })
          end
        end
      end
      lists[category] = list
      list.loading = false
      if page and pages and page + 1 < pages then
        list.loading = true
        request('category|' .. category .. '|' .. (page + 1))
      end
      if listWindow and category == selectedCategory then renderCards() end
    end
  end)
  if not ok then g_logger.error('[game_bestiary] ' .. tostring(err)) end
end

function ensureListWindow()
  if listWindow then return end
  listWindow = g_ui.createWidget('BestiaryListWindow', rootWidget)
  local monstersPage = listWindow.pages.pageMonsters
  monstersPage.search.onTextChange = function() renderCards() end
  monstersPage.backButton.onClick = function() showPage('categories') end
  listWindow.helpButton.onClick = function()
    if g_game.isOnline() then g_game.talk('!bestiary help') end
  end
  listWindow.refreshButton.onClick = function() request('overview') end
  local function setFilter(name)
    filter = name
    updateFilterButtons()
    renderCards()
  end
  monstersPage.filterAll.onClick = function() setFilter('all') end
  monstersPage.filterFound.onClick = function() setFilter('found') end
  monstersPage.filterUnknown.onClick = function() setFilter('unknown') end
  updateFilterButtons()
end

function updateFilterButtons()
  local page = listWindow.pages.pageMonsters
  page.filterAll:setColor(filter == 'all' and '#ffd45a' or 'white')
  page.filterFound:setColor(filter == 'found' and '#ffd45a' or 'white')
  page.filterUnknown:setColor(filter == 'unknown' and '#ffd45a' or 'white')
end

-- the two views of the window: the cards of the categories, and the cards of the creatures of one category
function showPage(name)
  currentPage = name
  listWindow.pages.pageCategories:setVisible(name == 'categories')
  listWindow.pages.pageMonsters:setVisible(name == 'monsters')
end

function showOverview()
  local wasHidden = not listWindow or not listWindow:isVisible()
  ensureListWindow()
  local o = overview
  listWindow.summary:setText(string.format('Discovered %d / %d   |   Bestiary points %s / %s', o.discovered, o.total, formatNumber(o.points), formatNumber(o.totalPoints)))
  listWindow.discoveredBar:setPercent(o.total > 0 and math.floor(o.discovered * 100 / o.total) or 0)
  listWindow.discoveredBar:setText(o.discovered .. ' / ' .. o.total .. ' monsters')

  local panel = listWindow.pages.pageCategories.categoryCards
  panel:destroyChildren()
  for _, c in ipairs(o.categories) do
    local card = g_ui.createWidget('BestiaryCategoryCard', panel)
    card:getChildById('name'):setText(c.name)
    local sprite = card:getChildById('sprite')
    if c.outfit then
      local outfit = c.outfit
      if c.found == 0 then
        outfit = { type = outfit.type, head = outfit.head, body = outfit.body, legs = outfit.legs, feet = outfit.feet, addons = outfit.addons,
                   auxType = outfit.auxType, shader = 'outfit_gray' }
      end
      sprite:setOutfit(outfit)
    else
      sprite:setVisible(false)
    end
    local bar = card:getChildById('bar')
    bar:setPercent(c.total > 0 and math.floor(c.found * 100 / c.total) or 0)
    bar:setText(c.found .. ' / ' .. c.total)
    if c.found == c.total then
      bar:setBackgroundColor('#c8a030')
      card:setBorderColor('#ffd45a')
    end
    card:setTooltip('Click to see the creatures of this category')
    card.onClick = function()
      selectedCategory = c.name
      listWindow.pages.pageMonsters.categoryTitle:setText(c.name)
      listWindow.pages.pageMonsters.cards:destroyChildren()
      showPage('monsters')
      if lists[c.name] then renderCards() else request('category|' .. c.name) end
    end
  end

  -- a hidden window opens on the categories; a refresh keeps the view the player is on
  if wasHidden or currentPage == nil or not selectedCategory then
    showPage('categories')
  elseif currentPage == 'monsters' then
    request('category|' .. selectedCategory)
  end
  show(listWindow)
end

-- the card of a creature: its sprite, name and progress. Not discovered: gray silhouette, "????" and no details.
function renderCards()
  if not listWindow or not selectedCategory then return end
  local list = lists[selectedCategory]
  local page = listWindow.pages.pageMonsters
  local panel = page.cards
  panel:destroyChildren()
  if not list then return end

  local text = page.search:getText():lower()
  local found, total = 0, #list.items
  for _, m in ipairs(list.items) do if m.found then found = found + 1 end end
  page.categoryTitle:setText(string.format('%s   -   %d / %d discovered', selectedCategory, found, total))

  for _, m in ipairs(list.items) do
    local show = true
    if filter == 'found' and not m.found then show = false end
    if filter == 'unknown' and m.found then show = false end
    if show and text ~= '' and not (m.found and m.name:lower():find(text, 1, true)) then show = false end
    if show then
      local card = g_ui.createWidget('BestiaryCard', panel)
      local sprite = card:getChildById('sprite')
      local outfit = m.outfit
      if outfit then
        if not m.found then
          outfit = { type = outfit.type, head = outfit.head, body = outfit.body, legs = outfit.legs, feet = outfit.feet, addons = outfit.addons,
                     auxType = outfit.auxType, shader = 'outfit_gray' }
        end
        sprite:setOutfit(outfit)
      else
        sprite:setVisible(false)
      end
      local name, info = card:getChildById('name'), card:getChildById('info')
      if m.found then
        name:setText(m.name)
        info:setText(formatNumber(m.kills) .. ' kills')
        -- one star per level of knowledge: gold for the levels reached, gray for the ones that are missing
        local stars = card:getChildById('stars')
        local count = math.max(1, m.maxLevel)
        stars:setWidth(count * 11 - 2)
        for i = 1, count do
          g_ui.createWidget(i <= m.level and 'BestiaryStar' or 'BestiaryStarOff', stars)
        end
        card:setTooltip('Click for details   (level ' .. m.level .. ' of ' .. m.maxLevel .. ')')
        if m.level >= m.maxLevel then
          card:setBorderColor('#ffd45a')
          name:setColor('#ffd45a')
        end
        card.onClick = function()
          hideList()
          if g_game.isOnline() then g_game.talk('!bestiary ' .. m.name) end
        end
      else
        name:setText('????')
        name:setColor('#808080')
        info:setText('Not discovered')
        card:setTooltip('Defeat this creature to discover it')
      end
    end
  end
end

-- detail -------------------------------------------------------------------------------------------------------

local function setBar(bar, label, cur, max)
  cur, max = tonumber(cur), tonumber(max)
  if cur and max and max > 0 then
    bar:setPercent(math.min(100, math.floor(cur * 100 / max)))
  else
    bar:setPercent(cur and 100 or 0)
  end
  bar:setText(label)
end

function showDetail(text)
  local lines = splitLines(text)
  local name = lines[1]:match("^Bestiary %- (.-) %(ID")
  local props, body = {}, {}
  local sprite
  local bodyStarted = false
  for i = 2, #lines do
    local line = lines[i]
    if bodyStarted then
      table.insert(body, line)
    elseif line ~= '' then
      local k, v = line:match("^(%S[^:]-): (.+)$")
      if k == 'Sprite' then
        sprite = parseOutfit(v)
      elseif k then
        table.insert(props, { k, v })
      else
        bodyStarted = true
        table.insert(body, line)
      end
    end
  end

  if not detailWindow then
    detailWindow = g_ui.createWidget('BestiaryDetailWindow', rootWidget)
    detailWindow.listButton.onClick = function()
      hideDetail()
      if g_game.isOnline() then g_game.talk('!bestiary') end
    end
  end

  detailWindow.title:setText(name or '')
  setSprite(detailWindow.sprite, sprite)
  detailWindow:setText(name or 'Bestiary')

  local shown = {}
  detailWindow.killsBar:setPercent(0)
  detailWindow.killsBar:setText('Kills')
  detailWindow.levelBar:setPercent(0)
  detailWindow.levelBar:setText('Knowledge level')
  for _, p in ipairs(props) do
    if p[1] == 'Kills' then
      local k, m = p[2]:match("%[(%d+)/(%S+)%]")
      setBar(detailWindow.killsBar, 'Kills: ' .. (k or '?') .. ' / ' .. (m or '?'), k, tonumber(m) or k)
    elseif p[1] == 'Knowledge level' then
      local c, m = p[2]:match("^(%d+)/(%d+)")
      setBar(detailWindow.levelBar, 'Knowledge level: ' .. p[2], c, m)
    else
      table.insert(shown, p)
    end
  end

  local panel = detailWindow.props
  panel:destroyChildren()
  for _, p in ipairs(shown) do
    local row = g_ui.createWidget('BestiaryPropRow', panel)
    row:getChildById('name'):setText(p[1])
    row:getChildById('value'):setText(p[2])
    if p[2]:find('???', 1, true) then row:getChildById('value'):setColor('#707070') end
  end
  panel:setHeight(#shown * 16 + 4)

  while #body > 0 and body[#body] == '' do table.remove(body) end
  detailWindow.body:setText(table.concat(body, '\n'))
  detailWindow.body:setEditable(false)
  detailWindow.body:setCursorVisible(false)
  show(detailWindow)
end

-- sheet of a monster (extended opcode 108) -------------------------------------------------------------------------
-- "D|name|id" "S|outfit" "K|kills|level|maxLevel|expBonus|points|maxPoints|killsToNext|killsPerLevel" "H|hp" "E|exp" "A|armor|defense|speed"
-- "V|elementsKnown|lootKnown|chancesKnown|attacksKnown" "R|element|percent" "L|itemId|clientId|name|tier|chance"
-- "N|suggestedLevel" "B|kind|element|min|max|intervalMs|chance|range" (one damaging attack; kind = melee, ranged or area)
local SHEET_OPCODE = 108
local TIER_ORDER = { 'common', 'uncommon', 'rare', 'veryrare' }
local TIERS = {
  common = { label = 'Common', color = '#c8c8c8' },
  uncommon = { label = 'Uncommon', color = '#3fbf3f' },
  rare = { label = 'Rare', color = '#3f8fff' },
  veryrare = { label = 'Very rare', color = '#b050ff' },
}
local ELEMENT_COLORS = { physical = '#c8c8c8', energy = '#d070ff', earth = '#5fbf3f', fire = '#ff7a30', ice = '#6fd0ff', holy = '#ffe070',
                         death = '#a0a0a0', drown = '#4f8fff', lifedrain = '#e04040', manadrain = '#5f5fff', healing = '#3fbf3f', undefined = '#c8c8c8' }
local KIND_NAMES = { melee = 'melee', ranged = 'ranged', area = 'area' }
local RESIST_GOOD, RESIST_BAD = '#3fbf3f', '#e04040'
local ELEMENT_NAMES = { physical = 'Physical', energy = 'Energy', earth = 'Earth', fire = 'Fire', ice = 'Ice', holy = 'Holy', death = 'Death', drown = 'Drown' }

function hideSheet() if sheetWindow then sheetWindow:hide() end end

function registerSheet()
  ProtocolGame.registerExtendedOpcode(SHEET_OPCODE, onSheetOpcode)
end

function unregisterSheet()
  ProtocolGame.unregisterExtendedOpcode(SHEET_OPCODE)
  if sheetWindow then sheetWindow:destroy() sheetWindow = nil end
end

local function sectionHeader(parent, text)
  local header = g_ui.createWidget('BestiarySectionHeader', parent)
  header:setText(text)
  return header
end

local function infoLabel(parent, text, color)
  local label = g_ui.createWidget('Label', parent)
  label:setText(text)
  label:setColor(color or '#a0a0a0')
  label:setTextWrap(true)
  label:setTextAutoResize(true)
  label:setMarginTop(6)
  return label
end

local function addAttackRow(parent, a)
  local label = g_ui.createWidget('Label', parent)
  local text = string.format('%s (%s)   %s - %s   every %.1fs   %d%%', ELEMENT_NAMES[a.element] or a.element, KIND_NAMES[a.kind] or a.kind,
    formatNumber(a.min), formatNumber(a.max), a.interval / 1000, a.chance)
  if a.range > 0 then text = text .. '   range ' .. a.range end
  label:setText(text)
  label:setColor(ELEMENT_COLORS[a.element] or '#c8c8c8')
  label:setMarginTop(3)
  label:setMarginLeft(6)
  label:setTextAlign(AlignLeft)
  return label
end

local function addResistRow(parent, element, value)
  local row = g_ui.createWidget('BestiaryResistRow', parent)
  row:getChildById('name'):setText(ELEMENT_NAMES[element] or element)
  local track = row:getChildById('track')
  local fill = track:getChildById('fill')
  local label = row:getChildById('value')
  -- the track is 240 px wide with the axis in the middle: 100% is 120 px to the right (resistance) or to the left (weakness)
  local pixels = math.min(120, math.floor(math.abs(value) * 1.2))
  if value > 0 then
    fill:setBackgroundColor(RESIST_GOOD)
    fill:setMarginLeft(121)
    fill:setWidth(math.max(1, pixels))
    label:setText(value >= 100 and 'Immune' or ('+' .. value .. '%'))
    label:setColor(RESIST_GOOD)
  elseif value < 0 then
    fill:setBackgroundColor(RESIST_BAD)
    fill:setMarginLeft(120 - pixels)
    fill:setWidth(math.max(1, pixels))
    label:setText(value .. '%')
    label:setColor(RESIST_BAD)
  else
    fill:setWidth(0)
    label:setText('0%')
    label:setColor('#808080')
  end
end

function onSheetOpcode(protocol, opcode, buffer)
  local ok, err = pcall(function()
    local sheet = { resists = {}, loot = {}, known = {}, attacks = {} }
    for _, line in ipairs(splitLines(tostring(buffer))) do
      local p = split(line)
      if p[1] == 'D' then sheet.name, sheet.id = p[2], p[3]
      elseif p[1] == 'S' then sheet.outfit = parseOutfit(p[2])
      elseif p[1] == 'K' then
        sheet.kills, sheet.level, sheet.maxLevel = tonumber(p[2]) or 0, tonumber(p[3]) or 0, tonumber(p[4]) or 0
        sheet.bonus, sheet.points, sheet.maxPoints, sheet.toNext = p[5] or '0', p[6] or '0', p[7] or '0', tonumber(p[8]) or 0
        sheet.perLevel = p[9] or ''
      elseif p[1] == 'H' then sheet.hp = p[2]
      elseif p[1] == 'E' then sheet.exp = p[2]
      elseif p[1] == 'N' then sheet.suggested = p[2]
      elseif p[1] == 'B' then
        table.insert(sheet.attacks, { kind = p[2] or 'ranged', element = p[3] or 'physical', min = tonumber(p[4]) or 0, max = tonumber(p[5]) or 0,
                                      interval = tonumber(p[6]) or 2000, chance = tonumber(p[7]) or 100, range = tonumber(p[8]) or 0 })
      elseif p[1] == 'A' then sheet.armor, sheet.defense, sheet.speed = p[2], p[3], p[4]
      elseif p[1] == 'V' then sheet.known = { elements = p[2] == '1', loot = p[3] == '1', chances = p[4] == '1', attacks = p[5] == '1' }
      elseif p[1] == 'R' then table.insert(sheet.resists, { element = p[2], value = tonumber(p[3]) or 0 })
      elseif p[1] == 'L' then
        table.insert(sheet.loot, { id = tonumber(p[2]) or 0, clientId = tonumber(p[3]) or 0, name = p[4] or '?', tier = p[5] or 'common',
                                   chance = tonumber(p[6]) or -1 })
      end
    end
    showSheet(sheet)
  end)
  if not ok then g_logger.error('[game_bestiary] ' .. tostring(err)) end
end

function showSheet(sheet)
  if not sheetWindow then
    sheetWindow = g_ui.createWidget('BestiarySheetWindow', rootWidget)
    sheetWindow.listButton.onClick = function()
      hideSheet()
      if g_game.isOnline() then g_game.talk('!bestiary') end
    end
  end
  local w = sheetWindow
  w:setText(sheet.name or 'Bestiary')
  w.title:setText(sheet.name or '')
  setSprite(w.sprite, sheet.outfit)

  -- knowledge level as stars, kills and the way to the next level
  w.stars:destroyChildren()
  local count = math.max(1, sheet.maxLevel or 1)
  w.stars:setWidth(count * 11 - 2)
  for i = 1, count do g_ui.createWidget(i <= (sheet.level or 0) and 'BestiaryStar' or 'BestiaryStarOff', w.stars) end
  w.progress:setText(string.format('Knowledge level %d / %d   -   %s kills   -   +%s%% experience', sheet.level or 0, sheet.maxLevel or 0,
    formatNumber(sheet.kills or 0), sheet.bonus or '0'))
  if (sheet.toNext or 0) > 0 then
    local total = 0
    local needed = {}
    for n in (sheet.perLevel or ''):gmatch("%d+") do table.insert(needed, tonumber(n)) end
    local nextTotal = needed[(sheet.level or 0) + 1] or (sheet.kills + sheet.toNext)
    w.killsBar:setPercent(math.min(100, math.floor((sheet.kills or 0) * 100 / math.max(1, nextTotal))))
    w.killsBar:setText(string.format('%s / %s kills to the next level', formatNumber(sheet.kills or 0), formatNumber(nextTotal)))
  else
    w.killsBar:setPercent(100)
    w.killsBar:setBackgroundColor('#c8a030')
    w.killsBar:setText('Knowledge complete')
  end

  local function value(v) return (v == nil or v == '?') and '???' or v end
  w.stats:setText(string.format('Suggested level %s   |   Hitpoints %s   |   Experience %s\nArmor %s   |   Defense %s   |   Speed %s',
    value(sheet.suggested), value(sheet.hp), value(sheet.exp), value(sheet.armor), value(sheet.defense), value(sheet.speed)))

  -- resistances (bars) and loot (by rarity group)
  local content = w.content
  content:destroyChildren()
  sectionHeader(content, 'Attacks')
  if sheet.known.attacks then
    if #sheet.attacks == 0 then
      infoLabel(content, 'This creature has no damaging attacks that the bestiary can list.')
    else
      for _, a in ipairs(sheet.attacks) do addAttackRow(content, a) end
      infoLabel(content, 'Damage range, how often the attack is tried (interval and chance) and its reach. Special abilities are not listed.')
    end
  else
    infoLabel(content, 'Unknown. Reach knowledge level 2 to learn how this creature attacks.')
  end

  sectionHeader(content, 'Resistances')
  if sheet.known.elements then
    for _, r in ipairs(sheet.resists) do addResistRow(content, r.element, r.value) end
    infoLabel(content, 'Green: the creature resists the element. Red: it takes extra damage from it.')
  else
    infoLabel(content, 'Unknown. Reach knowledge level 2 to learn how this creature resists each element.')
  end

  sectionHeader(content, 'Loot')
  if not sheet.known.loot then
    infoLabel(content, 'Unknown. Reach knowledge level 3 to learn what this creature drops.')
  elseif #sheet.loot == 0 then
    infoLabel(content, 'This creature drops nothing.')
  else
    for _, tier in ipairs(TIER_ORDER) do
      local items = {}
      for _, item in ipairs(sheet.loot) do if item.tier == tier then table.insert(items, item) end end
      if #items > 0 then
        local header = g_ui.createWidget('Label', content)
        header:setText(TIERS[tier].label .. '  (' .. #items .. ')')
        header:setColor(TIERS[tier].color)
        header:setMarginTop(8)
        local grid = g_ui.createWidget('BestiaryLootGrid', content)
        grid:setHeight(math.ceil(#items / 12) * 38)
        for _, item in ipairs(items) do
          local slot = g_ui.createWidget('Item', grid)
          slot:setItemId(item.clientId)
          slot:setVirtual(true)
          local tip = item.name
          if sheet.known.chances and item.chance >= 0 then tip = tip .. string.format('  -  %.2f%%', item.chance) end
          slot:setTooltip(tip)
        end
      end
    end
    if not sheet.known.chances then
      infoLabel(content, 'Complete the knowledge of this creature (all levels) to see the drop chance of each item when you hover it.')
    end
  end

  w:show()
  w:raise()
  w:focus()
end
