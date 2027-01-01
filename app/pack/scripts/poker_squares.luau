--!nolint UnknownGlobal

-- American scoring, from high card to royal flush.
local points = {0, 2, 5, 10, 15, 20, 25, 50, 75, 100}
local function score(hand)
  local _, category = PokerHands.five(hand)
  return points[category]
end

Cards.play({
  title = "Poker Squares", width = 6, height = 5, undo = true,
  rules = "Tap an empty square or drag the card on the right into the grid. "
    .. "Build five poker hands across and five down. Try for **75 points** in total. "
    .. "Aces can be high or low.\n\n"
    .. "Pair 2 · Two pairs 5 · Three of a kind 10 · Straight 15 · Flush 20 · Full house 25 · "
    .. "Four of a kind 50 · Straight flush 75 · Royal flush 100.",
  deal = function(deck)
    while #deck > 25 do table.remove(deck) end
    return {grid = table.create(25, false), stock = deck}
  end,
  valid = function(s)
    local seen = {}
    if not Cards.isPile(s.stock, 25, seen) or type(s.grid) ~= "table" or #s.grid ~= 25 then return false end
    local blanks = 0
    for _, card in ipairs(s.grid) do
      if not card then
        blanks += 1
      elseif not Cards.isCard(card) or seen[card] then
        return false
      else
        seen[card] = true
      end
    end
    return blanks == #s.stock
  end,
  view = function(s, b)
    if #s.stock > 0 then
      b.card(5, 2, s.stock[#s.stock])
      b.mark(5, 2, "selection")
    end
    local total, rows, columns = 0, {}, {}
    for y = 0, 4 do
      local row, column = {}, {}
      for x = 0, 4 do
        local i = y * 5 + x + 1
        row[x + 1], column[x + 1] = s.grid[i], s.grid[x * 5 + y + 1]
        if s.grid[i] then
          b.card(x, y, s.grid[i])
        else
          local function place() s.grid[i] = table.remove(s.stock) end
          b.mark(x, y, "move")
          b.tap(x, y, place)
          b.move(5, 2, x, y, place)
        end
      end
      local r, c = score(row), score(column)
      total += (r or 0) + (c or 0)
      table.insert(rows, r or "–")
      table.insert(columns, c or "–")
    end
    if #s.stock == 0 then
      b.finish(total .. " points" .. (total >= 75 and " · Target reached!" or " · Try for 75 next time."), total >= 75, total)
    else
      b.status("**" .. total .. " points** · " .. #s.stock .. " cards left")
    end
    b.status("Rows · " .. table.concat(rows, " / ") .. "  \nColumns · " .. table.concat(columns, " / "))
  end,
})
