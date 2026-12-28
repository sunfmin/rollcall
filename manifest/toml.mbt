///|
/// A value of the file and the line it stands on.
priv struct Entry {
  line : Int32
  value : Value
}

///|
priv enum Value {
  Text(String)
  Whole(Int32)
  Flag(Bool)
  List(Array[Entry])
  Nested(Table)
  /// Given, and refused already: its reader says nothing more of it.
  Broken
}

///|
priv struct Table {
  entries : Map[String, Entry]
  /// The line of its header, or where it is written inline; 0 while only a
  /// longer name has made it. It is named once.
  mut named : Int32
}

///|
/// The part of TOML that rollcall.toml needs, read here so that every fault
/// of a file is found in one reading: tables by dotted names, strings on one
/// line, whole numbers from 0, true and false, arrays and inline tables.
/// Dates, fractions, strings of several lines and lists of tables are refused.

///|
fn toml(text : String) -> (Table, Array[Fault]) {
  let reader = Reader::{
    chars: text.to_array(),
    at: 0,
    line: 1,
    start: 0,
    faults: [],
  }
  let root = Table::{ entries: {}, named: 1, }
  let mut here = root
  while reader.skip(lines=true) is Some(first) {
    let line = reader.line
    try {
      if first == '[' {
        // What follows a refused header belongs to no table.
        here = { entries: {}, named: line, }
        here = reader.header(root)
      } else {
        reader.pair(here)
      }
      if !(reader.skip() is (None | Some('\n'))) {
        reader.refuse(
          "something follows a finished line", "start a new line, or put `#` before a comment",
        )
      }
    } catch {
      Unread(fault) => {
        reader.faults.push(fault)
        reader.recover(line)
      }
    }
  }
  (root, reader.faults)
}

///|
priv suberror Unread {
  Unread(Fault)
}

///|
priv struct Reader {
  chars : Array[Char]
  mut at : Int32
  mut line : Int32
  /// Where the line begins.
  mut start : Int32
  faults : Array[Fault]
}

///|
fn[T] Reader::refuse(
  self : Reader,
  what : String,
  fix : String,
) -> T raise Unread {
  raise Unread({ line: self.line, what, fix, })
}

///|
fn Reader::peek(self : Reader) -> Char? {
  self.chars.get(self.at)
}

///|
fn Reader::next(self : Reader) -> Unit {
  let ended = self.peek() is Some('\n')
  self.at += 1
  if ended {
    self.line += 1
    self.start = self.at
  }
}

///|
fn Reader::take(self : Reader, ch : Char) -> Bool {
  let there = self.peek() == Some(ch)
  if there {
    self.next()
  }
  there
}

///|
/// Past blanks and a comment, and past line ends where `lines`; answers what
/// stands there.
fn Reader::skip(self : Reader, lines~ : Bool = false) -> Char? {
  let mut comment = false
  while self.peek() is Some(ch) {
    match ch {
      '\n' if lines => comment = false
      '\n' => break
      ' ' | '\t' | '\r' => ()
      '#' => comment = true
      _ if comment => ()
      _ => break
    }
    self.next()
  }
  self.peek()
}

///|
/// To where reading goes on after a fault in what began on `line`: a value
/// left open is most often refused at the next good line, which is read again.
fn Reader::recover(self : Reader, line : Int32) -> Unit {
  if self.line > line {
    self.at = self.start
  } else {
    while self.peek() is Some(ch) && ch != '\n' {
      self.next()
    }
  }
}

///|
/// `[a.b]`: the table it names, for the pairs below it.
fn Reader::header(self : Reader, root : Table) -> Table raise Unread {
  let line = self.line
  self.next()
  if self.peek() is Some('[') {
    self.refuse(
      "a list of tables is not read", "give each table a name of its own, `[check.<name>]`",
    )
  }
  let path = self.key()
  if !self.take(']') {
    self.refuse("a table's name has no `]` after it", "write `[check.<name>]`")
  }
  let table = self.inner(root, path, line)
  if table.named > 0 {
    self.again(path[path.length() - 1], table.named)
  }
  table.named = line
  table
}

///|
/// `key = value`. A key whose value is refused stays, as `Broken`, so that no
/// one calls it missing.
fn Reader::pair(self : Reader, table : Table) -> Unit raise Unread {
  let line = self.line
  let path = self.key()
  let name = path[path.length() - 1]
  if !self.take('=') {
    self.refuse("a key has no `=` after it", "write `key = value`")
  }
  let table = self.inner(table, path[:path.length() - 1], line)
  if table.entries.get(name) is Some(entry) {
    self.again(name, entry.line)
  }
  table.entries[name] = { line, value: Broken, }
  table.entries[name] = { line, value: self.value(), }
}

///|
fn[T] Reader::again(
  self : Reader,
  name : String,
  first : Int32,
) -> T raise Unread {
  self.refuse(
    "`\{name}` is set again, first on line \{first}",
    "keep one of the two",
  )
}

///|
/// The table at `path` under `table`, made where there is none.
fn Reader::inner(
  self : Reader,
  table : Table,
  path : ArrayView[String],
  line : Int32,
) -> Table raise Unread {
  let mut table = table
  for name in path {
    match table.entries.get(name) {
      Some({ value: Nested(inner), .. }) => table = inner
      Some(entry) => self.again(name, entry.line)
      None => {
        let inner = Table::{ entries: {}, named: 0, }
        table.entries[name] = { line, value: Nested(inner), }
        table = inner
      }
    }
  }
  table
}

