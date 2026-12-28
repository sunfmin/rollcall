///|
/// Why a command that reads the project, git, GitHub or a document of runs
/// was refused. `core.Refusal` holds the arguments' and the store's reasons.
#derive(Eq, Debug)
pub(all) enum Refusal {
  BadFile
  BadInput
  UnknownKind
  UnknownVersion
  UnknownField
  Unavailable
}

///|
pub fn Refusal::all() -> Array[Refusal] {
  [BadFile, BadInput, UnknownKind, UnknownVersion, UnknownField, Unavailable]
}

///|
pub impl @help.Table for Refusal with fn code(self) {
  match self {
    BadFile => "bad_file"
    BadInput => "bad_input"
    UnknownKind => "unknown_kind"
    UnknownVersion => "unknown_version"
    UnknownField => "unknown_field"
    Unavailable => "unavailable"
  }
}

///|
pub impl @help.Table for Refusal with fn help(self) {
  match self {
    BadFile =>
      "`rollcall.toml` is missing or wrong: each fault names its line and its fix."
    BadInput =>
      "What `import` read is no document of runs: each fault names the run and the field."
    UnknownKind => "What `import` read is another program's document."
    UnknownVersion =>
      "The document is of a version this binary does not know: upgrade the older `rollcall`."
    UnknownField => "The document holds a field this binary does not know."
    Unavailable =>
      "Git, `gh` or the machine did not answer: the message holds what it said."
  }
}

///|
pub fn Refusal::exit_code(self : Refusal) -> Int32 {
  match self {
    BadFile => 6
    BadInput => 7
    UnknownKind => 7
    UnknownVersion => 7
    UnknownField => 7
    Unavailable => 8
  }
}

///|
/// One reason a command was refused: what happened, and what to do.
#derive(Eq, Debug)
pub(all) struct Fault {
  code : Refusal
  message : String
  fix : String
}

///|
/// A check failed, or a round fails for another reason.
pub const FAILED : Int32 = 10

///|
/// `check` found a test nothing claims, or a claim or CI job that is wrong.
pub const UNCLAIMED : Int32 = 11

///|
/// Nothing failed, and a check asked for outside a round was not checked.
pub const NOT_CHECKED : Int32 = 75

///|
/// What a command answers: its JSON, its words, and its exit code.
pub struct Answer {
  json : Json
  words : String
  code : Int32
}

///|
/// An answer whose words are `words`, else its fields as `help` writes any.
pub fn Answer::new(json : Json, words? : String, code~ : Int32 = 0) -> Answer {
  { json, words: words.unwrap_or_else(() => @help.words(json)), code, }
}

///|
/// An answer of the skeleton's own commands, or a refusal of the store's.
pub fn Answer::core(answer : @core.Answer) -> Answer {
  {
    json: ToJson::to_json(answer),
    words: answer.words(),
    code: answer.exit_code().get(),
  }
}

///|
/// The refusal for `faults`, every one of them; the first one's exit code.
pub fn Answer::refuse(faults : Array[Fault]) -> Answer {
  let error = match faults {
    [fault] => fault.message
    _ => "\{faults.length()} faults"
  }
  Answer::new(
    {
      "error": Json::string(error),
      "faults": Json::array(
        faults.map(fault => {
          "code": Json::string(@help.Table::code(fault.code)),
          "message": Json::string(fault.message),
          "fix": Json::string(fault.fix),
        }),
      ),
    },
    code=match faults {
      [fault, ..] => fault.code.exit_code()
      [] => 1
    },
  )
}
