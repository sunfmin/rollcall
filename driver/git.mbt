///|
/// What git prints for `args` in `root`, asked of that repository even when a
/// hook of another started this process.
async fn git(
  root : String,
  args : Array[String],
  env~ : Map[String, String] = {},
  accepted~ : (Int32) -> Bool = code => code == 0,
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
    stdin=Empty,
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
/// Git's hash of the files of the repository `root` is in, as they are now:
/// changes not committed and files not tracked are in it, ignored files are
/// not. It equals a commit's tree when the files do. The repository is not
/// touched: the index is a copy, and new objects go to a directory that is
/// removed.
pub async fn tested_tree(root : String) -> String {
  with_tmp(tmp => {
    let paths = git(root, [
      "rev-parse", "--path-format=absolute", "--git-path", "index", "--git-path",
      "objects",
    ])
    guard paths.split("\n").collect() is [index, objects, ..] else {
      raise Failed("git rev-parse in \{root}: \{paths}")
    }
    if @fs.exists(index) {
      // With its time, by which git knows which files it must read again.
      ignore(@process.run("/bin/cp", ["-p", index.to_owned(), "\{tmp}/index"]))
    }
    @fs.mkdir("\{tmp}/objects")
    let env = {
      "GIT_INDEX_FILE": "\{tmp}/index",
      "GIT_OBJECT_DIRECTORY": "\{tmp}/objects",
      "GIT_ALTERNATE_OBJECT_DIRECTORIES": objects.to_owned(),
    }
    ignore(git(root, ["add", "--all", "--", ":/"], env~))
    git(root, ["write-tree"], env~).trim().to_owned()
  })
}

///|
#derive(Eq, Debug)
pub(all) struct Commit {
  hash : String
  tree : String
}

///|
/// The commit `revision` names and those before it, newest first, at most
/// `most`.
pub async fn commits(
  root : String,
  revision : String,
  most~ : Int32,
) -> Array[Commit] {
  let printed = git(root, [
    "log",
    "--max-count=\{most}",
    "--format=%H %T",
    "--end-of-options",
    revision,
    "--",
  ])
  [
    for line in printed.split("\n") if line.split_once(" ")
    is Some((hash, tree)) => { hash: hash.to_owned(), tree: tree.to_owned(), }
  ]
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
