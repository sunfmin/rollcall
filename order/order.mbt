///|
/// Whether a check may start beside the `running` ones, of which
/// `with_alone` says one is an `alone` check. `others` says another check
/// could start or is still to end that is not `alone`.
pub fn may_start(
  alone~ : Bool,
  running~ : Int32,
  with_alone~ : Bool,
  others~ : Bool,
  jobs~ : Int32,
) -> Bool where {
  proof_require: 0 <= running && 1 <= jobs,
  proof_ensure: result => {
    !result ||
    (running < jobs && !with_alone && (!alone || (running == 0 && !others)))
  },
  proof_ensure: result => {
    !(running == 0 && !with_alone && !(alone && others)) || result
  },
} {
  if with_alone {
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
/// `alone` one until no other can start.
pub fn next(
  pending : Array[@roll.Check],
  running : Array[@roll.Check],
  jobs : Int32,
) -> @roll.Check? {
  let open = [..pending, ..running].map(check => check.name)
  let ready = pending.filter(check => {
    !check.after.iter().any(name => open.contains(name))
  })
  let others = ready.iter().any(check => !check.alone)
  ready
  .iter()
  .find_first(check => {
    may_start(
      alone=check.alone,
      running=running.length(),
      with_alone=running.iter().any(check => check.alone),
      others~,
      jobs=if jobs < 1 { 1 } else { jobs },
    )
  })
}
