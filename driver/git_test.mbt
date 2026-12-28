///|
/// A repository of its own under `dir`, which reads no configuration of the
/// person who runs the tests.
async fn git(dir : String, args : Array[String]) -> String {
  @process.run(
    "git",
    [
      "-c", "user.name=A", "-c", "user.email=a@example.com", "-c", "commit.gpgsign=false",
      ..args,
    ],
    cwd=dir,
    extra_env={ "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1" },
    stdout=Collect,
    stderr=Collect,
  )
  .stdout_text()
  .trim()
  .to_owned()
}

///|
/// Every file under `.git` with its size and time.
async fn inside(dir : String) -> String {
  @process.run(
    "/bin/sh",
    [
      "-c", "find .git -type f -exec ls -lT {} + 2>/dev/null || find .git -type f -exec ls -l --full-time {} +",
    ],
    cwd=dir,
    stdout=Collect,
  ).stdout_text()
}

///|
async fn commit(dir : String, message : String) -> Unit {
  ignore(git(dir, ["add", "--all"]))
  ignore(git(dir, ["commit", "--quiet", "--message", message]))
}

///|
async test "the hash of the tested files is the tree of the commit that holds them" {
  @scratch.with_dir("tree", dir => {
    ignore(git(dir, ["init", "--quiet"]))
    @fs.mkdir("\{dir}/sub")
    @fs.write_text("\{dir}/.gitignore", "build/\n")
    @fs.write_text("\{dir}/a", "one\n")
    // Before the first commit there is no index to copy.
    let first = @driver.tested_tree(dir)
    commit(dir, "first")
    assert_eq(git(dir, ["rev-parse", "HEAD^{tree}"]), first)
    // Changed, staged, untracked, removed and ignored, asked from below.
    @fs.write_text("\{dir}/a", "two\n")
    @fs.write_text("\{dir}/sub/new", "new\n")
    @fs.write_text("\{dir}/staged", "staged\n")
    ignore(git(dir, ["add", "staged"]))
    let before = inside(dir)
    let second = @driver.tested_tree("\{dir}/sub")
    assert_eq(inside(dir), before)
    assert_not_eq(second, first)
    @fs.mkdir("\{dir}/build")
    @fs.write_text("\{dir}/build/out", "ignored\n")
    assert_eq(@driver.tested_tree(dir), second)
    commit(dir, "second")
    assert_eq(@driver.tested_tree(dir), second)
    assert_eq(@driver.commits(dir, "HEAD", most=5), [
      { hash: git(dir, ["rev-parse", "HEAD"]), tree: second, },
      { hash: git(dir, ["rev-parse", "HEAD~1"]), tree: first, },
    ])
    assert_eq(@driver.commits(dir, "HEAD", most=1).length(), 1)
    @fs.remove("\{dir}/sub/new")
    assert_not_eq(@driver.tested_tree(dir), second)
  })
}

///|
async test "a file changed right after it was staged, its size the same, is seen" {
  @scratch.with_dir("racy", dir => {
    ignore(git(dir, ["init", "--quiet"]))
    // Nor may the time the file system itself keeps give it away.
    ignore(git(dir, ["config", "core.trustctime", "false"]))
    @fs.write_text("\{dir}/a", "one\n")
    ignore(git(dir, ["add", "a"]))
    let one = @driver.tested_tree(dir)
    // The same time as the index: only the content tells.
    ignore(
      @process.run(
        "/bin/sh",
        ["-c", "printf 'two\\n' > a; touch -r .git/index a"],
        cwd=dir,
      ),
    )
    assert_not_eq(@driver.tested_tree(dir), one)
  })
}

///|
async test "tracked files are listed, or those that hold a line" {
  @scratch.with_dir("tracked", dir => {
    ignore(git(dir, ["init", "--quiet"]))
    @fs.write_text("\{dir}/caf\u{e9} one.txt", "func testTea() {\n")
    @fs.write_text("\{dir}/b.txt", "nothing\n")
    ignore(git(dir, ["add", "--all"]))
    @fs.write_text("\{dir}/untracked", "func testNo() {\n")
    assert_eq(@driver.tracked(dir), ["b.txt", "caf\u{e9} one.txt"])
    assert_eq(@driver.tracked(dir, holding="func +test[A-Z]"), [
      "caf\u{e9} one.txt",
    ])
    assert_eq(@driver.tracked(dir, holding="no such line"), [])
  })
}

///|
async test "a commit git does not know is refused in git's words" {
  @scratch.with_dir("unknown", dir => {
    ignore(git(dir, ["init", "--quiet"]))
    let found = @driver.commits(dir, "--all", most=1) catch {
      @driver.Failed(why) => {
        assert_true(why.contains("--all"))
        return
      }
      error => raise error
    }
    fail(@debug.to_string(found))
  })
}

///|
async test "the machine says its name and its system" {
  let (place, os) = @driver.machine()
  assert_true(place != "" && !place.contains(" "))
  assert_true(os.contains(" "))
}
