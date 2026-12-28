///|
/// What became of a check, without the reasons. A skip is a check not checked.
#derive(Eq, Debug)
pub(all) enum Kind {
  Pass
  Fail
  Skip
}

///|
/// Whether all of them hold.
pub fn every(
  all : FixedArray[Bool],
) -> Bool where {
  proof_ensure: result => {
    result == (∀ i : Int32, 0 <= i && i < all.length() → all[i])
  },
} {
  for i = 0, good = true; i < all.length(); {
    continue i + 1, good && all[i]
  } nobreak {
    good
  } where {
    proof_invariant: 0 <= i && i <= all.length(),
    proof_invariant: good == (∀ j : Int32, 0 <= j && j < i → all[j]),
  }
}

///|
/// The one path to a pass. `had` is each need of the check, `once` each line
/// of its evidence printed exactly once, `said` whether it printed a line
/// `NOT CHECKED:`, and `code` its exit when it `exited` by itself.
pub fn judge(
  had~ : FixedArray[Bool],
  exited~ : Bool,
  code~ : Int32,
  said~ : Bool,
  once~ : FixedArray[Bool],
) -> Kind where {
  proof_ensure: result => {
    match result {
      Pass =>
        (∀ i : Int32, 0 <= i && i < had.length() → had[i]) &&
        exited &&
        code == 0 &&
        !said &&
        (∀ i : Int32, 0 <= i && i < once.length() → once[i])
      Skip =>
        !(∀ i : Int32, 0 <= i && i < had.length() → had[i]) ||
        (
          exited &&
          said &&
          (
            code == 75 ||
            (
              code == 0 &&
              (∀ i : Int32, 0 <= i && i < once.length() → once[i])
            )
          )
        )
      Fail =>
        (∀ i : Int32, 0 <= i && i < had.length() → had[i]) &&
        (
          !exited ||
          (code != 0 && code != 75) ||
          (code == 75 && !said) ||
          (
            code == 0 &&
            !(∀ i : Int32, 0 <= i && i < once.length() → once[i])
          )
        )
    }
  },
} {
  if !every(had) {
    Skip
  } else if !exited {
    Fail
  } else if code == 75 && said {
    Skip
  } else if code != 0 || !every(once) {
    Fail
  } else if said {
    Skip
  } else {
    Pass
  }
}

///|
/// Whether a round may stay green with this check. `excused` is each need
/// that was missing: in a local round, that `must` does not name it; in a CI
/// round, that `lacks` does. `named` is that `lacks` names the check.
pub fn tolerates(
  kind : Kind,
  ci~ : Bool,
  named~ : Bool,
  excused~ : FixedArray[Bool],
) -> Bool where {
  proof_ensure: result => {
    match kind {
      Pass => result
      Fail => !result
      Skip =>
        result ==
        (
          (ci && named) ||
          (
            (!ci || excused.length() > 0) &&
            (∀ i : Int32, 0 <= i && i < excused.length() → excused[i])
          )
        )
    }
  },
} {
  match kind {
    Pass => true
    Fail => false
    Skip => (ci && named) || ((!ci || excused.length() > 0) && every(excused))
  }
}

///|
/// What one tree's runs say of a check together, given the newest of each
/// place: a failure outweighs a pass, and a pass outweighs a skip. None when
/// there is no run.
pub fn settle(
  runs : FixedArray[Kind],
) -> Kind? where {
  proof_ensure: result => {
    match result {
      None => runs.length() == 0
      Some(Fail) =>
        ∃ i : Int32,
          0 <= i &&
            i < runs.length() &&
            (match runs[i] {
              Fail => true
              _ => false
            })
      Some(Pass) =>
        (∃ i : Int32,
          0 <= i &&
            i < runs.length() &&
            (match runs[i] {
              Pass => true
              _ => false
            })) &&
        (∀ i : Int32,
          0 <= i && i < runs.length() →
          (match runs[i] {
            Fail => false
            _ => true
          }))
      Some(Skip) =>
        runs.length() > 0 &&
        (∀ i : Int32,
          0 <= i && i < runs.length() →
          (match runs[i] {
            Skip => true
            _ => false
          }))
    }
  },
} {
  for i = 0, fail = -1, pass = -1; i < runs.length(); {
    match runs[i] {
      Fail => continue i + 1, i, pass
      Pass => continue i + 1, fail, i
      Skip => continue i + 1, fail, pass
    }
  } nobreak {
    if runs.length() == 0 {
      None
    } else if fail != -1 {
      Some(Fail)
    } else if pass != -1 {
      Some(Pass)
    } else {
      Some(Skip)
    }
  } where {
    proof_invariant: 0 <= i && i <= runs.length(),
    proof_invariant: fail == -1 ||
    (
      0 <= fail &&
      fail < i &&
      (match runs[fail] {
        Fail => true
        _ => false
      })
    ),
    proof_invariant: pass == -1 ||
    (
      0 <= pass &&
      pass < i &&
      (match runs[pass] {
        Pass => true
        _ => false
      })
    ),
    proof_invariant: ∀ j : Int32,
      fail == -1 && 0 <= j && j < i →
      (match runs[j] {
        Fail => false
        _ => true
      }),
    proof_invariant: ∀ j : Int32,
      pass == -1 && 0 <= j && j < i →
      (match runs[j] {
        Pass => false
        _ => true
      }),
  }
}

///|
/// How many checks ended each way. `never` is those with no run.
#derive(Eq, Debug)
pub(all) struct Counts {
  passed : Int32
  failed : Int32
  not_checked : Int32
  never_ran : Int32
}

///|
/// Each check counted once: the four add up to the checks, and all are passed
/// only when each one is.
pub fn tally(
  checks : FixedArray[Kind?],
) -> Counts where {
  proof_ensure: result => {
    0 <= result.passed &&
    0 <= result.failed &&
    0 <= result.not_checked &&
    0 <= result.never_ran &&
    result.passed + result.failed + result.not_checked + result.never_ran ==
    checks.length() &&
    (∀ i : Int32,
      result.passed == checks.length() && 0 <= i && i < checks.length() →
      (match checks[i] {
        Some(Pass) => true
        _ => false
      }))
  },
} {
  for i = 0, passed = 0, failed = 0, not_checked = 0; i < checks.length(); {
    match checks[i] {
      Some(Pass) => continue i + 1, passed + 1, failed, not_checked
      Some(Fail) => continue i + 1, passed, failed + 1, not_checked
      Some(Skip) => continue i + 1, passed, failed, not_checked + 1
      None => continue i + 1, passed, failed, not_checked
    }
  } nobreak {
    {
      passed,
      failed,
      not_checked,
      never_ran: checks.length() - passed - failed - not_checked,
    }
  } where {
    proof_invariant: 0 <= i && i <= checks.length(),
    proof_invariant: 0 <= passed && 0 <= failed && 0 <= not_checked,
    proof_invariant: passed <= i && failed <= i && not_checked <= i,
    proof_invariant: passed + failed + not_checked <= i,
    proof_invariant: ∀ j : Int32,
      passed == i && 0 <= j && j < i →
      (match checks[j] {
        Some(Pass) => true
        _ => false
      }),
  }
}
