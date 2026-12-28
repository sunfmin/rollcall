///|
/// What git prints for `args` in `root`, asked of that repository even when a
/// hook of another started this process.
async fn git(
  root : String,
  args : Array[String],
  env~ : Map[String, String] = {},
  accepted~ : (Int32) -> Bool = code => code == 0,
  stdin~ : @process.ProcessInput = Empty,
) -> String {
  let ran = @process.run(
    "/usr/bin/env",
    [
      "-u",
      "GIT_DIR",
      "-u",
      "GIT_WORK_TREE",
      "-u",
      "GIT_INDEX_FILE",
      "-u",
      "GIT_PREFIX",
      "-u",
      "GIT_OBJECT_DIRECTORY",
      "-u",
      "GIT_ALTERNATE_OBJECT_DIRECTORIES",
      ..env.iter().map(entry => "\{entry.0}=\{entry.1}"),
      "git",
      "-c",
      "core.fsmonitor=false",
      "-c",
      "core.hooksPath=/dev/null",
      ..args,
    ],
    cwd=root,
    stdin~,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  guard accepted(ran.exit_code) else {
    let why = @utf8.decode_lossy(ran.stderr_binary()).trim()
    raise Failed("git \{args[0]} in \{root}: \{why}")
  }
  @utf8.decode_lossy(ran.stdout_binary())
}

///|
/// The files a check ran on, or a commit holds: git's hash of them all, and
/// each path, from `root`, with its mode and content's hash.
///
/// Those that their own rollcall.toml declares under `[written]` are left
/// out. So the hash depends on the files alone: a declaration made later
/// takes no pass from an earlier commit. With none declared it is git's tree.
pub(all) struct Files {
  tree : String
  entries : Map[String, String]
}

///|
/// The paths that are not the same in both, in order.
pub fn Files::differ(self : Files, other : Files) -> Array[String] {
  let all = [..self.entries.keys(), ..other.entries.keys()]
  let paths = all.filter(path => {
    self.entries.get(path) != other.entries.get(path)
  })
  paths.sort_by((a, b) => a.lexical_compare(b))
  paths.dedup()
  paths
}

///|
/// The files as they are now: changes not committed and files not tracked are
/// among them, ignored files are not. Nothing in the repository
/// changes but the times of objects git already has: the index is a copy, and
/// new objects go to a directory that is removed.
pub async fn tested(root : String) -> Files {
  indexed(root, ["add", "--all", "--", ":/"])
}

///|
/// The files of `commit`.
pub async fn committed(root : String, commit : String) -> Files {
  indexed(root, ["read-tree", "--end-of-options", commit])
}

///|
/// The files in the index that git's `fill` makes of a copy of the repository's
/// own.
async fn indexed(root : String, fill : Array[String]) -> Files {
  with_tmp(async fn(tmp) {
    let paths = git(root, [
      "rev-parse", "--path-format=absolute", "--git-path", "index", "--git-path",
      "objects",
    ])
    guard paths.split("\n").collect() is [index, objects, ..] else {
      raise Failed("git rev-parse in \{root}: \{paths}")
    }
    // With its time, by which git knows which files it must read again.
    // Before the first commit there is none, and git makes one.
    ignore(
      @process.run(
        "/bin/cp",
        ["-p", index.to_owned(), "\{tmp}/index"],
        stderr=Discard,
        accepted_exit_code=_ => true,
      ),
    )
    @fs.mkdir("\{tmp}/objects")
    let env = {
      "GIT_INDEX_FILE": "\{tmp}/index",
      "GIT_OBJECT_DIRECTORY": "\{tmp}/objects",
      "GIT_ALTERNATE_OBJECT_DIRECTORIES": objects.to_owned(),
    }
    ignore(git(root, fill, env~))
    // It fails when there is no such file: then none is declared.
    let declared = git(root, ["cat-file", "blob", ":./rollcall.toml"], env~, accepted=_ => {
      true
    })
    let globs = @manifest.written(declared)
    let entries : Map[String, String] = Map([])
    let written = []
    for
      line in git(root, ["ls-files", "--stage", "-z", "--", ":/"], env~).split(
        "\u0000",
      ) {
      guard line.split_once("\t") is Some((entry, path)) else { continue }
      if globs.any(glob => @claims.matches(glob, path)) {
        written.push("\{path}\u0000")
      } else {
        entries[path.to_owned()] = entry.to_owned()
      }
    }
    let list = "\{tmp}/written"
    @fs.write_text(list, written.join(""))
    let remove = ["update-index", "--force-remove", "-z", "--stdin"]
    ignore(git(root, remove, env~, stdin=FromFile(list)))
    { tree: git(root, ["write-tree"], env~).trim().to_owned(), entries, }
  })
}

///|
#derive(Eq, Debug)
pub(all) struct Commit {
  hash : String
  tree : String
}

///|
/// How many commits `commits` reads whole to leave their written files out.
/// Each costs seven git processes: fifty add half a second to a status over
/// 1,700 files, a thousand would add ten, and what they tell is only how long
/// ago a check last passed.
const REDUCED : Int32 = 50

///|
/// The commit `revision` names and those before it, newest first, at most
/// `most`, each with git's own tree. With `written`, for a project that
/// declares some, the newest `REDUCED` have the hash of `Files` instead. A
/// pass of an older commit is then known by the commit it ran on alone.
pub async fn commits(
  root : String,
  revision : String,
  most~ : Int32,
  written~ : Bool = false,
) -> Array[Commit] {
  let printed = git(root, [
    "log",
    "--max-count=\{most}",
    "--format=%H %T",
    "--end-of-options",
    revision,
    "--",
  ])
  let commits : Array[Commit] = [
    for line in printed.split("\n") if line.split_once(" ")
    is Some((hash, tree)) => { hash: hash.to_owned(), tree: tree.to_owned(), }
  ]
  if !written {
    return commits
  }
  let newest = commits.iter().take(REDUCED).to_array()
  let trees = @async.all(
    newest.map(commit => () => committed(root, commit.hash).tree),
    max_concurrency=8,
  )
  for i, tree in trees {
    commits[i] = { ..commits[i], tree, }
  }
  commits
}

///|
/// The tracked files under `root`, relative to it. With `holding`, an
/// extended regular expression, only those with a line that matches.
pub async fn tracked(root : String, holding? : String) -> Array[String] {
  let printed = match holding {
    None => git(root, ["ls-files", "-z"])
    // It exits 1 when no file matches.
    Some(pattern) =>
      git(root, ["grep", "-z", "-l", "-I", "-E", "-e", pattern], accepted=code => {
        code <= 1
      })
  }
  [
    for path in printed.split("\u0000") if path != "" => path.to_owned()
  ]
}

///|
/// The name of this machine, as records call the place, and its system.
pub async fn machine() -> (String, String) {
  let script =
    #|if [ "$(uname -s)" = Darwin ]; then
    #|  scutil --get LocalHostName || hostname -s
    #|  echo "macOS $(sw_vers -productVersion)"
    #|else
    #|  uname -n
    #|  (. /etc/os-release && echo "$PRETTY_NAME") || uname -s
    #|fi
  let ran = @process.run(
    "/bin/sh",
    ["-c", script],
    stdout=Collect,
    stderr=Discard,
    accepted_exit_code=_ => true,
  )
  guard ran.stdout_text().split("\n").collect() is [place, os, ..] else {
    raise Failed("this machine does not say its name")
  }
  (place.to_owned(), os.to_owned())
}
