///|
/// One thing wrong with the file.
#derive(Eq, Debug)
pub(all) struct Fault {
  line : Int32
  what : String
  fix : String
}

///|
/// The project that the text of rollcall.toml declares, whole and consistent,
/// or every fault of it in the order of its lines. Each check has its limit,
/// its own or the file's. The needs are the project's own, then each built-in
/// that a round or a check asks for. A round that gives no `jobs` has 1.
pub fn parse(text : String) -> Result[@roll.Project, Array[Fault]] {
  let (table, faults) = toml(text)
  let file = Section::{ name: "", line: 1, table, faults, asked: [], }
  let name = file
    .text(
      "project",
      owed="add `project = \"<name>\"`, which names it in the records",
    )
    .unwrap_or("")
  let categories = file.texts(
    "categories",
    owed="add `categories = [\"<name>\", ...]`, in the order to show them",
  )
  let limit = file.number("limit")
  let env = file.variables("env")
  let needs = file.inners("need").map(read_need)
  let round_tables = file.inners("round")
  let check_tables = file.inners("check")
  let left_out = file.reasons("left-out")
  let written = file.reasons("written")
  for glob in written.keys() {
    if @claims.matches(glob, "rollcall.toml") {
      file.refuse(
        file.line_of("written"),
        "`written` holds \"\{glob}\", which takes rollcall.toml itself out of the files tested",
        "name only the files the checks write",
      )
    }
  }
  file.close()
  let names = check_tables.map(check => check.own_name())
  let rounds = round_tables.map(round => read_round(round, needs, names))
  let declared = Declared::{
    categories: categories.map(names => names.map(name => name.0)),
    limit: if file.has("limit") {
      Some(limit.unwrap_or(0))
    } else {
      None
    },
    needs,
    rounds,
    checks: names,
  }
  let checks = check_tables.map(check => read_check(check, declared))
  if check_tables.all(check => {
      check.holds_list("needs") && check.holds_list("rounds")
    }) {
    for at, round in rounds {
      refuse_idle(round_tables[at], round, checks, needs)
    }
  }
  refuse_circles(checks, check_tables)
  if !faults.is_empty() {
    faults.mut_view().stable_sort_by((a, b) => a.line.compare(b.line))
    return Err(faults)
  }
  Ok({
    name,
    categories: categories.unwrap_or([]).map(category => category.0),
    env,
    needs,
    rounds,
    checks,
    left_out,
    written,
  })
}

///|
/// The paths and globs `[written]` declares in the text of a rollcall.toml,
/// whatever else is wrong with it: an old commit's was written for an older
/// `rollcall`.
pub fn written(text : String) -> Array[String] {
  let (table, faults) = toml(text)
  let file = Section::{ name: "", line: 1, table, faults, asked: [], }
  file.reasons("written").keys().collect()
}

///|
/// What the rest of the file says, for a check to be held to.
priv struct Declared {
  /// None when they are missing or refused: nothing is held to them then.
  categories : Array[String]?
  /// The file's own. None only when it gives none.
  limit : Int32?
  needs : Array[@roll.Need]
  rounds : Array[@roll.Round]
  checks : Array[String]
}

///|
/// What a built-in need is, for a person. None for a word that is no built-in.
fn built_in(word : String) -> String? {
  fn named(name : StringView) -> Bool {
    !name.is_empty() &&
    name
    .iter()
    .all(ch => {
      ch is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '.' | '_' | '+' | '-')
    })
  }

  match word {
    "login" => Some("a window session of someone logged in")
    "app-launch" =>
      Some("a login session that can start apps, such as Terminal's own window")
    "screen" => Some("a physical screen")
    "rosetta" => Some("Rosetta, which runs x86_64 programs")
    "xcode" => Some("Xcode")
    [.. "program:", .. name] if named(name) => Some("the program \{name}")
    [.. "library:", .. name] if named(name) =>
      Some("the library \{name}, by its pkg-config name")
    _ => None
  }
}

///|
/// Whether `word` is a need. A built-in joins `needs` when first asked for.
fn asks(needs : Array[@roll.Need], word : String) -> Bool {
  if needs.any(need => need.word == word) {
    return true
  }
  guard built_in(word) is Some(says) else { return false }
  needs.push({ word, probe: "", says, })
  true
}

///|
let need_fix = "declare it with `[need.<word>]`, or use a built-in: login, app-launch, screen, rosetta, xcode, program:<name>, library:<pkg-config name>"

///|
fn read_need(need : Section) -> @roll.Need {
  let word = need.own_name()
  if built_in(word) is Some(_) {
    need.refuse(
      need.line,
      "\{need.shown()} is a built-in need",
      "remove it, or give the project's own need another word",
    )
  }
  let probe = need
    .text(
      "probe",
      owed="add `probe = '<one shell line>'`, exit 0 when it is there",
    )
    .unwrap_or("")
  let says = need
    .text("says", owed="add `says = \"<what it is>\"`, for whoever lacks it")
    .unwrap_or("")
  need.close()
  { word, probe, says, }
}

