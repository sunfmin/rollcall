///|
/// A thing a machine must have before a check can start: a built-in, such as
/// `login` or `program:jq`, or the project's own word with its probe.
#derive(Eq, Debug)
pub(all) struct Need {
  word : String
  /// One shell line, exit 0 when the machine has it. Empty for a built-in.
  probe : String
  says : String
}

///|
/// How a check proves its pass besides exit 0.
#derive(Eq, Debug)
pub(all) enum Evidence {
  /// Whole lines, each printed exactly once.
  Lines(Array[String])
  /// Exit 0 alone, the weaker proof.
  ExitOnly
}

///|
#derive(Eq, Debug)
pub(all) struct Check {
  name : String
  category : String
  protects : String
  run : String
  evidence : Evidence
  needs : Array[String]
  rounds : Array[String]
  /// Why no round starts it. Given when `rounds` is empty and `by_name` is not.
  by_hand : String?
  /// Why only a person starts it, by its name: nothing else ever does.
  by_name : String?
  /// Why no CI round starts it.
  no_ci : String?
  /// Seconds.
  limit : Int32
  alone : Bool
  /// It takes none of a round's `jobs`. Never with `alone`.
  beside : Bool
  after : Array[String]
  covers : Array[String]
}

///|
/// Checks started together: a gate, or a job of CI.
#derive(Eq, Debug)
pub(all) struct Round {
  name : String
  jobs : Int32
  /// The CI job that runs it. None for a local gate.
  ci : String?
  /// Needs whose absence fails a local round.
  must : Array[String]
  /// Needs or checks this CI round is known to lack, each with its reason.
  lacks : Map[String, String]
  env : Map[String, String]
}

///|
/// What `rollcall.toml` says.
#derive(Eq, Debug)
pub(all) struct Project {
  name : String
  categories : Array[String]
  env : Map[String, String]
  needs : Array[Need]
  rounds : Array[Round]
  /// In the order they start.
  checks : Array[Check]
  /// Tests no check covers, each with its reason.
  left_out : Map[String, String]
  /// Files the checks write, by path or glob, each with why its content is no
  /// input of any check. They are no part of the files tested.
  written : Map[String, String]
}

///|
#derive(Eq, Debug)
pub(all) enum Outcome {
  Passed
  /// Why, in one line.
  Failed(String)
  /// Every reason. Never counts as passed.
  NotChecked(Array[String])
}

///|
/// One run of one check at one place.
#derive(Eq, Debug)
pub(all) struct Run {
  check : String
  commit : String
  /// The files it ran on. None when they changed while it ran.
  tree : String?
  outcome : Outcome
  /// When it started, Unix milliseconds.
  at : Int64
  seconds : Double
  cpu_seconds : Double
  /// The machine's load for each core as it started.
  busy : Double
  place : String
  os : String
  round : String?
  ci_run : String?
  /// Each need asked, and whether it was there.
  needs : Map[String, Bool]
}
