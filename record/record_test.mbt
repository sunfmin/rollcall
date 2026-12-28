///|
let ran : @roll.Run = {
  check: "Lint",
  commit: "c1",
  tree: Some("t1"),
  outcome: Passed,
  at: 1700000000123L,
  seconds: 1.25,
  cpu_seconds: 0.5,
  busy: 0.1,
  place: "desk",
  os: "macOS 15.1",
  round: Some("gate"),
  ci_run: None,
  needs: { "login": true },
}

///|
let runs : Array[@roll.Run] = [
  ran,
  {
    ..ran,
    tree: None,
    outcome: Failed("exit 1"),
    round: None,
    ci_run: Some("7"),
    needs: {},
  },
  { ..ran, outcome: NotChecked(["needs login", "needs screen"]), },
]

///|
fn faults(text : String) -> Array[(@wire.Refusal, String)] raise {
  match @record.read(text) {
    Ok(_) => fail("read: \{text}")
    Err(faults) => faults.map(fault => (fault.code, fault.message))
  }
}

///|
test "a document of runs reads back as it was written" {
  let written = @record.write({ project: "demo", runs, })
  assert_eq(@record.read(written.stringify()), Ok({ project: "demo", runs, }))
  guard written is { "kind": String(kind), "version": Number(version, ..), .. } else {
    fail(written.stringify())
  }
  assert_eq((kind, version), ("rollcall.runs", 1))
}

///|
test "a bad document is refused with every fault at once" {
  let one = @record.run_json(ran)
  let edited = (key : String, value : Json) => {
    guard one is Object(fields) else { return one }
    let fields = fields.copy()
    fields[key] = value
    Json::object(fields)
  }
  let document : Json = {
    "kind": "rollcall.runs",
    "version": 1,
    "project": "",
    "extra": 1,
    "runs": [
      edited("result", "fine"),
      edited("seconds", -1),
      edited("at", 1.5),
      edited("needs", { "login": "yes" }),
      edited("colour", "red"),
      edited("reasons", ["left over"]),
      "no run",
    ],
  }
  assert_eq(faults(document.stringify()), [
    (UnknownField, "the document has a field `extra`"),
    (BadInput, "`project` of the document is not a name"),
    (BadInput, "`result` of run 1 is not `passed`, `failed` or `not_checked`"),
    (BadInput, "`seconds` of run 2 is not a number from 0"),
    (BadInput, "`at` of run 3 is not whole milliseconds"),
    (BadInput, "`needs` of run 4 does not say true or false for each need"),
    (UnknownField, "run 5 has a field `colour`"),
    (BadInput, "`reasons` of run 6 do not fit its result"),
    (BadInput, "run 7 is not an object"),
  ])
}

///|
test "another kind, another version and no JSON are each refused as such" {
  assert_eq(faults("{\"kind\": \"other.runs\", \"version\": 1}"), [
    (UnknownKind, "the document's kind is not `rollcall.runs`"),
  ])
  assert_eq(faults("{\"kind\": \"rollcall.runs\", \"version\": 2}"), [
    (UnknownVersion, "the document is of version 2, and this binary knows 1"),
  ])
  assert_eq(faults("nothing")[0].0, BadInput)
}

///|
test "a reason is one line of at most 200 characters, cut when written and refused when read" {
  assert_eq(@record.reason_line("a\u{1b}[31m red\n\tline "), "a [31m red line")
  let long = String::make(250, '長')
  let cut = @record.reason_line(long)
  assert_eq(cut, String::make(199, '長') + "…")
  assert_eq(@record.reason_line(cut), cut)
  let kept = @record.clean({ ..ran, outcome: NotChecked([long, "two\nlines"]), })
  assert_eq(kept.outcome, NotChecked([cut, "two lines"]))
  let bad = { ..ran, outcome: @roll.Outcome::Failed("two\nlines"), }
  assert_eq(
    faults(@record.write({ project: "demo", runs: [bad], }).stringify()),
    [(BadInput, "a reason of run 1 is not one line of at most 200 characters")],
  )
}

///|
test "GitHub's list says of each run whether it ended, and how" {
  assert_eq(
    @record.ci_runs(
      (
        #|[{"databaseId": 52000000001, "status": "completed", "conclusion": "success", "workflowName": "CI"},
        #| {"databaseId": 2, "status": "completed", "conclusion": "cancelled", "workflowName": "CI"},
        #| {"databaseId": 3, "status": "queued", "conclusion": "", "workflowName": "Docs"}]
      ),
    ),
    Some([
      { id: "52000000001", workflow: "CI", state: "success", ended: true, },
      { id: "2", workflow: "CI", state: "cancelled", ended: true, },
      { id: "3", workflow: "Docs", state: "queued", ended: false, },
    ]),
  )
  assert_eq(@record.ci_runs("{}"), None)
}
