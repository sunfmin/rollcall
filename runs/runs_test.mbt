///|
fn run(check : String, at : Int64) -> @roll.Run {
  {
    check,
    commit: "c1",
    tree: Some("t1"),
    outcome: Failed("exit 1,\nand more"),
    at,
    seconds: 1.5,
    cpu_seconds: 1,
    busy: 0.2,
    place: "desk",
    os: "macOS 15.1",
    round: None,
    ci_run: None,
    needs: { "login": false },
  }
}

///|
async test "every run is kept, one row for each start, and keeping it again changes nothing" {
  @scratch.with_dir("runs", async fn(root) {
    let store = @db.open("\{root}/rollcall.db", migrations=@core.migrations)
    defer store.close()
    let document : @record.Document = {
      project: "demo",
      runs: [run("Lint", 20), run("Units", 10), run("Lint", 10)],
    }
    assert_eq(@runs.keep(store, document), 3)
    let (changes, cursor) = store.changes(None)
    assert_eq(changes.length(), 3)
    assert_eq(@runs.keep(store, document), 0)
    assert_eq(store.changes(None).1, cursor)
    let kept = @runs.known(store, "demo")
    assert_eq(kept.map(run => (run.check, run.at)), [
      ("Units", 10),
      ("Lint", 10),
      ("Lint", 20),
    ])
    assert_eq(kept[0], @record.clean(run("Units", 10)))
    // The same check elsewhere is another run, and so is another project's.
    let elsewhere = { ..run("Lint", 20), place: "attic", }
    assert_eq(@runs.keep(store, { project: "demo", runs: [elsewhere], }), 1)
    assert_eq(
      @runs.keep(store, { project: "other", runs: [run("Lint", 20)], }),
      1,
    )
    assert_eq(@runs.known(store, "other").length(), 1)
  })
}
