///|
/// A whole file: every key, each kind of value, a comment on most lines.
let kitchen =
  #|# a bakery's checks
  #|project = "bakery"   # its name
  #|categories = ["Dough", "Oven"]
  #|limit = 600
  #|
  #|[env]
  #|CACHE = "{shared}/cache"
  #|
  #|[need.oven]
  #|probe = 'test -n "$OVEN"'
  #|says = "an oven, named in OVEN"
  #|
  #|[need.scale]
  #|probe = "test -e /dev/scale"
  #|says = "a scale"
  #|
  #|[round.fast]
  #|jobs = 8
  #|must = ["program:jq"]
  #|
  #|[round.cloud]
  #|ci = "build"
  #|lacks = { scale = "the runner has none", Knead = "too slow there" }
  #|env = { MODE = "ci" }
  #|
  #|[check.Knead]
  #|category = "Dough"
  #|protects = "the dough's \"feel\""
  #|run = "sh knead.sh"
  #|evidence = [
  #|  "PASS stretch", # one line
  #|  'PASS \fold',
  #|]
  #|needs = ["scale"]
  #|rounds = ["fast", "cloud"]
  #|covers = ["tests/dough_*"]
  #|
  #|[check."Bake all"]
  #|category = "Oven"
  #|protects = "the crust"
  #|run = "sh bake.sh"
  #|evidence = "exit"
  #|needs = ["oven", "login", "program:jq"]
  #|rounds = ["fast"]
  #|no-ci = "the runner has no oven"
  #|limit = 1200
  #|alone = true
  #|after = ["Knead"]
  #|
  #|[check.Taste]
  #|category = "Oven"
  #|protects = "the taste"
  #|run = "sh taste.sh"
  #|evidence = "exit"
  #|needs = []
  #|rounds = []
  #|by-hand = "a person tastes"
  #|
  #|[left-out]
  #|test-smell = "by hand: it takes a nose"

///|
fn faults(text : String) -> Array[(Int32, String)] {
  match @manifest.parse(text) {
    Ok(_) => []
    Err(faults) => faults.map(fault => (fault.line, fault.what))
  }
}

///|
/// The faults of the kitchen with one text of it changed, without lines.
fn spoiled(old : String, new : String) -> Array[String] raise {
  assert_true(kitchen.contains(old))
  faults(kitchen.replace(old~, new~)).map(fault => fault.1)
}

///|
test "a whole file is read into the project" {
  guard @manifest.parse(kitchen) is Ok(project) else {
    fail("refused: \{Repr(faults(kitchen))}")
  }
  assert_eq(project.name, "bakery")
  assert_eq(project.categories, ["Dough", "Oven"])
  assert_eq(project.env, { "CACHE": "{shared}/cache" })
  assert_eq(project.left_out, { "test-smell": "by hand: it takes a nose" })
  assert_eq(project.written, {})
  assert_eq(project.rounds, [
    {
      name: "fast",
      jobs: 8,
      ci: None,
      must: ["program:jq"],
      lacks: {},
      env: {},
    },
    {
      name: "cloud",
      jobs: 1,
      ci: Some("build"),
      must: [],
      lacks: { "scale": "the runner has none", "Knead": "too slow there" },
      env: { "MODE": "ci" },
    },
  ])
  assert_eq(project.checks, [
    {
      name: "Knead",
      category: "Dough",
      protects: "the dough's \"feel\"",
      run: "sh knead.sh",
      evidence: Lines(["PASS stretch", "PASS \\fold"]),
      needs: ["scale"],
      rounds: ["fast", "cloud"],
      by_hand: None,
      by_name: None,
      no_ci: None,
      limit: 600,
      alone: false,
      beside: false,
      after: [],
      covers: ["tests/dough_*"],
    },
    {
      name: "Bake all",
      category: "Oven",
      protects: "the crust",
      run: "sh bake.sh",
      evidence: ExitOnly,
      needs: ["oven", "login", "program:jq"],
      rounds: ["fast"],
      by_hand: None,
      by_name: None,
      no_ci: Some("the runner has no oven"),
      limit: 1200,
      alone: true,
      beside: false,
      after: ["Knead"],
      covers: [],
    },
    {
      name: "Taste",
      category: "Oven",
      protects: "the taste",
      run: "sh taste.sh",
      evidence: ExitOnly,
      needs: [],
      rounds: [],
      by_hand: Some("a person tastes"),
      by_name: None,
      no_ci: None,
      limit: 600,
      alone: false,
      beside: false,
      after: [],
      covers: [],
    },
  ])
}

