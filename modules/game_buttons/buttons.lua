buttonsWindow = nil
contentsPanel = nil

function init()
  buttonsWindow = g_ui.loadUI('buttons', modules.game_interface.getRightPanel())
  buttonsWindow:disableResize()
  buttonsWindow:setup()
  contentsPanel = buttonsWindow.contentsPanel
  if not buttonsWindow.forceOpen or not contentsPanel.buttons then
    buttonsWindow:close()
  end
end

function terminate()
  buttonsWindow:destroy()
end

function takeButtons(buttons)
  if not buttonsWindow.forceOpen or not contentsPanel.buttons then return end
  for i, button in ipairs(buttons) do
    takeButton(button, true)
  end
  updateOrder()
end

function takeButton(button, dontUpdateOrder)
  if not buttonsWindow.forceOpen or not contentsPanel.buttons then return end
  button:setParent(contentsPanel.buttons)
  if not dontUpdateOrder then
    updateOrder()
  end
end

function updateOrder()
   local children = contentsPanel.buttons:getChildren()
   -- stable order: by index, and by the position the buttons already have when the index is the same (table.sort is not stable)
   local position = {}
   for i, child in ipairs(children) do position[child] = i end
   table.sort(children, function(a, b)
    local ia, ib = a.index or 1000, b.index or 1000
    if ia ~= ib then return ia < ib end
    return position[a] < position[b]
   end)
   contentsPanel.buttons:reorderChildren(children)
   local visibleCount = 0
   for _, child in ipairs(children) do
    if child:isVisible() then
      visibleCount = visibleCount + 1
    end
   end
   -- the window grows one row (20 px button + 3 px spacing) for every row of buttons, so no button is cut off.
   -- A row holds as many buttons as fit the width of the window.
   local width = buttonsWindow:getWidth()
   local columns = width > 60 and math.max(4, math.floor((width - 12 + 3) / 23)) or 8 -- 8 per row until the window has a size
   local rows = math.max(1, math.ceil(visibleCount / columns))
   if visibleCount > 6 or buttonsWindow:getHeight() > 30 then
    buttonsWindow:setHeight(26 + (rows - 1) * 23)
   end
end
