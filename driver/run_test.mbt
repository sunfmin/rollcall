///|
fn check(
  run : String,
  needs~ : Array[String] = [],
  limit~ : Int32 = 20,
) -> @roll.Check {
  {
    name: "sample",
    category: "Samples",
    protects: "nothing",
    run,
    evidence: ExitOnly,
    needs,
    rounds: [],
    by_hand: None,
    no_ci: None,
    limit,
    alone: false,
    after: [],
    covers: [],
  }
}

///|
async fn ran(
  dir : String,
  check : @roll.Check,
  needs~ : Array[@roll.Need] = [],
  env~ : Map[String, String] = {},
  log~ : String = "log",
) -> @driver.Ran {
  @driver.run(check, needs~, root=dir, env~, log="\{dir}/\{log}")
}

///|
/// Whether a process holds `file` open. It is asked by what a process does,
/// since a system may give its number away again.
async fn held(file : String) -> Bool {
  @process.run("/usr/sbin/lsof", ["-t", file], stdout=Discard, stderr=Discard, accepted_exit_code=_ => {
    true
  }).exit_code ==
  0
}

///|
async test "a check runs in the root with its environment, no input, a TMPDIR of its own" {
  @scratch.with_dir("run", dir => {
    let script =
      #|read line && exit 3
      #|echo "$GREETING"
      #|echo "$TMPDIR" >&2
      #|touch here "$TMPDIR/there"
      #|printf 'last\r\n\nno newline'
      #|exit 7
    let ran = ran(dir, check(script), env={
      "GREETING": "hello",
      "TMPDIR": "/x",
    })
    guard ran.did
      is Exited(code=7, lines=["hello", tmp, "last", "", "no newline"]) else {
      fail(@debug.to_string(ran))
    }
    assert_true(@fs.exists("\{dir}/here"))
    assert_not_eq(tmp, "/x")
    assert_false(@fs.exists(tmp))
    assert_eq(ran.needs, {})
  })
}

///|
async test "a check that a signal ends has a shell's code for it" {
  @scratch.with_dir("signal", dir => {
    assert_eq(ran(dir, check("kill -9 $$")).did, Exited(code=137, lines=[]))
  })
}

///|
async test "a check whose need is missing is never started" {
  @scratch.with_dir("missing", dir => {
    let needs : Array[@roll.Need] = [
      { word: "kettle", probe: "test \"$KETTLE\" = on", says: "a kettle", },
      { word: "cup", probe: "false", says: "a cup", },
    ]
    let tea = check("touch started", needs=["kettle", "cup", "program:sh"])
    let env = { "KETTLE": "on" }
    let without = ran(dir, tea, needs~, env~)
    assert_eq(without.needs, {
      "kettle": true,
      "cup": false,
      "program:sh": true,
    })
    assert_eq(without.did, NotStarted)
    assert_false(@fs.exists("\{dir}/started"))
    needs[1] = { ..needs[1], probe: "true", }
    assert_eq(ran(dir, tea, needs~, env~).did, Exited(code=0, lines=[]))
    assert_true(@fs.exists("\{dir}/started"))
  })
}

///|
async test "at its limit a check ends with its whole tree, and only the log holds a leaf's arguments" {
  @scratch.with_dir("limit", dir => {
    let script =
      #|exec 9>held
      #|sh -c 'trap "" TERM; /usr/bin/perl -e "sleep 301" -- --password=hunter2; :' &
      #|sleep 302
      #|echo never
    let ran = ran(dir, check(script, limit=1))
    guard ran.did is PastLimit(leaves~) else { fail(@debug.to_string(ran)) }
    leaves.sort()
    // macOS's `perl` runs the program of its version, such as `perl5.34`.
    guard leaves is [perl, "sleep"] else { fail(@fs.read_text("\{dir}/log")) }
    assert_true(perl.has_prefix("perl") && !perl.contains(" "))
    assert_false(@debug.to_string(ran).contains("hunter2"))
    let log = @fs.read_text("\{dir}/log")
    assert_true(log.contains("-e sleep 301 -- --password=hunter2\n"))
    assert_true(log.contains("sleep 302\n"))
    assert_true(ran.seconds >= 1 && ran.seconds < 3)
    assert_false(held("\{dir}/held"))
  })
}

