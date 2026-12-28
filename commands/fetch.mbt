///|
/// What `gh` answered: its output, or None when it says the run holds no
/// artifact asked for. Any other failure is a refusal.
async fn gh(args : Array[String]) -> String? {
  let ran = @process.run(
    "gh",
    args,
    stdin=Empty,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  ) catch {
    error if @async.is_being_cancelled() => raise error
    error =>
      raise refuse(
        Unavailable,
        "`gh` cannot be started: \{error}",
        "install the GitHub CLI and sign in with `gh auth login`",
      )
  }
  if ran.exit_code == 0 {
    return Some(@utf8.decode_lossy(ran.stdout_binary()))
  }
  let why = @utf8.decode_lossy(ran.stderr_binary())
  // gh gives these the exit code of every failure.
  if why.contains("no valid artifacts found to download") ||
    why.contains("no artifact matches any of the names or patterns provided") {
    return None
  }
  raise refuse(
    Unavailable,
    "`gh \{args[0]} \{args[1]}` failed: \{@verdict.one_line(why)}",
    "try `gh auth status`, and that the commit is pushed",
  )
}

///|
/// The runs in the artifacts of the CI run `id`, or why they cannot be used.
async fn artifacts(
  id : String,
  project : String,
) -> Result[Array[@roll.Run], String] {
  @driver.with_tmp(async fn(dir) {
    let args = ["run", "download", id, "--pattern", "rollcall*", "--dir", dir]
    if gh(args) is None {
      return Ok([])
    }
    let runs = []
    for artifact in @fs.readdir(dir, sort=true) {
      for file in @fs.readdir("\{dir}/\{artifact}", sort=true) {
        let text = @utf8.decode_lossy(
          @fs.read_binary("\{dir}/\{artifact}/\{file}"),
        )
        match @record.read(text) {
          Err(faults) =>
            return Err(
              "\{artifact}/\{file}: \{faults.map(fault => fault.message).join("; ")}",
            )
          Ok(document) if document.project != project =>
            return Err(
              "\{artifact}/\{file} is of the project `\{document.project}`",
            )
          Ok(document) => runs.append(document.runs)
        }
      }
    }
    Ok(runs)
  })
}

///|
async fn fetch(db : String, commit : String?) -> @wire.Answer {
  let project = project().name
  let commit = @driver.commits(".", commit.unwrap_or("HEAD"), most=1)[0].hash
  let listed = gh([
    "run", "list", "--commit", commit, "--limit", "100", "--json", @github.ci_fields,
  ]).unwrap_or("")
  guard @github.ci_runs(listed) is Some(ci) else {
    raise refuse(
      Unavailable,
      "`gh run list` answered no list of runs",
      "upgrade `gh`",
    )
  }
  let mut new = 0
  let entries = []
  let lines = []
  for run in ci {
    // A run not ended may still leave records: it is fetched again later.
    let (records, fault) = if !run.ended {
      (0, None)
    } else {
      match artifacts(run.id, project) {
        Ok(runs) => {
          new += with_store(db, store => @runs.keep(store, { project, runs, }))
          (runs.length(), None)
        }
        Err(fault) => (0, Some(fault))
      }
    }
    entries.push(
      (
        {
          "run": Json::string(run.id),
          "workflow": Json::string(run.workflow),
          "state": Json::string(run.state),
          "records": Json::number(records.to_double()),
          "fault": fault.map_or(Json::null(), fault => Json::string(fault)),
        } : Json),
    )
    let held = match fault {
      Some(fault) => "its records cannot be read: \{fault}"
      None if records == 0 => "without records"
      None => "\{records} records"
    }
    lines.push("\{run.workflow} \{run.id}, \{run.state}: \{held}")
  }
  lines.push(
    if ci.is_empty() {
      "GitHub knows no run for \{commit}: push it, or wait for CI to start"
    } else {
      "\{new} runs new here"
    },
  )
  @wire.Answer::new(
    {
      "commit": Json::string(commit),
      "new": Json::number(new.to_double()),
      "ci": Json::array(entries),
    },
    words=lines.join("\n"),
  )
}
