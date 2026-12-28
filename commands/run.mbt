///|
/// The checks asked for, in the file's order, and the round that asked.
fn chosen(
  project : @roll.Project,
  names : Array[String],
  category : String?,
  round : String?,
  missing : Bool,
) -> (Array[@roll.Check], @roll.Round?) raise {
  let ways = [!names.is_empty(), category is Some(_), round is Some(_), missing].filter(way =>
      way,
  )
  if ways.length() != 1 {
    raise usage(
      "say which checks in one way: names, `--category`, `--round` or `--missing`",
      "run",
    )
  }
  known(project, names, "run")
  if category is Some(category) && !project.categories.contains(category) {
    raise usage(
      "no category is named `\{category}`: there are \{project.categories.join(", ")}",
      "run",
    )
  }
  let asked = match round {
    None => None
    Some(name) =>
      match project.rounds.search_by(round => round.name == name) {
        Some(i) => Some(project.rounds[i])
        None =>
          raise usage(
            "no round is named `\{name}`: there are \{project.rounds.map(round => round.name).join(", ")}",
            "run",
          )
      }
  }
  let checks = project.checks.filter(check => {
    missing ||
    names.contains(check.name) ||
    category == Some(check.category) ||
    (round is Some(round) && check.rounds.contains(round))
  })
  (checks, asked)
}

///|
/// One line on stderr. A reader that is gone stops no check.
async fn say(line : String) -> Unit {
  @stdio.stderr.write(@utf8.encode(line + "\n")) catch {
    error => if @async.is_being_cancelled() { raise error }
  }
}

///|
/// What every check of one `rollcall run` shares.
priv struct Here {
  project : @roll.Project
  round : @roll.Round?
  root : String
  env : Map[String, String]
  commit : String
  place : String
  os : String
  ci_run : String?
  /// Where the newest output of each check is left.
  logs : String
  tmp : String
}

///|
async fn run(
  db : String,
  names : Array[String],
  category : String?,
  round : String?,
  missing : Bool,
) -> @wire.Answer {
  let project = project()
  let (checks, round) = chosen(project, names, category, round, missing)
  let root = @fs.realpath(".")
  let commit = @driver.commits(root, "HEAD", most=1)[0]
  let (place, os) = @driver.machine()
  @driver.with_tmp(async fn(tmp) {
    let shared = "\{tmp}/shared"
    @fs.mkdir(shared)
    let env : Map[String, String] = Map([])
    for vars in [Some(project.env), round.map(round => round.env)] {
      for name, value in vars.unwrap_or({}) {
        env[name] = value.replace_all(old="{shared}", new=shared)
      }
    }
    let here = {
      project,
      round,
      root,
      env,
      commit: commit.hash,
      place,
      os,
      ci_run: match @env.get_env_var("GITHUB_RUN_ID") {
        Some(id) if id != "" => Some(id)
        _ => None
      },
      logs: "\{directory(db)}/logs/\{file_name(project.name)}",
      tmp,
    }
    @fs.mkdir(here.logs, recursive=true, allow_existing=true)
    with_store(db, async fn(store) {
      // One only a person starts, and nobody named: told, not started.
      let left = (check : @roll.Check) => {
        names.is_empty() && check.by_name is Some(_)
      }
      let open = if missing || checks.any(left) {
        here.unpassed(checks, @runs.known(store, project.name))
      } else {
        checks
      }
      let passed = if missing { checks.length() - open.length() } else { 0 }
      let unasked = open.filter(left)
      let checks = (if missing { open } else { checks }).filter(check => {
        !left(check)
      })
      let (runs, changed) = here.call(store, checks)
      let ending = @verdict.ending(checks, runs, round, unasked~)
      let lines = ending.lines
      let uncounted = runs.filter(run => run.tree is None)
      if !uncounted.is_empty() {
        lines.push(
          "counts for no commit: \{uncounted.map(run => run.check).join(", ")}",
        )
        lines.push(
          "files that changed meanwhile: \{@view.named(changed)}; when a check only writes a file, declare it under `[written]` in rollcall.toml",
        )
      }
      if passed > 0 {
        lines.push("left out: \{passed} passed for these files before")
      }
      @wire.Answer::new(
        {
          "green": Json::boolean(ending.result is Green),
          "lines": ToJson::to_json(lines),
          "runs": Json::array(runs.map(@record.run_json)),
        },
        words=lines.join("\n"),
        code=match ending.result {
          Green => 0
          Red => @wire.FAILED
          NotAllChecked => @wire.NOT_CHECKED
        },
      )
    })
  })
}

