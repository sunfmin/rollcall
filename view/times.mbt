///|
/// How long the passes of each check took, place by place.
#derive(Eq, Debug)
pub(all) struct Times {
  /// Places in order of name, the slowest check of each first.
  checks : Array[Time]
}

///|
/// The passes of one check at one place, whatever files they ran on.
#derive(Eq, Debug)
pub(all) struct Time {
  check : String
  place : String
  passes : Int32
  /// Seconds.
  median : Double
  median_cpu : Double
  /// The last five, newest first.
  last : Array[@roll.Run]
  slower : Slower?
}

///|
/// A check that got slower: the median CPU seconds of its last passes and of
/// those before them. A notice, never a failure.
#derive(Eq, Debug)
pub(all) struct Slower {
  now : Double
  before : Double
}

///|
const LAST_SHOWN : Int32 = 5

///|
/// Passes whose median is compared with that of the `BEFORE` ones earlier.
const NOW : Int32 = 3

///|
const BEFORE : Int32 = 10

///|
/// The times of every check of `project`, or of the one named `check`.
pub fn times(
  project : @roll.Project,
  runs : Array[@roll.Run],
  check? : String,
) -> Times {
  let passes : Map[(String, String), Array[@roll.Run]] = Map([])
  for run in runs {
    if run.outcome is Passed &&
      (check is None || check == Some(run.check)) &&
      project.checks.any(known => known.name == run.check) {
      passes.get_or_init((run.place, run.check), () => []).push(run)
    }
  }
  let checks = []
  for key, runs in passes {
    let (place, check) = key
    runs.sort_by((a, b) => b.at.compare(a.at))
    let cpu = runs.map(run => run.cpu_seconds)
    checks.push({
      check,
      place,
      passes: runs.length(),
      median: median(runs.map(run => run.seconds)),
      median_cpu: median(cpu),
      last: runs.iter().take(LAST_SHOWN).to_array(),
      slower: slower(cpu),
    })
  }
  checks.sort_by((a, b) => {
    let place = a.place.lexical_compare(b.place)
    if place != 0 {
      place
    } else if a.median != b.median {
      b.median.compare(a.median)
    } else {
      a.check.lexical_compare(b.check)
    }
  })
  { checks, }
}

///|
/// Whether the CPU seconds of one check's passes at one place, newest first,
/// went up by 1.3 times and by 2 s.
fn slower(cpu : Array[Double]) -> Slower? {
  guard cpu.length() >= NOW + BEFORE else { return None }
  let now = median(cpu[:NOW].to_owned())
  let before = median(cpu[NOW:NOW + BEFORE].to_owned())
  if now >= before * 1.3 && now - before >= 2 {
    Some({ now, before, })
  } else {
    None
  }
}

///|
/// The middle of `values`, at least one, or the mean of the two middle ones.
fn median(values : Array[Double]) -> Double {
  let sorted = values.copy()
  sorted.sort()
  let half = sorted.length() / 2
  if sorted.length() % 2 == 1 {
    sorted[half]
  } else {
    (sorted[half - 1] + sorted[half]) / 2
  }
}
