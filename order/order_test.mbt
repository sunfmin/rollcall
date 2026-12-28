///|
fn check(
  name : String,
  alone~ : Bool = false,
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
    no_ci: None,
    limit: 1,
    alone,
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
