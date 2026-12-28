///|
let workflow : String =
  #|on: push
  #|jobs:
  #|  # The gate.
  #|  mac:
  #|    runs-on: macos-15
  #|    steps:
  #|      - run: rollcall run --round mac
  #|
  #|  docs:
  #|    steps:
  #|      # rollcall run --round docs
  #|      - run: rollcall run --round docs-fast
  #|env:
  #|  late: 1

///|
fn round(name : String, ci : String?) -> @roll.Round {
  { name, jobs: 1, ci, must: [], lacks: {}, env: {}, }
}

///|
fn found(rounds : Array[@roll.Round]) -> Array[String] {
  @github.unrun(rounds, [workflow]).map(finding => finding.finding)
}

///|
test "a CI round is run by its job, by its whole name and not in a comment" {
  assert_eq(found([round("mac", Some("mac")), round("gate", None)]), [])
  assert_eq(found([round("docs-fast", Some("docs"))]), [])
  assert_eq(
    found([
      round("docs", Some("docs")),
      round("mac", Some("linux")),
      round("late", Some("late")),
    ]),
    [
      "the CI job `docs` never says `rollcall run --round docs`", "no workflow has the job `linux` of the round `mac`",
      "no workflow has the job `late` of the round `late`",
    ],
  )
}

///|
test "GitHub's list says of each run whether it ended, and how" {
  assert_eq(
    @github.ci_runs(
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
  assert_eq(@github.ci_runs("{}"), None)
}
