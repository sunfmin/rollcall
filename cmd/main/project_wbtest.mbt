///|
/// A project of its own for one test: a git repository with one commit, a
/// store beside it, and the stand-in of `gh` first on PATH.
priv struct Scratch {
  exe : String
  root : String
}

///|
let checks : String =
  #|project = "lantern"
  #|categories = ["Core", "Window"]
  #|limit = 20
  #|
  #|[need.lamp]
  #|probe = "test -e \"$LAMP\""
  #|says = "a lamp"
  #|
  #|[round.gate]
  #|jobs = 4
  #|
  #|[round.mac]
  #|jobs = 1
  #|ci = "mac"
  #|
  #|[check.Units]
  #|category = "Core"
  #|protects = "the parser"
  #|run = "echo PASS units; echo $TMPDIR > ../units"
  #|evidence = ["PASS units"]
  #|needs = ["program:sh"]
  #|rounds = ["gate", "mac"]
  #|
  #|[check.Timer]
  #|category = "Core"
  #|protects = "the timer"
  #|run = "echo the timer is late; exit 3"
  #|evidence = ["PASS timer"]
  #|needs = []
  #|rounds = ["gate"]
  #|no-ci = "slow"
  #|
  #|[check.Glow]
  #|category = "Window"
  #|protects = "how bright the lamp is"
  #|run = "touch ../glowed; echo PASS glow"
  #|evidence = ["PASS glow"]
  #|needs = ["lamp"]
  #|rounds = ["gate"]
  #|no-ci = "a runner has no lamp"
  #|
  #|[check.Colour]
  #|category = "Window"
  #|protects = "the colours"
  #|run = "echo PASS colour; echo NOT CHECKED: the screen is grey"
  #|evidence = ["PASS colour"]
  #|needs = []
  #|rounds = ["gate"]
  #|no-ci = "a runner is grey"
  #|
  #|[check.Stuck]
  #|category = "Core"
  #|protects = "that it ends"
  #|run = "sleep 307; echo late"
  #|evidence = "exit"
  #|needs = []
  #|rounds = ["gate"]
  #|no-ci = "slow"
  #|limit = 1

