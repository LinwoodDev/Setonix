--!nolint UnknownGlobal

local function deal(deck)
  local s = {
    columns = Patience.piles(7), hidden = {0, 1, 2, 3, 4, 5, 6},
    stock = deck, waste = Setonix.collections.copy({}), foundations = Patience.piles(4),
  }
  for row = 1, 7 do
    for i = row, 7 do table.insert(s.columns[i], table.remove(deck)) end
  end
  return s
end

local function valid(s)
  local seen = {}
  if type(s.hidden) ~= "table" or #s.hidden ~= 7 or s.cells ~= nil
    or not Cards.isPile(s.stock, 24, seen) or not Cards.isPile(s.waste, 24, seen) then return false end
  local count = #s.stock + #s.waste
  return count <= 24 and Patience.valid(s, seen, count)
end

local function view(s, b, variant)
  local n = variant == "three" and 3 or 1
  if #s.stock > 0 then
    local function draw()
      for _ = 1, math.min(n, #s.stock) do table.insert(s.waste, table.remove(s.stock)) end
    end
    b.card(0, 0, true)
    b.tap(0, 0, draw)
    b.move(0, 0, 1, 0, draw)
    b.action("draw", "Draw " .. n, draw)
  elseif #s.waste > 0 then
    local function recycle()
      while #s.waste > 0 do table.insert(s.stock, table.remove(s.waste)) end
    end
    b.mark(0, 0, "move")
    b.tap(0, 0, recycle)
    b.action("recycle", "Recycle", recycle)
  end
  b.fan(1, 0, s.waste, n)
  local labels = {}
  for i = math.max(1, #s.waste - n + 1), #s.waste do table.insert(labels, Cards.label(s.waste[i])) end
  b.status("**" .. #s.stock .. "** in stock · Waste " .. (#labels == 0 and "empty" or table.concat(labels, " ")))
  Patience.tableau(s, b, false)
end

Cards.play({
  title = "Klondike", width = 7, height = 20, undo = true,
  stacks = {
    type = "StackedCellMergeStrategy", visiblePercentage = 46,
    firstRow = 1, lastRow = 19,
  },
  variants = {{id = "one", label = "Draw one"}, {id = "three", label = "Draw three"}},
  rules = function(variant)
    return "Build the four foundations at top right from ace to king by suit. "
      .. "Drag a card or tap a source and destination. Build columns downward in alternating colors. "
      .. "Choose the first card of a run to move it together. Only kings can start empty columns. "
      .. "Score 10 points per card on a foundation and 5 per hidden card revealed. You can bring a foundation card back down.\n\nTap the stock to draw "
      .. (variant == "three" and "up to three cards" or "one card")
      .. ". Only the top waste card can play. Recycle the waste as often as you like."
  end,
  deal = deal, valid = valid, view = view,
})
