///|
pub impl ToJson for Status with fn to_json(self) {
  let { passed, failed, not_checked, never_ran, } = self.counts
  let object : Map[String, Json] = {
    "project": Json::string(self.project),
    "commit": Json::string(self.commit),
    "tree": Json::string(self.tree),
    "changed": {
      "count": number(self.changed.length()),
      "first": strings(self.changed.iter().take(NAMED).to_array()),
    },
    "counts": {
      "checks": number(self.checks.length()),
      "passed": number(passed),
      "failed": number(failed),
      "not_checked": number(not_checked),
      "never_ran": number(never_ran),
    },
    "checks": Json::array(self.checks.map(entry => entry.json())),
    "next": nullable(self.next(), Json::string),
  }
  Json::object(object)
}

///|
fn Entry::json(self : Entry) -> Json {
  {
    "check": Json::string(self.check.name),
    "category": Json::string(self.check.category),
    "state": Json::string(
      match self.state {
        Some(kind) => result(kind)
        None => "never_ran"
      },
    ),
    "by_name": nullable(self.check.by_name, Json::string),
    "ran": Json::array(self.ran.map(run_json)),
    "could_run": Json::array(
      self.could_run.map(place => {
        "place": Json::string(place.name),
        "lacks": strings(place.lacks),
        "never_asked": strings(place.never_asked),
      }),
    ),
    "nowhere": strings(self.nowhere),
    "never_asked": strings(self.never_asked),
    "last_passed": nullable(self.last_passed, last => {
      "commits_ago": number(last.commits_ago),
      "exact": Json::boolean(last.exact),
      "commit": Json::string(last.commit),
      "place": Json::string(last.run.place),
      "at": milliseconds(last.run.at),
    }),
  }
}

///|
fn run_json(run : @roll.Run) -> Json {
  {
    "place": Json::string(run.place),
    "result": Json::string(result(kind_of(run.outcome))),
    "reason": nullable(reason(run.outcome), Json::string),
    "at": milliseconds(run.at),
    "seconds": Json::number(run.seconds),
    "cpu_seconds": Json::number(run.cpu_seconds),
    "busy": Json::number(run.busy),
    "round": nullable(run.round, Json::string),
    "ci_run": nullable(run.ci_run, Json::string),
  }
}

///|
pub impl ToJson for Times with fn to_json(self) {
  {
    "checks": Json::array(
      self.checks.map(time => {
        "check": Json::string(time.check),
        "place": Json::string(time.place),
        "passes": number(time.passes),
        "median_seconds": Json::number(time.median),
        "median_cpu_seconds": Json::number(time.median_cpu),
        "last": Json::array(
          time.last.map(run => {
            "at": milliseconds(run.at),
            "commit": Json::string(run.commit),
            "seconds": Json::number(run.seconds),
            "cpu_seconds": Json::number(run.cpu_seconds),
            "busy": Json::number(run.busy),
          }),
        ),
        "slower": nullable(time.slower, slower => {
          "now_cpu_seconds": Json::number(slower.now),
          "before_cpu_seconds": Json::number(slower.before),
        }),
      }),
    ),
  }
}

///|
fn result(kind : @rules.Kind) -> String {
  match kind {
    Pass => "passed"
    Fail => "failed"
    Skip => "not_checked"
  }
}

///|
/// Why a run did not pass, in one line.
fn reason(outcome : @roll.Outcome) -> String? {
  match outcome {
    Passed => None
    Failed(why) => Some(why)
    NotChecked(reasons) => Some(reasons.join("; "))
  }
}

///|
fn[T] nullable(value : T?, json : (T) -> Json) -> Json {
  match value {
    Some(value) => json(value)
    None => Json::null()
  }
}

///|
fn number(value : Int32) -> Json {
  Json::number(value.to_double())
}

///|
/// Unix milliseconds, which a double holds exactly.
fn milliseconds(at : Int64) -> Json {
  Json::number(at.to_double())
}

///|
fn strings(texts : Array[String]) -> Json {
  Json::array(texts.map(Json::string))
}
