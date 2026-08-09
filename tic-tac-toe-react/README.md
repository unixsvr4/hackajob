# Tic-Tac-Toe React — hackajob Challenge

## Task

Interactive Tic-Tac-Toe in React, graded purely on CSS classes present in the DOM:

- 9 clickable elements with class `square`, each showing `X`/`O` once clicked
- A `div` with class `status`, text exactly one of: `Next player: X`, `Next player: O`, `Winner: X`, `Winner: O`, `Tie`
- A reset button with class `reset` that clears the board back to the start state

## Confirmed IDE environment

Project root is `app/`, containing `src/` and `package.json` at that level. `package.json` confirms: **React 16.12.0 + react-scripts 3.4.1** — old CRA, meaning the **classic JSX runtime** (no `react/jsx-runtime` auto-import like React 17+). Every file with JSX needs an explicit `import React from "react"` or it throws `ReferenceError: React is not defined` — `src/App.js` does this correctly.

The scaffold's actual `src/` layout has **no `App.css`**: it's `App.js`, `index.js`, and a shared stylesheet at `src/static/style/main.css`. The original draft of this solution assumed a plain `App.css` sitting next to `App.js` (a common CRA default) — corrected once the real layout was confirmed.

## Files

- **`src/App.js`** — the whole game: board state, click handling, win/tie detection, reset. Named `App.js` (not `.jsx`) to match the scaffold exactly. Exports both `App` (default) and `calculateWinner` (named) — the latter so it's independently testable. Imports its styles from `./static/style/main.css`, matching the scaffold's real path.
- **`src/static/style/main.css`** — layout only (3x3 grid, basic styling). Not required by the grading spec (which only checks classes), but makes it visually usable if you preview it.
- **`src/index.js`**, **`public/index.html`**, **`package.json`** — the rest of the CRA scaffold (`ReactDOM.render(<App/>, ...)`, matching the confirmed hackajob IDE `index.js` exactly; a bare `<div id="root">`; pinned `react`/`react-dom`/`react-scripts` versions). Not part of the hackajob drop-in (the IDE already provides these) — added so this directory is a complete, runnable app for anyone cloning the public repo. See "Run locally" below.
- **`verify/`** — a standalone render/interaction test run against the real React 16.12 classic runtime (not just the pure win-detection logic) — see `RESEARCH.md` for what it covers and how to re-run it.

## How to drop this into the hackajob IDE

1. Open `app/src/App.js` and replace its contents with this directory's `src/App.js`.
2. Append this directory's `src/static/style/main.css` contents into `app/src/static/style/main.css` (the scaffold's existing shared stylesheet — don't overwrite whatever's already there, just add the `.game`/`.status`/`.board`/`.square`/`.reset` rules).
3. Restart the app via the Tasks panel (the IDE's own README calls out that a restart is needed after changes) and preview via **Preview Application**.

`index.js` doesn't need any changes — it's the scaffold's existing entry point and already renders `<App />`.

## Run locally (outside the hackajob IDE)

```bash
cd tic-tac-toe-react
npm install
npm start   # dev server at http://localhost:3000
```

**Node 17+**: `react-scripts 3.4.1` uses webpack 4, which calls into an MD4 hash routine OpenSSL 3 dropped support for — `npm start`/`npm run build` fail with `error:0308010C:digital envelope routines::unsupported` on any Node 17+ runtime (this is the same pinned-to-old-CRA tradeoff the hackajob IDE itself made; not something wrong with this code). Fix, either:

```bash
NODE_OPTIONS=--openssl-legacy-provider npm start
NODE_OPTIONS=--openssl-legacy-provider npm run build
```

or use a Node 16.x runtime (`nvm install 16 && nvm use 16`) where the flag isn't needed.

## Why it satisfies the spec exactly

- Board renders via `squares.map(...)`, producing exactly 9 `<button className="square">` elements — no extra wrapper elements carry the `square` class, so the grader's class-based DOM check sees exactly 9.
- `status` is computed as one string and rendered inside a single `<div className="status">` — text matches the 5 required strings verbatim (`Winner: X`, `Winner: O`, `Tie`, `Next player: X`, `Next player: O`).
- Reset is a single `<button className="reset">` that resets both the `squares` array and `xIsNext` back to initial state — matches "resets all cell values" and also correctly resets whose turn it is (an easy detail to miss: resetting only the board without resetting `xIsNext` would make X always start except after an odd-length game).
- Clicking an already-filled square, or clicking after a winner is decided, is a no-op (`if (squares[index] || winner) return;`) — prevents overwriting marks or continuing to play after the game ends, which the spec implies even though it isn't stated as an explicit requirement.

## Verification

Two layers, both passing — see `RESEARCH.md` for exact commands and the bug this caught:

1. **`verify_winner_logic.mjs`** — pure win-detection logic, 6 cases (row/column/both diagonals/in-progress/tie), zero dependencies.
2. **`verify/test.js`** — full render + click-interaction test against the actual React 16.12 classic-runtime setup the IDE uses, 14 checks (initial render, click alternation, mark placement, reset, win detection, post-win/post-fill no-ops, tie). This is what caught the missing `import React` bug before it ever reached the IDE.
