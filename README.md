# hackajob.co Challenges

Solutions to individual hackajob.co assessment challenges. Each subdirectory is a self-contained challenge; see its own `README.md` for the exact task and how to use the solution.

## Challenges

- **[azure_2vms_1lb/](azure_2vms_1lb/README.md)** — provision an Azure Load Balancer (`hackajob-lb`) fronting two VMs (`hackajob-vm-1`, `hackajob-vm-2`) via `az` CLI, in a live monitored terminal against a real Azure account. Includes an idempotent, size-fallback-aware `create_lb.sh` and a confirm-before-delete `cleanup.sh`.
- **[tic-tac-toe-react/](tic-tac-toe-react/README.md)** — interactive Tic-Tac-Toe built in React (16.12, classic JSX runtime, matching the IDE's `react-scripts 3.4.1` scaffold), graded on specific CSS classes in the DOM. Includes both a pure-logic test and a full render/interaction test against the real pinned React version.

## Origin

Both challenges were originally built inside `~/myclaude/my-talon/bb/` (Bloomberg interview prep repo) alongside unrelated Bloomberg-specific material, then moved here on 2026-08-09 once it was clear these were general hackajob.co platform challenges rather than Bloomberg-specific content — this repo is the more correct home for them and any future hackajob challenges. `azure_2vms_1lb/`'s git history (the SkuNotAvailable debugging trail, the idempotency fix) was migrated along with it rather than left behind — see `RESEARCH.md` for exactly how.
