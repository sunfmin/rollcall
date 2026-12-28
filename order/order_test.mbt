///|
fn check(
  name : String,
  alone~ : Bool = false,
  beside~ : Bool = false,
  after~ : Array[String] = [],
) -> @roll.Check {
  {
    name,
    category: "Core",
    protects: "it",
    run: "true",
    evidence: ExitOnly,
    needs: [],
    rounds: [],
    by_hand: None,
    by_name: None,
    no_ci: None,
    limit: 1,
    alone,
    beside,
    after,
    covers: [],
  }
}

///|
/// The batches `jobs` at once make of `checks`, each ending together.
fn batches(checks : Array[@roll.Check], jobs : Int32) -> Array[Array[String]] {
  let mut pending = checks
  let batches = []
  while !pending.is_empty() {
    let running = []
    while @order.next(pending, running, jobs) is Some(check) {
      running.push(check)
      pending = pending.filter(other => other.name != check.name)
    }
    if running.is_empty() {
      batches.push(["stuck"])
      break
    }
    batches.push(running.map(check => check.name))
  }
  batches
}

///|
test "checks start in the file's order, jobs at once, after those they name, the alone ones last" {
  let checks = [
    check("Speed", alone=true),
    check("Units"),
    check("Pack", after=["Build", "Elsewhere"]),
    check("Build"),
    check("Heat", alone=true),
    check("Report", after=["Speed"]),
  ]
  assert_eq(batches(checks, 2), [
    ["Units", "Build"],
    ["Pack"],
    ["Speed"],
    ["Report"],
    ["Heat"],
  ])
  assert_eq(batches([check("Units"), check("Build")], 1), [["Units"], ["Build"]])
}

///|
test "a check beside the others starts at once, takes no job, and no alone one waits for it" {
  let long = check("Long", beside=true)
  let units = check("Units")
  let speed = check("Speed", alone=true)
  let next = (pending : Array[@roll.Check], running : Array[@roll.Check]) => {
    @order.next(pending, running, 1).map(check => check.name)
  }
  // It joins a job, an `alone` check too, and leaves the job free.
  assert_eq(next([speed, long], [units]), Some("Long"))
  assert_eq(next([long], [speed]), Some("Long"))
  assert_eq(next([speed, units], [long]), Some("Units"))
  // The `alone` one waits for the job, not for the one beside.
  assert_eq(next([speed], [long, units]), None)
  assert_eq(next([speed], [long]), Some("Speed"))
  // While it runs no other job starts, however many are free.
  assert_eq(@order.next([units], [speed], 4).map(check => check.name), None)
}

///|
test "after holds between a check beside the others and any other" {
  let long = check("Long", beside=true)
  let report = check("Report", after=["Long"])
  let speed = check("Speed", alone=true)
  let next = (pending : Array[@roll.Check], running : Array[@roll.Check]) => {
    @order.next(pending, running, 4).map(check => check.name)
  }
  assert_eq(
    next([check("Late", beside=true, after=["Units"])], [check("Units")]),
    None,
  )
  assert_eq(next([report], [long]), None)
  assert_eq(next([check("Heat", alone=true, after=["Long"])], [long]), None)
  // One that shares the jobs is waited for by the `alone` one, though it
  // cannot start yet itself; unless it waits for an `alone` one in turn.
  assert_eq(next([report, speed], [long]), None)
  assert_eq(next([report, speed], []), Some("Report"))
  assert_eq(
    next(
      [
        check("Sum", after=["Last"]),
        check("Last", beside=true, after=["Speed"]),
        speed,
      ],
      [],
    ),
    Some("Speed"),
  )
}
