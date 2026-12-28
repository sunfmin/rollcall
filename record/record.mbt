///|
/// The document's kind and version: the version is raised when a field is
/// renamed, removed or changes meaning.
let kind : String = "rollcall.runs"

///|
let version : Int32 = 1

///|
/// The most characters of a reason. One home: the writer cuts to it, the
/// reader refuses past it.
pub const REASON_LIMIT : Int32 = 200

///|
/// The runs of one project, as `export` writes and `import` reads them.
#derive(Eq, Debug)
pub(all) struct Document {
  project : String
  runs : Array[@roll.Run]
}

///|
/// `text` as a reason: one line, no control character, cut at the limit.
pub fn reason_line(text : String) -> String {
  let words = StringBuilder()
  for char in text {
    words.write_char(if char < ' ' || char == '\u{7f}' { ' ' } else { char })
  }
  let line = words
    .to_string()
    .split(" ")
    .filter(word => word != "")
    .collect()
    .join(" ")
  let chars = line.to_array()
  if chars.length() <= REASON_LIMIT {
    line
  } else {
    String::from_array(chars[:REASON_LIMIT - 1]) + "…"
  }
}

///|
/// `run` with each reason one short line, as every store and document holds
/// it.
pub fn clean(run : @roll.Run) -> @roll.Run {
  let outcome : @roll.Outcome = match run.outcome {
    Passed => Passed
    Failed(why) => Failed(reason_line(why))
    NotChecked(why) => NotChecked(why.map(reason_line))
  }
  { ..run, outcome, }
}

///|
/// A run as JSON, the one shape of it in the store and in a document.
pub fn run_json(run : @roll.Run) -> Json {
  let (result, reasons) = match run.outcome {
    Passed => ("passed", [])
    Failed(why) => ("failed", [why])
    NotChecked(why) => ("not_checked", why)
  }
  {
    "check": Json::string(run.check),
    "commit": Json::string(run.commit),
    "tree": @help.nullable(run.tree),
    "result": Json::string(result),
    "reasons": ToJson::to_json(reasons),
    "at": Json::number(run.at.to_double()),
    "seconds": Json::number(run.seconds),
    "cpu_seconds": Json::number(run.cpu_seconds),
    "busy": Json::number(run.busy),
    "place": Json::string(run.place),
    "os": Json::string(run.os),
    "round": @help.nullable(run.round),
    "ci_run": @help.nullable(run.ci_run),
    "needs": Json::object(run.needs.map((_, had) => Json::boolean(had))),
  }
}

///|
pub fn write(document : Document) -> Json {
  {
    "kind": Json::string(kind),
    "version": Json::number(version.to_double()),
    "project": Json::string(document.project),
    "runs": Json::array(document.runs.map(run_json)),
  }
}

///|
/// The fields of one object, its faults gathered as they are read.
priv struct Reader {
  fields : Map[String, Json]
  of : String
  faults : Array[@wire.Fault]
}

///|
fn Reader::fault(self : Reader, message : String) -> Unit {
  self.faults.push({
    code: BadInput,
    message,
    fix: "give `import` what `rollcall export` wrote, unchanged",
  })
}

///|
/// The name under `key`; an empty one is a fault.
fn Reader::name(self : Reader, key : String) -> String {
  match self.fields.get(key) {
    Some(String(text)) if text != "" => text
    _ => {
      self.fault("`\{key}` of \{self.of} is not a name")
      ""
    }
  }
}

///|
/// The name under `key`, or None for `null`.
fn Reader::optional(self : Reader, key : String) -> String? {
  match self.fields.get(key) {
    Some(Null) => None
    _ => Some(self.name(key))
  }
}

///|
fn Reader::number(self : Reader, key : String) -> Double {
  match self.fields.get(key) {
    Some(Number(number, ..)) if number >= 0 => number
    _ => {
      self.fault("`\{key}` of \{self.of} is not a number from 0")
      0
    }
  }
}

///|
/// Names each field not in `known`.
fn Reader::only(self : Reader, known : Array[String]) -> Unit {
  for key in self.fields.keys() {
    if !known.contains(key) {
      self.faults.push({
        code: UnknownField,
        message: "\{self.of} has a field `\{key}`",
        fix: "upgrade `rollcall` here if a newer one wrote it",
      })
    }
  }
}

