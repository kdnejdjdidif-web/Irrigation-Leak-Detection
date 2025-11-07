# Irrigation-Leak-Detection

Leak detection using flow variance and pressure sensors with maintenance bounties.

This repository contains a Clarinet project with two standalone Clarity smart contracts that support a simple leak-detection and maintenance-bounty workflow for irrigation systems:

- anomaly-bounties.clar — Crowd-create and resolve leak-fix bounties; fund bounties in STX; appoint fixers; mark work complete; withdraw payouts and refunds. No cross-contract calls.
- savings-sharing.clar — Record baseline water usage, log measured usage after fixes, compute savings, and distribute share-of-savings STX payouts among contributors. No cross-contract calls.

Both contracts are intentionally independent (no cross-contract calls, no trait usage) and can be deployed separately.

## Project structure

- contracts/
  - anomaly-bounties.clar — Bounty marketplace for leak fixes
  - savings-sharing.clar — Share-of-savings accounting and payouts
- settings/ — Clarinet network configuration
- tests/ — Test scaffolding (you can add vitest tests)
- Clarinet.toml — Clarinet project configuration
- package.json — JavaScript tooling config scaffold (installed by Clarinet)

## Branching model

- main — Contains only the Clarinet project initialization files and this README.
- development — Contains the contracts and development work. Pull Requests will target main.

## High-level design

### anomaly-bounties
Core ideas:
- Anyone can open a bounty for a suspected leak location, staking STX as a reward.
- Bounties have an owner, optional appointed fixer, and a status (open, assigned, completed, canceled).
- Owners can appoint a fixer or unassign; fixers can submit completion; owners finalize and trigger payout.
- If canceled before assignment, owners can reclaim funds.
- All funds are kept in-contract; withdrawals use native stx-transfer? with checks.

Data tracked:
- bounties: id => { owner, title, description, location, stx-amount, status, fixer, created-at, updated-at }
- balances: principal => pending STX they can withdraw
- simple counters and events for transparency

### savings-sharing
Core ideas:
- Register a site with a declared baseline consumption (e.g., liters per day) and a share schedule.
- Log actual measured consumption after fixes; computed savings are attributed to contributors.
- Contributors accrue shares of savings in-contract and can withdraw STX when funded.
- Owner or manager can fund the pool with STX.

Data tracked:
- sites: id => { owner, baseline, description, active }
- readings: id => site => { timestamp, usage }
- shares: site => contributor => basis points allocation
- balances: principal => pending STX withdrawals

Note: This contract does not pull data from other contracts; it only records inputs and applies deterministic formulas. No traits, no cross-contract calls.

## Workflows

### Create and fund a leak-fix bounty
1) Call open-bounty with a title, location, and description; attach STX via tx-sender.
2) Optionally assign a fixer.
3) Fixer completes work and submits a completion proof (URI or hash).
4) Owner finalizes; the reward is moved to fixer’s withdrawable balance.
5) Fixer calls withdraw to receive STX.

### Log savings and distribute
1) Register a site and set baseline usage (e.g., daily average before fixes).
2) Define contributors (addresses) and their shares (basis points totaling 10_000).
3) Log measured usage; the difference from baseline is the saving; when pool is funded, shares accrue.
4) Contributors call withdraw to receive their STX.

## Run locally

- Check syntax:
  clarinet check

- Create new contracts (already done in development branch):
  clarinet contract new anomaly-bounties
  clarinet contract new savings-sharing

## Security notes

- No external calls or traits are used; only native stx-transfer? for payouts.
- Administrative functions are limited to the bounty owner or site owner.
- Inputs are validated via asserts and bounds checks.

## License

MIT