///|
fn read_round(
  round : Section,
  needs : Array[@roll.Need],
  checks : Array[String],
) -> @roll.Round {
  let jobs = round.number("jobs").unwrap_or(1)
  let ci = round.text("ci")
  let must = round.texts("must").unwrap_or([])
  let lacks = round.reasons("lacks")
  let env = round.variables("env")
  round.close()
  for word in must {
    if !asks(needs, word.0) {
      round.refuse(
        word.1,
        "\{round.shown()} must have \"\{word.0}\", which nobody declares",
        need_fix,
      )
    }
  }
  for word in lacks.keys() {
    if !checks.contains(word) &&
      !needs.any(need => need.word == word) &&
      built_in(word) is None {
      round.refuse(
        round.line_of("lacks"),
        "\{round.shown()} lacks \"\{word}\", which is no need and no check",
        "name a need or a check as the file declares it",
      )
    }
  }
  {
    name: round.own_name(),
    jobs,
    ci,
    must: must.map(word => word.0),
    lacks,
    env,
  }
}

///|
/// Refuses a need under `must` that no check of the round needs, which nothing
/// would enforce, and a key of `lacks` that excuses nothing there. A word that
/// nobody declares is refused already.
fn refuse_idle(
  table : Section,
  round : @roll.Round,
  checks : Array[@roll.Check],
  needs : Array[@roll.Need],
) -> Unit {
  let own = checks.filter(check => check.rounds.contains(round.name))
  fn needed(word : String) -> Bool {
    own.any(check => check.needs.contains(word))
  }

  fn need(word : String) -> Bool {
    needs.any(need => need.word == word) || built_in(word) is Some(_)
  }

  for word in round.must {
    if need(word) && !needed(word) {
      table.refuse(
        table.line_of("must"),
        "\{table.shown()} must have \"\{word}\", which no check of it needs",
        "remove it, or name it under `needs` of a check of this round",
      )
    }
  }
  for word in round.lacks.keys() {
    if (need(word) || checks.any(check => check.name == word)) &&
      !needed(word) &&
      !own.any(check => check.name == word) {
      table.refuse(
        table.line_of("lacks"),
        "\{table.shown()} lacks \"\{word}\", which is no check of it and no need of one",
        "remove it, or name a check of this round or a need of one",
      )
    }
  }
}

///|
fn read_check(check : Section, declared : Declared) -> @roll.Check {
  let category = check.text(
    "category",
    owed="add `category`, one of `categories`",
  )
  let protects = check.text(
    "protects",
    owed="add `protects = \"<what breaks unseen without it>\"`",
  )
  let run = check.text("run", owed="add `run = \"<command>\"`")
  let evidence = read_evidence(check)
  let asked = check
    .texts(
      "needs",
      owed="add `needs = [...]`, or `needs = []` when it needs nothing",
    )
    .unwrap_or([])
  let placed = check.texts(
    "rounds",
    owed="add `rounds = [...]`, or `rounds = []` with `by-hand = \"<why>\"`",
  )
  let by_hand = check.text("by-hand")
  let by_name = check.text("by-name")
  let no_ci = check.text("no-ci")
  let limit = match check.number("limit") {
    None => declared.limit
    own => own
  }
  let alone = check.flag("alone")
  let beside = check.flag("beside")
  let after = check.texts("after").unwrap_or([])
  let covers = check.texts("covers").unwrap_or([])
  check.close()
  if category is Some(name) &&
    declared.categories is Some(known) &&
    !known.contains(name) {
    check.refuse(
      check.line_of("category"),
      "\{check.shown()} is of the category \"\{name}\", which nobody declares",
      "use one of `categories`, or add it there",
    )
  }
  if limit is None && !check.has("limit") {
    check.refuse(
      check.line,
      "\{check.shown()} has no `limit`, and the file gives none",
      "add `limit = <seconds>` to it, or at the top for every check",
    )
  }
  for word in asked {
    if !asks(declared.needs, word.0) {
      check.refuse(
        word.1,
        "\{check.shown()} needs \"\{word.0}\", which nobody declares",
        need_fix,
      )
    }
  }
  for name in after {
    if !declared.checks.contains(name.0) {
      check.refuse(
        name.1,
        "\{check.shown()} runs after \"\{name.0}\", which is no check",
        "name a check as the file declares it",
      )
    }
  }
  if alone && beside {
    check.refuse(
      check.line_of("beside"),
      "\{check.shown()} is both `alone` and `beside`",
      "keep `alone` when no check that shares the jobs may run with it, `beside` when it mostly waits",
    )
  }
  if placed is Some(placed) {
    refuse_placing(check, placed, declared.rounds)
  }
  {
    name: check.own_name(),
    category: category.unwrap_or(""),
    protects: protects.unwrap_or(""),
    run: run.unwrap_or(""),
    evidence,
    needs: asked.map(word => word.0),
    rounds: placed.unwrap_or([]).map(round => round.0),
    by_hand,
    by_name,
    no_ci,
    limit: limit.unwrap_or(0),
    alone,
    beside,
    after: after.map(name => name.0),
    covers: covers.map(claim => claim.0),
  }
}

