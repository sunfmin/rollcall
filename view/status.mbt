///|
/// What ran for a commit.
#derive(Eq, Debug)
pub(all) struct Status {
  project : String
  commit : String
  tree : String
  /// The files that are not as the commit has them. Empty when the status is
  /// the commit's own.
  changed : Array[String]
  counts : @rules.Counts
  /// Every check, in the project's order.
  checks : Array[Entry]
}

///|
/// One check of a status.
#derive(Eq, Debug)
pub(all) struct Entry {
  check : @roll.Check
  /// None when it never ran for these files, and for a check only a person
  /// starts `Skip` then.
  state : @rules.Kind?
  /// The newest run of each place for these files, places in order of name.
  ran : Array[@roll.Run]
  /// For a check not checked or never ran: the places that have all it needs,
  /// or, when none does, those that lack a part of it.
  could_run : Array[Place]
  /// Its needs some place answered no to and none has.
  nowhere : Array[String]
  /// Its needs no place was ever asked for. With any here or in `nowhere`,
  /// `could_run` is empty.
  never_asked : Array[String]
  /// For a check not passed: its nearest pass of other files.
  last_passed : LastPassed?
}

///|
#derive(Eq, Debug)
pub(all) struct Place {
  name : String
  /// The needs it answered no to.
  lacks : Array[String]
  /// The needs it was never asked for.
  never_asked : Array[String]
}

///|
/// A pass of other files, which never counts.
#derive(Eq, Debug)
pub(all) struct LastPassed {
  run : @roll.Run
  /// The commit it is a pass of, by its files or else by what was checked out.
  commit : String
  commits_ago : Int32
  /// Whether it ran on that commit's own files, not on changed ones.
  exact : Bool
}

///|
/// What ran for the files `tree`, those of `commit`. `history` is each commit
/// with its tree, `commit` first and then what came before it, newest first.
/// `changed` are the files of `tree` that are not as `commit` has them.
pub fn status(
  project : @roll.Project,
  runs : Array[@roll.Run],
  commit~ : String,
  tree~ : String,
  history~ : Array[(String, String)],
  changed~ : Array[String] = [],
) -> Status {
  let places = places(runs)
  let by_check : Map[String, Array[@roll.Run]] = Map([])
  for run in runs {
    by_check.get_or_init(run.check, () => []).push(run)
  }
  let checks = project.checks.map(check => {
    let runs = by_check.get(check.name).unwrap_or([])
    let ran = newest_by_place(runs.filter(run => run.tree == Some(tree)))
    let state = match
      @rules.settle(
        FixedArray::from_array(ran.map(run => kind_of(run.outcome))),
      ) {
      None if check.by_name is Some(_) => Some(@rules.Kind::Skip)
      state => state
    }
    let (could_run, nowhere, never_asked) = match state {
      None | Some(Skip) => could_run(check, ran, places)
      Some(Pass | Fail) => ([], [], [])
    }
    let last_passed = match state {
      Some(Pass) => None
      _ => last_passed(runs, tree, history)
    }
    { check, state, ran, could_run, nowhere, never_asked, last_passed, }
  })
  let counts = @rules.tally(
    FixedArray::from_array(checks.map(entry => entry.state)),
  )
  { project: project.name, commit, tree, changed, counts, checks, }
}

///|
fn kind_of(outcome : @roll.Outcome) -> @rules.Kind {
  match outcome {
    Passed => Pass
    Failed(_) => Fail
    NotChecked(_) => Skip
  }
}

///|
/// The newest run of each place, places in order of name.
fn newest_by_place(runs : Array[@roll.Run]) -> Array[@roll.Run] {
  let newest : Map[String, @roll.Run] = Map([])
  for run in runs {
    match newest.get(run.place) {
      Some(other) if other.at > run.at => ()
      _ => newest[run.place] = run
    }
  }
  let newest = newest.values().to_array()
  newest.sort_by((a, b) => a.place.lexical_compare(b.place))
  newest
}

///|
/// Each place seen, in order of name, with the needs its latest answers say
/// it has.
fn places(runs : Array[@roll.Run]) -> Array[(String, Map[String, Bool])] {
  let places : Map[String, Map[String, Bool]] = Map([])
  let runs = runs.copy()
  runs.sort_by((a, b) => a.at.compare(b.at))
  for run in runs {
    let has = places.get_or_init(run.place, () => Map([]))
    for need, there in run.needs {
      has[need] = there
    }
  }
  let places = places.to_array()
  places.sort_by((a, b) => a.0.lexical_compare(b.0))
  places
}

///|
/// Where `check` could run, its needs no place has though one was asked, and
/// those no place was asked for. A place where it was
/// not checked for these files (`ran`) is one only when a need it missed then
/// is there now.
fn could_run(
  check : @roll.Check,
  ran : Array[@roll.Run],
  places : Array[(String, Map[String, Bool])],
) -> (Array[Place], Array[String], Array[String]) {
  let never_asked = check.needs.filter(need => {
    !places.any(place => place.1.contains(need))
  })
  let nowhere = check.needs.filter(need => {
    !never_asked.contains(need) &&
    !places.any(place => place.1.get(need) == Some(true))
  })
  guard nowhere.is_empty() && never_asked.is_empty() else {
    return ([], nowhere, never_asked)
  }
  let ready = []
  let short = []
  for place in places {
    let (name, has) = place
    let lacks = check.needs.filter(need => has.get(need) == Some(false))
    let never_asked = check.needs.filter(need => !has.contains(need))
    let missed = match ran.search_by(run => run.place == name) {
      Some(i) => ran[i].needs.values().any(there => !there)
      None => true
    }
    if lacks.is_empty() && never_asked.is_empty() {
      if missed {
        ready.push({ name, lacks, never_asked, })
      }
    } else {
      short.push({ name, lacks, never_asked, })
    }
  }
  (if ready.is_empty() { short } else { ready }, [], [])
}

///|
/// The pass nearest in `history` among `runs` of other files than `tree`; of
/// two as near, one on a commit's own files, then the newest.
fn last_passed(
  runs : Array[@roll.Run],
  tree : String,
  history : Array[(String, String)],
) -> LastPassed? {
  let mut best : LastPassed? = None
  for run in runs {
    guard run.outcome is Passed && run.tree != Some(tree) else { continue }
    let same = history.search_by(commit => run.tree == Some(commit.1))
    let exact = same is Some(_)
    let nearest = match same {
      Some(_) => same
      None => history.search_by(commit => commit.0 == run.commit)
    }
    guard nearest is Some(commits_ago) else { continue }
    let rank = (last : LastPassed) => {
      (-last.commits_ago, last.exact, last.run.at)
    }
    let last = { run, commit: history[commits_ago].0, commits_ago, exact, }
    if best is None || (best is Some(other) && rank(last) > rank(other)) {
      best = Some(last)
    }
  }
  best
}
