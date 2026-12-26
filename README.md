# Snow Rush

An arcade snowboarding game that runs in the browser (Three.js).

## Modes
- **Classic Mode**: ride solo down five endless maps with an avalanche behind you. Rocks, ice and dead trees come down without warning, and cracks split the run: jump them. Pick a power at each checkpoint, and ride a whole leg without falling to win back a life. Boost smashes through obstacles, but every hit burns it. Clean tricks, grinds and close calls raise your flow multiplier up to x5; one bail resets it. Three lives.
- **VS Computer**: race the CPU to the finish line across five levels (Easy, Medium, Hard, Pro, GOAT). Hit the arrow pads for speed.
- **Player Settings**: change your jacket, board colour, headwear style and colour.

## Controls
- **PC:** arrow keys or WASD to steer, Space to jump, Shift to boost, hold a direction in the air for flips and spins, Esc to pause.
- **Mobile:** on-screen stick and buttons.
- **Gamepad:** supported.

## Graphics
[**Snow Rush graphics upgrades (PDF)**](docs/snow-rush-graphics-upgrades.pdf): eight pages with pictures from the game, showing all twelve upgrades, where to see each one, and what was tested.

PBR materials, ridged fractal terrain, procedural foliage, particle simulation, god rays, signed distance fields, instanced foliage, flow maps and mist, global illumination, high-poly models, emissive maps and GPU particles.

Phones and small built-in graphics chips get lighter scenery automatically. Add `?q=high` or `?q=low` to the address to choose yourself.

## Run locally
Serve the folder with any static server, for example:

```
npx http-server . -p 8765
```

Accounts, the live leaderboard and online multiplayer need the game's hosted backend and show as unavailable on this static build.