///|
fn directory(path : String) -> String {
  match path.rev_find("/") {
    Some(i) => path[:i].to_owned()
    None => "."
  }
}

///|
fn file_name(name : String) -> String {
  name.replace_all(old="/", new="_")
}

///|
/// Those of `checks` with no pass for the files as they are. One whose need
/// is not here goes the way of any other: asked, not started, and told.
async fn Here::unpassed(
  self : Here,
  checks : Array[@roll.Check],
  runs : Array[@roll.Run],
) -> Array[@roll.Check] {
  let tree = @driver.tested(self.root).tree
  let status = @view.status(
    { ..self.project, checks, },
    runs,
    commit=self.commit,
    tree~,
    history=[(self.commit, tree)],
  )
  status.checks
  .filter(entry => !(entry.state is Some(Pass)))
  .map(entry => entry.check)
}

///|
/// Runs `checks`, as many at once as the round says, each in its turn, and
/// keeps each run as it ends. Answers them, and the files that changed while
/// one ran.
async fn Here::call(
  self : Here,
  store : @db.Store,
  checks : Array[@roll.Check],
) -> (Array[@roll.Run], Array[String]) {
  let jobs = self.round.map_or(1, round => round.jobs)
  let runs = []
  let changed = []
  let ended : @async.Queue[(@roll.Run, Array[String])] = @async.Queue(
    kind=Unbounded,
  )
  @async.with_task_group(async fn(group) {
    let mut pending = checks
    let mut running = []
    while !pending.is_empty() || !running.is_empty() {
      while @order.next(pending, running, jobs) is Some(check) {
        pending = pending.filter(other => other.name != check.name)
        running.push(check)
        group.spawn_bg(() => ended.put(self.one(check)))
      }
      guard !running.is_empty() else {
        fail(
          "no check of \{pending.map(check => check.name).join(", ")} can start",
        )
      }
      let (run, names) = ended.get()
      changed.append(names.filter(name => !changed.contains(name)))
      running = running.filter(check => check.name != run.check)
      runs.push(run)
      @runs.keep(store, { project: self.project.name, runs: [run], }) |> ignore
    }
  })
  changed.sort_by((a, b) => a.lexical_compare(b))
  (runs, changed)
}

///|
/// One check from its needs to its verdict, told on stderr as it goes, and
/// the files that changed meanwhile.
async fn Here::one(
  self : Here,
  check : @roll.Check,
) -> (@roll.Run, Array[String]) {
  let name = file_name(check.name)
  let log = "\{self.tmp}/\{name}.log"
  let before = @driver.tested(self.root)
  say("\{check.name} starts")
  let ran = @driver.run(
    check,
    needs=self.project.needs,
    root=self.root,
    env=self.env,
    log~,
  )
  let after = @driver.tested(self.root)
  let changed = before.differ(after)
  let outcome = match @verdict.outcome(check, ran.needs, ran.did) {
    NotChecked(reasons) =>
      @roll.Outcome::NotChecked(
        reasons.map(reason => {
          if ran.silent.iter().any(need => reason == "needs \{need}") {
            "\{reason}, whose probe did not answer in \{@driver.PROBE_LIMIT} s"
          } else {
            reason
          }
        }),
      )
    outcome => outcome
  }
  let run = @record.clean({
    check: check.name,
    commit: self.commit,
    tree: if before.tree == after.tree {
      Some(after.tree)
    } else {
      None
    },
    outcome,
    at: ran.at,
    seconds: ran.seconds,
    cpu_seconds: ran.cpu_seconds,
    busy: ran.busy,
    place: self.place,
    os: self.os,
    round: self.round.map(round => round.name),
    ci_run: self.ci_run,
    needs: ran.needs,
  })
  let output = if ran.did is NotStarted {
    b""
  } else {
    let output = @fs.read_binary(log)
    @fs.write_binary("\{self.logs}/\{name}.log", output)
    output
  }
  let told = match run.outcome {
    Passed => "passed"
    Failed(why) => {
      // One write, so that two checks' outputs never mix.
      say(
        "\{check.name} printed:\n\{@utf8.decode_lossy(output).trim_end(chars="\n")}",
      )
      "failed: \{why}"
    }
    NotChecked(why) => "not checked: \{why.join("; ")}"
  }
  let seconds = (run.seconds * 10).round() / 10
  say("\{check.name} \{told} (\{seconds} s)")
  if run.tree is None {
    say(
      "\{check.name}: files changed while it ran, so it counts for no commit: \{@view.named(changed)}",
    )
  }
  (run, changed)
}