///|
fn read_evidence(check : Section) -> @roll.Evidence {
  let owed = "add `evidence = [\"<a line it prints once when it passes>\"]`, or `evidence = \"exit\"` when it prints none"
  match check.get("evidence", owed~) {
    None => ExitOnly
    Some(Text("exit")) => ExitOnly
    Some(List(items)) => {
      let lines = check.texts("evidence").unwrap_or([]).map(line => line.0)
      let wrong = if items.is_empty() {
        "names no line"
      } else if lines.any(line => line.contains_any(chars="\r\n")) {
        "holds a text of several lines"
      } else {
        ""
      }
      if wrong != "" {
        check.refuse(
          check.line_of("evidence"),
          "`evidence` of \{check.shown()} \{wrong}",
          "give each whole line as a text of its own, or write `evidence = \"exit\"`",
        )
      }
      Lines(lines)
    }
    Some(_) => {
      check.refuse(
        check.line_of("evidence"),
        "`evidence` of \{check.shown()} is neither a list of lines nor \"exit\"",
        "write `evidence = [\"<line>\"]`, or `evidence = \"exit\"`",
      )
      ExitOnly
    }
  }
}

///|
/// A check in no round owes `by-hand` or `by-name`, and one in local rounds
/// alone, where the project has a CI round, `no-ci`. None may give the reason
/// for what is not so, and the first two speak for CI too.
fn refuse_placing(
  check : Section,
  placed : Array[(String, Int32)],
  rounds : Array[@roll.Round],
) -> Unit {
  let mut unknown = false
  for name in placed {
    if !rounds.any(round => round.name == name.0) {
      unknown = true
      check.refuse(
        name.1,
        "\{check.shown()} is in the round \"\{name.0}\", which nobody declares",
        "declare it with `[round.\{name.0}]`, or name one that is declared",
      )
    }
  }
  let ci = rounds.filter(round => round.ci is Some(_))
  let in_ci = ci.any(round => placed.any(name => name.0 == round.name))
  let line = check.line_of("rounds")
  let why = ["by-name", "by-hand"].filter(key => check.has(key))
  if placed.is_empty() && why.is_empty() {
    check.refuse(
      line,
      "\{check.shown()} is in no round and has no `by-hand`",
      "put it in a round, or add `by-hand = \"<why no round starts it>\"`, or `by-name = \"<why only a person starts it>\"`",
    )
  }
  if !placed.is_empty() &&
    !ci.is_empty() &&
    !in_ci &&
    !unknown &&
    !check.has("by-name") &&
    !check.has("no-ci") {
    check.refuse(
      line,
      "\{check.shown()} is in no CI round and has no `no-ci`",
      "put it in one, or add `no-ci = \"<why CI does not run it>\"`",
    )
  }
  if !placed.is_empty() && why is [key, ..] {
    check.refuse(
      check.line_of(key),
      "\{check.shown()} has a `\{key}` and is in a round",
      "remove the one that is not so",
    )
  }
  if placed.is_empty() && why is [key, .. rest] {
    for other in [..rest, "no-ci"] {
      if check.has(other) {
        check.refuse(
          check.line_of(other),
          "\{check.shown()} has a `\{other}` beside its `\{key}`",
          "remove `\{other}`: `\{key}` says why no round starts it, CI's included",
        )
      }
    }
  }
  if in_ci && check.has("no-ci") {
    check.refuse(
      check.line_of("no-ci"),
      "\{check.shown()} has a `no-ci` and is in a CI round",
      "remove the one that is not so",
    )
  }
}

///|
/// Refuses each circle of `after` once, at the check that enters it first.
fn refuse_circles(checks : Array[@roll.Check], tables : Array[Section]) -> Unit {
  let done = []
  fn follow(name : String, path : Array[String]) -> Unit {
    guard !done.contains(name) &&
      checks.search_by(check => check.name == name) is Some(at) else {
      return
    }
    if path.search(name) is Some(from) {
      let circle = [..path[from:], name].join(", ")
      tables[at].refuse(
        tables[at].line_of("after"),
        "`after` makes a circle: \{circle}",
        "remove one `after` of these checks",
      )
      return
    }
    path.push(name)
    for before in checks[at].after {
      follow(before, path)
    }
    path.pop() |> ignore
    done.push(name)
  }

  for check in checks {
    follow(check.name, [])
  }
}