///|
test "the needs are the project's own, then each built-in it names, once" {
  guard @manifest.parse(kitchen) is Ok(project) else { fail("refused") }
  assert_eq(project.needs.map(need => (need.word, need.probe)), [
    ("oven", "test -n \"$OVEN\""),
    ("scale", "test -e /dev/scale"),
    ("program:jq", ""),
    ("login", ""),
  ])
  assert_true(project.needs.all(need => need.says != ""))
}

///|
test "every fault of a file is named at once by its line" {
  let text =
    #|project = "bakery"
    #|categories = ["Dough"]
    #|color = "red"
    #|
    #|[check.Knead]
    #|category = "Oven"
    #|protects = "the dough
    #|run = "sh knead.sh"
    #|evidence = []
    #|needs = ["yeast"]
    #|rounds = ["fast"]
    #|after = ["Mix"]
  assert_eq(faults(text), [
    (3, "the file has an unknown key `color`"),
    (5, "`check.Knead` has no `limit`, and the file gives none"),
    (6, "`check.Knead` is of the category \"Oven\", which nobody declares"),
    (7, "a string is still open at the end of its line"),
    (9, "`evidence` of `check.Knead` names no line"),
    (10, "`check.Knead` needs \"yeast\", which nobody declares"),
    (11, "`check.Knead` is in the round \"fast\", which nobody declares"),
    (12, "`check.Knead` runs after \"Mix\", which is no check"),
  ])
}

///|
test "every fault carries a fix" {
  guard @manifest.parse("limit = 0\n[check.A]\n[[x]]\nevidence = 3\n")
    is Err(faults) else {
    fail("read")
  }
  assert_true(faults.length() > 4)
  assert_true(faults.all(fault => fault.fix != ""))
}

///|
test "a missing fact refuses the file" {
  assert_eq(faults(""), [
    (1, "the file has no `project`"),
    (1, "the file has no `categories`"),
  ])
  assert_eq(
    faults("project = \"p\"\ncategories = [\"C\"]\nlimit = 9\n[check.A]").map(fault => {
      fault.1
    }),
    [
      "`check.A` has no `category`", "`check.A` has no `protects`", "`check.A` has no `run`",
      "`check.A` has no `evidence`", "`check.A` has no `needs`", "`check.A` has no `rounds`",
    ],
  )
  assert_eq(spoiled("says = \"an oven, named in OVEN\"", ""), [
    "`need.oven` has no `says`",
  ])
}

///|
test "a key nobody knows is refused in every table" {
  assert_eq(spoiled("jobs = 8", "job = 8"), [
    "`round.fast` has an unknown key `job`",
  ])
  assert_eq(spoiled("alone = true", "alon = true"), [
    "`check.Bake all` has an unknown key `alon`",
  ])
  assert_eq(spoiled("[left-out]", "[left_out]"), [
    "the file has an unknown key `left_out`",
  ])
}

