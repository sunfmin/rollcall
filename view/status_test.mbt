///|
fn check(name : String, needs~ : Array[String] = []) -> @roll.Check {
  {
    name,
    category: "Core",
    protects: "p",
    run: "true",
    evidence: ExitOnly,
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
fn project(checks : Array[@roll.Check]) -> @roll.Project {
  {
    name: "shop",
    categories: ["Core"],
    env: {},
    needs: [],
    rounds: [],
    checks,
    left_out: {},
    written: {},
  }
}

///|
/// 2026-03-01 09:00 UTC, in milliseconds.
const NINE : Int64 = 1772355600000

///|
/// A run at `north`, `minute` minutes past nine, of the files `t0`.
fn ran(
  check : String,
  outcome : @roll.Outcome,
  minute~ : Int64 = 0,
  place~ : String = "north",
  tree~ : String? = Some("t0"),
  commit~ : String = "c0",
  seconds~ : Double = 1,
  cpu~ : Double = 1,
  needs~ : Map[String, Bool] = {},
  round? : String,
  ci_run? : String,
) -> @roll.Run {
  {
    check,
    commit,
    tree,
    outcome,
    at: NINE + minute * 60000,
    seconds,
    cpu_seconds: cpu,
    busy: 0.5,
    place,
    os: "macos",
    round,
    ci_run,
    needs,
  }
}

///|
let history : Array[(String, String)] = [
  ("c0", "t0"),
  ("c1", "t1"),
  ("c2", "t2"),
  ("c3", "t3"),
]

///|
fn status(checks : Array[@roll.Check], runs : Array[@roll.Run]) -> @view.Status {
  @view.status(project(checks), runs, commit="c0", tree="t0", history~)
}

///|
/// The state of the one check `Core` after `runs`.
fn state(runs : Array[@roll.Run]) -> @rules.Kind? {
  status([check("Core")], runs).checks[0].state
}

///|
test "only runs of the same files count" {
  assert_eq(state([ran("Core", Passed)]), Some(Pass))
  // Tested before the commit was made: other commit, same files.
  assert_eq(state([ran("Core", Passed, commit="c1")]), Some(Pass))
  assert_eq(state([ran("Core", Passed, tree=Some("t1"))]), None)
  // The files changed while it ran.
  assert_eq(state([ran("Core", Passed, tree=None)]), None)
  assert_eq(state([ran("Gone", Passed)]), None)
}

///|
test "the newest run of a place counts, and a failure outweighs a pass elsewhere" {
  let failed : @roll.Outcome = Failed("exit 1")
  // Given out of order: the newer one is the pass.
  assert_eq(
    state([ran("Core", Passed, minute=5), ran("Core", failed, minute=1)]),
    Some(Pass),
  )
  assert_eq(
    state([
      ran("Core", Passed, minute=5),
      ran("Core", failed, minute=1, place="south"),
    ]),
    Some(Fail),
  )
  assert_eq(
    state([
      ran("Core", NotChecked(["half"]), minute=9),
      ran("Core", Passed, place="south"),
    ]),
    Some(Pass),
  )
}

///|
test "an older pass is shown as older and never counted" {
  let last = (runs : Array[@roll.Run]) => {
    let entry = status([check("Core")], runs).checks[0]
    assert_eq(entry.state, None)
    entry.last_passed.map(last => (last.commits_ago, last.exact, last.run.at))
  }
  let old = (minute : Int64, tree : String?, commit : String) => {
    ran("Core", Passed, minute~, tree~, commit~)
  }
  assert_eq(
    last([old(1, Some("t3"), "c3"), old(0, Some("t2"), "c9")]),
    Some((2, true, NINE)),
  )
  // Files never committed: the commit they were changed from is what is known.
  assert_eq(last([old(0, Some("x"), "c1")]), Some((1, false, NINE)))
  assert_eq(last([old(0, None, "c0")]), Some((0, false, NINE)))
  assert_eq(last([old(0, Some("x"), "elsewhere")]), None)
  assert_eq(last([ran("Core", Failed("exit 1"), tree=Some("t1"))]), None)
}

///|
fn could(entry : @view.Entry) -> Array[(String, Array[String])] {
  entry.could_run.map(place => (place.name, place.lacks))
}

///|
test "a check could run where the latest records had its needs" {
  let screen = check("Window", needs=["screen"])
  let had = (place : String, there : Bool, minute : Int64) => {
    ran("Other", Passed, place~, minute~, tree=Some("t1"), needs={
      "screen": there,
    })
  }
  let of = (runs : Array[@roll.Run]) => status([screen], runs).checks[0]
  let entry = of([had("north", true, 1), had("south", false, 1)])
  assert_eq(could(entry), [("north", [])])
  // The newest answer of a place counts.
  let entry = of([
    had("north", false, 2),
    had("north", true, 1),
    had("south", false, 1),
  ])
  assert_eq(could(entry), [])
  assert_eq(entry.nowhere, ["screen"])
  // Nobody has both.
  let both = check("Window", needs=["screen", "login"])
  let entry = status([both], [
      had("north", true, 1),
      ran("Other", Passed, place="south", needs={
        "login": true,
        "screen": false,
      }),
    ]).checks[0]
  assert_eq(could(entry), [("north", []), ("south", ["screen"])])
  assert_eq(entry.could_run[0].never_asked, ["login"])
  assert_eq(entry.nowhere, [])
}

///|
test "a need nobody was asked for is unknown, never missing" {
  let jq = check("Window", needs=["program:jq", "screen"])
  let of = (runs : Array[@roll.Run]) => status([jq], runs)
  let asked = (place : String, needs : Map[String, Bool]) => {
    ran("Other", Passed, place~, needs~)
  }
  let says = (status : @view.Status, line : String) => {
    status.words().split("\n").any(own => own.trim() == "Window  \{line}")
  }
  let unknown = "not known yet where: nobody asked for"
  // No run at all, then a place asked for one need of the two.
  assert_true(says(of([]), "\{unknown} program:jq, screen"))
  let one = of([asked("north", { "screen": true })])
  assert_true(says(one, "\{unknown} program:jq"))
  assert_eq(one.checks[0].nowhere, [])
  assert_eq(one.checks[0].never_asked, ["program:jq"])
  // One place said no, the other was never asked: neither could run it.
  let no = of([
    asked("north", { "program:jq": false, "screen": true }),
    asked("south", { "screen": true }),
  ])
  assert_true(says(no, "no machine seen has program:jq"))
  assert_eq(no.checks[0].nowhere, ["program:jq"])
  assert_eq(no.checks[0].never_asked, [])
  // Both kinds are named.
  let both = of([asked("north", { "screen": false })])
  assert_true(says(both, "no machine seen has screen"))
  assert_true(both.words().contains("\{unknown} program:jq"))
  for status in [one, no, both] {
    assert_eq(status.checks[0].could_run, [])
    assert_false(status.words().contains("could run on"))
  }
  // Somebody has each: a place is said to lack only what it answered no to.
  let split = of([
    asked("north", { "program:jq": true }),
    asked("south", { "program:jq": false, "screen": true }),
  ])
  assert_true(
    says(
      split, "could run on: north if it has screen (never asked), south once it has program:jq",
    ),
  )
}

///|
test "a place that left a check not checked is offered once it has the need" {
  let screen = check("Window", needs=["screen"])
  let skipped = ran("Window", NotChecked(["needs screen"]), needs={
    "screen": false,
  })
  let other = ran("Other", Passed, minute=1, place="south", tree=None, needs={
    "screen": true,
  })
  let of = (runs : Array[@roll.Run]) => could(status([screen], runs).checks[0])
  assert_eq(of([skipped, other]), [("south", [])])
  let now = ran("Other", Passed, minute=2, needs={ "screen": true })
  assert_eq(of([skipped, now]), [("north", [])])
  // The check left a part out itself: running it there again says the same.
  let itself = ran("Window", NotChecked(["half"]), needs={ "screen": true })
  assert_eq(of([itself]), [])
  // One that passed has no need of a place.
  assert_eq(of([ran("Window", Passed), other]), [])
}

///|
/// Five checks at two places, one of them CI's.
fn example() -> @view.Status {
  let there = { "login": true, "arm": true }
  let ci = (check : String, outcome : @roll.Outcome, minute : Int64) => {
    ran(
      check,
      outcome,
      minute~,
      place="south",
      round="mac",
      ci_run="77",
      seconds=2.25,
      needs={ "arm": false },
    )
  }
  status(
    [
      check("Cart"),
      check("Video"),
      check("Arm", needs=["arm"]),
      check("Pay", needs=["phone"]),
      check("Windows"),
      check("Search"),
      check("Slow"),
    ],
    [
      ran("Cart", Passed, needs=there, seconds=12.04),
      ran("Video", Failed("exit 1"), minute=1, seconds=3),
      ran("Search", Passed, minute=2, seconds=0.5),
      ran("Slow", Passed, minute=3, seconds=100),
      ran("Windows", Passed, tree=Some("t2"), commit="c2"),
      ci("Cart", Passed, 10),
      ci("Video", Passed, 11),
      ci("Arm", NotChecked(["needs arm"]), 12),
      ci("Search", Passed, 13),
    ],
  )
}

///|
test "the status in words" {
  inspect(
    example().words(),
    content=(
      #|shop c0, 7 checks: 3 passed, 1 failed, 1 not checked, 2 never ran
      #|
      #|failed
      #|  Video  north: exit 1 (3.0 s, 2026-03-01 09:01Z)
      #|         passed on south (CI mac), 2.3 s, 2026-03-01 09:11Z
      #|not checked
      #|  Arm  south (CI mac): needs arm
      #|       could run on: north
      #|never ran for these files
      #|  Pay      not known yet where: nobody asked for phone
      #|  Windows  could run on: north, south
      #|           last passed 2 commits ago, on north, 2026-03-01 09:00Z
      #|passed, with its seconds
      #|  north / south  Cart 12.0/2.3  Search 0.5/2.3
      #|  north alone    Slow 100.0
      #|records of these files
      #|  north  4 checks, 2026-03-01 09:00Z to 2026-03-01 09:03Z
      #|  south  4 checks, 2026-03-01 09:10Z to 2026-03-01 09:13Z, CI run 77
      #|next: rollcall run --missing
    ),
  )
}

///|
test "the four counts add up to the checks" {
  let status = example()
  assert_eq(status.counts, {
    passed: 3,
    failed: 1,
    not_checked: 1,
    never_ran: 2,
  })
  assert_eq(status.checks.length(), 7)
}

///|
test "the status in JSON" {
  let json = ToJson::to_json(
    @view.status(
      project([check("Video"), check("Arm", needs=["arm"]), check("Pay")]),
      [
        ran("Video", Failed("exit 1"), seconds=3, cpu=4),
        ran(
          "Arm",
          NotChecked(["needs arm", "half"]),
          round="mac",
          ci_run="77",
          needs={ "arm": false },
        ),
        ran("Pay", Passed, tree=Some("t1")),
      ],
      commit="c0",
      tree="t0",
      history~,
    ),
  )
  inspect(
    json.stringify(indent=1),
    content=(
      #|{
      #| "project": "shop",
      #| "commit": "c0",
      #| "tree": "t0",
      #| "changed": {
      #|  "count": 0,
      #|  "first": []
      #| },
      #| "counts": {
      #|  "checks": 3,
      #|  "passed": 0,
      #|  "failed": 1,
      #|  "not_checked": 1,
      #|  "never_ran": 1
      #| },
      #| "checks": [
      #|  {
      #|   "check": "Video",
      #|   "category": "Core",
      #|   "state": "failed",
      #|   "by_name": null,
      #|   "ran": [
      #|    {
      #|     "place": "north",
      #|     "result": "failed",
      #|     "reason": "exit 1",
      #|     "at": 1772355600000,
      #|     "seconds": 3,
      #|     "cpu_seconds": 4,
      #|     "busy": 0.5,
      #|     "round": null,
      #|     "ci_run": null
      #|    }
      #|   ],
      #|   "could_run": [],
      #|   "nowhere": [],
      #|   "never_asked": [],
      #|   "last_passed": null
      #|  },
      #|  {
      #|   "check": "Arm",
      #|   "category": "Core",
      #|   "state": "not_checked",
      #|   "by_name": null,
      #|   "ran": [
      #|    {
      #|     "place": "north",
      #|     "result": "not_checked",
      #|     "reason": "needs arm; half",
      #|     "at": 1772355600000,
      #|     "seconds": 1,
      #|     "cpu_seconds": 1,
      #|     "busy": 0.5,
      #|     "round": "mac",
      #|     "ci_run": "77"
      #|    }
      #|   ],
      #|   "could_run": [],
      #|   "nowhere": [
      #|    "arm"
      #|   ],
      #|   "never_asked": [],
      #|   "last_passed": null
      #|  },
      #|  {
      #|   "check": "Pay",
      #|   "category": "Core",
      #|   "state": "never_ran",
      #|   "by_name": null,
      #|   "ran": [],
      #|   "could_run": [
      #|    {
      #|     "place": "north",
      #|     "lacks": [],
      #|     "never_asked": []
      #|    }
      #|   ],
      #|   "nowhere": [],
      #|   "never_asked": [],
      #|   "last_passed": {
      #|    "commits_ago": 1,
      #|    "exact": true,
      #|    "commit": "c1",
      #|    "place": "north",
      #|    "at": 1772355600000
      #|   }
      #|  }
      #| ],
      #| "next": "rollcall run --missing"
      #|}
    ),
  )
}

///|
test "all passed asks for nothing more" {
  let words = status([check("Core")], [ran("Core", Passed)]).words()
  assert_false(words.contains("next:"))
  assert_false(words.contains("\nfailed"))
  assert_true(
    status([check("Core")], []).words().contains("next: rollcall run --missing"),
  )
}

///|
test "days are the calendar's, over a leap day and a new year" {
  for
    day in [
      (1772355600000L, "2026-03-01 09:00Z"),
      (1835395199000L, "2028-02-28 23:59Z"),
      (1835395200000L, "2028-02-29 00:00Z"),
      (1835481600000L, "2028-03-01 00:00Z"),
      (1798761599000L, "2026-12-31 23:59Z"),
      (1798761600000L, "2027-01-01 00:00Z"),
      (0L, "1970-01-01 00:00Z"),
    ] {
    let run = { ..ran("Core", Failed("exit 1")), at: day.0, }
    assert_true(
      status([check("Core")], [run]).words().contains("(1.0 s, \{day.1})"),
    )
  }
}

///|
test "a long line of passed checks is broken under itself" {
  let names = Array::makei(30, i => "Check\{i}")
  let words = status(
    names.map(name => check(name)),
    names.map(name => ran(name, Passed)),
  ).words()
  let lines = words.split("\n").map(line => line.to_owned()).to_array()
  assert_true(lines.all(line => line.char_length() <= 104))
  assert_true(lines[3].has_prefix("  north alone  Check0 1.0  Check1 1.0"))
  assert_true(lines[4].has_prefix("               Check"))
  for name in names {
    assert_true(words.contains("\{name} 1.0"))
  }
}

///|
test "a status says in its second line which working files differ from the commit" {
  let status = (changed : Array[String]) => {
    @view.status(
      project([check("Core")]),
      [],
      commit="c0",
      tree="new",
      history~,
      changed~,
    )
  }
  let second = (changed : Array[String]) => {
    status(changed).words().split("\n").collect()[1].to_owned()
  }
  assert_eq(second([]), "")
  assert_eq(second(["a"]), "1 working file differs from the commit: a")
  let six = ["a", "b", "c", "d", "e", "f"]
  assert_eq(
    second(six[:5].to_owned()),
    "5 working files differ from the commit: a, b, c, d, e",
  )
  assert_eq(
    second(six),
    "6 working files differ from the commit: a, b, c, d, e and 1 more",
  )
  assert_true(status(six).words().contains("next: rollcall run --missing"))
  guard ToJson::to_json(status(six)) is { "changed": changed, .. } else {
    fail("no `changed`")
  }
  assert_eq(changed, { "count": 6, "first": ["a", "b", "c", "d", "e"] })
}

///|
test "a check only a person starts is not checked with that reason, and next leads nobody to it" {
  let film = { ..check("Film"), by_name: Some("it takes the screen"), }
  let of = (runs : Array[@roll.Run]) => status([check("Core"), film], runs)
  let why = "Film  only a person starts it, by its name: it takes the screen"
  let next = (status : @view.Status) => {
    guard ToJson::to_json(status) is { "next": next, .. } else { fail("json") }
    assert_eq(status.words().contains("next: "), !(next is Null))
    next
  }
  let fresh = of([])
  assert_eq(fresh.counts, {
    passed: 0,
    failed: 0,
    not_checked: 1,
    never_ran: 1,
  })
  assert_true(
    fresh.words().contains("not checked\n  \{why}\n"),
    msg=fresh.words(),
  )
  assert_eq(next(fresh), "rollcall run --missing")
  // All others passed: there is nothing to do.
  let rest = of([ran("Core", Passed)])
  assert_true(rest.words().contains(why))
  assert_eq(next(rest), Json::null())
  guard ToJson::to_json(rest)
    is {
      "checks": [
        { "by_name": Null, .. },
        { "state": "not_checked", "by_name": "it takes the screen", .. },
      ],
      ..
    } else {
    fail("json")
  }
  // One a person started counts as any other, and its failure is his.
  let failed = of([ran("Core", Passed), ran("Film", Failed("exit 1"))])
  assert_eq(failed.checks[1].state, Some(Fail))
  assert_true(failed.words().contains("only a person starts it, by its name"))
  assert_eq(next(failed), Json::null())
  let passed = of([ran("Core", Passed), ran("Film", Passed)])
  assert_eq(passed.counts.passed, 2)
  assert_false(passed.words().contains("only a person"))
}
