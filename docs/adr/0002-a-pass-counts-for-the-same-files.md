# A pass counts for the same files

The question asked most is what ran for this commit, and on which machine.

- Each machine keeps every run in a SQLite store of its own. A run holds the check, commit, tree, result, reasons, when it started, its seconds and CPU seconds, how busy the machine was, the place, and which needs were there. It holds no output, environment or path.
- A pass counts for a commit when git's hash of the tested files, uncommitted and untracked ones included, equals the commit's tree. Making that hash changes nothing in the repository.
- A run during which the files changed counts for no commit, and names them.
- Files a check writes, such as a table with the time in it, are declared under `[written]`, each with why its content is no input. They are left out of the hash on both sides, by the `rollcall.toml` those same files hold.
- An older pass is shown as older and never counted. "The files this check reads" is not a rule: one forgotten path would make a false pass. `[written]` is its opposite: narrow and visible, and a path forgotten there costs a run and makes no false pass.
- For one tree the newest run of each place counts. Across places a failure outweighs a pass, and a pass outweighs not checked.
- CI's runs travel as an artifact of its job, and another machine's by `export` and `import`. A git ref was refused: it needs a token that can write.
- GitHub masks secrets in logs and not in artifacts, so a reason must hold none.
- Times of two places are never compared, and only passes count for times.
