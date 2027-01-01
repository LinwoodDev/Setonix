--!nolint UnknownGlobal

local function deal(deck)
  local columns = {}
  for i = 1, 7 do
    columns[i] = {}
    for _ = 1, 5 do table.insert(columns[i], table.remove(deck)) end
  end
  return {columns = columns, stock = deck, waste = table.remove(deck)}
end

local function valid(s)
  if type(s) ~= "table" or type(s.columns) ~= "table" or #s.columns ~= 7
    or not Cards.isCard(s.waste) then return false end
  local seen = {[s.waste] = true}
  if not Cards.isPile(s.stock, 16, seen) then return false end
  for i = 1, 7 do
    if not Cards.isPile(s.columns[i], 5, seen) then return false end
  end
  return true
end

local function view(s, b, variant)
  local remaining, playable = 0, false
  b.card(3, 5, s.waste)
  for i, column in ipairs(s.columns) do
    remaining += #column
    for j, card in ipairs(column) do b.card(i - 1, j - 1, card) end
    local bottom = column[#column]
    local distance = bottom and math.abs(Cards.rank(bottom) - Cards.rank(s.waste))
    if distance == 1 or (variant == "wrap" and distance == 12) then
      local function play() s.waste = table.remove(column) end
      b.mark(i - 1, #column - 1, "move")
      b.tap(i - 1, #column - 1, play)
      b.move(i - 1, #column - 1, 3, 5, play)
      playable = true
    end
  end
  b.status("**" .. remaining .. "** left on the table · **" .. #s.stock .. "** draws left")
  if #s.stock > 0 then
    local function draw() s.waste = table.remove(s.stock) end
    b.card(0, 5, true)
    b.tap(0, 5, draw)
    b.move(0, 5, 3, 5, draw)
    b.action("draw", "Draw", draw)
  end
  if remaining == 0 then
    b.finish("You cleared all seven columns!", true, 0)
  elseif not playable and #s.stock == 0 then
    b.finish("No moves left. Your score is " .. remaining .. ".", false, remaining)
  elseif not playable then
    b.status("Draw to change the bottom card.")
  end
end

Cards.play({
  title = "Golf", width = 7, height = 6, undo = true,
  stacks = {
    type = "StackedCellMergeStrategy", visiblePercentage = 46,
    firstRow = 0, lastRow = 4,
  },
  variants = {{id = "classic", label = "Classic"}, {id = "wrap", label = "Wrap kings and aces"}},
  rules = function(variant)
    return "Clear all seven columns. Tap the lowest card in a column or drag it to the bottom pile. "
      .. "It must be one rank above or below the pile. "
      .. (variant == "wrap" and "Kings and aces also connect. "
        or "Aces connect only to twos and kings only to queens. ")
      .. "Tap the stock to draw a new card. Each card left in a column costs one point."
  end,
  deal = deal, valid = valid, view = view,
})
