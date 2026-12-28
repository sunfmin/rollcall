///|
/// Where a line of names is broken.
const WIDTH : Int32 = 100

///|
/// How many of a list of files are named.
const NAMED : Int32 = 5

///|
/// The first few of `names`, and how many more there are.
pub fn named(names : Array[String]) -> String {
  let first = names.iter().take(NAMED).join(", ")
  if names.length() > NAMED {
    "\{first} and \{names.length() - NAMED} more"
  } else {
    first
  }
}

///|
/// What to run for the checks with no pass for these files. None when only a
/// person starts those left: whoever follows this line was not asked to.
fn Status::next(self : Status) -> String? {
  if self.checks.any(entry => {
      !(entry.state is Some(Pass)) && entry.check.by_name is None
    }) {
    Some("rollcall run --missing")
  } else {
    None
  }
}

///|
/// The status, made to be read as it is: what did not pass first, each check
/// with its reason and where it could run, then what passed, by place.
pub fn Status::words(self : Status) -> String {
  let { passed, failed, not_checked, never_ran, } = self.counts
  let commit = String::from_iter(self.commit.iter().take(8))
  let lines = [
    "\{self.project} \{commit}, \{self.checks.length()} checks: \{passed} passed, \{failed} failed, \{not_checked} not checked, \{never_ran} never ran",
  ]
  match self.changed {
    [] => ()
    [name] => lines.push("1 working file differs from the commit: \{name}")
    names =>
      lines.push(
        "\{names.length()} working files differ from the commit: \{named(names)}",
      )
  }
  if !self.checks.is_empty() {
    lines.push("")
  }
  for
    section in [
      ("failed", Some(@rules.Kind::Fail)),
      ("not checked", Some(Skip)),
      ("never ran for these files", None),
    ] {
    let entries = self.checks.filter(entry => entry.state == section.1)
    table(
      lines,
      section.0,
      entries.map(entry => (entry.check.name, entry.said())),
    )
  }
  table(lines, "passed, with its seconds", self.passed())
  table(lines, "records of these files", self.records())
  if self.next() is Some(next) {
    lines.push("next: \{next}")
  }
  lines.join("\n")
}

///|
/// A heading, then each name with its lines beside it. Nothing for no rows.
fn table(
  lines : Array[String],
  heading : String,
  rows : Array[(String, Array[String])],
) -> Unit {
  guard !rows.is_empty() else { return }
  lines.push(heading)
  let width = rows.fold(init=0, (width, row) => {
    let own = row.0.char_length()
    if own > width {
      own
    } else {
      width
    }
  })
  for row in rows {
    let (name, said) = row
    if said.is_empty() {
      lines.push("  \{name}")
    }
    for i, text in said {
      let name = if i == 0 { name } else { "" }
      lines.push("  \{pad(name, width)}  \{text}")
    }
  }
}

///|
/// What is said of a check that did not pass: its worst runs first.
fn Entry::said(self : Entry) -> Array[String] {
  let said = []
  for kind in [@rules.Kind::Fail, Skip, Pass] {
    for run in self.ran {
      if kind_of(run.outcome) == kind {
        let took = "\{seconds(run.seconds)} s, \{utc(run.at)}"
        said.push(
          match reason(run.outcome) {
            None => "passed on \{at_place(run)}, \{took}"
            Some(reason) if kind == Fail =>
              "\{at_place(run)}: \{reason} (\{took})"
            Some(reason) => "\{at_place(run)}: \{reason}"
          },
        )
      }
    }
  }
  if @verdict.only_by_name(self.check) is Some(why) {
    said.push(why)
  }
  if !self.nowhere.is_empty() {
    said.push("no machine seen has \{self.nowhere.join(", ")}")
  }
  if !self.never_asked.is_empty() {
    said.push(
      "not known yet where: nobody asked for \{self.never_asked.join(", ")}",
    )
  }
  if !self.could_run.is_empty() {
    let places = self.could_run.map(place => {
      let lacks = if place.lacks.is_empty() {
        ""
      } else {
        " once it has \{place.lacks.join(" and ")}"
      }
      let unknown = if place.never_asked.is_empty() {
        ""
      } else {
        " if it has \{place.never_asked.join(" and ")} (never asked)"
      }
      "\{place.name}\{lacks}\{unknown}"
    })
    said.push("could run on: \{places.join(", ")}")
  }
  if self.last_passed is Some(last) {
    let ago = match (last.commits_ago, last.exact) {
      (0, _) => "on this commit with other files"
      (1, true) => "1 commit ago"
      (ago, true) => "\{ago} commits ago"
      (1, false) => "1 commit ago with uncommitted changes"
      (ago, false) => "\{ago} commits ago with uncommitted changes"
    }
    said.push("last passed \{ago}, on \{last.run.place}, \{utc(last.run.at)}")
  }
  said
}

///|
/// A run's place, and the CI round it ran in.
fn at_place(run : @roll.Run) -> String {
  match (run.ci_run, run.round) {
    (None, _) => run.place
    (Some(_), Some(round)) => "\{run.place} (CI \{round})"
    (Some(_), None) => "\{run.place} (CI)"
  }
}

