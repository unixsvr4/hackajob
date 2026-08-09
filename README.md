# hackajob.co Challenges

Solutions to individual hackajob.co assessment challenges. Each subdirectory is a self-contained challenge; see its own `README.md` for the exact task and how to use the solution.

## Challenges

- **[azure_2vms_1lb/](azure_2vms_1lb/README.md)** — provision an Azure Load Balancer (`hackajob-lb`) fronting two VMs (`hackajob-vm-1`, `hackajob-vm-2`) via `az` CLI, in a live monitored terminal against a real Azure account. Includes an idempotent, size-fallback-aware `create_lb.sh` and a confirm-before-delete `cleanup.sh`.
- **[gcloud_2vms_1lb/](gcloud_2vms_1lb/README.md)** — the GCP equivalent of the Azure challenge above: a Network Load Balancer (`hackajob-lb`, target pool + forwarding rule) fronting two `f1-micro` VMs (`hackajob-vm-1`, `hackajob-vm-2`) via `gcloud` CLI, against a real GCP account. Same idempotent `create_lb.sh` / confirm-before-delete `cleanup.sh` shape; unlike the Azure script, this one hasn't been run against a live project yet (see its README's "Known limitation").
- **[tic-tac-toe-react/](tic-tac-toe-react/README.md)** — interactive Tic-Tac-Toe built in React (16.12, classic JSX runtime, matching the IDE's `react-scripts 3.4.1` scaffold), graded on specific CSS classes in the DOM. Includes both a pure-logic test and a full render/interaction test against the real pinned React version, plus a standalone CRA scaffold so it also runs outside the IDE.
- **[nginx/](nginx/README.md)** — 3 NGINX virtual hosts (8081/8082/8083, each returning `Hello From <port>`) fronted by a round-robin load balancer on 8080, with a surgical detect-and-kill of whatever's pre-occupying that port. Unlike the cloud challenges, this one's fully local — `setup.sh` was tested end-to-end for real, catching two live bugs along the way (see its README's "Known gotchas").
- **[python/](python/)** — small, self-contained hackajob "Solution class" challenges that don't warrant their own subdirectory-with-README: `football_session.py` fetches a Premier League season JSON and sums a given team's goals for 2014/15; `english_to_morse.py` converts English text to Morse and back, validating letter/word spacing (1 space between letters, 3 between words, N consecutive English spaces <-> 3N morse spaces).

## Origin

Both challenges were originally built inside `~/myclaude/my-talon/bb/` (Bloomberg interview prep repo) alongside unrelated Bloomberg-specific material, then moved here on 2026-08-09 once it was clear these were general hackajob.co platform challenges rather than Bloomberg-specific content — this repo is the more correct home for them and any future hackajob challenges. `azure_2vms_1lb/`'s git history (the SkuNotAvailable debugging trail, the idempotency fix) was migrated along with it rather than left behind — see `RESEARCH.md` for exactly how.
