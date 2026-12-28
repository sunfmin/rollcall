///|
fn check(name : String, needs~ : Array[String] = []) -> @roll.Check {
  {
    name,
    category: "Core",
    protects: "p",
    run: "true",
    evidence: Lines(["PASS \{name}"]),
    needs,
    rounds: ["gate"],
    by_hand: None,
    by_name: None,
    no_ci: None,
    limit: 60,
    alone: false,
    beside: false,
    after: [],
    covers: [],
  }
}

///|
fn exited(code : Int32, lines : Array[String]) -> @verdict.Did {
  Exited(code~, lines~)
}

///|
test "exit 0 with its evidence once is a pass" {
  let core = check("Core")
  assert_eq(
    @verdict.outcome(core, {}, exited(0, ["PASS Core", "a PASS Core b"])),
    Passed,
  )
  assert_eq(
    @verdict.outcome({ ..core, evidence: ExitOnly, }, {}, exited(0, [])),
    Passed,
  )
}

///|
test "a failure says each thing that was wrong" {
  let core = check("Core")
  let of = (did : @verdict.Did) => @verdict.outcome(core, {}, did)
  assert_eq(of(exited(2, [])), Failed("exit 2, no line \"PASS Core\""))
  assert_eq(of(exited(2, ["PASS Core"])), Failed("exit 2"))
  assert_eq(of(exited(0, [])), Failed("no line \"PASS Core\""))
  assert_eq(
    of(exited(0, ["PASS Core", "PASS Core"])),
    Failed("line \"PASS Core\" 2 times"),
  )
  assert_eq(
    of(exited(75, ["PASS Core"])),
    Failed("exit 75 without a line NOT CHECKED: <reason>"),
  )
  assert_eq(
    of(PastLimit(leaves=["cc", "ld"], prompts=[])),
    Failed("past its limit of 60 s, in cc, ld"),
  )
  // What a person was asked comes first: a reason is cut at its end.
  assert_eq(
    of(
      PastLimit(leaves=["cc"], prompts=[
        "Camera for Lantern", "Removable Volumes for sh",
      ]),
    ),
    Failed(
      "past its limit of 60 s; macOS was asking a person for Camera for Lantern, Removable Volumes for sh; in cc",
    ),
  )
  assert_eq(
    of(PastLimit(leaves=[], prompts=["Camera for Lantern"])),
    Failed(
      "past its limit of 60 s; macOS was asking a person for Camera for Lantern",
    ),
  )
  assert_eq(
    of(PastLimit(leaves=[], prompts=[])),
    Failed("past its limit of 60 s"),
  )
  assert_eq(of(NotStarted), Failed("it never started"))
}

///|
test "a line NOT CHECKED outweighs exit 0 and all its evidence, never a failure" {
  let core = check("Core")
  let lines = ["PASS Core", "NOT CHECKED: no network", "  NOT CHECKED:"]
  let reasons : @roll.Outcome = NotChecked([
    "no network", "the check gave no reason",
  ])
  assert_eq(@verdict.outcome(core, {}, exited(0, lines)), reasons)
  assert_eq(
    @verdict.outcome(core, {}, exited(75, lines[1:].to_owned())),
    reasons,
  )
  assert_eq(@verdict.outcome(core, {}, exited(1, lines)), Failed("exit 1"))
  assert_eq(
    @verdict.outcome(core, {}, exited(0, lines[1:].to_owned())),
    Failed("no line \"PASS Core\""),
  )
}

///|
test "a need missing or never asked is every reason not to start" {
  let core = check("Core", needs=["login", "screen", "program:jq"])
  assert_eq(@verdict.missing(core, { "login": false, "program:jq": true }), [
    "login", "screen",
  ])
  assert_eq(
    @verdict.outcome(
      core,
      { "login": false, "program:jq": true },
      exited(0, ["PASS Core"]),
    ),
    NotChecked(["needs login", "needs screen"]),
  )
}

///|
test "a reason is one line of at most 200 characters" {
  let long = "x".repeat(300)
  guard @verdict.outcome(
      check("Core"),
      {},
      exited(75, ["NOT CHECKED: a\tb\{long}"]),
    )
    is NotChecked([reason]) else {
    fail("not checked")
  }
  assert_eq(reason.char_length(), 200)
  assert_true(reason.has_prefix("a bxx"))
  assert_true(reason.has_suffix("x…"))
}

///|
test "nothing not checked is ever passed" {
  // Every mix of a need there or not, an exit, a NOT CHECKED line and the
  // evidence printed 0, 1 or 2 times.
  let core = check("Core", needs=["login"])
  let mut passes = 0
  for login in [true, false] {
    for code in [0, 1, 75] {
      for marked in [true, false] {
        for times in 0..<3 {
          let lines = Array::make(times, "PASS Core")
          if marked {
            lines.push("NOT CHECKED: half of it")
          }
          let got = @verdict.outcome(
            core,
            { "login": login },
            exited(code, lines),
          )
          if got == Passed {
            passes += 1
            assert_true(login && code == 0 && !marked && times == 1)
          }
          if !login {
            assert_eq(got, NotChecked(["needs login"]))
          }
        }
      }
    }
  }
  assert_eq(passes, 1)
}
