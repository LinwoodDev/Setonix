--!nolint UnknownGlobal

local function deal(deck)
  local rows = {}
  for r = 1, 7 do
    rows[r] = {}
    for c = 1, r do rows[r][c] = table.remove(deck) end
  end
  return {rows = rows, stock = deck, waste = {}}
end

local function valid(s)
  local seen = {}
  if type(s) ~= "table" or type(s.rows) ~= "table" or #s.rows ~= 7
    or not Cards.isPile(s.stock, 24, seen) or not Cards.isPile(s.waste, 24, seen)
    or #s.stock + #s.waste > 24 then return false end
  for r = 1, 7 do
    local row = s.rows[r]
    if type(row) ~= "table" or #row ~= r then return false end
    for c = 1, r do
      local card = row[c]
      if card ~= false then
        if not Cards.isCard(card) or seen[card] then return false end
        seen[card] = true
      end
    end
  end
  return true
end

local function view(s, b)
  local exposed, remaining, playable = {}, 0, false
  local function expose(x, y, card, remove)
    local rank = Cards.rank(card)
    if rank == 13 then
      b.mark(x, y, "move")
      b.tap(x, y, remove)
      playable = true
      return
    end
    for _, other in ipairs(exposed) do
      if other.rank + rank == 13 then
        local function pair()
          remove()
          other.remove()
        end
        b.move(x, y, other.x, other.y, pair)
        b.move(other.x, other.y, x, y, pair)
        playable = true
      end
    end
    table.insert(exposed, {x = x, y = y, rank = rank, remove = remove})
  end

  for r, row in ipairs(s.rows) do
    local below = s.rows[r + 1]
    for c, card in ipairs(row) do
      if card then
        remaining += 1
        local x, y = 7 - r + 2 * (c - 1), r - 1
        b.card(x, y, card)
        if not below or (not below[c] and not below[c + 1]) then
          expose(x, y, card, function() row[c] = false end)
        end
      end
    end
  end
  local waste = s.waste[#s.waste]
  if waste then
    b.card(8, 7, waste)
    expose(8, 7, waste, function() table.remove(s.waste) end)
  end
  if #s.stock > 0 then
    local function draw() table.insert(s.waste, table.remove(s.stock)) end
    b.card(4, 7, true)
    b.tap(4, 7, draw)
    b.move(4, 7, 8, 7, draw)
    b.action("draw", "Draw", draw)
  end
  b.status("**" .. remaining .. "** left in the pyramid · **" .. #s.stock .. "** draws left")
  if remaining == 0 then
    b.finish("You cleared the pyramid!", true)
  elseif not playable and #s.stock == 0 then
    b.finish("No moves left. You cleared " .. (28 - remaining) .. " of 28 cards.", false)
  elseif not playable then
    b.status("Draw a card to look for a partner.")
  end
end

Cards.play({
  title = "Pyramid", width = 13, height = 8, undo = true,
  stacks = {
    type = "StackedCellMergeStrategy", visiblePercentage = 46,
    firstRow = 0, lastRow = 6, spacing = {x = 0.5, y = 0.46},
  },
  rules = "Clear the pyramid. A card is free when both cards directly below it are gone. "
    .. "Tap two free cards or drag one onto another to make **13**. Aces count as 1, jacks as 11 and queens as 12. Tap kings alone. "
    .. "Draw from the stock once through. The top card on the waste pile can also play.",
  deal = deal, valid = valid, view = view,
})
