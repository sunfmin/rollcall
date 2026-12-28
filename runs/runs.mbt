///|
/// Keeps `document`'s runs, each reason made one short line, and answers how
/// many the store did not hold yet. A run it holds is left as it is, so
/// keeping a document twice changes nothing.
pub fn keep(
  store : @db.Store,
  document : @record.Document,
) -> Int32 raise @db.StoreError {
  let { project, runs, } = document
  store.write(dry_run=false, tx => {
    let mut kept = 0
    for run in runs {
      let run = @record.clean(run)
      let json = @record.run_json(run)
      let new = tx.query(
        "INSERT INTO runs (project, run) VALUES (?, ?) ON CONFLICT DO NOTHING RETURNING 1",
        [Text(project), Text(json.stringify())],
      )
      if !new.is_empty() {
        kept += 1
        tx.change(
          kind="run",
          id="\{project}/\{run.check}/\{run.place}/\{run.at}",
          from=None,
          to=Some(json),
        )
      }
    }
    kept
  }).0
}

///|
/// Every run of `project` the store holds, oldest first.
pub fn known(
  store : @db.Store,
  project : String,
) -> Array[@roll.Run] raise @db.StoreError {
  store.read(tx => {
    tx
    .query(
      "SELECT run FROM runs WHERE project = ? ORDER BY run ->> 'at', rowid",
      [Text(project)],
    )
    .map(row => {
      let text = row.text(0)
      guard @record.run_of(text) is Some(run) else {
        fail("a run of `\{project}` cannot be read: \{text}")
      }
      run
    })
  })
}
