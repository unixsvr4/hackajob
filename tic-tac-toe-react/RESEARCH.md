# RESEARCH.md — tic-tac-toe-react

## Context

hackajob.co coding challenge: build an interactive Tic-Tac-Toe game in React, graded purely by checking CSS classes in the rendered DOM (`square` x9, `status` div with one of 5 exact strings, `reset` button) rather than by running a test suite against exported functions. Full spec pasted by the user is reproduced in `README.md`.

## Design decisions

- **Functional component + `useState`**, not a class component — minimal state (the 9-square array + whose-turn-it-is boolean).
- **`calculateWinner` exported separately** from the default `App` export — makes the win-detection logic testable in isolation without needing a React renderer.
- **Reset clears both `squares` AND `xIsNext`** — resetting only the board would leave whichever player went second still "next" on a fresh board in some cases, which is a real bug the spec's wording ("resets all cell values") doesn't explicitly call out but clearly implies.
- **Clicks on filled squares or after a winner are no-ops** — not explicitly required by the spec text, but implied by "the game winner is decided..." — a game that lets you keep playing after a winner isn't really following the stated rules.
- **`import React from "react"` explicitly, even though it's only used implicitly via JSX** — required because the confirmed IDE scaffold runs React 16.12 (see below), which predates the automatic JSX runtime. This was originally missed (the file was first written assuming a modern React 17+/Vite-style setup with `import { useState } from "react"` only) — see the bug below.

## Confirmed IDE scaffold (from user-provided `package.json`)

Project root is `app/`, with `src/` and `package.json` at that level (`app/package.json`, `app/src/App.js`, `app/src/index.js`). Key deps: **`react` ^16.12.0, `react-dom` ^16.12.0, `react-scripts` ^3.4.1**. This is old CRA — react-scripts 3.x's Babel config only supports the **classic JSX runtime**, not the automatic one introduced in React 17. Consequence: every file with JSX must explicitly `import React` or it throws `ReferenceError: React is not defined` at runtime.

`src/` has no `App.css` — the scaffold's only files are `App.js` and `index.js`, with a shared stylesheet at `src/static/style/main.css` instead of a per-component CSS file. This was confirmed directly by looking at the IDE's file tree (`src` → `static/style/main.css`, `App.js`, `index.js`), after the first draft of this solution assumed a plain `App.css` next to `App.js` — the more common CRA layout, but not what this scaffold actually uses. `App.js` was updated to `import "./static/style/main.css"` and the local `src/App.css` in this directory was moved to `src/static/style/main.css` to mirror the real path exactly, so the drop-in instructions in `README.md` point at the right file.

`index.js`'s actual contents were confirmed by the user:

```js
import React from 'react';
import ReactDOM from 'react-dom';
import App from "./App";

ReactDOM.render( <App/>, document.getElementById('root') );
```

Two things this verifies: (1) it imports no CSS at all, so `App.js`'s own `import "./static/style/main.css"` is the only thing that loads the stylesheet — confirms that import can't be dropped; (2) `ReactDOM.render(...)` (not `createRoot`) is the legacy React 16 render API, consistent with the confirmed `react-dom ^16.12.0` dependency and the classic-JSX-runtime conclusion above. No changes needed to `index.js` or to this solution as a result.

## Bug caught by verification: missing `import React`

The first draft of `src/App.jsx` (built before the scaffold's `package.json` was shared) only had `import { useState } from "react"`, which is correct for a modern React 17+/Vite setup using the automatic JSX runtime, but **would have thrown `ReferenceError: React is not defined` the moment it was previewed** in this specific React 16.12 scaffold. Caught by building a real render test against the exact confirmed React version (see "Full render/interaction verification" below) rather than trusting the code by inspection — the file was renamed `App.js` (matching the scaffold's existing filename) and fixed to `import React, { useState } from "react"`.

## Verification — two layers

### 1. Pure win-detection logic (`verify_winner_logic.mjs`)

`calculateWinner`'s line-checking logic has no React dependency, so it was pulled into a standalone Node script (identical function body) and checked against the 8 winning-line shapes plus two non-winning shapes:

```bash
node verify_winner_logic.mjs
```

Cases: top-row win, left-column win, main-diagonal win, anti-diagonal win, an in-progress board (→ `null`), a full board with no 3-in-a-row (→ `null`, the tie case). All 6 passed.

