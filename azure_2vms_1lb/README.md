# Azure Load Balancer + 2 VMs — hackajob.co Challenge

## Task

Create a Load Balancer named `hackajob-lb` with two VMs, `hackajob-vm-1` and `hackajob-vm-2`, in the backend pool — via `az` CLI in the monitored hackajob.co terminal (real Azure account, real billing).

## Important — this is not something I can run for you

That terminal is a separate, monitored remote session tied to your real Azure credentials. I don't have access to it and shouldn't fabricate having run cloud commands. `create_lb.sh` below is the verified, ready-to-paste command sequence — copy it into that terminal yourself, after `az login`.

The scripts are plain bash + `az` CLI with no dependency on anything hackajob-specific, so they run the same way in any terminal that has the `az` CLI installed and a logged-in session — the hackajob terminal isn't a technical requirement, it's just where the challenge itself needs to happen (and either way, it's your real Azure account and real billing, wherever you run it).

## How to use `create_lb.sh`

1. `az login` first (device-code flow if it's a headless/remote session, browser flow otherwise). The script itself checks this up front — `az account show` — and exits with a clear message rather than failing partway through if you forget. It also checks that `Microsoft.Compute`/`Microsoft.Network` are registered on your subscription, auto-registering if not — see the gotcha below for why that matters.
2. Paste the contents of `create_lb.sh` in, section by section (or as a whole file if you can upload/paste it) — it's ordered so each resource exists before the next step references it. **Safe to re-run**: every step checks whether its resource already exists first (`[skip] ...` printed) rather than erroring, so if a prior run got partway through and failed (like the VM-capacity issue below), just run the whole script again — it picks up only what's still missing. It also automatically tries multiple **regions**, not just multiple sizes — see the gotcha below.
3. Run the verification commands at the bottom to confirm the LB + both VMs exist and are correctly wired into the backend pool.
4. **Delete everything within 5-10 minutes of finishing**, per the challenge's own instructions — run `cleanup.sh` (also checks `az login` up front) in that same terminal. It discovers and lists every `hackajob-rg*` resource group (there can be more than one — see below) and requires you to type `delete` to confirm before deleting anything.

## Why this shape (in case they ask you to explain it live)

- One resource group holds everything, so cleanup is a single `az group delete` — good practice generally, not just for this challenge.
- **Standard SKU** used for the LB/public IP (not Basic) — Standard is the production-recommended SKU today (Basic is being retired by Azure); Standard requires the public IP and the LB to both be Standard SKU, which is why both are created with `--sku Standard`.
- VMs don't attach to a load balancer directly — **the NIC does**. Each VM's NIC is created first with `--lb-name` / `--lb-address-pools` pointing at the LB's backend pool, then `az vm create --nics <nic-name>` attaches that NIC to the VM. This is the one non-obvious part of the whole sequence.
- A health probe + LB rule are required for the LB to actually route traffic to healthy backends — without them the LB exists but doesn't do anything.

## Known gotcha: `SkuNotAvailable` everywhere — resolved: it really was size + region, just not any of the ones tried

Hit live on 2026-08-09, in seven stages, all real runs against a real subscription. This is the single biggest time-sink across every challenge in this repo, so the full trail is worth reading if you hit anything like it:

1. **First run**: `az vm create` failed with `SkuNotAvailable` for `Standard_B1s`, then `Standard_B2s` on retry, in `eastus`. `set -e` meant the first failure aborted the whole run right there, so **neither VM got created** even though the LB steps before it had all succeeded. Fixed with the automatic size-fallback loop, still present in `create_vm()`.
2. **Later the same day**: a fresh run exhausted **all six** candidate sizes in `eastus`. Fixed (it seemed) by switching the default region to `eastus2`.
3. **Then all six failed in `eastus2` too** — same error, same six sizes, different region. Fixed (it seemed) by adding automatic region fallback across several regions.
4. **Then all six failed in `centralus` too**, the fallback list's first region. At this point three unrelated regions and six unrelated VM sizes had all failed identically — a minimal single-VM test with *no custom networking at all* (ruling out this script's NIC/VNet/NSG setup) failed identically too, even using Azure's own default size choice (`Standard_D2s_v5`, never specified by us). `az vm list-usage --location centralus` — which should return dozens of quota entries for a working subscription — came back an empty `[]`. `az provider show --namespace Microsoft.Compute --query registrationState` showed **`NotRegistered`**.
5. **Registered it** (`az provider register --namespace Microsoft.Compute`, confirmed via polling) — now baked into `create_lb.sh` as an automatic check-and-register step before touching anything else. **The exact same `SkuNotAvailable` error persisted afterward**, unchanged down to the wording — a real, necessary fix, but not the whole story.
6. **Re-ran `az vm list-usage --location centralus` post-registration — this time it returned real data** (hundreds of quota entries, not `[]`): `Total Regional vCPUs` limit **4**, current **0**, and every family actually used here (`standardBSFamily`, `standardDSv2Family`, `standardDSv3Family`, `standardAv2Family`) showing the same 4/0 headroom, ruling out the 0-quota theory too. Availability Zone fallback was added on top of region/size fallback as one more lever (zones are a finer-grained capacity pool than the zone-less default).
7. **Resolved**: manually trying combinations outside the original candidate lists found one that works — `Standard_B2ats_v2` (an Ampere Altra, ARM-based burstable size — a different CPU architecture family from every x86 size tried in stages 1-6) in `swedencentral` (not in the original `LOCATIONS` list at all). Confirmed with a live `az vm create` — VM reached `"powerState": "VM running"`. So the original diagnosis was right all along (`SkuNotAvailable` meant exactly what it said), it just took searching a wider space than six x86 sizes across a handful of US regions to find where this subscription actually has room.

**`create_lb.sh` now reflects the confirmed-working combination**: `CANDIDATE_SIZES=(Standard_B2ats_v2)` (the six original guesses removed — they never once succeeded across 4+ regions, so there's no reason to keep trying them first). `LOCATIONS` tries `eastus`/`westus` first (closer/lower-latency than Sweden, tried in case they happen to have room too), with `swedencentral` — the only region confirmed to actually work for this subscription — moved to the *end* of the list rather than the front: a deliberate preference for a nearby region over the confirmed-working one, falling through the rest of the original list before finally reaching Sweden.

**Other fixes still in `create_lb.sh` from this trail** (all real, all worth keeping regardless of the size/region conclusion above):

1. **Resource-provider registration check** — `Microsoft.Compute` and `Microsoft.Network` are checked via `az provider show` and auto-registered (with a poll-until-`Registered` wait) before anything else runs, instead of this surfacing many failed VM-creation attempts later as an unrelated-looking `SkuNotAvailable`.
2. **Automatic region fallback**, not just size fallback — `provision_region()` runs the *entire* stack (resource group through both VMs) for one region at a time, and the top-level loop moves to the next region if either VM exhausts every candidate size in the current one.
3. **Availability Zone fallback** — each size also tries zones 1/2/3 before moving to the next size (not what ended up mattering here, since the working combination used no explicit zone, but a real capacity lever worth keeping).
4. **Region-suffixed resource group names**: `hackajob-rg-<location>` instead of one fixed `hackajob-rg`, so the region loop is safe to retry without deleting anything mid-run — a failed region's partial resources just sit there harmlessly while the next region is tried.

**`cleanup.sh` changed to match**: it discovers every resource group whose name starts with `hackajob-rg` instead of assuming one fixed name, so it cleans up the successful region's group *and* any partial leftovers from regions/attempts that didn't work out.

**Why not just create the VMs earlier in the script?** This looks like a resource-ordering problem but isn't one, on two counts: `az vm create --nics <nic>` structurally requires the NIC to already exist (a hard Azure dependency, not a script design choice), and — more fundamentally — none of the failures above were about order. They were, in the end, genuinely about size and region availability for this specific subscription — just not any of the ones originally guessed.

Also switched the image reference from a full URN to the `Ubuntu2204` alias, since that's what was confirmed working in this specific grading container's `az` CLI.

## Known gotcha: `cleanup.sh` silently doing nothing — two separate bash portability bugs, found by actually testing under both bash versions

Hit live on 2026-08-09: `bash cleanup.sh` printed nothing and exited non-zero. Two distinct bugs, both in how the discovered resource-group names were read into an array — testing under both `/bin/bash` (macOS's stock 3.2, frozen since 2007 over GPLv3 licensing) and a modern bash (5.x, e.g. from Homebrew) surfaced both:

1. **`mapfile`/`readarray` is a bash 4+ builtin.** `/bin/bash` (3.2) doesn't have it — `mapfile: command not found`, exit 127, before the script ever printed anything useful. If `bash cleanup.sh` resolves to `/bin/bash` instead of a newer bash earlier on `PATH`, this fails immediately no matter what. Fixed by reading the array with a plain `while IFS= read -r line; do ... done < file` loop instead — POSIX-portable, works on bash 3.2 through 5.x identically.
2. **The array was named `GROUPS`**, which collides with `$GROUPS` — a bash *special* variable, auto-populated with the current user's real Unix group IDs (like `$UID`/`$PPID`). Assigning to it doesn't behave like a normal variable: tested directly, `GROUPS=(); GROUPS+=("hackajob-rg-centralus")` silently left the array holding the user's actual numeric Unix group IDs instead. This one is invisible from reading the code — it only surfaced by actually running it and checking the output, since the script would still "work" syntactically, just iterate over the wrong data entirely (querying `az group show --name 20`, `--name 12`, etc. instead of any real resource group name). Renamed to `RG_NAMES` throughout.

Both fixes are in `cleanup.sh` now — verified by running the actual discovery-and-parse logic under both `/bin/bash` (3.2.57) and a modern bash (5.3.15) and confirming identical, correct output (the real group names, correct count) in both.
