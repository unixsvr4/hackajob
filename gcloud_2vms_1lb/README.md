# GCP Load Balancer + 2 VMs — hackajob.co Challenge

## Task

Create a Load Balancer named `hackajob-lb` with two `f1-micro` VM instances, `hackajob-vm-1` and `hackajob-vm-2`, using your own Google Cloud Platform account. `gcloud init` must be run in a terminal (not just the Console UI) so the login itself is visible, not only the resulting resources — either the challenge's built-in terminal or your own local one is fine.

## Important — this is not something I can run for you

This targets your real GCP account and real billing. `create_lb.sh` below is the ready-to-run command sequence — run it yourself, after `gcloud init`, in whichever terminal you choose.

Unlike the [azure_2vms_1lb](../azure_2vms_1lb/README.md) version of this challenge (a specific monitored remote session I have no access to), this challenge's own instructions explicitly permit your own local terminal, as long as `gcloud init` happens there. The script is plain bash + `gcloud` CLI either way — no dependency on any particular terminal.

## How to use `create_lb.sh`

1. `gcloud init` first — logs in and lets you pick/create a project. The script itself also checks this up front (`gcloud auth list` + `gcloud config get-value project`) and exits with a clear message rather than failing partway through if you skip it.
2. Run `create_lb.sh` (or paste it in section by section). **Safe to re-run**: every step checks whether its resource already exists first (`[skip] ...` printed) rather than erroring, so a partial failure just needs the whole script run again.
3. Use the verification commands it prints at the end to confirm the load balancer + both VMs exist and are wired together, and curl the printed IP once the instances finish booting.
4. Run `cleanup.sh` when you're done, to avoid ongoing billing. It lists what it's about to delete and requires you to type `hackajob-lb` to confirm before deleting anything.

## Why this shape (in case they ask you to explain it live)

- **Network Load Balancer** (regional external passthrough, via a target pool + forwarding rule) rather than an HTTP(S) load balancer — the challenge just asks for "one Load Balancing" fronting two VMs, and the target-pool flavor is the simplest GCP construct that satisfies that with the fewest moving parts (no backend service / URL map / target proxy layer needed).
- The **forwarding rule** is the actual load-balancer object — it's what appears under Network Services → Load Balancing in the Console — so it (and the target pool backing it) are both named `hackajob-lb` to match whichever one gets checked.
- VMs don't join the load balancer directly — they join the **target pool**, and the forwarding rule points at the target pool. `gcloud compute target-pools add-instances` is what actually puts a VM "in" the load balancer.
- A **health check** is required for the target pool to know which backends are healthy — without it (and without something actually answering on port 80, hence the tiny Apache startup script on each VM) the LB exists but never routes traffic, same reasoning as the probe + rule in the Azure version of this challenge.
- **`f1-micro`** is what the challenge specifies — it's Compute Engine's smallest/cheapest shared-core machine type, part of GCP's always-free tier in `us-central1`/`us-east1`/`us-west1` (one instance, subject to current free-tier terms) — used here anyway since the challenge asks for two.

## Known gotcha: wrong default project passes login checks, then fails opaquely

Hit live on 2026-08-09: `create_lb.sh` got past the auth check (`[ok] logged in as ...`) but then died on the very first real step —

```
ERROR: (gcloud.services.enable) PERMISSION_DENIED: Permission denied to enable service [compute.googleapis.com]
```

Root cause wasn't a real permissions problem: `gcloud config get-value project` was silently returning a stale/wrong default project (`askd-312716`) that this account had no role on at all, while the account's actual project — found via `gcloud projects get-iam-policy <project-number>` after listing projects by number rather than trusting the cached ID — showed `roles/owner` the whole time. Fixed with `gcloud config set project <correct-id>`, then a clean re-run of `create_lb.sh` completed successfully end to end (LB, health check, both VMs, target pool membership all created and verified).

Now baked into `create_lb.sh` as a fail-fast check: right after resolving `$PROJECT`, it queries `gcloud projects get-iam-policy` for the active account's role and exits with a clear message (pointing at `gcloud projects list` + `gcloud config set project`) if it isn't owner/editor/serviceusage-admin, instead of letting the failure surface many steps later as a cryptic `PERMISSION_DENIED` from deep inside `gcloud services enable`.

Every flag `create_lb.sh` uses was also confirmed against the real, currently-installed `gcloud 579.0.0 --help` output (not just matched against docs) — the CLI in this environment was itself broken before this challenge was written (an old 430.0.0 install whose bundled Python shelled out to the `imp` module, removed in Python 3.12+; fixed by `brew reinstall --cask gcloud-cli`). If `debian-12` is no longer a current image family by the time you run this, list current ones with `gcloud compute images list --filter=family:debian --project=debian-cloud` and adjust `IMAGE_FAMILY`.
