# Meteor Merge (working title), version 6

An endless drop, bounce and merge game for Roblox. Aim, let go, and a few
numbered balls bounce through tough numbered blocks. They roll home through the
tube, and equal neighbours merge into one twice as big. Blocks climb after every
shot. The run lasts until they reach the top and you don't save it.

## Open and test it

1. Open `MeteorMerge-v6.rbxlx` with Roblox Studio (double-click it, or File > Open from File).
2. Press **Play** (F5). Drag on the board to aim, let go to fire.
3. For the phone layout: **Test > Device**, pick a phone, turn it upright.
4. For two players: **Test > Clients and Servers**, 2 players, Start. Then
   Settings > **Walk around and watch others**.

In Studio the power-ups in the shop are free, so you can try them all.

**Saving in Studio** needs the game published and Game Settings > Security >
"Enable Studio Access to API Services" on. Without it the game runs but starts
fresh each time.

## Before you launch

1. Publish it as a **new** experience (File > Publish to Roblox As), and set the
   server size to **12** (there are 12 boards around the plaza).
2. Create the VIP pass and the 11 developer products listed in
   `src/shared/Monetization.luau`, and paste their IDs there. Until then they show "Soon".
3. Turn on phone, tablet and PC under Game Settings.

## How a run works

- You start with three balls: 2, 4 and 8. There are no stats or upgrades to buy.
  Your balls get stronger only by merging.
- **Aim matters.** White dots show the way to the first block, golden dots how the
  first ball bounces off it. Rows have gaps, walls are slippery instead of bouncy, and balls pass
  through each other until they are in the tube.
- **Damage is your score.** A ball takes its number off a block with every hit.
- **Blocks** come in many shapes. Some hide a ball chest, a star shard or a power-up.
  Every 8 rows or so a big one comes: a giant star that never stops sliding, a capsule that shrinks,
  a boulder, or a wall of slabs.
- **Missile block**: all one colour. It flies off after 2 shots, so break it first.
- **3D event**: about every 25 to 35 rows, for 5 shots. The blocks turn into deep
  stacks, the box swings round and glows golden, and balls also fly to the back,
  where they land on the blocks behind.
- **Chest colours**: green has 2 balls, blue has 3, purple has a power-up. The
  golden one is the star vault.
- **Clear the board**: a ring of tough stars appears at the bottom and pays extra. It
  climbs with new rows under it.
- **Star shards**: 5 of them open the vault, with balls, a power-up and sometimes a ball skin.
- **New biggest ball**: stop the dial to win an extra ball.
- **Row markers**: every 10 rows one rides up with a power-up chest.
- **Power-ups** (one of each to start): Nova Bomb (your first ball blows up the
  blocks where it hits), Block Lift (more blocks
  slide in under yours), Star Press (squashes blocks to half their height, once each), Orbit Sort (lines
  up equal balls so they merge). When blocks get close to the top, the edges glow red and
  the Bomb and the Press pulse.
- **Game over**: once a block crosses the line, only a Robux revive brings the run back.
  It clears the top blocks and keeps your score, balls and row.
- **Daily tasks, goals and a league** give more power-ups and something to come back for.

## Changing the balance

Every number is in `src/shared/Rules.luau`. Then run the bot with the
[Luau CLI](https://github.com/luau-lang/luau/releases) to see how long runs last
(`random`, `casual`, `careful` or `noitems`, then a seed and the number of runs):

```
luau -O2 --codegen tools/Pacing.luau -a casual 1 7
```

## Building the place file

```
rojo build default.project.json -o MeteorMerge.rbxlx
```

## Code map

```
src/shared/Sim.luau           The ball physics; the same on phone, PC and server
src/shared/Shapes.luau        Block shapes
src/shared/Board.luau         What happens between shots, and the power-ups
src/shared/Rules.luau         Every number
src/shared/Monetization.luau  Robux items
src/server/GameService.luau   Shots, power-ups, prizes, joining and leaving
src/server/PlayerData.luau    Saving
src/server/Shop.luau, Leaderboards.luau, WorldBuilder.luau
src/client/BoardView.luau     Draws a board and plays its shots
src/client/Prism.luau, Icons.luau  3D blocks and 3D icons
src/client/Play.luau          Aiming and camera
src/client/Hud.luau, Windows.luau, Ui.luau  Screen layout, windows and buttons
```

Players only send an aim or a button press. The server plays every shot itself
and works out the score, so there is nothing useful to fake.
