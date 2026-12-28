# rollcall

Calls the roll of a project's checks: which ran, where, and which did not.

One file, `rollcall.toml`, names each check, what it protects and what it needs. `rollcall` runs a check only where its needs are there, records every run, and answers for a commit what passed, failed, was not checked or never ran.

## Install

On an Apple silicon Mac or on Linux: `brew install sunfmin/tap/rollcall`. For Windows x64, take the archive of the newest [release](https://github.com/sunfmin/rollcall/releases). It is tested on macOS. Linux and Windows are built and only started once.

## Use

`rollcall --help` is the manual, and its only copy. `rollcall doctor` says whether this machine can run it.

An agent that works with the tool is sent to its help by [the skill](skills/rollcall/SKILL.md).

## Develop

One director uses `ringmaster` in one directory on `main`, runs `./gate.sh` once and pushes when it is green. Decisions are in [docs/adr](docs/adr). Track work left for later in a GitHub issue. See `tide-cli help hand-in`.