///|
test "a value of another kind is refused" {
  assert_eq(spoiled("jobs = 8", "jobs = \"8\""), [
    "`jobs` of `round.fast` is not a whole number from 1",
  ])
  assert_eq(spoiled("limit = 1200", "limit = 0"), [
    "`limit` of `check.Bake all` is not a whole number from 1",
  ])
  assert_eq(spoiled("alone = true", "alone = \"yes\""), [
    "`alone` of `check.Bake all` is not true or false",
  ])
  assert_eq(spoiled("run = \"sh bake.sh\"", "run = \" \""), [
    "`run` of `check.Bake all` is not a text with something in it",
  ])
  assert_eq(spoiled("rounds = [\"fast\"]", "rounds = \"fast\""), [
    "`rounds` of `check.Bake all` is not a list of texts",
  ])
  assert_eq(spoiled("MODE = \"ci\"", "MODE = 1"), [
    "`MODE` of `round.cloud.env` is not a text",
  ])
  assert_eq(spoiled("[check.Taste]", "[check]\nTaste = 1\n[need.nose]"), [
    "`check.Taste` is not a table", "`need.nose` has no `probe`", "`need.nose` has no `says`",
    "`need.nose` has an unknown key `category`", "`need.nose` has an unknown key `protects`",
    "`need.nose` has an unknown key `run`", "`need.nose` has an unknown key `evidence`",
    "`need.nose` has an unknown key `needs`", "`need.nose` has an unknown key `rounds`",
    "`need.nose` has an unknown key `by-hand`",
  ])
}

///|
test "evidence is whole lines, or the word exit" {
  assert_eq(
    spoiled(
      "evidence = \"exit\"\nneeds = []", "evidence = \"PASS\"\nneeds = []",
    ),
    ["`evidence` of `check.Taste` is neither a list of lines nor \"exit\""],
  )
  assert_eq(spoiled("'PASS \\fold'", "\"PASS\\nfold\""), [
    "`evidence` of `check.Knead` holds a text of several lines",
  ])
}

///|
test "a built-in need is not declared again, and an unknown one is refused" {
  assert_eq(
    spoiled(
      "[need.oven]", "[need.login]\nprobe = 'true'\nsays = \"x\"\n[need.oven]",
    ),
    ["`need.login` is a built-in need"],
  )
  assert_eq(
    spoiled(
      "[need.oven]", "[need.\"library:zlib\"]\nprobe = 'true'\nsays = \"x\"\n[need.oven]",
    ),
    ["`need.library:zlib` is a built-in need"],
  )
  assert_eq(spoiled("must = [\"program:jq\"]", "must = [\"program:\"]"), [
    "`round.fast` must have \"program:\", which nobody declares",
  ])
  assert_eq(spoiled("scale = \"the", "stove = \"the"), [
    "`round.cloud` lacks \"stove\", which is no need and no check",
  ])
  for
    word in [
      "login", "app-launch", "screen", "rosetta", "xcode", "program:x86_64-gcc",
      "library:sdl2",
    ] {
    assert_eq(spoiled("needs = []", "needs = [\"\{word}\"]"), [])
  }
}

///|
test "a check in no round says why and so does one in local rounds alone" {
  assert_eq(spoiled("by-hand = \"a person tastes\"", ""), [
    "`check.Taste` is in no round and has no `by-hand`",
  ])
  assert_eq(spoiled("no-ci = \"the runner has no oven\"", ""), [
    "`check.Bake all` is in no CI round and has no `no-ci`",
  ])
  // Without a CI round nothing owes a `no-ci`.
  assert_eq(
    spoiled("ci = \"build\"", "").filter(what => what.contains("no-ci")),
    [],
  )
}

///|
test "a reason for what is not so is refused" {
  assert_eq(
    spoiled("rounds = [\"fast\"]", "rounds = [\"fast\"]\nby-hand = \"x\""),
    ["`check.Bake all` has a `by-hand` and is in a round"],
  )
  assert_eq(spoiled("rounds = [\"fast\"]", "rounds = [\"fast\", \"cloud\"]"), [
    "`check.Bake all` has a `no-ci` and is in a CI round",
  ])
  assert_eq(spoiled("by-hand =", "no-ci = \"x\"\nby-hand ="), [
    "`check.Taste` has a `no-ci` beside its `by-hand`",
  ])
}

