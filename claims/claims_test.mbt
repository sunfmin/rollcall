///|
fn check(name : String, covers : Array[String]) -> @roll.Check {
  {
    name,
    category: "Core",
    protects: "the core",
    run: "sh \{name}.sh",
    evidence: ExitOnly,
    needs: [],
    rounds: ["gate"],
    by_hand: None,
    by_name: None,
    no_ci: None,
    limit: 60,
    alone: false,
    beside: false,
    after: [],
    covers,
  }
}

///|
/// The findings for `files` when one check covers `covers`, the idle claims
/// by their globs.
fn judged(
  files : Array[@claims.File],
  covers : Array[String],
  left_out~ : Map[String, String] = Map([]),
  written~ : Map[String, String] = Map([]),
) -> (Array[String], Array[String]) {
  let findings = @claims.judge(files, {
    name: "lantern",
    categories: ["Core"],
    env: Map([]),
    needs: [],
    rounds: [],
    checks: [check("Units", covers)],
    left_out,
    written,
  })
  (findings.unclaimed, findings.idle.map(claim => claim.glob))
}

///|
fn plain(path : String) -> @claims.File {
  @claims.File::new(path, "")
}

///|
fn holds(path : String, text : String) -> @claims.Holds {
  @claims.File::new(path, text).holds
}

///|
test "a script or a Go test is known by its name" {
  for
    path in [
      "test_glow.py", "test_v1.2.py", "tests/glow_test.py", "a/test_glow.sh", "test-glow.js",
      "glow_test.rb", "net/dial_test.go",
    ] {
    assert_eq(holds(path, ""), Tests)
    assert_false(@claims.reads(path))
  }
  for
    path in [
      "tests/glow.py", "latest.sh", "test/glow.sh", "contest_a", "testing.py",
    ] {
    assert_eq(holds(path, "#!/bin/sh"), Nothing)
    assert_false(@claims.reads(path))
  }
}

///|
test "a file of another name for a test is one when an interpreter runs it" {
  for
    path in [
      "tests/test-glow", "glow_test", "test_glow.command", "test_card.png",
    ] {
    assert_true(@claims.reads(path))
    assert_eq(holds(path, "#!/usr/bin/env python3\n"), Tests)
    assert_eq(holds(path, "PNG\n#!/bin/sh\n"), Nothing)
    assert_eq(holds(path, ""), Nothing)
  }
}

///|
test "a Swift file holds tests by its text" {
  assert_true(@claims.reads("Tests/Glow.swift"))
  for
    text in [
      "  func testGlow() {", "@MainActor func test_glow() async {", "@Test func glow() {",
      "@Test(\"glows\")\nfunc glow() {",
    ] {
    assert_eq(holds("Tests/Glow.swift", text), Tests)
  }
  for
    text in [
      "", "func glow() {", "let test = 1", "// func testGlow() {", "@Testable", "func tested = 1",
      "@testable import Lamp",
    ] {
    assert_eq(holds("Tests/test_glow.swift", text), Nothing)
  }
}

///|
test "a Rust or MoonBit file holds tests by its text" {
  for text in ["  #[test]\n  fn glows() {", "#[tokio::test(flavor = \"x\")]"] {
    assert_eq(holds("src/lib.rs", text), Tests)
  }
  for text in ["#[cfg(test)]", "// #[test]", "fn test() {", "#[test_only]"] {
    assert_eq(holds("src/lib.rs", text), Nothing)
  }
  for
    text in [
      "fn a {}\ntest \"glows\" {", "test {", "async test \"x\" {", "test\"x\"{",
    ] {
    assert_eq(holds("lamp/lamp.mbt", text), Tests)
  }
  for
    text in ["fn test_() {}", "  #|test \"x\" {", "tested()", "// test \"x\" {"] {
    assert_eq(holds("lamp/lamp_test.mbt", text), Nothing)
  }
  assert_eq(holds("lamp/README.mbt.md", "```mbt\ntest \"x\" {\n```"), Tests)
}

///|
test "Make's test targets and Swift packages' test targets are named" {
  let make =
    #|.PHONY: test test-glow
    #|test-flags := -v
    #|test-mode ?= a:b
    #|test-opts ::= x
    #|test: build
    #|build test-glow test-$(NAME) test-%: lamp
    #|	test-x: not a rule
    #|testing: x
    #|test-dark:: x
  for path in ["Makefile", "sub/GNUmakefile", "makefile", "rules/unit.mk"] {
    assert_true(@claims.reads(path))
    assert_eq(holds(path, make), Targets(["test", "test-glow", "test-dark"]))
  }
  let manifest =
    #|  .target(name: "Lamp"),
    #|  .testTarget(
    #|    name: "LampTests", dependencies: ["Lamp"]),
    #|  // .testTarget(name: "Old"),
    #|  .testTarget(name: "GlowTests"),
  assert_eq(
    holds("kit/Package.swift", manifest),
    Targets(["LampTests", "GlowTests"]),
  )
  assert_eq(holds("Makefile", "all: x"), Nothing)
}

