///|
/// Each permission macOS asked a person for, once, as `<service> for
/// <program>`, from what `log show --style compact` printed of its privacy
/// daemon. One whose program or service the log keeps private is left out.
pub fn prompts(log : String) -> Array[String] {
  let prompts = []
  for line in log.split("\n") {
    guard line.contains("AUTHREQ_PROMPTING") &&
      field(line, "service=") is Some([.. "kTCCService", .. service]) &&
      program(line) is Some(program) else {
      continue
    }
    let prompt = "\{words(service)} for \{program}"
    if !prompts.contains(prompt) {
      prompts.push(prompt)
    }
  }
  prompts
}

///|
/// The program a prompt is about, by its name without the directory: the one
/// macOS names to the person, or else the one that asked.
fn program(line : StringView) -> StringView? {
  ["subject=Sub:{", "binary_path=", "client=", "identifier="]
  .iter()
  .filter_map(key => field(line, key))
  .map(path => path.rev_find("/").map_or(path, at => path[at + 1:]))
  .find_first(name => name != "" && name != "<private>")
}

///|
/// What follows `key` in `line`, up to the end of its field.
fn field(line : StringView, key : String) -> StringView? {
  guard line.find(key) is Some(at) else { return None }
  let rest = line[at + key.length():]
  Some(rest.split_once(",").map_or(rest, pair => pair.0)).map(value => {
    value.split_once("}").map_or(value, pair => pair.0)
  })
}

///|
/// `SystemPolicyRemovableVolumes` as `Removable Volumes`.
fn words(service : StringView) -> String {
  let name = service.strip_prefix("SystemPolicy").unwrap_or(service)
  let words = StringBuilder()
  let mut small = false
  for char in name {
    let capital = char is ('A'..<='Z')
    if capital && small {
      words.write_char(' ')
    }
    words.write_char(char)
    small = !capital
  }
  words.to_string()
}
