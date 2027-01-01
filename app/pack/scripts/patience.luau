--!nolint UnknownGlobal

local Patience = {}
local suits = {"heart", "diamond", "club", "spade"}

-- Preserve the JSON array shape even after moving the last card out.
function Patience.piles(count)
  local piles = {}
  for i = 1, count do piles[i] = Setonix.collections.copy({}) end
  return piles
end

-- Row zero holds the reserves and foundations. Each card's row below it is
-- its index in the column, even when the board overlaps the card faces.
function Patience.columns(s, b)
  local lines = {}
  for i, pile in ipairs(s.columns) do
    local hidden = s.hidden and s.hidden[i] or 0
    local labels = {}
    if hidden > 0 then table.insert(labels, "(" .. hidden .. " down)") end
    for j, card in ipairs(pile) do
      if j > hidden then table.insert(labels, Cards.label(card)) end
      b.card(i - 1, j, j <= hidden or card)
    end
    if #pile == 0 then b.mark(i - 1, 1, "move") end
    table.insert(lines, i .. ". " .. (#pile == 0 and "Empty" or table.concat(labels, " ")))
  end
  b.status("**Columns** · exposed card last\n\n" .. table.concat(lines, "\n"))
end

local function red(card)
  return Cards.suit(card) == "heart" or Cards.suit(card) == "diamond"
end

local function follows(card, previous, sameSuit)
  if Cards.rank(card) + 1 ~= Cards.rank(previous) then return false end
  if sameSuit then return Cards.suit(card) == Cards.suit(previous) end
  return red(card) ~= red(previous)
end

-- Both games use one complete deck. The caller has counted and checked the
-- cards in its stock, waste or free cells before validating the common piles.
function Patience.valid(s, seen, count)
  if type(s.foundations) ~= "table" or #s.foundations ~= 4
    or type(s.columns) ~= "table" or #s.columns ~= (s.hidden and 7 or 8) then return false end
  for i = 1, 4 do
    local pile = s.foundations[i]
    if not Cards.isPile(pile, 13, seen) then return false end
    for j, card in ipairs(pile) do
      if Cards.suit(card) ~= suits[i] or Cards.rank(card) ~= j then return false end
    end
    count += #pile
  end
  for i = 1, #s.columns do
    local pile = s.columns[i]
    if not Cards.isPile(pile, s.hidden and 19 or 52, seen) then return false end
    if s.hidden then
      local n = s.hidden[i]
      if type(n) ~= "number" or n % 1 ~= 0 or n < 0 or n >= i or (n > 0 and n >= #pile) then return false end
      for j = n + 2, #pile do
        if not follows(pile[j], pile[j - 1], false) then return false end
      end
    end
    count += #pile
  end
  return count == 52
end

function Patience.tableau(s, b, sameSuit)
  local free, spaces, total = 0, 0, 0
  local base = #s.columns - 4
  for i, pile in ipairs(s.foundations) do
    total += #pile
    b.card(base + i - 1, 0, pile[#pile] or suits[i])
  end
  for i, cell in ipairs(s.cells or {}) do
    b.card(i - 1, 0, cell[1])
    if #cell == 0 then
      b.mark(i - 1, 0, "move")
      free += 1
    end
  end
  for _, pile in ipairs(s.columns) do
    if #pile == 0 then spaces += 1 end
  end
  b.status("**" .. total .. "** of 52 on foundations · ♥ ♦ ♣ ♠")
  Patience.columns(s, b)
  local points
  if s.hidden then
    local revealed = 21
    for _, count in ipairs(s.hidden) do revealed -= count end
    points = 10 * total + 5 * revealed
  end
  if total == 52 then
    b.finish("All four suits complete. You win!", true, points)
    return
  end

  local playable = false
  -- The dragged card identifies the entire run below it.
  local function source(pile, start, x, column, foundation)
    local card, count = pile[start], #pile - start + 1
    local function offer(destination, tx, ty)
      playable = true
      b.move(x, column and start or 0, tx, ty, function()
        for _ = 1, count do table.insert(destination, table.remove(pile, start)) end
        if column and s.hidden and #pile > 0 and #pile == s.hidden[column] then
          s.hidden[column] -= 1
        end
      end)
    end

    if count == 1 and not foundation then
      local suit = table.find(suits, Cards.suit(card))
      local home = s.foundations[suit]
      if #home + 1 == Cards.rank(card) then offer(home, base + suit - 1, 0) end
      if column and s.cells then
        for i, cell in ipairs(s.cells) do
          if #cell == 0 then offer(cell, i - 1, 0) end
        end
      end
    end
    for i, target in ipairs(s.columns) do
      if i == column then continue end
      local empty = #target == 0
      if empty then
        if not s.cells and Cards.rank(card) ~= 13 then continue end
      elseif not follows(card, target[#target], sameSuit) then
        continue
      end
      -- Each spare column doubles the FreeCell transfer capacity. The
      -- destination cannot serve as a temporary column in its own move.
      if s.cells and count > (free + 1) * 2 ^ (spaces - (empty and 1 or 0)) then continue end
      offer(target, i - 1, math.max(1, #target))
    end
  end

  for i, pile in ipairs(s.columns) do
    local hidden = s.hidden and s.hidden[i] or 0
    for j = #pile, hidden + 1, -1 do
      if j < #pile and not follows(pile[j + 1], pile[j], sameSuit) then break end
      source(pile, j, i - 1, i)
    end
  end
  if s.cells then
    for i, cell in ipairs(s.cells) do
      if #cell > 0 then source(cell, 1, i - 1) end
    end
  else
    for i, pile in ipairs(s.foundations) do
      if #pile > 0 then source(pile, #pile, base + i - 1, nil, true) end
    end
    if #s.waste > 0 then source(s.waste, #s.waste, 1) end
    if #s.stock + #s.waste > 0 then playable = true end
  end
  if not playable then b.finish("No moves left. Try a new deal.", false, points) end
end
