///|
/// Ends a command early with its answer, a refusal.
priv suberror Stop {
  Stop(@wire.Answer)
}

///|
fn refuse(code : @wire.Refusal, message : String, fix : String) -> Error {
  Stop(@wire.Answer::refuse([{ code, message, fix, }]))
}

///|
/// Answers every command: the one function the binary carries a `Request`
/// to. The project is the directory it runs in, the store the file `db`.
pub async fn handle(request : @wire.Request, db~ : String) -> @wire.Answer {
  answer(request, db) catch {
    Stop(answer) => answer
    @driver.Failed(why) =>
      @wire.Answer::refuse([
        {
          code: Unavailable,
          message: @verdict.one_line(why),
          fix: "run `\{@core.binary}` in the project's git repository, with a commit it has",
        },
      ])
    @db.Newer(..)
    | @db.Expired(..)
    | @db.NotACursor(_)
    | @db.Failed(_) as error => {
      // The skeleton's words for a store that does not open.
      let opened = @service.handle(Doctor, db~)
      @wire.Answer::core(
        if opened is Refused(..) {
          opened
        } else {
          @core.Answer::refuse(
            BadStore,
            "the store `\{db}` cannot be read or written: \{error}",
            "check the disk, or point `--db` at another file",
          )
        },
      )
    }
    error =>
      @wire.Answer::refuse([
        {
          code: Unavailable,
          message: @verdict.one_line(error.to_string()),
          fix: "run `\{@core.binary} doctor`",
        },
      ])
  }
}

///|
async fn answer(request : @wire.Request, db : String) -> @wire.Answer {
  match request {
    Run(check~, also~, category~, round~, missing~) =>
      run(db, [..check.iter(), ..also], category, round, missing)
    Check => check()
    Status(commit~) => status(db, commit)
    List => list(project())
    Times(check~) => {
      let project = project()
      if check is Some(name) {
        known(project, [name], "times")
      }
      let times = @view.times(project, stored(db, project.name), check?)
      @wire.Answer::new(ToJson::to_json(times), words=times.words())
    }
    Fetch(commit~) => fetch(db, commit)
    Export(round~) => {
      let project = project()
      let runs = stored(db, project.name).filter(run => {
        round is None || run.round == round
      })
      @wire.Answer::new(@record.write({ project: project.name, runs, }))
    }
    Import(document~) => {
      let text = if document == "-" {
        @stdio.stdin.read_all()
      } else {
        @fs.read_binary(document) catch {
          error =>
            raise refuse(
              BadInput,
              "`\{document}` cannot be read: \{error}",
              "give the file `\{@core.binary} export` was written to, or `-` for stdin",
            )
        }
      }
      let document = match @record.read(@utf8.decode_lossy(text)) {
        Ok(document) => document
        Err(faults) => raise Stop(@wire.Answer::refuse(faults))
      }
      let runs = document.runs.length()
      let new = with_store(db, store => @runs.keep(store, document))
      @wire.Answer::new(
        {
          "project": Json::string(document.project),
          "runs": Json::number(runs.to_double()),
          "new": Json::number(new.to_double()),
        },
        words="\{document.project}: \{new} new of \{runs} runs",
      )
    }
    Doctor => doctor(db)
    Changes(since~) => @wire.Answer::core(@service.handle(Changes(since~), db~))
    Db(Export) => @wire.Answer::core(@service.handle(Db(Export), db~))
  }
}

///|
async fn[T] with_store(db : String, body : async (@db.Store) -> T) -> T {
  let store = @db.open(db, migrations=@core.migrations)
  defer store.close()
  body(store)
}

///|
async fn stored(db : String, project : String) -> Array[@roll.Run] {
  with_store(db, store => @runs.known(store, project))
}

///|
/// What `rollcall.toml` here says.
async fn project() -> @roll.Project {
  let path = "rollcall.toml"
  let text = @fs.read_text(path) catch {
    error =>
      raise refuse(
        BadFile,
        "no `\{path}` can be read here: \{error}",
        "run in the project's directory, or write the file: `\{@core.binary} help file`",
      )
  }
  match @manifest.parse(text) {
    Ok(project) => project
    Err(faults) =>
      raise Stop(
        @wire.Answer::refuse(
          faults.map(fault => {
            code: BadFile,
            message: "\{path}:\{fault.line}: \{fault.what}",
            fix: fault.fix,
          }),
        ),
      )
  }
}

