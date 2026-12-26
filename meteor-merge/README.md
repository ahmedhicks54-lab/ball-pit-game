# Meteor Merge (working title)

An endless drop, bounce and merge game for Roblox. Aim, let go, and your
numbered balls bounce through the rocks. They ride the tubes back up to the
launcher, and equal neighbours merge in line. Rocks climb one row per shot. The
run lasts until rocks cross the line and you don't save it.

## Open and test it

1. Download `MeteorMerge-v1.rbxlx` and open it with Roblox Studio (double-click,
   or File > Open from File).
2. Press **Play** (F5). Drag on the board to aim, let go to fire.
3. To see the phone layout: **Test > Device**, pick a phone, turn it upright.
4. For two players: **Test > Clients and Servers**, 2 players, Start. Tap
   **Explore** to walk around and watch the other board.

Things to try: tap a power-up with none left (shop, free in Studio), let the rocks cross
the line (the "save your run" screen), and wait about 100 seconds for the Mega Meteor.

**Saving in Studio** needs the game published and Game Settings > Security >
"Enable Studio Access to API Services" on. Without it the game runs but
starts fresh each time.

## Before you launch

1. Publish it as a **new** experience (File > Publish to Roblox As), and set the
   server size to **12** (there are 12 boards around the plaza; more get built
   further out if needed).
2. Create the 2 passes and 9 developer products listed in
   `src/shared/Monetization.luau` and paste their IDs there. Until then they show "Soon".
3. Turn on phone, tablet and PC under Game Settings.

## How a run works

- **Rocks**: box, round, diamond and triangle, plus special ones:
  bomb (hurts its neighbours), chest (pours out balls and coins, sometimes a power-up),
  bubble (a free ball), missile (all one colour; flies off after 2 shots, pays 8x and
  clears its column if you break it first).
- **Clear the board**: a ring of 12 tough stars appears for 3 shots. Each pays 6x
  and drops a ball. Nothing rises while they're out.
- **Chests**: break 22 rocks and the next row brings one.
- **Nova ball**: fill the meter with merges and breaks; the next first ball
  ploughs straight through for 10x damage.
- **Run upgrades** cost coins and last for the run. **Star perks** cost stars, which
  you get when a run ends, and last for ever.
- **Power-ups**: Star Bomb (3 highest rows), Gravity Press (each column becomes one
  rock at the bottom), Fusion (merge and double your balls), Gold Vein (a row of 5x rocks
  slides in under yours). The first two can save a run.
- **Together**: everyone's board is visible, friends in the server give +10% coins
  each, and all shots hit the shared Mega Meteor.

## Changing the balance

Every number is in `src/shared/Rules.luau`. Then run the bot with the
[Luau CLI](https://github.com/luau-lang/luau/releases) to see how long runs last:

```
luau -O2 --codegen tools/Pacing.luau
```

## Building the place file

```
rojo build default.project.json -o MeteorMerge.rbxlx
```

## Code map

```
src/shared/Sim.luau        The ball physics; the same on phone, PC and server
src/shared/Board.luau      What happens between shots, and the power-ups
src/shared/Rules.luau      Every number
src/shared/Monetization.luau  Robux items
src/server/GameService.luau   Shots, buying, chests, joining and leaving
src/server/PlayerData.luau    Saving
src/server/Shop.luau, Boss.luau, Leaderboards.luau, WorldBuilder.luau
src/client/BoardView.luau     Draws a board and plays its shots
src/client/Play.luau          Aiming and camera
src/client/Hud.luau, Windows.luau  Screen layout and pop-ups
```

Players only send an aim or a button press. The server plays every shot itself
and works out the coins, so there is nothing useful to fake.
