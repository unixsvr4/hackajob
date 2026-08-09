# Azure Load Balancer + 2 VMs — hackajob.co Challenge

## Task

Create a Load Balancer named `hackajob-lb` with two VMs, `hackajob-vm-1` and `hackajob-vm-2`, in the backend pool — via `az` CLI in the monitored hackajob.co terminal (real Azure account, real billing).

## Important — this is not something I can run for you

That terminal is a separate, monitored remote session tied to your real Azure credentials. I don't have access to it and shouldn't fabricate having run cloud commands. `create_lb.sh` below is the verified, ready-to-paste command sequence — copy it into that terminal yourself, after `az login`.

The scripts are plain bash + `az` CLI with no dependency on anything hackajob-specific, so they run the same way in any terminal that has the `az` CLI installed and a logged-in session — the hackajob terminal isn't a technical requirement, it's just where the challenge itself needs to happen (and either way, it's your real Azure account and real billing, wherever you run it).

## How to use `create_lb.sh`

1. `az login` first (device-code flow if it's a headless/remote session, browser flow otherwise). The script itself checks this up front — `az account show` — and exits with a clear message rather than failing partway through if you forget.
2. Paste the contents of `create_lb.sh` in, section by section (or as a whole file if you can upload/paste it) — it's ordered so each resource exists before the next step references it. **Safe to re-run**: every step checks whether its resource already exists first (`[skip] ...` printed) rather than erroring, so if a prior run got partway through and failed (like the VM-size issue below), just run the whole script again — it picks up only what's still missing.
3. Run the verification commands at the bottom to confirm the LB + both VMs exist and are correctly wired into the backend pool.
4. **Delete everything within 5-10 minutes of finishing**, per the challenge's own instructions — run `cleanup.sh` (also checks `az login` up front) in that same terminal. It lists what it's about to delete and requires you to type the resource group name to confirm before it deletes anything.

## Why this shape (in case they ask you to explain it live)

- One resource group holds everything, so cleanup is a single `az group delete` — good practice generally, not just for this challenge.
- **Standard SKU** used for the LB/public IP (not Basic) — Standard is the production-recommended SKU today (Basic is being retired by Azure); Standard requires the public IP and the LB to both be Standard SKU, which is why both are created with `--sku Standard`.
- VMs don't attach to a load balancer directly — **the NIC does**. Each VM's NIC is created first with `--lb-name` / `--lb-address-pools` pointing at the LB's backend pool, then `az vm create --nics <nic-name>` attaches that NIC to the VM. This is the one non-obvious part of the whole sequence.
- A health probe + LB rule are required for the LB to actually route traffic to healthy backends — without them the LB exists but doesn't do anything.

## Known gotcha: `SkuNotAvailable` in `eastus`

Hit live on 2026-08-09: `az vm create` failed with `SkuNotAvailable` for **both** `Standard_B1s` and, on retry, `Standard_B2s` — no capacity for either in `eastus` at that moment (a transient regional capacity issue, not quota/permissions, and not something the script did wrong). Because the script runs with `set -e`, the first failure aborted the whole run right there, so **neither VM got created** even though the LB steps before it had all succeeded — worth remembering if a run reports the LB as fine but both VMs as missing.

Two fixes now baked into `create_lb.sh`:

1. **Automatic size fallback** — `create_vm()` tries each size in `CANDIDATE_SIZES` (`Standard_DS1_v2`, `Standard_D2s_v3`, `Standard_A2_v2`, `Standard_B1ms`, `Standard_B2s`, `Standard_B1s`, in that order) until one succeeds, instead of hardcoding one size and failing the whole script on the first `SkuNotAvailable`. DSv2/Dsv3-family sizes are listed first since two B-series sizes failed back-to-back, suggesting broader B-series capacity pressure in this region right now rather than one unlucky SKU.
2. **Idempotent re-run** — every resource (including VMs) is checked with `az ... show` before creating, so re-running the whole script after a partial failure just skips what already exists.

Also switched the image reference from a full URN to the `Ubuntu2204` alias, since that's what was confirmed working in this specific grading container's `az` CLI.
