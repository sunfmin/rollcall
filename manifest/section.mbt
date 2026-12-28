///|
/// One table of the file while it is read. Each key asked for is noted, so
/// that `close` refuses the others: no list of keys stands beside the reading.
priv struct Section {
  /// Its dotted name, "" for the file itself.
  name : String
  line : Int32
  table : Table
  faults : Array[Fault]
  asked : Array[String]
}

///|
fn Section::refuse(
  self : Section,
  line : Int32,
  what : String,
  fix : String,
) -> Unit {
  self.faults.push({ line, what, fix, })
}

///|
fn Section::shown(self : Section) -> String {
  if self.name == "" {
    "the file"
  } else {
    "`\{self.name}`"
  }
}

///|
/// The name of the thing the table declares: `Knead` of `check.Knead`.
fn Section::own_name(self : Section) -> String {
  self.name.split_once(".").map_or(self.name, pair => pair.1.to_owned())
}

///|
fn Section::has(self : Section, key : String) -> Bool {
  self.table.entries.contains(key)
}

///|
fn Section::line_of(self : Section, key : String) -> Int32 {
  self.table.entries.get(key).map_or(self.line, entry => entry.line)
}

///|
fn Section::holds_list(self : Section, key : String) -> Bool {
  self.table.entries.get(key) is Some({ value: List(_), .. })
}

///|
/// What `key` holds. A key that is `owed`, the fix saying how to give it, is
/// refused when missing. None too for a value refused already.
fn Section::get(self : Section, key : String, owed? : String) -> Value? {
  self.asked.push(key)
  match (self.table.entries.get(key), owed) {
    (Some({ value: Broken, .. }), _) => None
    (Some(entry), _) => Some(entry.value)
    (None, None) => None
    (None, Some(fix)) => {
      self.refuse(self.line, "\{self.shown()} has no `\{key}`", fix)
      None
    }
  }
}

///|
fn[T] Section::not(
  self : Section,
  key : String,
  kind : String,
  fix : String,
) -> T? {
  self.refuse(
    self.line_of(key),
    "`\{key}` of \{self.shown()} is not \{kind}",
    fix,
  )
  None
}

///|
fn Section::text(self : Section, key : String, owed? : String) -> String? {
  match self.get(key, owed?) {
    None => None
    Some(Text(text)) if !text.is_blank() => Some(text)
    Some(_) =>
      self.not(
        key,
        "a text with something in it",
        "write it in quotes: `\{key} = \"...\"`",
      )
  }
}

///|
fn Section::number(self : Section, key : String) -> Int32? {
  match self.get(key) {
    None => None
    Some(Whole(number)) if number > 0 => Some(number)
    Some(_) =>
      self.not(
        key,
        "a whole number from 1",
        "write it in plain digits: `\{key} = 8`",
      )
  }
}

///|
fn Section::flag(self : Section, key : String) -> Bool {
  match self.get(key) {
    None => false
    Some(Flag(flag)) => flag
    Some(_) =>
      self
      .not(key, "true or false", "write `\{key} = true`, or leave it out")
      .unwrap_or(false)
  }
}

///|
/// The texts of a list, each with its line. None when there is none to judge.
fn Section::texts(
  self : Section,
  key : String,
  owed? : String,
) -> Array[(String, Int32)]? {
  match self.get(key, owed?) {
    None => None
    Some(List(items)) => {
      let texts = items.filter_map(item => {
        match item.value {
          Text(text) if !text.is_blank() => Some((text, item.line))
          _ => None
        }
      })
      if texts.length() == items.length() {
        Some(texts)
      } else {
        self.not(
          key,
          "a list of texts with something in each",
          "write `\{key} = [\"...\"]`",
        )
      }
    }
    Some(_) => self.not(key, "a list of texts", "write `\{key} = [\"...\"]`")
  }
}

///|
fn Section::inner(self : Section, key : String) -> Section? {
  match self.get(key) {
    None => None
    Some(Nested(table)) =>
      Some({
        name: if self.name == "" {
          key
        } else {
          "\{self.name}.\{key}"
        },
        line: self.line_of(key),
        table,
        faults: self.faults,
        asked: [],
      })
    Some(_) => {
      let name = if self.name == "" { key } else { "\{self.name}.\{key}" }
      self.refuse(
        self.line_of(key),
        "`\{name}` is not a table",
        "write `[\{name}]` with its keys below it",
      )
      None
    }
  }
}

///|
/// The tables under `key`, in the file's order: `[check.A]`, `[check.B]`.
fn Section::inners(self : Section, key : String) -> Array[Section] {
  guard self.inner(key) is Some(group) else { return [] }
  group.table.entries.keys().filter_map(name => group.inner(name)).collect()
}

///|
/// A table of the project's own keys, each with a reason.
fn Section::reasons(self : Section, key : String) -> Map[String, String] {
  let reasons = Map([])
  if self.inner(key) is Some(inner) {
    for name in inner.table.entries.keys() {
      reasons[name] = inner.text(name).unwrap_or("")
    }
  }
  reasons
}

///|
/// Variables for the checks' processes. An empty value is one.
fn Section::variables(self : Section, key : String) -> Map[String, String] {
  let variables = Map([])
  if self.inner(key) is Some(inner) {
    for name in inner.table.entries.keys() {
      match inner.get(name) {
        Some(Text(text)) => variables[name] = text
        None => ()
        Some(_) =>
          inner.not(name, "a text", "write it in quotes: `\{name} = \"1\"`")
          |> Option::unwrap_or(())
      }
    }
  }
  variables
}

///|
/// Refuses each key nobody asked for.
fn Section::close(self : Section) -> Unit {
  for key, entry in self.table.entries {
    if !self.asked.contains(key) {
      self.refuse(
        entry.line,
        "\{self.shown()} has an unknown key `\{key}`",
        "remove it, or use one of: \{self.asked.join(", ")}",
      )
    }
  }
}
