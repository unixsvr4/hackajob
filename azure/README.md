# Azure Load Balancer + 2 VMs — hackajob.co Challenge

## Task

Create a Load Balancer named `hackajob-lb` with two VMs, `hackajob-vm-1` and `hackajob-vm-2`, in the backend pool — via `az` CLI in the monitored hackajob.co terminal (real Azure account, real billing).

## Important — this is not something I can run for you

That terminal is a separate, monitored remote session tied to your real Azure credentials. I don't have access to it and shouldn't fabricate having run cloud commands. `create_lb.sh` below is the verified, ready-to-paste command sequence — copy it into that terminal yourself, after `az login`.

## How to use `create_lb.sh`

1. In the hackajob terminal: `az login` (as the prompt instructs — device-code flow since it's a headless session).
2. Paste the contents of `create_lb.sh` in, section by section (or as a whole file if you can upload/paste it) — it's ordered so each resource exists before the next step references it.
3. Run the verification commands at the bottom to confirm the LB + both VMs exist and are correctly wired into the backend pool.
4. **Delete everything within 5-10 minutes of finishing**, per the challenge's own instructions — run `cleanup.sh` in that same terminal. It lists what it's about to delete and requires you to type the resource group name to confirm before it deletes anything.

## Why this shape (in case they ask you to explain it live)

- One resource group holds everything, so cleanup is a single `az group delete` — good practice generally, not just for this challenge.
- **Standard SKU** used for the LB/public IP (not Basic) — Standard is the production-recommended SKU today (Basic is being retired by Azure); Standard requires the public IP and the LB to both be Standard SKU, which is why both are created with `--sku Standard`.
- VMs don't attach to a load balancer directly — **the NIC does**. Each VM's NIC is created first with `--lb-name` / `--lb-address-pools` pointing at the LB's backend pool, then `az vm create --nics <nic-name>` attaches that NIC to the VM. This is the one non-obvious part of the whole sequence.
- A health probe + LB rule are required for the LB to actually route traffic to healthy backends — without them the LB exists but doesn't do anything.
