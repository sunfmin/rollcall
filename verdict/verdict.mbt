///|
/// What the check's process did.
#derive(Eq, Debug)
pub(all) enum Did {
  /// It ended by itself. `lines` is all it printed.
  Exited(code~ : Int32, lines~ : Array[String])
  /// It was ended at the check's limit, while in the commands `leaves`.
  /// `prompts` are the permissions macOS asked a person for meanwhile.
  PastLimit(leaves~ : Array[String], prompts~ : Array[String])
  /// Nothing was started.
  NotStarted
}

///|
/// The exit of a check that checked nothing and says why.
const NOTHING_CHECKED : Int32 = 75

///|
const MARK = "NOT CHECKED:"

///|
/// The longest reason a record holds, in characters.
pub const REASON_CHARS : Int32 = 200

///|
/// The needs of `check` that are not there, in its order. `asked` holds each
/// need asked just now and whether it was there; one not asked is missing. A
/// check with any is not started.
pub fn missing(check : @roll.Check, asked : Map[String, Bool]) -> Array[String] {
  check.needs.filter(need => asked.get(need) != Some(true))
}

///|
/// Why nothing but a person starts `check`. None for one that a round, a
/// category or `--missing` may start.
pub fn only_by_name(check : @roll.Check) -> String? {
  check.by_name.map(why => {
    one_line("only a person starts it, by its name: \{why}")
  })
}

///|
/// What became of `check`. `@rules.judge` alone decides; the rest is reasons.
pub fn outcome(
  check : @roll.Check,
  asked : Map[String, Bool],
  did : Did,
) -> @roll.Outcome {
  let missing = missing(check, asked)
  let (exit, lines) = match did {
    Exited(code~, lines~) => (Some(code), lines)
    PastLimit(..) | NotStarted => (None, [])
  }
  let said = lines.filter_map(not_checked)
  let evidence = match check.evidence {
    Lines(evidence) => evidence
    ExitOnly => []
  }
  let printed = evidence.map(want => {
    (want, lines.filter(line => line == want).length())
  })
  match
    @rules.judge(
      had=FixedArray::from_array(
        check.needs.map(need => !missing.contains(need)),
      ),
      exited=exit is Some(_),
      code=exit.unwrap_or(0),
      said=said.length() > 0,
      once=FixedArray::from_array(printed.map(line => line.1 == 1)),
    ) {
    Pass => Passed
    Skip =>
      NotChecked(
        if missing.is_empty() {
          said
        } else {
          missing.map(need => one_line("needs \{need}"))
        },
      )
    Fail => Failed(one_line(why(check, did, printed)))
  }
}

///|
/// The reason in a line `NOT CHECKED: <reason>`. An indented line counts, and
/// so does one with no reason: a doubt is never a pass.
fn not_checked(line : String) -> String? {
  guard line.trim().strip_prefix(MARK) is Some(reason) else { return None }
  let reason = one_line(reason.to_owned())
  Some(if reason is "" { "the check gave no reason" } else { reason })
}

///|
fn why(
  check : @roll.Check,
  did : Did,
  printed : Array[(String, Int32)],
) -> String {
  match did {
    NotStarted => "it never started"
    PastLimit(leaves~, prompts~) => {
      let limit = "past its limit of \{check.limit} s"
      // The prompts before the commands: a long reason loses its end.
      let (why, within) = if prompts.is_empty() {
        (limit, ", in")
      } else {
        (
          "\{limit}; macOS was asking a person for \{prompts.join(", ")}",
          "; in",
        )
      }
      if leaves.is_empty() {
        why
      } else {
        "\{why}\{within} \{leaves.join(", ")}"
      }
    }
    Exited(code=NOTHING_CHECKED, ..) =>
      "exit \{NOTHING_CHECKED} without a line \{MARK} <reason>"
    Exited(code~, ..) => {
      let why = if code == 0 { [] } else { ["exit \{code}"] }
      for line in printed {
        match line {
          (_, 1) => ()
          (want, 0) => why.push("no line \"\{want}\"")
          (want, times) => why.push("line \"\{want}\" \{times} times")
        }
      }
      why.join(", ")
    }
  }
}

///|
/// `text` as a record holds a reason: one line, cut at `REASON_CHARS`.
/// Done twice, it changes nothing more.
pub fn one_line(text : String) -> String {
  let line = StringBuilder()
  for char in text {
    line.write_char(if char < ' ' || char == '\u{7f}' { ' ' } else { char })
  }
  let chars = line.to_string().trim().to_owned().to_array()
  if chars.length() > REASON_CHARS {
    String::from_array(chars[:REASON_CHARS - 1]) + "…"
  } else {
    String::from_array(chars)
  }
}
