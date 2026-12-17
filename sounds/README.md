# Sounds

Drop the sound files you download here (mp3 or ogg) so you keep track of them.
Roblox can't play files straight from this folder: each one has to be uploaded
to Roblox first, which gives it an asset id. Then you paste that id into
`src/shared/Sounds.luau`.

## How to add a sound

1. In Roblox Studio, open **View > Asset Manager**, click **Bulk Import**, and pick
   the file. (Or upload it on the Creator Hub, under Creations > Development Items > Audio.)
2. Right-click the uploaded sound and choose **Copy ID**.
3. Open `src/shared/Sounds.luau` in VS Code and paste the id into the matching line,
   for example `Deposit = "rbxassetid://1234567890",`
4. Save. Rojo syncs it into Studio, and the sound plays next time you press Play.

Any sound left as `""` is simply skipped, so you can add them one at a time.
You can also tweak each sound's loudness in `Sounds.Volumes` in the same file.

## Sounds to find

| Name in Sounds.luau | When it plays | What to look for | Suggested file name |
|---|---|---|---|
| `VacuumLoop` | While you hold the vacuum | A vacuum cleaner motor hum that loops cleanly, 2-5 seconds | `vacuum_loop.ogg` |
| `BallPop` | Each ball that gets sucked in | A very short, soft "pop" or "thwip" (under 0.3 s). It plays a lot, so keep it gentle | `ball_pop.ogg` |
| `BagFull` | When your bag is full | A soft "bonk", thud or low "nope" blip | `bag_full.ogg` |
| `Deposit` | Emptying your bag on a deposit pad | Coins pouring or a cash register "ka-ching" | `deposit.ogg` |
| `Purchase` | Buying an upgrade | A bright, happy upgrade chime | `purchase.ogg` |
| `UIClick` | Shop buttons | A soft UI click | `ui_click.ogg` |
| `WallOpen` | A red glass wall sliding down | A glass/stone slide or a big whoosh, 1-2 s | `wall_open.ogg` |
| `LevelComplete` | Clearing a pit | A short celebration jingle or fanfare, 1-3 s | `level_complete.ogg` |
| `Refill` | Pipes pouring balls back into a pit | Rumbling pipes or lots of plastic balls tumbling, about 3 s | `refill.ogg` |
| `Music` | Background, always | A calm, chill, loopable music track (optional) | `music.ogg` |

Only use sounds you're allowed to use (your own, free-to-use with a licence that
allows games, or ones from the Roblox Creator Store).
