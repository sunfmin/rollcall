///|
/// What a text holds, written as JSON would, and its faults by line.
fn shown(text : String) -> (String, Array[(Int32, String)]) {
  fn show(value : Value) -> String {
    match value {
      Text(text) => text.escape()
      Whole(number) => number.to_string()
      Flag(flag) => flag.to_string()
      List(items) => "[\{items.map(item => show(item.value)).join(", ")}]"
      Nested(table) => {
        let rows = table.entries
          .to_array()
          .map(row => "\{row.0}: \{show(row.1.value)}")
        "{\{rows.join(", ")}}"
      }
      Broken => "broken"
    }
  }

  let (table, faults) = toml(text)
  (show(Nested(table)), faults.map(fault => (fault.line, fault.what)))
}

///|
test "tables nest by their dotted names, in the order of the file" {
  assert_eq(
    shown("a = 1\r\n[t.\"x y\"]\nb = true # c\n[t]\nc.d = false\n[ t . z ]\n"),
    ("{a: 1, t: {x y: {b: true}, c: {d: false}, z: {}}}", []),
  )
}

///|
test "strings are basic, with escapes, or literal" {
  let text =
    #|a = "\t\"q\" \\ \u00e9 \U0001F35E # no comment"
    #|b = 'C:\new "x"'
    #|c = ""
  let (table, faults) = toml(text)
  assert_eq(faults, [])
  assert_true(
    table.entries["a"].value is Text(a) &&
    a == "\t\"q\" \\ é 🍞 # no comment",
  )
  assert_true(table.entries["b"].value is Text(b) && b == "C:\\new \"x\"")
  assert_true(table.entries["c"].value is Text(""))
}

///|
test "arrays and inline tables span lines and nest" {
  let text =
    #|a = [ # why
    #|  "x", 2,
    #|  # a line of its own
    #|  [true],
    #|]
    #|b = { c = 1, "d e" = { f = [] } }
    #|g = []
  assert_eq(
    shown(text),
    ("{a: [\"x\", 2, [true]], b: {c: 1, d e: {f: []}}, g: []}", []),
  )
}

///|
test "a fault leaves the rest of the file read" {
  let text =
    #|a = "open
    #|b = [1, 2
    #|c = 3
    #|d = 1.5
    #|e = 4 4
    #|f 5
    #|g = "\q"
    #|h =
    #|i = 6
  assert_eq(
    shown(text),
    (
      "{a: broken, b: broken, c: 3, d: broken, e: 4, g: broken, h: broken, i: 6}",
      [
        (1, "a string is still open at the end of its line"),
        (3, "a list has neither `,` nor `]` after a value"),
        (4, "`1.5` is no value rollcall reads"),
        (5, "something follows a finished line"),
        (6, "a key has no `=` after it"),
        (7, "`\\q` is no escape"),
        (8, "a value is missing"),
      ],
    ),
  )
}

///|
test "a file that ends too early says so" {
  assert_eq(shown("a = [1,").1, [(1, "a value is missing")])
  assert_eq(shown("a = {b = 1").1, [
    (1, "an inline table has neither `,` nor `}` after a value"),
  ])
  assert_eq(shown("a = 'x").1, [
    (1, "a string is still open at the end of its line"),
  ])
  assert_eq(shown("[a").1, [(1, "a table's name has no `]` after it")])
}

///|
test "nothing is set twice" {
  assert_eq(
    shown("a = 1\na = 2\n[t]\nb = 1\n[t]\nb = 2\n[a.c]\n"),
    (
      "{a: 1, t: {b: 1}}",
      [
        (2, "`a` is set again, first on line 1"),
        (5, "`t` is set again, first on line 3"),
        (7, "`a` is set again, first on line 1"),
      ],
    ),
  )
  assert_eq(shown("t = { a = 1 }\n[t]\n").1, [
    (2, "`t` is set again, first on line 1"),
  ])
}

///|
test "what TOML has and rollcall does not read is refused" {
  assert_eq(
    shown("[[t]]\na = '''x'''\nb = 1_000\nc = 1234567890\nd = 07\n").1,
    [
      (1, "a list of tables is not read"),
      (2, "a string of several lines is not read"),
      (3, "`1_000` is no value rollcall reads"),
      (4, "`1234567890` is no value rollcall reads"),
      (5, "`07` is no value rollcall reads"),
    ],
  )
}
