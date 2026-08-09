# RESEARCH.md — hackajob

This repo consolidates hackajob.co coding-challenge solutions. Each subdirectory's own `RESEARCH.md`/`README.md` has the detailed research/command trail for that specific challenge:

- **`azure_2vms_1lb/README.md`** — the "Known gotcha" section documents the live debugging trail: `az vm create` hitting `SkuNotAvailable` for both `Standard_B1s` and `Standard_B2s` in `eastus` (a real-time capacity issue, not quota), the fix (an automatic size-fallback loop trying `DS1_v2`/`D2s_v3`/`A2_v2`/`B1ms`/`B2s`/`B1s` in order), and why the script is idempotent (check-then-create on every resource) so it's safe to re-run after a partial failure.
- **`tic-tac-toe-react/RESEARCH.md`** — full research trail: design decisions, the confirmed IDE scaffold (React 16.12 / react-scripts 3.4.1, classic JSX runtime), a real bug caught by verification (`App.jsx` initially missing an explicit `import React`, which the classic runtime requires), and the two-layer verification approach (pure win-detection logic in plain Node, then a full render/interaction test against the actual pinned React version via `react-test-renderer`).

## This file's role

Repo-root `RESEARCH.md` per this workspace's convention that every new repo carries one. Since both challenges are independent and already have their own detailed research docs, this file is intentionally just an index rather than a duplicate — see the linked files above for the actual findings, commands, and debug trails.

## Move history

2026-08-09: both directories moved here from `~/myclaude/my-talon/bb/azure` and `~/myclaude/my-talon/bb/tic-tac-toe-react`, originally as a plain filesystem move (no history), then redone with real history migration so `my-talon` stays fully cleaned up:

- `azure_2vms_1lb/`'s two real content commits (the initial solution, then the idempotency/size-fallback fix) were extracted from `my-talon` with `git filter-repo --path bb/azure/ --path-rename bb/azure/:azure/` (directory was still named `azure/` at that point; renamed to `azure_2vms_1lb/` afterward), run against a branch pinned to the commit *before* the later deletion-from-my-talon commit (so the extracted history ends with working content, not an empty directory). One commit message was reworded since filter-repo correctly dropped an unrelated fizzbuzz-file change bundled into that commit originally, but the message text still referenced it.
- The `cleanup.sh` wait-loop improvement was never committed in `my-talon` (it was still a working-tree edit when the directories moved out), so it's recreated here as its own commit on top of the extracted history rather than lost.
- `tic-tac-toe-react/` had no prior git history anywhere (it was always untracked in `my-talon`), so it's added here as a fresh commit.
- This repo's `main` branch was rebuilt on top of the extracted `azure/` history (`git checkout -b main-rebuilt <extracted-history>`, then the `tic-tac-toe-react/` and root-doc commits layered on top), replacing the original single squashed "Initial commit." The directory was renamed `azure/` → `azure_2vms_1lb/` on 2026-08-09 after this rebuild.
