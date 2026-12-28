///|
#derive(Eq, Debug)
pub(all) enum Result {
  Green
  Red
  /// Nothing failed, and a check asked for outside a round was not checked.
  NotAllChecked
}

///|
/// How checks started together ended.
#derive(Eq, Debug)
pub(all) struct Ending {
  result : Result
  /// A line for each check that did not pass, then one for them all.
  lines : Array[String]
}

///|
/// How `checks` ended, each by its run in `runs`. `round` is the one that
/// started them, `None` when they were asked for otherwise. A check with no
/// run is as red as a failure. `unasked` are those left to a person, who
/// alone starts them: named and counted as not checked, and red for nobody.
pub fn ending(
  checks : Array[@roll.Check],
  runs : Array[@roll.Run],
  round : @roll.Round?,
  unasked~ : Array[@roll.Check] = [],
) -> Ending {
  let lines = []
  let good = []
  let mut passed = 0
  let mut failed = 0
  let mut not_checked = 0
  let mut never_ran = 0
  for check in checks {
    guard runs.search_by(run => run.check == check.name) is Some(i) else {
      never_ran += 1
      good.push(false)
      lines.push("\{check.name} never ran")
      continue
    }
    match runs[i].outcome {
      Passed => {
        passed += 1
        good.push(@rules.tolerates(Pass, ci=false, named=false, excused=[]))
      }
      Failed(why) => {
        failed += 1
        good.push(@rules.tolerates(Fail, ci=false, named=false, excused=[]))
        lines.push("\{check.name} failed: \{why}")
      }
      NotChecked(reasons) => {
        not_checked += 1
        let (tolerated, note) = excuse(runs[i], round)
        good.push(tolerated)
        lines.push("\{check.name} not checked: \{reasons.join("; ")}\{note}")
      }
    }
  }
  let result = if !@rules.every(FixedArray::from_array(good)) {
    Red
  } else if round is None && not_checked > 0 {
    NotAllChecked
  } else {
    Green
  }
  for check in unasked {
    if only_by_name(check) is Some(why) {
      not_checked += 1
      lines.push("\{check.name} not checked: \{why}")
    }
  }
  let word = match result {
    Green => "green"
    Red => "red"
    NotAllChecked => "not all checked"
  }
  let total = [
    match round {
      Some(round) => "\{round.name}: \{word}"
      None => word
    },
  ]
  for
    count in [
      (passed, "passed"),
      (failed, "failed"),
      (not_checked, "not checked"),
      (never_ran, "never ran"),
    ] {
    if count.0 > 0 {
      total.push("\{count.0} \{count.1}")
    }
  }
  lines.push(total.join(", "))
  { result, lines, }
}

///|
/// Whether `round` stays green with `run`, a check not checked, and the words
/// that say why, to follow its reasons.
fn excuse(run : @roll.Run, round : @roll.Round?) -> (Bool, String) {
  guard round is Some(round) else { return (true, "") }
  let missing = [ for need, there in run.needs if !there => need ]
  let ci = round.ci is Some(_)
  let excused = need => {
    if ci {
      round.lacks.contains(need)
    } else {
      !round.must.contains(need)
    }
  }
  let good = @rules.tolerates(
    Skip,
    ci~,
    named=round.lacks.contains(run.check),
    excused=FixedArray::from_array(missing.map(excused)),
  )
  let note = match (ci, good) {
    (true, true) => {
      let known = match round.lacks.get(run.check) {
        Some(reason) => [reason]
        None => missing.filter_map(need => round.lacks.get(need))
      }
      ". Known: \{known.join("; ")}"
    }
    (true, false) => ". lacks names neither the check nor each need"
    (false, true) => ""
    (false, false) => {
      let must = missing.filter(need => round.must.contains(need))
      ". This round must have \{must.join(", ")}"
    }
  }
  (good, note)
}