///|
/// A dotted key, and the blanks after it.
fn Reader::key(self : Reader) -> Array[String] raise Unread {
  let path = []
  for ;; {
    let part = match self.skip() {
      Some('"' | '\'') => self.string()
      _ =>
        self.word(ch => ch is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '_' | '-'))
    }
    if part == "" {
      self.refuse(
        "a key is missing", "write a name of letters, digits, `-` and `_`, or any text in quotes",
      )
    }
    path.push(part)
    self.skip() |> ignore
    if !self.take('.') {
      return path
    }
  }
}

///|
fn Reader::word(self : Reader, part : (Char) -> Bool) -> String {
  let word = StringBuilder()
  while self.peek() is Some(ch) && part(ch) {
    word.write_char(ch)
    self.next()
  }
  word.to_string()
}

///|
fn Reader::value(self : Reader) -> Value raise Unread {
  match self.skip() {
    Some('"' | '\'') => Text(self.string())
    Some('[') => {
      self.next()
      let items = []
      self.items(']', "a list", () => {
        let line = self.line
        items.push({ line, value: self.value(), })
      })
      List(items)
    }
    Some('{') => {
      self.next()
      let table = Table::{ entries: {}, named: self.line, }
      self.items('}', "an inline table", () => self.pair(table))
      Nested(table)
    }
    _ => {
      let word = self.word(ch => {
        !(ch is (' ' | '\t' | '\r' | '\n' | ',' | ']' | '}' | '#'))
      })
      match word {
        "" =>
          self.refuse(
            "a value is missing", "write a text in quotes, a whole number, true, false or a list",
          )
        "true" => Flag(true)
        "false" => Flag(false)
        _ =>
          if whole(word) is Some(number) {
            Whole(number)
          } else {
            self.refuse(
              "`\{word}` is no value rollcall reads",
              "put a text in quotes; write a number as at most nine plain digits",
            )
          }
      }
    }
  }
}

///|
/// What stands between commas up to `close`, over lines and comments.
fn Reader::items(
  self : Reader,
  close : Char,
  what : String,
  item : () -> Unit raise Unread,
) -> Unit raise Unread {
  while self.skip(lines=true) != Some(close) {
    item()
    if self.skip(lines=true) != Some(close) && !self.take(',') {
      self.refuse(
        "\{what} has neither `,` nor `\{close}` after a value",
        "separate its values with `,` and close it with `\{close}`",
      )
    }
  }
  self.next()
}

///|
fn whole(word : String) -> Int32? {
  guard word.length() <= 9 && (word == "0" || !word.has_prefix("0")) else {
    return None
  }
  for ch in word; number = 0 {
    guard ch is ('0'..<='9') else { return None }
    continue number * 10 + (ch.to_int() - '0')
  } nobreak {
    Some(number)
  }
}

///|
/// `"basic"`, with escapes, or `'literal'`.
fn Reader::string(self : Reader) -> String raise Unread {
  let quote = self.chars[self.at]
  if self.chars.get(self.at + 1) == Some(quote) &&
    self.chars.get(self.at + 2) == Some(quote) {
    self.refuse(
      "a string of several lines is not read", "write it on one line; a longer command goes in a script",
    )
  }
  self.next()
  let text = StringBuilder()
  while !self.take(quote) {
    match self.peek() {
      None | Some('\n') =>
        self.refuse(
          "a string is still open at the end of its line",
          "close it with `\{quote}`",
        )
      Some('\\') if quote == '"' => {
        self.next()
        text.write_char(self.escape())
      }
      Some(ch) => {
        self.next()
        text.write_char(ch)
      }
    }
  }
  text.to_string()
}

///|
fn Reader::escape(self : Reader) -> Char raise Unread {
  let letter = self.peek()
  let plain = match letter {
    Some('b') => '\b'
    Some('t') => '\t'
    Some('n') => '\n'
    Some('f') => '\u000C'
    Some('r') => '\r'
    Some('"') => '"'
    Some('\\') => '\\'
    _ => '\u0000'
  }
  if plain != '\u0000' {
    self.next()
    return plain
  }
  let digits = match letter {
    Some('u') => 4
    Some('U') => 8
    _ => 0
  }
  let mut code = 0
  for i in 1..<=digits {
    let digit = match self.chars.get(self.at + i) {
      Some('0'..<='9' as ch) => ch.to_int() - '0'
      Some('a'..<='f' as ch) => ch.to_int() - 'a' + 10
      Some('A'..<='F' as ch) => ch.to_int() - 'A' + 10
      _ => 0x10000
    }
    code = if code > 0x10FFFF { code } else { code * 16 + digit }
  }
  guard digits > 0 && code.to_char() is Some(ch) else {
    let shown = letter.map_or("", ch => ch.to_string())
    self.refuse(
      "`\\\{shown}` is no escape",
      "write a backslash as `\\\\`, or the text in single quotes",
    )
  }
  for _ in 0..<=digits {
    self.next()
  }
  ch
}
