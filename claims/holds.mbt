///|
/// What a tracked file holds that a check should run.
#derive(Eq, Debug)
pub(all) enum Holds {
  Nothing
  Tests
  /// Named targets, each a test of its own.
  Targets(Array[String])
}

///|
/// A file git tracks.
#derive(Eq, Debug)
pub(all) struct File {
  path : String
  holds : Holds
}

///|
/// What is a test in a file, by its path.
priv enum Kind {
  Swift
  SwiftPackage
  Rust
  MoonBit
  Make
  Go
  /// A script by its extension, a test by its name.
  Script
  /// Named as a test, and a script only when its text says so.
  Unsure
  Other
}

///|
fn split_path(path : String) -> (String, String) {
  match path.rev_split_once("/") {
    Some((dir, name)) => (dir.to_owned(), name.to_owned())
    None => (".", path)
  }
}

///|
fn kind(path : String) -> Kind {
  match split_path(path).1 {
    "Package.swift" => SwiftPackage
    [.., .. ".swift"] => Swift
    [.., .. ".rs"] => Rust
    [.., .. ".mbt"] | [.., .. ".mbt.md"] => MoonBit
    "Makefile" | "makefile" | "GNUmakefile" | [.., .. ".mk"] => Make
    [.., .. "_test.go"] => Go
    name => {
      let (stem, extension) = name.rev_split_once(".").unwrap_or((name, ""))
      if !name.has_prefix("test_") &&
        !name.has_prefix("test-") &&
        !stem.has_suffix("_test") {
        Other
      } else if scripts.contains(extension) {
        Script
      } else {
        Unsure
      }
    }
  }
}

///|
/// The extensions of what a shell or an interpreter runs. A script with any
/// other, or none, is known by its `#!`.
let scripts : Array[StringView] = [
  "sh", "bash", "zsh", "fish", "py", "rb", "pl", "php", "lua", "tcl", "js", "mjs",
  "cjs", "ts", "ps1", "bat", "cmd",
]

///|
/// Whether a file's tests are known only from its text: read it for
/// `File::new`, and no other.
pub fn reads(path : String) -> Bool {
  kind(path) is (Swift | SwiftPackage | Rust | MoonBit | Make | Unsure)
}

///|
/// The file at `path`, from git's root, with `text` in it: "" where `reads`
/// says no. Found by its lines, so a test that a condition or a mark leaves
/// out counts, and one that a macro or a variable makes is not seen.
pub fn File::new(path : String, text : String) -> File {
  fn tests(found : (StringView) -> Bool) -> Holds {
    if text.split("\n").any(found) {
      Tests
    } else {
      Nothing
    }
  }

  fn targets(names : Array[String]) -> Holds {
    if names.is_empty() {
      Nothing
    } else {
      Targets(names)
    }
  }

  let holds = match kind(path) {
    Script | Go => Tests
    Unsure => if text.has_prefix("#!") { Tests } else { Nothing }
    Other => Nothing
    Swift => tests(swift_test)
    Rust => tests(rust_test)
    MoonBit => tests(moonbit_test)
    Make => targets(make_targets(text))
    SwiftPackage => targets(package_targets(text))
  }
  { path, holds, }
}

///|
fn in_name(ch : Char) -> Bool {
  ch is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '_')
}

///|
/// `text` after its first characters that are `part`.
fn past(text : StringView, part : (Char) -> Bool) -> StringView {
  match text {
    [ch, .. rest] if part(ch) => past(rest, part)
    _ => text
  }
}

///|
/// `@Test`, or `func test...()`, which takes nothing: with arguments it is a helper.
fn swift_test(line : StringView) -> Bool {
  if line.trim().has_prefix("//") {
    return false
  }
  // The part before the first mark is no test.
  let marked = line.split("@Test").drop(1)
  let named = line.split("func test").drop(1)
  marked.any(rest => !(rest is [ch, ..] && in_name(ch))) ||
  named.any(rest => past(rest, in_name).has_prefix("()"))
}

///|
/// `#[test]`, or another crate's, such as `#[tokio::test(...)]`.
fn rust_test(line : StringView) -> Bool {
  guard line.trim() is [.. "#[", .. rest] else { return false }
  let end = past(rest, ch => in_name(ch) || ch == ':')
  let name = rest[:rest.length() - end.length()]
  name == "test" || name.has_suffix("::test")
}

///|
fn moonbit_test(line : StringView) -> Bool {
  let line = line.strip_prefix("async ").unwrap_or(line)
  line is [.. "test", ' ' | '"' | '{', ..]
}

///|
/// The rules named `test` or `test-...`, without those that a variable or a
/// pattern names.
fn make_targets(text : String) -> Array[String] {
  let names = []
  for line in text.split("\n") {
    guard !line.has_prefix("\t") &&
      line.split_once(":") is Some((left, right)) &&
      !left.contains_any(chars="=#") &&
      !right.has_prefix("=") &&
      !right.has_prefix(":=") else {
      continue
    }
    for name in left.split(" ") {
      if (name == "test" || name.has_prefix("test-")) &&
        !name.contains_any(chars="$%") &&
        !names.contains(name.to_owned()) {
        names.push(name.to_owned())
      }
    }
  }
  names
}

///|
/// The first text after each `testTarget(`, which is its name.
fn package_targets(text : String) -> Array[String] {
  let code = text
    .split("\n")
    .filter(line => !line.trim().has_prefix("//"))
    .join("\n")
  code
  .split("testTarget(")
  .drop(1)
  .filter_map(rest => {
    guard rest.split_once("\"") is Some((_, name)) &&
      name.split_once("\"") is Some((name, _)) else {
      return None
    }
    Some(name.to_owned())
  })
  .collect()
}
