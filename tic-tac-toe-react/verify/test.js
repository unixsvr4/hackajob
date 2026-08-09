// Verifies src/App.js against the EXACT React version the hackajob IDE scaffold
// uses (react-scripts 3.4.1 / React 16.12), with the classic JSX runtime forced —
// this is deliberate: React 16 has no automatic JSX runtime, so every JSX file
// needs an explicit `import React`. Compiling with the automatic runtime would
// hide a missing-import bug that would actually break in the real IDE.
//
// Node's automatic ESM-syntax detection intercepts require() of files containing
// import/export before Babel's CJS transform can run, so App.js is pre-compiled
// to plain CommonJS with Babel first, then the compiled file is required.
require.extensions[".css"] = () => {};

const fs = require("fs");
const path = require("path");
const babel = require("@babel/core");
const React = require("react");
const TestRenderer = require("react-test-renderer");
const { act } = TestRenderer;

const SRC_DIR = path.join(__dirname, "..", "src");
const SOURCE_PATH = path.join(SRC_DIR, "App.js");
// Compiled into __dirname (not SRC_DIR) so require("react") resolves against
// this directory's node_modules; a stub main.css sits alongside it (at the
// same relative path App.js imports it from) so the compiled
// require("./static/style/main.css") resolves to a real (empty) file —
// require.extensions[".css"] below stubs out its *contents*, but Node still
// needs the file to exist on disk to resolve the path in the first place.
const COMPILED_PATH = path.join(__dirname, "App.compiled.cjs");
const CSS_STUB_DIR = path.join(__dirname, "static", "style");
const CSS_STUB_PATH = path.join(CSS_STUB_DIR, "main.css");

const result = babel.transformFileSync(SOURCE_PATH, {
  presets: [
    ["@babel/preset-env", { targets: { node: "current" }, modules: "commonjs" }],
    ["@babel/preset-react", { runtime: "classic" }],
  ],
});
fs.writeFileSync(COMPILED_PATH, result.code);
fs.mkdirSync(CSS_STUB_DIR, { recursive: true });
fs.writeFileSync(CSS_STUB_PATH, "");

let AppModule;
try {
  AppModule = require(COMPILED_PATH);
} finally {
  fs.unlinkSync(COMPILED_PATH);
  fs.unlinkSync(CSS_STUB_PATH);
  fs.rmdirSync(CSS_STUB_DIR);
  fs.rmdirSync(path.join(__dirname, "static"));
}
const App = AppModule.default;

let failures = 0;
function assert(condition, label) {
  if (condition) {
    console.log(`PASS ${label}`);
  } else {
    console.log(`FAIL ${label}`);
    failures++;
  }
}

let renderer;
act(() => {
  renderer = TestRenderer.create(React.createElement(App));
});

function getStatusText() {
  return renderer.root.findByProps({ className: "status" }).children[0];
}
function getSquares() {
  return renderer.root.findAllByProps({ className: "square" });
}
function clickSquare(i) {
  act(() => {
    getSquares()[i].props.onClick();
  });
}
function clickReset() {
  act(() => {
    renderer.root.findByProps({ className: "reset" }).props.onClick();
  });
}

// Initial render
assert(getSquares().length === 9, "renders exactly 9 .square elements");
assert(getStatusText() === "Next player: X", "initial status is 'Next player: X'");

// Click alternation + mark placement
clickSquare(0);
assert(getSquares()[0].children[0] === "X", "square 0 shows X after first click");
assert(getStatusText() === "Next player: O", "status becomes 'Next player: O' after X plays");

clickSquare(1);
assert(getSquares()[1].children[0] === "O", "square 1 shows O after second click");
assert(getStatusText() === "Next player: X", "status becomes 'Next player: X' after O plays");

// Reset
clickReset();
assert(getStatusText() === "Next player: X", "status resets to 'Next player: X'");
assert(
  getSquares().every((sq) => !sq.children || sq.children.length === 0),
  "all squares empty after reset"
);

// Win scenario: X takes left column (0, 3, 6)
clickSquare(0); // X
clickSquare(1); // O
clickSquare(3); // X
clickSquare(2); // O
clickSquare(6); // X wins
assert(getStatusText() === "Winner: X", "status becomes 'Winner: X' after left-column win");

// Clicking an empty square after the game is won should be a no-op
clickSquare(4);
assert(getStatusText() === "Winner: X", "status stays 'Winner: X' after clicking post-win");
assert(
  !getSquares()[4].children || getSquares()[4].children.length === 0,
  "square 4 stays empty after post-win click (no-op enforced)"
);

// Clicking an already-filled square should also be a no-op
clickReset();
clickSquare(0); // X
clickSquare(0); // O attempts same square — should be ignored
assert(getSquares()[0].children[0] === "X", "already-filled square keeps its original mark");
assert(getStatusText() === "Next player: O", "status still reflects only the first (valid) move");

// Tie scenario:
// X O X
// X O O
// O X X
clickReset();
[0, 1, 2, 4, 3, 5, 7, 6, 8].forEach(clickSquare);
assert(getStatusText() === "Tie", "status becomes 'Tie' on a full non-winning board");

console.log(failures === 0 ? "\nAll App render/interaction checks passed." : `\n${failures} check(s) FAILED.`);
process.exit(failures === 0 ? 0 : 1);
