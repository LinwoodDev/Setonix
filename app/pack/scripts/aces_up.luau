--!nolint UnknownGlobal

local function draw(s)
  for _, pile in ipairs(s.piles) do table.insert(pile, table.remove(s.stock)) end
end

local function deal(deck)
  local s = {piles = {{}, {}, {}, {}}, stock = deck}
  draw(s)
  return s
end

local function valid(s)
  local seen = {}
  if type(s) ~= "table" or type(s.piles) ~= "table" or #s.piles ~= 4
    or not Cards.isPile(s.stock, 48, seen) or #s.stock % 4 ~= 0 then return false end
  for i = 1, 4 do
    if not Cards.isPile(s.piles[i], 52, seen) then return false end
  end
  return true
end

local function value(card)
  local rank = Cards.rank(card)
  return rank == 1 and 14 or rank
end

local function view(s, b)
  local high, spaces, remaining, aces = {}, {}, #s.stock, 0
  for i, pile in ipairs(s.piles) do
    local top = pile[#pile]
    if top then
      local suit = Cards.suit(top)
      high[suit] = math.max(high[suit] or 0, value(top))
      remaining += #pile
      if Cards.rank(top) == 1 then aces += 1 end
    else
      table.insert(spaces, i)
      b.mark(i - 1, 0, "move")
    end
  end

  local playable = false
  for i, pile in ipairs(s.piles) do
    for j, card in ipairs(pile) do b.card(i - 1, j - 1, card) end
    local top = pile[#pile]
    if top and value(top) < high[Cards.suit(top)] then
      b.mark(i - 1, #pile - 1, "move")
      b.tap(i - 1, #pile - 1, function() table.remove(pile) end)
      playable = true
    end
    -- Moving a whole one-card pile only swaps columns and can loop forever.
    if #pile >= 2 then
      for _, j in ipairs(spaces) do
        b.move(i - 1, #pile - 1, j - 1, 0, function()
          table.insert(s.piles[j], table.remove(pile))
        end)
        playable = true
      end
    end
  end
  b.status("**" .. (52 - remaining) .. "** of 48 discarded · **" .. (#s.stock / 4) .. "** deals left")
  if #s.stock > 0 then
    local function nextRow() draw(s) end
    b.card(1, 52, true)
    b.tap(1, 52, nextRow)
    b.action("draw", "Deal four", nextRow)
  elseif remaining == 4 and aces == 4 then
    b.finish("Only the four aces remain. You win!", true)
  elseif not playable then
    b.finish("No moves left. You have " .. remaining .. " cards left.", false)
  end

  local lines = {}
  for i, pile in ipairs(s.piles) do
    local cards = {}
    for _, card in ipairs(pile) do table.insert(cards, Cards.label(card)) end
    table.insert(lines, i .. ". " .. (#pile == 0 and "Empty" or table.concat(cards, " ")))
  end
  b.status("**Columns** · playable card last\n\n" .. table.concat(lines, "\n"))
end

Cards.play({
  title = "Aces Up", width = 4, height = 53, undo = true,
  stacks = {
    type = "StackedCellMergeStrategy", visiblePercentage = 46,
    firstRow = 0, lastRow = 51,
  },
  rules = "Keep just the four aces. Play the bottom card of each column. When two share a suit, tap the lower rank to discard it. "
    .. "Aces are high. Drag a bottom card to an empty space to uncover the next card. "
    .. "Tap the stock to deal one card to each column.",
  deal = deal, valid = valid, view = view,
})
