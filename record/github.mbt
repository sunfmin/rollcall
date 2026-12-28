///|
/// One run of a workflow, as GitHub lists it.
#derive(Eq, Debug)
pub(all) struct CiRun {
  id : String
  workflow : String
  /// `success`, `failure`, `cancelled` and so on once it ended; `queued` or
  /// `in_progress` before.
  state : String
  ended : Bool
}

///|
/// The fields `ci_runs` reads, as `gh run list --json` takes them.
pub let ci_fields : String = "databaseId,status,conclusion,workflowName"

///|
/// What `gh run list --json` answered; None when it is not that.
pub fn ci_runs(text : String) -> Array[CiRun]? {
  let json = @json.parse(text) catch { _ => return None }
  guard json is Array(items) else { return None }
  let runs = []
  for item in items {
    guard item
      is {
        "databaseId": Number(id, ..),
        "status": String(status),
        "conclusion": String(conclusion),
        "workflowName": String(workflow),
        ..
      } else {
      return None
    }
    let ended = status == "completed"
    runs.push({
      id: id.to_int64().to_string(),
      workflow,
      state: if ended {
        conclusion
      } else {
        status
      },
      ended,
    })
  }
  Some(runs)
}