///|
/// Refuses the `names` that are no check of `project`, all of them at once.
fn known(
  project : @roll.Project,
  names : Array[String],
  command : String,
) -> Unit raise {
  let strange = names.filter(name => {
    !project.checks.iter().any(check => check.name == name)
  })
  if !strange.is_empty() {
    let names = strange.map(name => "`\{name}`").join(", ")
    raise usage("no check is named \{names}", command)
  }
}

///|
fn usage(message : String, command : String) -> Error {
  Stop(@wire.Answer::core(@core.Answer::usage(message, command~)))
}

///|
async fn status(db : String, commit : String?) -> @wire.Answer {
  let project = project()
  let history = @driver.commits(
    ".",
    commit.unwrap_or("HEAD"),
    most=1000,
    written=!project.written.is_empty(),
  )
  let held = @driver.committed(".", history[0].hash)
  let files = if commit is None { @driver.tested(".") } else { held }
  let status = @view.status(
    project,
    stored(db, project.name),
    commit=history[0].hash,
    tree=files.tree,
    history=history.map(commit => (commit.hash, commit.tree)),
    changed=files.differ(held),
  )
  @wire.Answer::new(ToJson::to_json(status), words=status.words())
}

///|
fn list(project : @roll.Project) -> @wire.Answer {
  let lines = []
  for category in project.categories {
    let checks = project.checks.filter(check => check.category == category)
    if checks.is_empty() {
      continue
    }
    lines.push(category)
    for check in checks {
      lines.push("  \{check.name}: \{check.protects}")
      let facts = []
      if !check.needs.is_empty() {
        facts.push("needs \{check.needs.join(", ")}")
      }
      facts.push(
        match check {
          { by_name: Some(why), .. } => "only by its name: \{why}"
          { by_hand: Some(why), .. } => "by hand: \{why}"
          _ => "rounds \{check.rounds.join(", ")}"
        },
      )
      if check.no_ci is Some(why) {
        facts.push("not in CI: \{why}")
      }
      if check.evidence is ExitOnly {
        facts.push("proved by its exit code alone")
      }
      lines.push("    \{facts.join("; ")}")
    }
  }
  let nullable = (text : String?) => {
    text.map_or(Json::null(), text => Json::string(text))
  }
  @wire.Answer::new(
    {
      "project": Json::string(project.name),
      "checks": Json::array(
        project.checks.map(check => {
          "check": Json::string(check.name),
          "category": Json::string(check.category),
          "protects": Json::string(check.protects),
          "run": Json::string(check.run),
          "evidence": match check.evidence {
            Lines(lines) => ToJson::to_json(lines)
            ExitOnly => "exit"
          },
          "needs": ToJson::to_json(check.needs),
          "rounds": ToJson::to_json(check.rounds),
          "by_hand": nullable(check.by_hand),
          "by_name": nullable(check.by_name),
          "no_ci": nullable(check.no_ci),
        }),
      ),
    },
    words=lines.join("\n"),
  )
}

///|
/// `findings` as an answer, exiting `code` when there is one.
fn found(findings : Array[@core.Finding], code~ : Int32) -> @wire.Answer {
  let answer = @wire.Answer::core(
    Doctor(findings=FixedArray::from_array(findings)),
  )
  if findings.is_empty() {
    answer
  } else {
    @wire.Answer::new(answer.json, code~)
  }
}

///|
async fn doctor(db : String) -> @wire.Answer {
  let opened = @service.handle(Doctor, db~)
  guard opened is Doctor(_) else { return @wire.Answer::core(opened) }
  let findings = []
  for program in ["git", "gh"] {
    let looked = @process.run(
      "/bin/sh",
      ["-c", "command -v \{program}"],
      stdout=Discard,
      stderr=Discard,
      accepted_exit_code=_ => true,
    )
    if looked.exit_code != 0 {
      findings.push(@core.Finding::{
        finding: "`\{program}` is not on PATH",
        fix: "install \{program}",
      })
    }
  }
  found(findings, code=0)
}
