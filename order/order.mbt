///|
/// Whether a check may start. `running` counts those that share the round's
/// jobs, of which `with_alone` says one is an `alone` check; those `beside`
/// are in neither. `others` says another that shares the jobs comes before
/// an `alone` one.
pub fn may_start(
  beside~ : Bool,
  alone~ : Bool,
  running~ : Int32,
  with_alone~ : Bool,
  others~ : Bool,
  jobs~ : Int32,
) -> Bool where {
  proof_require: 0 <= running && 1 <= jobs,
  proof_ensure: result => !beside || result,
  proof_ensure: result => {
    !result ||
    beside ||
    (running < jobs && !with_alone && (!alone || (running == 0 && !others)))
  },
  proof_ensure: result => {
    !(running == 0 && !with_alone && !(alone && others)) || result
  },
} {
  if beside {
    true
  } else if with_alone {
    false
  } else if alone {
    running == 0 && !others
  } else {
    running < jobs
  }
}

///|
/// The check of `pending`, in the order of the file, that starts now beside
/// `running`; None when a running one must end first. A check waits for
/// those under its `after` that are pending or running themselves, and an
/// `alone` one for all that share the jobs, but those that wait for an
/// `alone` one in turn. One `beside` waits for nothing else, and only `after`
/// makes another wait for it.
pub fn next(
  pending : Array[@roll.Check],
  running : Array[@roll.Check],
  jobs : Int32,
) -> @roll.Check? {
  let open = [..pending, ..running].map(check => check.name)
  let ready = pending.filter(check => {
    !check.after.iter().any(name => open.contains(name))
  })
  // `after` makes no circle: the file is refused.
  fn follows_alone(check : @roll.Check) -> Bool {
    check.alone ||
    pending
    .iter()
    .any(other => check.after.contains(other.name) && follows_alone(other))
  }

  let others = pending
    .iter()
    .any(check => !check.beside && !follows_alone(check))
  let sharing = running.filter(check => !check.beside)
  ready
  .iter()
  .find_first(check => {
    may_start(
      beside=check.beside,
      alone=check.alone,
      running=sharing.length(),
      with_alone=sharing.iter().any(check => check.alone),
      others~,
      jobs=if jobs < 1 { 1 } else { jobs },
    )
  })
}
