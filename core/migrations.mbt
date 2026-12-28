///|
/// The store's migration steps, in order: step `n` takes it from
/// `user_version` `n - 1` to `n`, each in a transaction of its own, run as
/// the store is opened (`tide-cli help database`). Only ever appended: a
/// released step is never edited, since stores past it never run it again.
/// The runtime keeps its own tables, `changes` and `store_config`, beside
/// these.
///
/// `run` is one run as a document carries it. A check starts once at a place
/// in one millisecond: a second row of the same start is the same run.
pub let migrations : Array[String] = [
  (
    #|CREATE TABLE runs (
    #|  project TEXT NOT NULL,
    #|  run TEXT NOT NULL CHECK (json_valid(run))
    #|);
    #|CREATE UNIQUE INDEX runs_once ON runs (
    #|  project, run ->> 'check', run ->> 'place', run ->> 'at'
    #|);
  ),
]
