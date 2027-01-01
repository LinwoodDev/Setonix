--!nolint UnknownGlobal

local suits = {heart = "Hearts", diamond = "Diamonds", club = "Clubs", spade = "Spades"}

local function deal(pack)
  local s = {trump = Cards.suit(pack[52]), upcard = pack[52], won = 0}
  Tricks.deal(s, pack, 1)
  return s
end

local function valid(s)
  if not Tricks.valid(s) or not suits[s.trump] or s.bids ~= nil
    or type(s.won) ~= "number" or s.won % 1 ~= 0 or s.won < 0 then return false end
  local played = Tricks.played(s)
  local upcard = s.upcard
  return s.won <= played and (played > 0 or s.lead == 1 and Cards.suit(upcard) == s.trump
    and table.find(s.hands[4], upcard) ~= nil)
end

local function win(s, seat)
  if seat % 2 == 1 then s.won += 1 end
end

local function view(s, b)
  local played = Tricks.played(s)
  b.card(0, 0, played == 0 and s.upcard or s.trump)
  b.status("**Trump · " .. suits[s.trump] .. "**   ·   South & North " .. s.won .. " – " .. (played - s.won) .. " West & East")
  Tricks.view(s, b, {win = win})
  if played == 13 then
    local team = b.viewer == 1 and "You and North" or "South and North"
    b.finish((s.won >= 7 and team or "West and East") .. " win the deal!", (s.won >= 7) == (b.viewer % 2 == 1))
  end
end

Cards.play({
  title = "Whist", seats = 4, width = 7, height = 5, deal = deal, valid = valid, view = view,
  rules = "South and North play against West and East. Win **7 of 13 tricks** in this single deal. " ..
    "East's last card at the top left sets trump. Tap a marked card or drag it to your seat. " ..
    "Follow the first suit if you can. The highest trump wins, or the highest card of the first suit if nobody trumps. " ..
    "Aces are high. The winner leads next.",
})
