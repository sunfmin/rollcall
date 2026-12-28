///|
fn run(
  name : String,
  outcome : @roll.Outcome,
  needs~ : Map[String, Bool] = {},
) -> @roll.Run {
  {
    check: name,
    commit: "c1",
    tree: Some("t1"),
    outcome,
    at: 0,
    seconds: 1,
    cpu_seconds: 1,
    busy: 0,
    place: "north",
    os: "macos",
    round: Some("gate"),
    ci_run: None,
    needs,
  }
}

///|
fn round(
  ci? : String,
  must~ : Array[String] = [],
  lacks~ : Map[String, String] = {},
) -> @roll.Round {
  { name: "gate", jobs: 1, ci, must, lacks, env: {}, }
}

///|
let no_screen : @roll.Run = run("Window", NotChecked(["needs screen"]), needs={
  "login": true,
  "screen": false,
})

///|
test "a local round stays green and names each check not checked" {
  let checks = [check("Core"), check("Window")]
  let ending = @verdict.ending(
    checks,
    [run("Core", Passed), no_screen],
    Some(round()),
  )
  assert_eq(ending.result, Green)
  assert_eq(ending.lines, [
    "Window not checked: needs screen", "gate: green, 1 passed, 1 not checked",
  ])
}

///|
test "a need under must fails a local round" {
  let ending = @verdict.ending(
    [check("Window")],
    [no_screen],
    Some(round(must=["screen"])),
  )
  assert_eq(ending.result, Red)
  assert_eq(ending.lines, [
    "Window not checked: needs screen. This round must have screen", "gate: red, 1 not checked",
  ])
}

///|
test "a CI round fails on a check not checked unless lacks names it" {
  let checks = [check("Window")]
  let of = (run : @roll.Run, lacks : Map[String, String]) => {
    @verdict.ending(checks, [run], Some(round(ci="mac", lacks~)))
  }
  let red = of(no_screen, {})
  assert_eq(red.result, Red)
  assert_eq(
    red.lines[0],
    "Window not checked: needs screen. lacks names neither the check nor each need",
  )
  let green = of(no_screen, { "screen": "the runner is virtual" })
  assert_eq(green.result, Green)
  assert_eq(
    green.lines[0],
    "Window not checked: needs screen. Known: the runner is virtual",
  )
  assert_eq(of(no_screen, { "Window": "too slow there" }).result, Green)
  // One need of two is named: the other one is news.
  let both = run("Window", NotChecked(["needs login", "needs screen"]), needs={
    "login": false,
    "screen": false,
  })
  assert_eq(of(both, { "screen": "the runner is virtual" }).result, Red)
  // The check said so itself: only its own name excuses it.
  let itself = run("Window", NotChecked(["half"]), needs={ "screen": true })
  assert_eq(of(itself, { "screen": "the runner is virtual" }).result, Red)
  assert_eq(of(itself, { "Window": "half is enough" }).result, Green)
}

///|
test "a failure, or a check that never ran, fails any round" {
  let checks = [check("Core"), check("Window")]
  let failed = @verdict.ending(
    checks,
    [run("Core", Failed("exit 1")), run("Window", Passed)],
    Some(round(ci="mac", lacks={ "Core": "x" })),
  )
  assert_eq(failed.result, Red)
  assert_eq(failed.lines, [
    "Core failed: exit 1", "gate: red, 1 passed, 1 failed",
  ])
  let absent = @verdict.ending(checks, [run("Core", Passed)], Some(round()))
  assert_eq(absent.result, Red)
  assert_eq(absent.lines, [
    "Window never ran", "gate: red, 1 passed, 1 never ran",
  ])
}

///|
test "checks asked for outside a round are green only when all are checked" {
  let checks = [check("Window")]
  let ending = @verdict.ending(checks, [no_screen], None)
  assert_eq(ending.result, NotAllChecked)
  assert_eq(ending.lines, [
    "Window not checked: needs screen", "not all checked, 1 not checked",
  ])
  assert_eq(
    @verdict.ending(checks, [run("Window", Passed)], None).result,
    Green,
  )
  assert_eq(
    @verdict.ending(checks, [run("Window", Failed("exit 1"))], None).result,
    Red,
  )
}

///|
test "a check only a person starts is named with its reason and holds nothing back" {
  let film = { ..check("Film"), by_name: Some("it takes\nthe screen"), }
  let of = (checks : Array[@roll.Check], runs : Array[@roll.Run]) => {
    @verdict.ending(checks, runs, None, unasked=[film])
  }
  let ending = of([check("Core")], [run("Core", Passed)])
  assert_eq(ending.result, Green)
  assert_eq(ending.lines, [
    "Film not checked: only a person starts it, by its name: it takes the screen",
    "green, 1 passed, 1 not checked",
  ])
  assert_eq(of([], []).result, Green)
  assert_eq(of([check("Window")], [no_screen]).result, NotAllChecked)
  assert_eq(of([check("Core")], [run("Core", Failed("exit 1"))]).result, Red)
}
