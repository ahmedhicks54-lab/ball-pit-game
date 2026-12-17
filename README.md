# Ball Pit Vacuum

A chill, solo Roblox game. Vacuum up colourful balls, empty your bag on a
deposit pad for coins, buy better vacuums and bigger bags, and clear each ball
pit to open the red glass wall to the next, bigger pit.

## Play it in Studio

You need: Roblox Studio with the **Rojo plugin**, VS Code with the **Rojo
extension** (`evaera.vscode-rojo`), and Git. The project pins **Rojo 7.7.1** in
`aftman.toml`.

1. **Clone the repo**
   ```
   git clone https://github.com/ahmedhicks54-lab/ball-pit-game.git
   ```
2. **Open it in VS Code**: File > Open Folder... and pick the `ball-pit-game` folder.
3. **Start Rojo**: press `Ctrl+Shift+P` (`Cmd+Shift+P` on Mac), run
   **Rojo: Open menu**, and click `default.project.json`. The Rojo panel then
   shows that it's serving on port 34872.
   - The first time, if the extension says Rojo isn't installed, click
     **Install Rojo**. The extension installs it for you through Aftman, a small
     tool manager it uses behind the scenes, and picks up the version in
     `aftman.toml`. You don't have to install anything else yourself.
4. **Open Studio** and create a new place from the **Baseplate** template.
   (The game removes the baseplate and its spawn and builds its own world.)
5. **Connect**: in Studio, go to the **Plugins** tab, click **Rojo**, then
   **Connect**. The scripts appear under ServerScriptService, ReplicatedStorage
   and StarterPlayer.
6. **Play**: press **Play** (F5).

While Rojo is connected, every file you save in VS Code updates in Studio right
away. Stop and start Play to try the change.

**Version mismatch?** If the Studio plugin says its version doesn't match the
server, check the plugin's version (it's shown in the Rojo plugin window) and
change the number in `aftman.toml` to match, for example
`rojo = "rojo-rbx/rojo@7.7.1"`. Then start Rojo again from VS Code.

### Saving

Progress (coins, upgrades, unlocked levels, the current pit and your bag) is
saved with DataStores. In Studio that only works once the place is published
and **Game Settings > Security > Enable Studio Access to API Services** is on.
Without that, the game still runs and prints a warning that progress isn't saved.

## How to play

- **Hold click** (or tap and hold on mobile) with the vacuum to suck up balls
  near you. Balls fly to the nozzle and go in your bag.
- When the bag is full, walk to the green **DEPOSIT** pad in the lobby. Each
  level's pad has a bigger multiplier (x1, x2, x4, ...).
- Press **E** at the **SHOP** stand to buy vacuums (faster, longer reach) and
  bags (more storage). Every level has the same shop.
- The red glass wall shows how many balls you've cleared, like `37/100 balls`.
  Clear the whole pit to open it.
- Once you move on, pipes rise next to the old pit and pour the balls back in,
  so you can keep collecting there.
- Ride the **conveyor belt** along the side to travel quickly: the lane nearer
  the middle goes forward, the outer lane goes back.

## Changing the balance

All the numbers live in `src/shared/Balance.luau`: level count, pit sizes,
multipliers, vacuum and bag stats, and how prices are worked out. Prices are
calculated from the pit sizes and multipliers, so they stay in step when you
change those. The comment at the top of that file explains the curve.

There are 100 vacuums and 100 bags. Tier N opens once you reach level N - 2,
so three of each are open at level 1 and one more opens per level. Locked
ones show "Must reach level N" in the shop (`UPGRADE_LEAD` changes how far
ahead you can buy).

To print the full tables and a time estimate per level, run the balance report
with the [Luau CLI](https://github.com/luau-lang/luau/releases):

```
luau tools/BalanceReport.luau
```

## Creator items (Robux)

The side menu has two items you can sell as game passes:

- **HEAVENLY VACUUM**: the top vacuum model in gold, with twice the top
  vacuum's suck rate and more reach.
- **INFINITE BAG**: the biggest bag model in gold, and it never fills up.
- **INFINITE GOLDEN BALL PIT**: a golden door in every level after level 1
  leads to a huge golden room with golden pipes that never stop pouring, its
  own shop and a deposit pad that pays 3x your best level's multiplier.

To put them on sale:

1. Publish the game (File > Publish to Roblox).
2. On create.roblox.com, open the experience, then Monetization > Passes >
   Create a Pass. Make "Heavenly Vacuum", "Infinite Bag" and
   "Infinite Golden Ball Pit", set each one On Sale and pick a price.
3. Copy each pass's ID (the number in its page URL) into
   `src/shared/Monetization.luau` (`HEAVENLY_VACUUM_PASS_ID`,
   `INFINITE_BAG_PASS_ID` and `GOLDEN_PIT_PASS_ID`).

Until an ID is filled in, that button says "Coming soon". To try both items
in Studio without buying, set `STUDIO_GIVE_ALL = true` in the same file
(remember to set it back).

## Play-testing perks (only you)

`src/server/Testing.luau`: in Studio, or as the game's owner in a live
server, you are topped up to 1,000,000 coins each time you join and own all
three creator items. Nobody else gets this. Turn it off before launch
(`OWNER_COINS = 0`, `TESTER_GETS_PASSES = false`).

Saving in Studio needs the game published and Game Settings > Security >
"Enable Studio Access to API Services" switched on.

## Sounds

Every sound uses a free Roblox Creator Store sound. Change them in
`src/shared/Sounds.luau` (`Sounds.Ids`; loudness in `Sounds.Volumes`).

## Project layout

```
default.project.json     Rojo: maps the folders below into the game
aftman.toml              Pins the Rojo version
src/shared/              ReplicatedStorage.Shared (server and client)
  Balance.luau           Every progression number
  Layout.luau            Where things go in the world (computed from Balance)
  Sounds.luau            Sound ids and play helpers
  Types.luau             Data shapes sent between server and client
src/server/              ServerScriptService.Server
  init.server.luau       Starts everything
  WorldBuilder.luau      Floors, pits, shops, deposit pads, conveyor
  GameService.luau       The rules: collecting, depositing, buying, unlocking
  PlayerData.luau        Saving and loading
  VacuumTool.luau        Gives everyone the vacuum tool
  Passes.luau            Creator items (game passes)
  GoldenPit.luau         Golden doors and the golden room
  Testing.luau           Play-test perks for you only
src/client/              StarterPlayerScripts.Client
  init.client.luau       Starts everything
  BallManager.luau       Spawns and tracks the balls
  VacuumController.luau  Pulls and swallows balls
  WorldView.luau         Your red walls, counters and refill pipes
  Hud.luau               Coins, bag meter, messages, shop
  ClientState.luau       Latest state from the server
sounds/                  Put downloaded sound files here (see its README)
tools/BalanceReport.luau Prints the balance tables
```

## How it works (short version)

Balls are physics parts created on your own client, so hundreds of them cost no
network traffic and every player has their own pits, walls and pipes. The server
still owns everything that matters: coins, bag contents, upgrades and unlocked
levels. For each pit it knows how many balls exist and which ones are already
taken, and it checks every vacuumed ball against your bag space, your distance
from the pit and how fast your vacuum can suck. Anything that doesn't add up is
sent back and the ball drops back into the pit.
