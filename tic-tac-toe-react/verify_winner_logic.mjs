const WINNING_LINES = [
  [0, 1, 2],
  [3, 4, 5],
  [6, 7, 8],
  [0, 3, 6],
  [1, 4, 7],
  [2, 5, 8],
  [0, 4, 8],
  [2, 4, 6],
];

function calculateWinner(squares) {
  for (const [a, b, c] of WINNING_LINES) {
    if (squares[a] && squares[a] === squares[b] && squares[a] === squares[c]) {
      return squares[a];
    }
  }
  return null;
}

function assertEqual(actual, expected, label) {
  if (actual !== expected) {
    throw new Error(`FAIL ${label}: expected ${expected}, got ${actual}`);
  }
  console.log(`PASS ${label}`);
}

const n = null;

// Row win
assertEqual(calculateWinner(["X", "X", "X", n, n, n, n, n, n]), "X", "top row X");
// Column win
assertEqual(calculateWinner(["O", n, n, "O", n, n, "O", n, n]), "O", "left column O");
// Diagonal win
assertEqual(calculateWinner(["X", n, n, n, "X", n, n, n, "X"]), "X", "main diagonal X");
// Anti-diagonal win
assertEqual(calculateWinner([n, n, "O", n, "O", n, "O", n, n]), "O", "anti-diagonal O");
// No winner, game in progress
assertEqual(calculateWinner(["X", "O", n, n, n, n, n, n, n]), null, "in progress -> null");
// Full board, tie (no winner)
assertEqual(
  calculateWinner(["X", "O", "X", "X", "O", "O", "O", "X", "X"]),
  null,
  "full board tie -> null"
);

console.log("\nAll calculateWinner checks passed.");
