# A check beside the others takes no job

A project's memory-heavy last check was `alone`, and so waited for its one long suite, which mostly waited itself. The gate took 109 s in place of 90.

- `beside = true` says that a check mostly waits, or manages its own parallelism. It starts at once and takes none of the round's `jobs`.
- An `alone` check waits for all that share the jobs, one still held back by its `after` among them. It does not wait for those beside.
- `after` holds between any two checks, whichever way each starts.
- A check that is both `alone` and `beside` is a fault of the file: the two contradict each other.
- More `jobs` was refused as the answer: it would let two heavy checks run together, and the `alone` one would still wait.
