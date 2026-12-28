///|
/// Where the project's file holds a glob.
#derive(Eq, Debug)
pub(all) enum Home {
  /// `covers` of the check so named.
  Covers(String)
  LeftOut
  Written
}

///|
/// A glob of the project's file. `*` and `?` stay in one directory, `**`
/// crosses them; every other character is itself.
#derive(Eq, Debug)
pub(all) struct Claim {
  home : Home
  glob : String
}

///|
#derive(Eq, Debug)
pub(all) struct Findings {
  /// The tests no claim matches: a file, a package's directory, or a target as
  /// `<file>:<target>`.
  unclaimed : Array[String]
  /// The claims that match no test and no file.
  idle : Array[Claim]
}

///|
/// One thing a check covers or not, and what a claim may call it.
priv struct Test {
  name : String
  called : Array[String]
}

///|
/// What is wrong between the files git tracks, all of them, and the claims of
/// the project. In Rust, Go and MoonBit the package is one test, claimed by
/// its directory or by any file of it that holds tests. A target is claimed by
/// its name alone too, where no other file has one of that name.
pub fn judge(files : Array[File], project : @roll.Project) -> Findings {
  let tests = tests_of(files)
  let claims : Array[Claim] = []
  for check in project.checks {
    for glob in check.covers {
      claims.push({ home: Covers(check.name), glob, })
    }
  }
  for glob in project.left_out.keys() {
    claims.push({ home: LeftOut, glob, })
  }
  fn claimed(test_ : Test) -> Bool {
    claims.any(claim => test_.called.any(name => matches(claim.glob, name)))
  }

  fn idle(claim : Claim) -> Bool {
    !files.any(file => matches(claim.glob, file.path)) &&
    !tests.any(one => one.called.any(name => matches(claim.glob, name)))
  }

  // A written file is no test: only a path makes such an entry good.
  let written = []
  for glob in project.written.keys() {
    if !files.any(file => matches(glob, file.path)) {
      written.push(Claim::{ home: Written, glob, })
    }
  }
  {
    unclaimed: tests.filter(one => !claimed(one)).map(one => one.name),
    idle: [..claims.filter(idle), ..written],
  }
}

///|
fn tests_of(files : Array[File]) -> Array[Test] {
  let crates = files.filter_map(file => {
    match split_path(file.path) {
      (dir, "Cargo.toml") => Some(dir)
      _ => None
    }
  })
  let targets : Array[String] = []
  for file in files {
    if file.holds is Targets(names) {
      targets.append(names)
    }
  }
  let tests = []
  let packages : Map[String, Test] = Map([])
  for file in files {
    match file.holds {
      Nothing => ()
      Targets(names) =>
        for name in names {
          let full = "\{file.path}:\{name}"
          let alone = targets.filter(other => other == name).length() == 1
          tests.push({
            name: full,
            called: if alone {
              [full, name]
            } else {
              [full]
            },
          })
        }
      Tests => {
        let package_ = match kind(file.path) {
          Rust => Some(crate_of(split_path(file.path).0, crates))
          Go | MoonBit => Some(split_path(file.path).0)
          _ => None
        }
        match package_ {
          None => tests.push({ name: file.path, called: [file.path], })
          Some(dir) =>
            if packages.get(dir) is Some(known) {
              known.called.push(file.path)
            } else {
              let test_ = Test::{ name: dir, called: [dir, file.path], }
              packages[dir] = test_
              tests.push(test_)
            }
        }
      }
    }
  }
  tests
}

///|
/// The nearest directory of a Cargo.toml, from `dir` up; `dir` without one.
fn crate_of(dir : String, crates : Array[String]) -> String {
  let mut at = dir
  while !crates.contains(at) {
    if at == "." {
      return dir
    }
    at = split_path(at).0
  }
  at
}

///|
/// Whether `text` is what `glob` names: `*` and `?` stay in a directory, `**`
/// does not, and any other character is itself.
pub fn matches(glob : StringView, text : StringView) -> Bool {
  match glob {
    [] => text.is_empty()
    [.. "**/", .. rest] =>
      matches(rest, text) ||
      (text.split_once("/") is Some((_, below)) && matches(glob, below))
    [.. "**", .. rest] =>
      matches(rest, text) || (text is [_, .. more] && matches(glob, more))
    ['*', .. rest] =>
      matches(rest, text) ||
      (text is [ch, .. more] && ch != '/' && matches(glob, more))
    [one, .. rest] =>
      text is [ch, .. more] &&
      (one == ch || (one == '?' && ch != '/')) &&
      matches(rest, more)
  }
}