///|
test "a test no claim matches is found, and a claim that matches nothing" {
  let files = [
    plain("README.md"),
    plain("tests/test_a.py"),
    plain("tests/deep/test_b.py"),
    plain("tests/run.sh"),
  ]
  assert_eq(judged(files, ["tests/*.py"]), (["tests/deep/test_b.py"], []))
  assert_eq(judged(files, ["tests/**"]), ([], []))
  assert_eq(
    judged(files, ["tests/**", "tests/test_c*"]),
    ([], ["tests/test_c*"]),
  )
  // A claim may name a file that no rule knows for a test.
  assert_eq(judged(files, ["tests/**/test_?.py", "tests/run.sh"]), ([], []))
  assert_eq(
    judged(files, ["tests"]),
    (["tests/test_a.py", "tests/deep/test_b.py"], ["tests"]),
  )
}

///|
test "a reason in left-out explains a test, and goes stale as a claim does" {
  let files = [plain("test_a.py"), plain("test_b.py")]
  let left_out = { "test_b.py": "by hand", "test_c.py": "by hand" }
  assert_eq(judged(files, ["test_a.py"], left_out~), ([], ["test_c.py"]))
}

///|
test "an idle claim names its check" {
  let project : @roll.Project = {
    name: "lantern",
    categories: [],
    env: Map([]),
    needs: [],
    rounds: [],
    checks: [check("Units", ["a"]), check("Glow", ["b"])],
    left_out: { "c": "by hand" },
    written: {},
  }
  assert_eq(@claims.judge([], project).idle, [
    { home: Covers("Units"), glob: "a", },
    { home: Covers("Glow"), glob: "b", },
    { home: LeftOut, glob: "c", },
  ])
}

///|
test "a package is claimed whole by its directory or a test file of it" {
  let files = [
    plain("Cargo.toml"),
    plain("lamp/Cargo.toml"),
    @claims.File::new("lamp/src/deep/a.rs", "#[test]"),
    @claims.File::new("lamp/tests/b.rs", "#[test]"),
    @claims.File::new("src/lib.rs", "#[test]"),
    plain("net/a_test.go"),
    plain("net/b_test.go"),
    plain("net/dial/c_test.go"),
    @claims.File::new("wick/wick.mbt", "test {"),
    @claims.File::new("wick/wick_wbtest.mbt", "test {"),
  ]
  assert_eq(judged(files, []), (["lamp", ".", "net", "net/dial", "wick"], []))
  assert_eq(
    judged(files, ["lamp", "net/*.go", "wick/*_wbtest.mbt", "."]),
    (["net/dial"], []),
  )
  // A file of it without tests claims none of it.
  assert_eq(
    judged(files, ["lamp/Cargo.toml", ".", "net/**", "wick"]),
    (["lamp"], []),
  )
}

///|
test "a target is claimed by its name, with its file where two have it" {
  let make = "test:\ntest-glow:\n"
  let one = [@claims.File::new("Makefile", make)]
  assert_eq(judged(one, ["test"]), (["Makefile:test-glow"], []))
  assert_eq(judged(one, ["test*"]), ([], []))
  assert_eq(
    judged(one, ["Makefile"]),
    (["Makefile:test", "Makefile:test-glow"], []),
  )
  let two = [..one, @claims.File::new("kit/Makefile", "test:\n")]
  assert_eq(
    judged(two, ["test", "test-glow"]),
    (["Makefile:test", "kit/Makefile:test"], ["test"]),
  )
  assert_eq(judged(two, ["Makefile:*", "kit/Makefile:test"]), ([], []))
}

///|
test "a glob's star stays in its directory, two cross them" {
  fn matches(glob : String, path : String) -> Bool {
    judged([plain(path)], [glob]).1.is_empty()
  }

  for
    pair in [
      ("a/*", "a/b"),
      ("a/*", "a/"),
      ("*", "ab"),
      ("a*c", "abbc"),
      ("a*c*e", "abcdce"),
      ("**", "a/b/c"),
      ("**/b", "b"),
      ("**/b", "a/a/b"),
      ("a/**/b", "a/b"),
      ("a/**/b", "a/x/y/b"),
      ("a/**", "a/b/c"),
      ("?b", "ab"),
      ("a[1]", "a[1]"),
      ("é*", "éa"),
    ] {
    assert_true(matches(pair.0, pair.1), msg="\{pair.0} \{pair.1}")
  }
  for
    pair in [
      ("a/*", "a/b/c"),
      ("*", "a/b"),
      ("a", "ab"),
      ("ab", "a"),
      ("?", "/"),
      ("a?", "a"),
      ("**/b", "ab"),
      ("a/**/b", "a/xb"),
      ("a/**", "b/c"),
      ("A", "a"),
    ] {
    assert_false(matches(pair.0, pair.1), msg="\{pair.0} \{pair.1}")
  }
}

///|
test "a Swift helper named like a test that takes arguments is no test" {
  let helper = "public static func testDefaults(_ name: String) -> Defaults {"
  assert_eq(
    @claims.File::new("Sources/Names.swift", helper).holds,
    @claims.Holds::Nothing,
  )
  assert_eq(
    @claims.File::new("Tests/A.swift", "  func testOpens() async throws {").holds,
    @claims.Holds::Tests,
  )
}

///|
test "an entry of written that is no tracked file is idle, and claims no test" {
  let files = [plain("test_a.py"), plain("out/table.txt")]
  assert_eq(
    judged(files, [], written={
      "out/*.txt": "a",
      "gone": "b",
      "test_a.py": "c",
    }),
    (["test_a.py"], ["gone"]),
  )
}
