# Snow Rush

An arcade snowboarding game that runs in the browser (Three.js).

## Modes
- **Classic Mode**: race five rivals down five endless maps with an avalanche behind you. Rocks, ice and dead trees come down without warning, and cracks split the run: jump them. Finish high enough at each checkpoint (top 4, then 3, then 2, then 1st) to win a power and a life. Boost smashes through obstacles and rivals, but every hit burns it. Clean tricks, grinds and close calls raise your flow multiplier up to x5; one bail resets it. Three lives.
- **VS Computer**: race the CPU to the finish line across five levels (Easy, Medium, Hard, Pro, GOAT). Hit the arrow pads for speed.
- **Player Settings**: change your jacket, board colour, headwear style and colour.

## Controls
- **PC:** arrow keys or WASD to steer, Space to jump, Shift to boost, hold a direction in the air for flips and spins, Esc to pause.
- **Mobile:** on-screen stick and buttons.
- **Gamepad:** supported.

## Run locally
Serve the folder with any static server, for example:

```
npx http-server . -p 8765
```

Accounts, the live leaderboard and online multiplayer need the game's hosted backend and show as unavailable on this static build.