///|
async fn sh(script : String, cwd~ : String) -> String {
  let ran = @process.run(
    "/bin/sh",
    ["-ec", script],
    cwd~,
    extra_env={ "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1" },
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  guard ran.exit_code == 0 else { fail("\{script}: \{ran.stderr_text()}") }
  ran.stdout_text()
}

///|
async fn with_project(file : String, body : async (Scratch) -> Unit) -> Unit {
  @scratch.with_dir("project", async fn(dir) {
    let root = "\{dir}/lantern"
    @fs.mkdir(root)
    @fs.write_text("\{root}/rollcall.toml", file)
    let commit = "git add -A && git -c user.name=t -c user.email=t@example.com commit -qm one"
    sh("git init -q && \{commit}", cwd=root) |> ignore
    body({ exe: @fs.realpath(binary()), root, })
  })
}

///|
/// What the binary answers `args` in the project: its exit code, stdout and
/// stderr.
async fn Scratch::call(
  self : Scratch,
  args : Array[String],
  env~ : Map[String, String] = {},
  stdin~ : String = "/dev/null",
) -> (Int32, String, String) {
  let path = @env.get_env_var("PATH").unwrap_or("")
  let all = {
    "ROLLCALL_DB": "\{self.root}/../rollcall.db",
    "GITHUB_RUN_ID": "",
    "GH_WORLD": "\{self.root}/../github",
    "LAMP": "\{self.root}/../lamp",
    "PATH": "\{@fs.realpath("tests/standins")}:\{path}",
  }
  for name, value in env {
    all[name] = value
  }
  let ran = @process.run(
    self.exe,
    args,
    cwd=self.root,
    extra_env=all,
    stdin=FromFile(stdin),
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  (ran.exit_code, ran.stdout_text(), ran.stderr_text())
}

///|
/// The check and state of each entry `status --json` answers.
async fn Scratch::states(
  self : Scratch,
  args~ : Array[String] = [],
) -> Array[(String, String)] {
  let (code, out, err) = self.call(["status", "--json", ..args])
  assert_eq((code, err), (0, ""))
  guard @json.parse(out) is { "checks": Array(checks), .. } else { fail(out) }
  checks.map(check => {
    guard check is { "check": String(name), "state": String(state), .. } else {
      fail(check.stringify())
    }
    (name, state)
  })
}

///|
async test "a check whose need is missing is never started, a round keeps every run, and status answers for the commit" {
  with_project(checks, async fn(project) {
    let (code, out, err) = project.call(["run", "--round", "gate"])
    assert_eq(code, 10)
    for
      line in [
        "Timer failed: exit 3, no line \"PASS timer\"", "Glow not checked: needs lamp",
        "Colour not checked: the screen is grey", "Stuck failed: past its limit of 1 s, in sleep",
        "gate: red, 1 passed, 2 failed, 2 not checked",
      ] {
      assert_true(out.contains(line), msg="\{line}\n---\n\{out}")
    }
    // A failed check's output is told whole, and the newest of each is kept.
    assert_true(err.contains("the timer is late"), msg=err)
    let logs = "\{project.root}/../logs/lantern"
    assert_eq(@fs.read_text("\{logs}/Units.log"), "PASS units\n")
    // Its need missing, it was never started.
    assert_false(@fs.exists("\{project.root}/../glowed"))
    // Its TMPDIR was its own, and is gone.
    let tmp = @fs.read_text("\{project.root}/../units").trim().to_owned()
    assert_false(@fs.exists(tmp))
    let expected = [
      ("Units", "passed"),
      ("Timer", "failed"),
      ("Glow", "not_checked"),
      ("Colour", "not_checked"),
      ("Stuck", "failed"),
    ]
    assert_eq(project.states(), expected)
    let words = project.call(["status"]).1
    assert_true(
      words.contains("5 checks: 1 passed, 2 failed, 2 not checked, 0 never ran"),
      msg=words,
    )
    // The same files count under a new commit; other files do not, and the
    // older pass is only shown.
    sh(
      "git -c user.name=t -c user.email=t@example.com commit -q --amend -m two",
      cwd=project.root,
    )
    |> ignore
    assert_eq(project.states(args=["HEAD"]), expected)
    @fs.write_text("\{project.root}/new", "")
    assert_true(project.states().iter().all(entry => entry.1 == "never_ran"))
    let words = project.call(["status"]).1
    assert_true(words.contains("last passed"), msg=words)
  })
}

///|
async test "a check named and not checked exits 75, names not known and two ways of asking are refused" {
  with_project(checks, async fn(project) {
    let (code, out, _) = project.call(["run", "Units", "Glow", "--json"])
    assert_eq(code, 75)
    guard @json.parse(out)
      is {
        "green": False,
        "runs": [
          { "check": "Units", "result": "passed", .. },
          {
            "check": "Glow",
            "result": "not_checked",
            "reasons": ["needs lamp"],
            "needs": { "lamp": False, .. },
            ..
          },
        ],
        ..
      } else {
      fail(out)
    }
    let (code, out, _) = project.call(["run", "Units", "Nought", "Nil"])
    assert_eq(code, 2)
    assert_true(out.contains("no check is named `Nought`, `Nil`"), msg=out)
    assert_eq(project.call(["run"]).0, 2)
    assert_eq(project.call(["run", "Units", "--round", "gate"]).0, 2)
    assert_eq(project.call(["run", "--round", "night"]).0, 2)
    assert_eq(project.call(["run", "--category", "Cellar"]).0, 2)
  })
}

///|
async test "run --missing starts what has no pass for these files and can start here" {
  with_project(checks, async fn(project) {
    assert_eq(project.call(["run", "Units"]).0, 0)
    @fs.remove("\{project.root}/../units")
    let (code, out, _) = project.call(["run", "--missing"])
    assert_eq(code, 10)
    assert_true(out.contains("Glow not checked: needs lamp\n"), msg=out)
    assert_true(
      out.contains("left out: 1 passed for these files before"),
      msg=out,
    )
    assert_false(@fs.exists("\{project.root}/../units"))
    // The lamp comes: the check runs and passes.
    @fs.write_text("\{project.root}/../lamp", "")
    let (_, out, _) = project.call(["run", "--missing"])
    assert_true(out.contains("1 passed, 2 failed"), msg=out)
    assert_eq(project.states()[2], ("Glow", "passed"))
  })
}

///|
async test "a run during which the files changed is kept and counts for no commit" {
  let file = checks.replace(
    old="echo PASS units;",
    new="echo PASS units; date >> made;",
  )
  with_project(file, async fn(project) {
    let (code, _, err) = project.call(["run", "Units"])
    assert_eq(code, 0)
    assert_true(
      err.contains(
        "files changed while it ran, so it counts for no commit: made",
      ),
      msg=err,
    )
    assert_eq(project.states()[0], ("Units", "never_ran"))
    assert_true(project.call(["export"]).1.contains("\"tree\":null"))
  })
}

///|
async test "export and import carry the runs once, and a bad document changes nothing" {
  with_project(checks, async fn(project) {
    let elsewhere = { "ROLLCALL_DB": "\{project.root}/../elsewhere.db" }
    assert_eq(project.call(["run", "Units", "Glow"], env=elsewhere).0, 75)
    let document = "\{project.root}/../document.json"
    @fs.write_text(document, project.call(["export"], env=elsewhere).1)
    let (code, out, _) = project.call(["import", "-", "--json"], stdin=document)
    assert_eq(code, 0)
    assert_eq(@json.parse(out), { "project": "lantern", "runs": 2, "new": 2 })
    assert_eq(
      project.call(["import", document]),
      (0, "lantern: 0 new of 2 runs\n", ""),
    )
    assert_eq(project.states()[0], ("Units", "passed"))
    let text = @fs.read_text(document)
    @fs.write_text(
      document,
      text
      .replace(old="\"passed\"", new="\"fine\"")
      .replace(old="\"not_checked\"", new="\"passed\""),
    )
    let before = project.call(["changes"]).1
    let (code, out, _) = project.call(["import", document])
    assert_eq(code, 7)
    assert_true(
      out.contains("`result` of run 1") && out.contains("`reasons` of run 2"),
      msg=out,
    )
    assert_eq(project.call(["changes"]).1, before)
  })
}

///|
async test "fetch adds CI's runs from their artifacts once, and names the runs that left none" {
  with_project(checks, async fn(project) {
    let ci = {
      "ROLLCALL_DB": "\{project.root}/../ci.db",
      "GITHUB_RUN_ID": "41",
    }
    assert_eq(project.call(["run", "--round", "mac"], env=ci).0, 0)
    let world = "\{project.root}/../github"
    @fs.mkdir("\{world}/artifacts/41/rollcall-mac", recursive=true)
    @fs.mkdir("\{world}/artifacts/42/logs", recursive=true)
    @fs.mkdir("\{world}/artifacts/45/rollcall-mac", recursive=true)
    @fs.write_text(
      "\{world}/artifacts/41/rollcall-mac/rollcall.json",
      project.call(["export", "--round", "mac"], env=ci).1,
    )
    @fs.write_text("\{world}/artifacts/45/rollcall-mac/rollcall.json", "{}")
    let run = (id : String, status : String, conclusion : String) => {
      "{\"databaseId\": \{id}, \"status\": \"\{status}\", \"conclusion\": \"\{conclusion}\", \"workflowName\": \"CI\"}"
    }
    let runs = [
      run("41", "completed", "success"),
      run("42", "completed", "failure"),
      run("43", "completed", "cancelled"),
      run("44", "queued", ""),
      run("45", "completed", "success"),
    ]
    @fs.write_text("\{world}/runs.json", "[\{runs.join(",")}]")
    let (code, out, _) = project.call(["fetch"])
    assert_eq(code, 0)
    assert_eq(out.split("\n").map(line => line.to_owned()).collect(), [
      "CI 41, success: 1 records", "CI 42, failure: without records", "CI 43, cancelled: without records",
      "CI 44, queued: without records", "CI 45, success: its records cannot be read: rollcall-mac/rollcall.json: the document's kind is not `rollcall.runs`",
      "1 runs new here", "",
    ])
    assert_true(project.call(["fetch"]).1.contains("0 runs new here"))
    assert_eq(project.states()[0], ("Units", "passed"))
    let words = project.call(["status"]).1
    assert_true(words.contains("CI run 41"), msg=words)
    let (code, out, _) = project.call(["fetch"], env={
      "TRUEFIT_FAULT": "no-login",
    })
    assert_eq(code, 8)
    assert_true(out.contains("gh auth login"), msg=out)
  })
}

///|
async test "check fails on a test nothing claims, an idle claim and a CI round no workflow runs" {
  let covered = checks.replace(
    old="[check.Timer]",
    new="covers = [\"tests/test_units.py\", \"tests/test_gone.py\"]\n\n[check.Timer]",
  )
  with_project(covered, async fn(project) {
    let script = "mkdir tests; echo 'def test_a(): pass' | tee tests/test_units.py > tests/test_new.py; git add -A"
    sh(script, cwd=project.root) |> ignore
    let (code, out, _) = project.call(["check"])
    assert_eq(code, 11)
    for
      part in [
        "tests/test_new.py", "tests/test_gone.py", "no workflow has the job `mac`",
      ] {
      assert_true(out.contains(part), msg=out)
    }
    assert_false(out.contains("test_units"), msg=out)
  })
}

///|
async test "list and times read the project, a wrong or absent file is refused with its faults" {
  with_project(checks, async fn(project) {
    let (code, out, _) = project.call(["list"])
    assert_eq(code, 0)
    assert_true(
      out.contains(
        "Window\n  Glow: how bright the lamp is\n    needs lamp; rounds gate; not in CI: a runner has no lamp",
      ),
      msg=out,
    )
    assert_true(out.contains("proved by its exit code alone"), msg=out)
    assert_eq(project.call(["times"]), (0, "no check has passed yet\n", ""))
    assert_eq(project.call(["run", "Units"]).0, 0)
    let out = project.call(["times", "Units"]).1
    assert_true(out.contains("Units") && out.contains("median"), msg=out)
    assert_eq(project.call(["times", "Nought"]).0, 2)
    @fs.write_text(
      "\{project.root}/rollcall.toml",
      checks.replace(old="needs = []", new="").replace(old="jobs", new="jbos"),
    )
    let (code, out, _) = project.call(["list", "--json"])
    assert_eq(code, 6)
    guard @json.parse(out) is { "faults": [_, _, ..], .. } else { fail(out) }
    @fs.remove("\{project.root}/rollcall.toml")
    let (code, out, _) = project.call(["status"])
    assert_eq(code, 6)
    assert_true(out.contains("rollcall help file"), msg=out)
  })
}

///|
async test "run --missing exits 75 when nothing can start here, and 0 once every check passed" {
  let file = checks.split("[check.Timer]").collect()[0].to_owned() +
    "[check.Glow]" +
    checks.split("[check.Glow]").collect()[1].split("[check.Colour]").collect()[0].to_owned()
  with_project(file, async fn(project) {
    assert_eq(project.call(["run", "Units"]).0, 0)
    let words = "Glow not checked: needs lamp\nnot all checked, 1 not checked\nleft out: 1 passed for these files before\n"
    let (code, out, _) = project.call(["run", "--missing"])
    assert_eq((code, out), (75, words))
    @fs.write_text("\{project.root}/../lamp", "")
    assert_eq(project.call(["run", "--missing"]).0, 0)
    let (code, out, _) = project.call(["run", "--missing"])
    assert_eq(
      (code, out),
      (0, "green\nleft out: 2 passed for these files before\n"),
    )
  })
}

///|
/// Two checks of one round, the second of which writes a tracked file.
let writing : String =
  #|project = "lantern"
  #|categories = ["Core"]
  #|limit = 20
  #|
  #|[round.gate]
  #|jobs = 1
  #|
  #|[check.Units]
  #|category = "Core"
  #|protects = "the parser"
  #|run = "true"
  #|evidence = "exit"
  #|needs = []
  #|rounds = ["gate"]
  #|
  #|[check.Shades]
  #|category = "Core"
  #|protects = "the table of shades"
  #|run = "for n in 1 2 3 4 5 6 7; do date +%s%N$$ > shades/$n.txt; done"
  #|evidence = "exit"
  #|needs = []
  #|rounds = ["gate"]

///|
async fn with_shades(file : String, body : async (Scratch) -> Unit) -> Unit {
  with_project(file, async fn(project) {
    let script = "mkdir shades; for n in 1 2 3 4 5 6 7; do echo old > shades/$n.txt; done; git add -A; git -c user.name=t -c user.email=t@example.com commit -qm shades"
    sh(script, cwd=project.root) |> ignore
    body(project)
  })
}

///|
async test "a file declared as written takes no pass away, and one not declared is named with its fix" {
  let passed = [("Units", "passed"), ("Shades", "passed")]
  let never = [("Units", "never_ran"), ("Shades", "never_ran")]
  let declared = writing +
    "\n\n[written]\n\"shades/*.txt\" = \"Shades writes the time into them\"\n"
  with_shades(declared, async fn(project) {
    let (code, out, _) = project.call(["run", "--round", "gate"])
    assert_eq((code, out), (0, "gate: green, 2 passed\n"))
    assert_true(
      sh("git status --short", cwd=project.root).contains("shades/1.txt"),
    )
    assert_eq(project.states(), passed)
    assert_eq(project.states(args=["HEAD"]), passed)
    assert_false(project.call(["status"]).1.contains("differ"))
    // The new content committed keeps them, and any other file does not.
    let commit = "git add -A; git -c user.name=t -c user.email=t@example.com commit -qm"
    sh("\{commit} times", cwd=project.root) |> ignore
    assert_eq(project.states(args=["HEAD"]), passed)
    sh("echo new > lamp.txt; \{commit} lamp", cwd=project.root) |> ignore
    assert_eq(project.states(args=["HEAD"]), never)
    let words = project.call(["status"]).1
    assert_true(words.contains("last passed 1 commit ago, on"), msg=words)
    assert_eq(project.call(["check"]).0, 0)
    @fs.write_text(
      "\{project.root}/rollcall.toml",
      declared + "\"tints/*\" = \"gone\"\n",
    )
    let (code, out, _) = project.call(["check"])
    assert_eq(code, 11)
    assert_true(out.contains("`tints/*` in `[written]`"), msg=out)
  })
  with_shades(writing, async fn(project) {
    let (code, out, err) = project.call(["run", "--round", "gate"])
    assert_eq(code, 0)
    let names = "shades/1.txt, shades/2.txt, shades/3.txt, shades/4.txt, shades/5.txt and 2 more"
    assert_true(
      out.contains("counts for no commit: Shades") &&
      out.contains(names) &&
      out.contains("[written]"),
      msg=out,
    )
    assert_true(err.contains(names), msg=err)
    assert_eq(project.states(), never)
    assert_eq(project.states(args=["HEAD"]), [
      ("Units", "passed"),
      ("Shades", "never_ran"),
    ])
    let words = project.call(["status"]).1
    let second = words.split("\n").collect()[1].to_owned()
    assert_eq(second, "7 working files differ from the commit: \{names}")
    assert_true(words.contains("next: rollcall run --missing"), msg=words)
  })
}

///|
/// Three checks, the last of which only a person starts.
let filmed : String =
  #|project = "lantern"
  #|categories = ["Core"]
  #|limit = 20
  #|
  #|[round.gate]
  #|jobs = 1
  #|
  #|[check.Long]
  #|category = "Core"
  #|protects = "a day of use"
  #|run = "until [ -e ../sped ]; do sleep 0.02; done"
  #|evidence = "exit"
  #|needs = []
  #|rounds = ["gate"]
  #|beside = true
  #|
  #|[check.Speed]
  #|category = "Core"
  #|protects = "how fast the timer starts"
  #|run = "touch ../sped"
  #|evidence = "exit"
  #|needs = []
  #|rounds = ["gate"]
  #|alone = true
  #|
  #|[check.Film]
  #|category = "Core"
  #|protects = "how it looks"
  #|run = "touch ../filmed"
  #|evidence = "exit"
  #|needs = []
  #|rounds = []
  #|by-name = "it takes the screen"

///|
async test "a check only a person starts runs by its name alone, and is named as not checked till then" {
  with_project(filmed, async fn(project) {
    let film = "Film not checked: only a person starts it, by its name: it takes the screen\n"
    // Long ends only once Speed, which is `alone`, ran beside it.
    let (code, out, _) = project.call(["run", "--round", "gate"])
    assert_eq((code, out), (0, "gate: green, 2 passed\n"))
    let (code, out, _) = project.call(["run", "--category", "Core"])
    assert_eq((code, out), (0, "\{film}green, 2 passed, 1 not checked\n"))
    let missing = () => project.call(["run", "--missing"])
    assert_eq(
      missing(),
      (
        0,
        "\{film}green, 1 not checked\nleft out: 2 passed for these files before\n",
        "",
      ),
    )
    assert_false(@fs.exists("\{project.root}/../filmed"))
    let words = project.call(["status"]).1
    assert_true(
      words.contains("not checked\n  Film  only a person starts it") &&
      !words.contains("next:"),
      msg=words,
    )
    let list = project.call(["list"]).1
    assert_true(
      list.contains("only by its name: it takes the screen"),
      msg=list,
    )
    // A person does, and then it counts as any other.
    assert_eq(project.call(["run", "Film"]).1, "green, 1 passed\n")
    assert_true(@fs.exists("\{project.root}/../filmed"))
    assert_eq(
      missing(),
      (0, "green\nleft out: 3 passed for these files before\n", ""),
    )
    let (code, out, _) = project.call(["run", "--category", "Core"])
    assert_eq((code, out), (0, "green, 2 passed\n"))
  })
}
