--!nolint UnknownGlobal

local function deal(deck)
  local cards = {}
  for i = 1, 12 do
    table.insert(cards, deck[i])
    table.insert(cards, deck[i])
  end
  return {cards = Setonix.collections.shuffle(cards), flips = 0}
end

local function valid(s)
  if type(s.cards) ~= "table" or #s.cards ~= 24 or type(s.flips) ~= "number"
    or s.flips < 0 or s.flips % 1 ~= 0 then return false end
  local counts = {}
  for _, card in ipairs(s.cards) do
    if card ~= false then
      if not Cards.isCard(card) then return false end
      counts[card] = (counts[card] or 0) + 1
    end
  end
  for _, n in pairs(counts) do if n ~= 2 then return false end end
  if s.first ~= nil and not s.cards[s.first] then return false end
  return s.second == nil or (s.first ~= nil and s.first ~= s.second and s.cards[s.second] ~= false and s.cards[s.second] ~= nil)
end

local function view(s, b)
  local left = 0
  local match = s.second and s.cards[s.first] == s.cards[s.second]
  local function resolve()
    if match then
      s.cards[s.first], s.cards[s.second] = false, false
      b.award()
    else
      b.advance()
    end
    s.first, s.second = nil, nil
  end

  for i, card in ipairs(s.cards) do
    if card then
      left += 1
      local x, y = (i - 1) % 6, math.floor((i - 1) / 6)
      if i == s.first or i == s.second then
        b.card(x, y, card)
        b.mark(x, y, match and "move" or "selection")
        if s.second then b.tap(x, y, resolve) end
      else
        b.card(x, y, true)
        if not s.second then
          b.tap(x, y, function()
            if s.first then
              s.second = i
              s.flips += 1
            else
              s.first = i
            end
          end)
        end
      end
    end
  end
  b.status("**" .. (12 - left / 2) .. " of 12 pairs** · " .. s.flips .. " attempts")
  if left == 0 then
    b.finish("All pairs found in " .. s.flips .. " attempts!", true)
  elseif s.second then
    b.action("resolve", match and "Collect pair" or "Turn over", resolve)
    b.status(match and "A match! Collect the pair and go again." or "No match. Turn both cards back over.")
  else
    b.status(s.first and "Find the other " .. Cards.label(s.cards[s.first]) .. "." or "Tap a card to reveal it.")
  end
end

Cards.play({
  title = "Pairs", width = 6, height = 4, competitive = true,
  onTransfer = function(s) s.first, s.second = nil, nil end,
  rules = "Reveal two identical cards, including their suits. Tap a revealed pair to collect it or turn it back over. "
    .. "A match scores one point and keeps the turn. A miss passes play to the next player. "
    .. "Find the most pairs, or try to clear the table in as few attempts as possible when playing alone.",
  deal = deal, valid = valid, view = view,
})