///|
/// The checks passed, those of the same places on one line, each with its
/// seconds on every one of them.
fn Status::passed(self : Status) -> Array[(String, Array[String])] {
  let groups : Map[Array[String], Array[String]] = Map([])
  for entry in self.checks {
    guard entry.state == Some(Pass) else { continue }
    let runs = entry.ran.filter(run => run.outcome is Passed)
    groups
    .get_or_init(runs.map(run => run.place), () => [])
    .push(
      "\{entry.check.name} \{runs.map(run => seconds(run.seconds)).join("/")}",
    )
  }
  let groups = groups.to_array()
  groups.sort_by((a, b) => {
    match b.0.length().compare(a.0.length()) {
      0 => a.0.join("/").lexical_compare(b.0.join("/"))
      order => order
    }
  })
  groups.map(group => {
    let (places, names) = group
    let label = match places {
      [place] => "\{place} alone"
      _ => places.join(" / ")
    }
    (label, wrapped(names, WIDTH - label.char_length()))
  })
}

///|
/// `names` two spaces apart, in lines of at most `width` where they fit.
fn wrapped(names : Array[String], width : Int32) -> Array[String] {
  let lines = []
  let mut line = ""
  for name in names {
    if line is "" {
      line = name
    } else if line.char_length() + 2 + name.char_length() > width {
      lines.push(line)
      line = name
    } else {
      line = "\{line}  \{name}"
    }
  }
  lines.push(line)
  lines
}

///|
/// For each place, how many of the runs counted are its own, from when to
/// when they started, and their CI runs.
fn Status::records(self : Status) -> Array[(String, Array[String])] {
  let places : Map[String, Array[@roll.Run]] = Map([])
  for entry in self.checks {
    for run in entry.ran {
      places.get_or_init(run.place, () => []).push(run)
    }
  }
  let places = places.to_array()
  places.sort_by((a, b) => a.0.lexical_compare(b.0))
  places.map(place => {
    let (name, runs) = place
    runs.sort_by((a, b) => a.at.compare(b.at))
    let first = utc(runs[0].at)
    let last = utc(runs[runs.length() - 1].at)
    let when = if first == last { first } else { "\{first} to \{last}" }
    let ci = []
    for run in runs {
      if run.ci_run is Some(id) && !ci.contains(id) {
        ci.push(id)
      }
    }
    let ci = if ci.is_empty() { "" } else { ", CI run \{ci.join(", ")}" }
    (name, ["\{count(runs.length(), "check")}, \{when}\{ci}"])
  })
}

///|
/// The times, each place under its own heading.
pub fn Times::words(self : Times) -> String {
  if self.checks.is_empty() {
    return "no check has passed yet"
  }
  let lines = []
  let places : Map[String, Array[(String, Array[String])]] = Map([])
  let slower = []
  for time in self.checks {
    let last = time.last.map(run => seconds(run.seconds)).join(" ")
    places
    .get_or_init(time.place, () => [])
    .push(
      (
        time.check,
        [
          "median \{seconds(time.median)} s, CPU \{seconds(time.median_cpu)} s, of \{count(time.passes, "pass", many="passes")}; newest first \{last}",
        ],
      ),
    )
    if time.slower is Some({ now, before, }) {
      slower.push(
        (
          time.check,
          [
            "on \{time.place}: CPU \{seconds(now)} s in its last \{NOW} passes, \{seconds(before)} s in the \{BEFORE} before",
          ],
        ),
      )
    }
  }
  for place, rows in places {
    table(lines, "\{place}, slowest first", rows)
  }
  table(lines, "got slower", slower)
  lines.join("\n")
}

///|
fn count(n : Int32, one : String, many~ : String = one + "s") -> String {
  if n == 1 {
    "1 \{one}"
  } else {
    "\{n} \{many}"
  }
}

///|
fn pad(text : String, width : Int32) -> String {
  text + " ".repeat(width - text.char_length())
}

///|
/// Seconds to a tenth.
fn seconds(value : Double) -> String {
  let tenths = (value * 10).round().to_int64()
  "\{tenths / 10}.\{tenths % 10}"
}

///|
/// Unix milliseconds as `2026-03-01 09:00Z`, UTC.
fn utc(at : Int64) -> String {
  let minutes = at / 60000
  let days = minutes / 1440
  // Days counted from 1 March of year 0, so that a leap day ends its year
  // (Howard Hinnant's `civil_from_days`).
  let shifted = days + 719468
  let era = shifted / 146097
  let of_era : Int64 = shifted % 146097
  let year = (of_era - of_era / 1460 + of_era / 36524 - of_era / 146096) / 365
  let of_year = of_era - (year * 365 + year / 4 - year / 100)
  let month = (of_year * 5 + 2) / 153
  let day = of_year - (month * 153 + 2) / 5 + 1
  let (year, month) = if month < 10 {
    (year + era * 400, month + 3)
  } else {
    (year + era * 400 + 1, month - 9)
  }
  let two = (n : Int64) => if n < 10 { "0\{n}" } else { "\{n}" }
  "\{year}-\{two(month)}-\{two(day)} \{two(minutes % 1440 / 60)}:\{two(minutes % 60)}Z"
}