### 2. Full render/interaction verification (`verify/`)

This is what caught the missing-import bug above — pure logic verification alone would never have caught it, since `calculateWinner` doesn't touch JSX at all. Built a real `react-test-renderer` harness pinned to the exact confirmed dependency versions:

```bash
cd verify
npm install
npm test
```

**Why not just eyeball the JSX or trust `node --check`:** Node can't parse JSX at all, and even a Babel-transpile-only check wouldn't catch a runtime "React is not defined" error — that only surfaces when the compiled code actually executes against a React 16-shaped environment. So `verify/test.js`:

1. Pre-compiles `../src/App.js` with `@babel/preset-env` + `@babel/preset-react` (`runtime: "classic"` forced deliberately — this is what makes the missing-import bug reproducible; the automatic runtime would have papered over it) to plain CommonJS.
2. Requires the compiled output (Node 24's automatic ESM-syntax detection intercepts `require()` of files containing raw `import`/`export` before Babel-register's hook can run, so pre-compiling to a temp `.cjs` file sidesteps that entirely — this is a Node 22+ quirk, not anything specific to this project).
3. Renders `<App />` via `react-test-renderer`, then drives it through `TestRenderer.create` + `act()`: reads `.status`/`.square` elements by `className`, simulates clicks via `props.onClick()`.

14 checks, all passing:

- Renders exactly 9 `.square` elements; initial status is `Next player: X`
- Click alternation places `X` then `O` and flips the status text correctly
- Reset clears the board and restores `Next player: X`
- A left-column win (`0, 3, 6`) produces `Winner: X`
- Clicking an empty square after a win is a no-op (status and board both stay unchanged)
- Clicking an already-filled square is a no-op (mark and status stay as the first valid move left them)
- A full, non-winning board (`X O X / X O O / O X X`) produces `Tie`

`package.json` in `verify/` pins `react`/`react-dom`/`react-test-renderer` to `16.12.0` exactly (matching the scaffold) and Babel to the versions actually used (`@babel/core` 8.0.1, `@babel/preset-env` 8.0.2, `@babel/preset-react` 8.0.1). `node_modules/` and `package-lock.json` are gitignored — run `npm install` before `npm test`.

## Confirmed working in the live hackajob IDE

User pasted `src/App.js` and the `main.css` rules into the real IDE and confirmed it built and ran (`yarn build` → `Compiled successfully!`) — closing the loop the render/interaction test above could only approximate offline.

## Making the repo runnable standalone (outside the hackajob IDE)

Once this became a public repo, the directory as shipped for the IDE drop-in wasn't actually runnable on its own — it only had `src/App.js` + `src/static/style/main.css` (the IDE supplies everything else: `package.json`, `public/index.html`, `src/index.js`). Added the rest of a minimal CRA scaffold so `npm install && npm start` works for anyone cloning the repo:

- **`src/index.js`** — copied verbatim from the confirmed real IDE `index.js` (`ReactDOM.render(<App/>, document.getElementById('root'))`), not reconstructed from assumption.
- **`public/index.html`** — standard CRA template, just a `<div id="root">`.
- **`package.json`** — pins `react`/`react-dom` `^16.12.0` and `react-scripts` `^3.4.1`, matching the confirmed IDE `package.json` deps exactly (see "Confirmed IDE scaffold" above), so local behavior matches the graded environment as closely as possible.

**Verified**: `npm install` (1638 packages, `verify/`'s `node_modules` untouched — separate `package.json`), then `npm run build` failed on the first try with `error:0308010C:digital envelope routines::unsupported` — react-scripts 3.4.1 → webpack 4 → an MD4 hash call that OpenSSL 3 (default in Node 17+, this environment runs Node 24) no longer supports. Confirmed the standard fix works: `NODE_OPTIONS=--openssl-legacy-provider npm run build` → `Compiled successfully.`, producing a working `build/` (verified `build/index.html` references the compiled JS/CSS bundles correctly). `build/`, `node_modules/`, and `package-lock.json` are gitignored (new `tic-tac-toe-react/.gitignore`, matching the pattern already used in `verify/.gitignore`) — not committed, regenerated by `npm install`/`npm run build`.