///|
fn Reader::outcome(self : Reader) -> @roll.Outcome {
  let reasons = match self.fields.get("reasons") {
    Some(Array(items)) if items.iter().all(item => item is String(_)) =>
      items.filter_map(item => {
        if item is String(text) {
          Some(text)
        } else {
          None
        }
      })
    _ => {
      self.fault("`reasons` of \{self.of} are not a list of lines")
      return Passed
    }
  }
  if reasons.iter().any(reason => reason_line(reason) != reason) {
    self.fault(
      "a reason of \{self.of} is not one line of at most \{REASON_LIMIT} characters",
    )
  }
  match (self.fields.get("result"), reasons) {
    (Some(String("passed")), []) => Passed
    (Some(String("failed")), [why]) => Failed(why)
    (Some(String("not_checked")), [_, ..]) => NotChecked(reasons)
    (Some(String("passed" | "failed" | "not_checked")), _) => {
      self.fault("`reasons` of \{self.of} do not fit its result")
      Passed
    }
    _ => {
      self.fault(
        "`result` of \{self.of} is not `passed`, `failed` or `not_checked`",
      )
      Passed
    }
  }
}

///|
fn Reader::needs(self : Reader) -> Map[String, Bool] {
  let needs : Map[String, Bool] = Map([])
  if self.fields.get("needs") is Some(Object(fields)) &&
    fields.values().all(had => had is (True | False)) {
    for word, had in fields {
      needs[word] = had is True
    }
  } else {
    self.fault("`needs` of \{self.of} does not say true or false for each need")
  }
  needs
}

///|
/// The run `json` holds, each fault of it added to `faults`; the run is not
/// to be used when any was.
fn run_from(
  json : Json,
  of : String,
  faults : Array[@wire.Fault],
) -> @roll.Run? {
  let reader = { fields: Map([]), of, faults, }
  guard json is Object(fields) else {
    reader.fault("\{of} is not an object")
    return None
  }
  let reader = { ..reader, fields, }
  reader.only([
    "check", "commit", "tree", "result", "reasons", "at", "seconds", "cpu_seconds",
    "busy", "place", "os", "round", "ci_run", "needs",
  ])
  let at = match fields.get("at") {
    Some(Number(at, ..)) if at >= 0 && at < 9007199254740992 && at.floor() == at =>
      at.to_int64()
    _ => {
      reader.fault("`at` of \{of} is not whole milliseconds")
      0
    }
  }
  Some({
    check: reader.name("check"),
    commit: reader.name("commit"),
    tree: reader.optional("tree"),
    outcome: reader.outcome(),
    at,
    seconds: reader.number("seconds"),
    cpu_seconds: reader.number("cpu_seconds"),
    busy: reader.number("busy"),
    place: reader.name("place"),
    os: reader.name("os"),
    round: reader.optional("round"),
    ci_run: reader.optional("ci_run"),
    needs: reader.needs(),
  })
}

///|
/// A run as the store holds it: what `run_json` wrote.
pub fn run_of(text : String) -> @roll.Run? {
  let faults = []
  let json = @json.parse(text) catch { _ => return None }
  let run = run_from(json, "the run", faults)
  if faults.is_empty() {
    run
  } else {
    None
  }
}

///|
/// Reads a document whole, or names every fault of it at once.
pub fn read(text : String) -> Result[Document, Array[@wire.Fault]] {
  let faults : Array[@wire.Fault] = []
  let reader = { fields: Map([]), of: "the document", faults, }
  let json = @json.parse(text) catch {
    error => {
      reader.fault(
        "the document is not JSON: \{reason_line(error.to_string())}",
      )
      return Err(faults)
    }
  }
  guard json is Object(fields) else {
    reader.fault("the document is not an object")
    return Err(faults)
  }
  let reader = { ..reader, fields, }
  // Past another kind or version nothing more can be known.
  guard fields.get("kind") is Some(String(found)) && found == kind else {
    faults.push({
      code: UnknownKind,
      message: "the document's kind is not `\{kind}`",
      fix: "give `import` what `rollcall export` wrote",
    })
    return Err(faults)
  }
  guard fields.get("version") is Some(Number(found, ..)) &&
    found == version.to_double() else {
    let found = fields.get("version").unwrap_or(Json::null()).stringify()
    faults.push({
      code: UnknownVersion,
      message: "the document is of version \{found}, and this binary knows \{version}",
      fix: "upgrade `rollcall` on the older of the two machines",
    })
    return Err(faults)
  }
  reader.only(["kind", "version", "project", "runs"])
  let project = reader.name("project")
  let runs = []
  match fields.get("runs") {
    Some(Array(items)) =>
      for i, item in items {
        if run_from(item, "run \{i + 1}", faults) is Some(run) {
          runs.push(run)
        }
      }
    _ => reader.fault("`runs` of the document is not a list")
  }
  if faults.is_empty() {
    Ok({ project, runs, })
  } else {
    Err(faults)
  }
}
