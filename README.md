> **[Creta Electric India · 1.2.20](CRETA-260902.md)** · SU2IEV 260902 source snapshot, 28 December 2026. The general project documentation follows.

# gen5w-drive-log

[Creta integration notes](CRETA.md) cover the dashboard, idle export and eject workflow.

> **Made by AI agents.** The code, tests and documents in this repository were written by AI
> coding agents (Claude Code, by Anthropic). The repository's owner directed the work and tested
> it in one car, a Creta Electric (India). Use it with that in mind.

A logger for Hyundai, Kia and Genesis **Gen5W** head units running
[HMG-API](https://github.com/Open-HMG/HMG-API). It records the head unit's system log (logcat)
on a USB stick while you drive, to find out why something goes wrong: wireless Android Auto
dropping, a mod misbehaving, an app freezing.

## This is source, not a ready-made package

What is worth logging depends on the problem. A log that records everything is too big to keep
on the head unit and too long to read; a useful one records the few apps involved. So this
repository holds the shared part (writing to the stick, keeping logs safe when there's no stick,
going quiet when the car is off) and a small file that says what to record: a **flavour**.

It is meant to be read by an AI coding agent, which makes a flavour for your problem, builds it
and tells you how to install it. Open this repository with your agent and ask, for example:

> Read AGENTS.md in https://github.com/sirishant/gen5w-drive-log and make me a drive log
> flavour for my car: wireless Android Auto keeps disconnecting.

`AGENTS.md` is written for the agent. The generic flavour in `drive-log/` records only HMG-API,
crashes and app starts and stops; `examples/creta-electric/` is the full flavour this was built
for, with notes on every tag it logged and why.

There is no release here and no entry in HMG-API's mod catalogue, on purpose.

## What it does

- Logs to a USB stick that has the flavour's folder at the top level (`drive-logs` for the
  generic one). A stick without that folder is never written to. Each start gets its own
  `logN` folder; nothing is overwritten.
- With no such stick, logs to the head unit's own storage, keeping only the newest 40 MB and
  always leaving room for the car. When a stick comes, those logs move to it, each file
  checked before the head unit's copy is deleted.
- Can leave out its chattiest parts while the car is switched off.
- Only reads. It sends nothing to the car and changes no settings.

## Privacy

A head unit log can hold your phone's name and Bluetooth address, Wi-Fi names, numbers and
contacts from the phone link, and places from navigation. Look through a log before you post it
anywhere public.

## Requirements

A Gen5W head unit with HMG-API installed, a USB stick (FAT32), and an AI agent or a developer to
build a flavour (the HMG-API mod SDK, `mksh` and `python3` for the tests).

## Licence

AGPL-3.0 (`LICENSE`), as HMG-API.

## Status

The logger ran on a Creta Electric India (`SU2IEV`, head unit software 260430 and 260902) as
`drive-log-creta` 1.0 to 1.1.7, from October to December 2026. This layout (engine 2.0.0 with
flavours, the same logger split in two) has run there as `drive-log-creta` 1.2.1 since
8 December 2026. Engine 2.1.0 (a drive pulled and back within one check) and `drive-log-creta`
1.2.2 pass the off-car tests and haven't run in a car yet.
