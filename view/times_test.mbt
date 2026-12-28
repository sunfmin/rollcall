///|
/// Passes of `check` at `place`, one a minute from `from`, by CPU seconds.
fn passes(
  name : String,
  place : String,
  cpu : Array[Double],
  from~ : Int64 = 0,
) -> Array[@roll.Run] {
  cpu.mapi((i, cpu) => {
    ran(name, Passed, place~, minute=from + i.to_int64(), seconds=cpu / 2, cpu~)
  })
}

///|
test "times of two places are never compared, and only passes count for times" {
  let runs = passes("Core", "north", [1, 9, 2])
  runs.append(passes("Core", "south", [40, 60]))
  runs.push(ran("Core", Failed("exit 1"), cpu=500, seconds=500))
  runs.push(ran("Core", NotChecked(["half"]), cpu=0, seconds=0))
  let times = @view.times(project([check("Core")]), runs)
  assert_eq(
    times.checks.map(time => {
      (time.place, time.passes, time.median, time.median_cpu)
    }),
    [("north", 3, 1, 2), ("south", 2, 25, 50)],
  )
}

///|
test "the slowest check of a place comes first, its newest runs too" {
  let runs = passes("Core", "north", [1, 2, 3, 4, 5, 6, 7])
  runs.append(passes("Slow", "north", [30]))
  // The order they are given in says nothing.
  runs.rev_in_place()
  let project = project([check("Core"), check("Slow")])
  let times = @view.times(project, runs)
  assert_eq(times.checks.map(time => time.check), ["Slow", "Core"])
  assert_eq(times.checks[1].last.map(run => run.cpu_seconds), [7, 6, 5, 4, 3])
  assert_eq(
    @view.times(project, runs, check="Core").checks.map(time => time.check),
    ["Core"],
  )
}

///|
test "a check got slower by 1.3 times and 2 seconds of CPU, on one place" {
  let slower = (before : Double, now : Array[Double]) => {
    let cpu = Array::make(10, before)
    cpu.append(now)
    @view.times(project([check("Core")]), passes("Core", "north", cpu)).checks[0].slower
  }
  assert_eq(slower(10, [13, 13, 13]), Some({ now: 13, before: 10, }))
  assert_eq(slower(10, [12.9, 12.9, 12.9]), None)
  // One slow run is no trend.
  assert_eq(slower(10, [10, 90, 10]), None)
  // 1.9 s more, though twice as long.
  assert_eq(slower(1.9, [3.8, 3.8, 3.8]), None)
  assert_eq(slower(2, [4, 4, 4]), Some({ now: 4, before: 2, }))
  // Too few passes before to say.
  let few = passes("Core", "north", [1, 1, 1, 9, 9, 9])
  few.append(passes("Core", "south", Array::make(10, 1)))
  for time in @view.times(project([check("Core")]), few).checks {
    assert_eq(time.slower, None)
  }
}

///|
test "the times in words and JSON" {
  let cpu : Array[Double] = Array::make(10, 10)
  cpu.append([20, 20, 21])
  let runs = passes("Core", "north", cpu)
  runs.append(passes("Slow", "north", [250]))
  runs.append(passes("Core", "south", [3]))
  let project = project([check("Core"), check("Slow")])
  let times = @view.times(project, runs)
  inspect(
    times.words(),
    content=(
      #|north, slowest first
      #|  Slow  median 125.0 s, CPU 250.0 s, of 1 pass; newest first 125.0
      #|  Core  median 5.0 s, CPU 10.0 s, of 13 passes; newest first 10.5 10.0 10.0 5.0 5.0
      #|south, slowest first
      #|  Core  median 1.5 s, CPU 3.0 s, of 1 pass; newest first 1.5
      #|got slower
      #|  Core  on north: CPU 20.0 s in its last 3 passes, 10.0 s in the 10 before
    ),
  )
  let south = @view.times(project, passes("Core", "south", [3]))
  inspect(
    ToJson::to_json(south).stringify(indent=1),
    content=(
      #|{
      #| "checks": [
      #|  {
      #|   "check": "Core",
      #|   "place": "south",
      #|   "passes": 1,
      #|   "median_seconds": 1.5,
      #|   "median_cpu_seconds": 3,
      #|   "last": [
      #|    {
      #|     "at": 1772355600000,
      #|     "commit": "c0",
      #|     "seconds": 1.5,
      #|     "cpu_seconds": 3,
      #|     "busy": 0.5
      #|    }
      #|   ],
      #|   "slower": null
      #|  }
      #| ]
      #|}
    ),
  )
  assert_eq(@view.times(project, []).words(), "no check has passed yet")
}