///|
async test "what a check left behind in sessions of their own ends with it" {
  @scratch.with_dir("left", dir => {
    // Each forks and ends at once, as a daemon does: too quick to be found by
    // looking now and then. macOS hides the environment of its own perl.
    let script =
      #|exec 9>held
      #|for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
      #|  perl -MPOSIX -e 'fork and exit; POSIX::setsid(); sleep 303'
      #|done
      #|echo done
    let ran = ran(dir, check(script))
    assert_eq(ran.did, Exited(code=0, lines=["done"]))
    assert_false(held("\{dir}/held"))
  })
}

///|
async test "what another process started for a check ends with it" {
  @scratch.with_dir("for", dir => {
    // As launchd starts an app: no child of the check, but with its TMPDIR.
    @fs.write_text(
      "\{dir}/app.c",
      "#include <unistd.h>\nint main(void) { sleep(5); }\n",
    )
    ignore(@process.run("cc", ["-o", "app", "app.c"], cwd=dir))
    let script =
      #|echo "$TMPDIR" > tmp.new && mv tmp.new tmp
      #|until [ -e started ]; do sleep 0.02; done
    @async.with_task_group(group => {
      let check = group.spawn(() => ran(dir, check(script)))
      while !@fs.exists("\{dir}/tmp") {
        @async.sleep(10)
      }
      let tmp = @fs.read_text("\{dir}/tmp").trim().to_owned()
      let app = @process.spawn(
        group,
        "\{dir}/app",
        [],
        extra_env={ "TMPDIR": tmp },
        accepted_exit_code=_ => true,
      )
      @fs.write_text("\{dir}/started", "")
      assert_eq(check.wait().did, Exited(code=0, lines=[]))
      // It would have ended by itself with 0.
      assert_not_eq(app.wait(), 0)
    })
  })
}

///|
async test "checks side by side each keep their own time" {
  @scratch.with_dir("side", dir => {
    let burn = "perl -e '1 while (times)[0] + (times)[1] < 0.6'; echo burnt"
    let rans = @async.all([
      () => ran(dir, check("(\{burn}); \{burn}"), log="a"),
      () => ran(dir, check("sleep 1; echo slept"), log="b"),
    ])
    assert_eq(rans[0].did, Exited(code=0, lines=["burnt", "burnt"]))
    assert_eq(rans[1].did, Exited(code=0, lines=["slept"]))
    // Two of 0.6 s in a tree two deep.
    assert_true(rans[0].cpu_seconds >= 1.2 && rans[0].cpu_seconds < 2)
    assert_true(rans[1].cpu_seconds < 0.3)
    assert_true(rans[1].seconds >= 1)
    assert_true(rans[0].busy > 0)
    // Both had started before either ended.
    let apart = (rans[0].at - rans[1].at).to_double().abs() / 1000
    assert_true(apart < 0.9)
  })
}

///|
async test "a run that is cancelled leaves no process and no directory" {
  @scratch.with_dir("cancel", dir => {
    let script =
      #|exec 9>held
      #|echo "$TMPDIR" > tmp
      #|sleep 304
    let stopped = @async.with_timeout_opt(800, () => ran(dir, check(script)))
    assert_true(stopped is None)
    let tmp = @fs.read_text("\{dir}/tmp").trim()
    assert_false(@fs.exists(tmp))
    assert_false(held("\{dir}/held"))
  })
}

///|
async test "a check that cannot start says why" {
  @scratch.with_dir("start", dir => {
    let lost = { ..check("true"), run: "true", }
    let said = @driver.run(
      lost,
      needs=[],
      root="\{dir}/nowhere",
      env={},
      log="\{dir}/log",
    ) catch {
      @driver.Failed(why) => {
        assert_true(why.contains("nowhere"))
        return
      }
      error => raise error
    }
    fail(@debug.to_string(said))
  })
}