///|
test "a check only a person starts is in no round and gives that one reason" {
  let by_name = (rest : String) => {
    spoiled(
      "by-hand = \"a person tastes\"",
      "by-name = \"it takes the screen\"\n" + rest,
    )
  }
  let text = kitchen.replace(old="by-hand =", new="by-name =")
  guard @manifest.parse(text) is Ok(project) else { fail("refused") }
  let taste = project.checks[2]
  assert_eq((taste.by_name, taste.by_hand), (Some("a person tastes"), None))
  assert_eq(by_name("by-hand = \"x\""), [
    "`check.Taste` has a `by-hand` beside its `by-name`",
  ])
  assert_eq(by_name("no-ci = \"x\""), [
    "`check.Taste` has a `no-ci` beside its `by-name`",
  ])
  // In a local round and in a CI one: one fault each.
  assert_eq(spoiled("no-ci = \"the runner has no oven\"", "by-name = \"x\""), [
    "`check.Bake all` has a `by-name` and is in a round",
  ])
  assert_eq(spoiled("covers = [", "by-name = \"x\"\ncovers = ["), [
    "`check.Knead` has a `by-name` and is in a round",
  ])
}

///|
test "a check is beside the others or alone, never both" {
  let text = kitchen.replace(old="covers = [", new="beside = true\ncovers = [")
  guard @manifest.parse(text) is Ok(project) else { fail("refused") }
  assert_eq(project.checks.map(check => (check.beside, check.alone)), [
    (true, false),
    (false, true),
    (false, false),
  ])
  assert_eq(spoiled("alone = true", "alone = true\nbeside = true"), [
    "`check.Bake all` is both `alone` and `beside`",
  ])
  assert_eq(spoiled("alone = true", "alone = false\nbeside = true"), [])
}

///|
test "checks that wait for each other are refused, each circle once" {
  assert_eq(spoiled("covers = [", "after = [\"Bake all\"]\ncovers = ["), [
    "`after` makes a circle: Knead, Bake all, Knead",
  ])
  assert_eq(spoiled("after = [\"Knead\"]", "after = [\"Bake all\"]"), [
    "`after` makes a circle: Bake all, Bake all",
  ])
  // Two ways to one check are no circle.
  assert_eq(
    spoiled("by-hand =", "after = [\"Knead\", \"Bake all\"]\nby-hand ="),
    [],
  )
}

///|
test "a need that a round must have is needed by a check of that round" {
  assert_eq(
    spoiled("must = [\"program:jq\"]", "must = [\"program:jq\", \"xcode\"]"),
    ["`round.fast` must have \"xcode\", which no check of it needs"],
  )
  // A check of another round needs it.
  assert_eq(spoiled("ci = \"build\"", "ci = \"build\"\nmust = [\"oven\"]"), [
    "`round.cloud` must have \"oven\", which no check of it needs",
  ])
}

///|
test "what a round lacks is a check of that round or a need of one" {
  for word in ["oven", "xcode", "Taste"] {
    assert_eq(spoiled("scale = \"the", "\{word} = \"the"), [
      "`round.cloud` lacks \"\{word}\", which is no check of it and no need of one",
    ])
  }
}

///|
test "a check whose needs or rounds are refused brings no fault on its round" {
  assert_eq(spoiled("needs = [\"scale\"]", "needs = 3"), [
    "`needs` of `check.Knead` is not a list of texts",
  ])
  assert_eq(spoiled("rounds = [\"fast\", \"cloud\"]", "rounds = 3"), [
    "`rounds` of `check.Knead` is not a list of texts",
  ])
}

///|
test "written names files the checks write, and never the file itself" {
  let text = kitchen + "\n\n[written]\n\"out/*.txt\" = \"the time of day\"\n"
  guard @manifest.parse(text) is Ok(project) else { fail("refused") }
  assert_eq(project.written, { "out/*.txt": "the time of day" })
  assert_eq(@manifest.written(text), ["out/*.txt"])
  assert_eq(@manifest.written("nonsense\n" + text), ["out/*.txt"])
  assert_eq(@manifest.written(kitchen), [])
  let all = faults(kitchen + "\n\n[written]\n\"**\" = \"all\"\n")
  assert_eq(all.map(fault => fault.1), [
    "`written` holds \"**\", which takes rollcall.toml itself out of the files tested",
  ])
}
