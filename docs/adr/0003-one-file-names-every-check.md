# One file names every check

A list of what CI skips, kept by hand beside the list of checks, drifted, and a folder of tests was started by nothing.

- `rollcall.toml` is the one home of a check's category, command, evidence, needs, rounds and limit. What CI leaves out is derived from it.
- There are no silent defaults. A missing fact refuses the file, and a refusal names every fault at once.
- A check in no round says why under `by-hand`, or under `by-name` when only a person starts it. In a project with CI rounds, one in local rounds alone says why under `no-ci`.
- A test file no check claims under `covers`, and `left-out` does not explain, fails `rollcall check`. So does a claim that matches no file.
- Whether a check really runs what it claims cannot be proved by reading scripts. The claim is visible, and test reports may prove it later.
- `rollcall` orders the checks of a round and does not schedule a machine. Heavy rounds are queued with `greenlight`.
