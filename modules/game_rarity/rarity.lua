-- game_rarity: border color of the item slots by rarity / unique. The server (ProtocolGame::sendRarityContainer / sendRarityInventory)
-- pushes, whenever a container or the equipment changes:
--   "C|containerId|slot=code,slot=code"   all the slots of that container that have a rarity (slots start at 0)
--   "I|slot=code,slot=code"               the equipment slots (1 head ... 10 ammo)
-- code = "unique" or the lower case name of the rarity. Items on the ground are not marked.
local OPCODE = 104

local COLORS = {
  uncommon = '#3fbf3f', -- green
  rare = '#3f8fff',     -- blue
  epic = '#b050ff',     -- purple
  legendary = '#ff9a1f', -- orange
  unique = '#ffd45a',   -- gold
}
local DEFAULT_COLOR = '#c0c0c0' -- a rarity with another name

local paintContainer -- defined below
local containers = {}  -- container id -> { [slot] = code }
local inventory = {}   -- slot -> code

function init()
  g_ui.importStyle('rarity')
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, { onGameStart = onGameStart, onGameEnd = onGameEnd })
  connect(Container, { onClose = onContainerClose, onSizeChange = onContainerRefresh })
  if g_game.isOnline() then onGameStart() end
end

function terminate()
  disconnect(g_game, { onGameStart = onGameStart, onGameEnd = onGameEnd })
  disconnect(Container, { onClose = onContainerClose, onSizeChange = onContainerRefresh })
  ProtocolGame.unregisterExtendedOpcode(OPCODE)
  clear()
end

function onGameStart()
  -- the containers are pushed by the server; the equipment is asked once
  scheduleEvent(function()
    local protocol = g_game.getProtocolGame()
    if protocol and g_game.isOnline() and g_game.getFeature(GameExtendedOpcode) then
      protocol:sendExtendedOpcode(OPCODE, 'inventory')
    end
  end, 800)
end

function onGameEnd()
  clear()
end

function onContainerClose(container)
  containers[container:getId()] = nil
end

-- the window of a container was rebuilt by the game: paint it again from the last state the server sent
function onContainerRefresh(container)
  local id = container:getId()
  scheduleEvent(function()
    if containers[id] then paintContainer(id, containers[id]) end
  end, 30)
end

function clear()
  paintInventory({})
  containers, inventory = {}, {}
end

local function parse(list)
  local result = {}
  for slot, code in tostring(list or ''):gmatch("(%d+)=([%w_]+)") do
    result[tonumber(slot)] = code
  end
  return result
end

-- The border is a child widget of the slot, not the border of the slot itself: the game changes the border of the slot while an item
-- is dragged over it (UIItem:onHoverChange / onDragLeave set it to 0), which used to erase the color.
local function paint(widget, code)
  if not widget then return end
  local frame = widget:getChildById('rarityFrame')
  if not code then
    if frame then frame:setVisible(false) end
    return
  end
  if not frame then
    frame = g_ui.createWidget('RarityFrame', widget)
    frame:setId('rarityFrame')
  end
  frame:setBorderWidth(2)
  frame:setBorderColor(COLORS[code] or DEFAULT_COLOR)
  frame:setVisible(true)
end

function paintInventory(state)
  local panel = modules.game_inventory and modules.game_inventory.inventoryPanel
  if not panel then return end
  for slot = 1, 10 do
    paint(panel:getChildById('slot' .. slot), state[slot])
  end
end

function paintContainer(containerId, state, attempt)
  local container = g_game.getContainer(containerId)
  if not container then return end
  local panel = container.itemsPanel
  if not panel then
    -- the window is created by game_containers; try again a moment later
    if (attempt or 0) < 5 then
      scheduleEvent(function() paintContainer(containerId, containers[containerId] or state, (attempt or 0) + 1) end, 60)
    end
    return
  end
  for slot = 0, container:getCapacity() - 1 do
    paint(panel:getChildById('item' .. slot), state[slot])
  end
end

function onOpcode(protocol, opcode, buffer)
  local ok, err = pcall(function()
    buffer = tostring(buffer)
    local kind = buffer:sub(1, 1)
    if kind == 'C' then
      local id, list = buffer:match("^C|(%d+)|(.*)$")
      if id then
        id = tonumber(id)
        containers[id] = parse(list)
        paintContainer(id, containers[id])
      end
    elseif kind == 'I' then
      inventory = parse(buffer:match("^I|(.*)$"))
      paintInventory(inventory)
    end
  end)
  if not ok then g_logger.error('[game_rarity] ' .. tostring(err)) end
end
