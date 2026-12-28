///|
/// Each CI round that no job of `workflows`, the texts of their files, runs:
/// its job is absent, or never says `rollcall run --round <it>`.
pub fn unrun(
  rounds : Array[@roll.Round],
  workflows : Array[String],
) -> Array[@core.Finding] {
  let findings = []
  for round in rounds {
    guard round.ci is Some(job) else { continue }
    let command = "\{@core.binary} run --round \{round.name}"
    let jobs = workflows.filter_map(text => job_lines(text, job))
    if jobs.is_empty() {
      findings.push(@core.Finding::{
        finding: "no workflow has the job `\{job}` of the round `\{round.name}`",
        fix: "add the job to a file of `.github/workflows`, or correct the round's `ci`",
      })
    } else if !jobs
      .iter()
      .any(lines => lines.iter().any(line => says(line, command))) {
      findings.push(@core.Finding::{
        finding: "the CI job `\{job}` never says `\{command}`",
        fix: "run the round in that job with `\{command}`",
      })
    }
  }
  findings
}

///|
/// Whether `line` holds `command` as whole words.
fn says(line : String, command : String) -> Bool {
  (line + " ").contains(command + " ")
}

///|
/// The lines of the job `name`, comments left out: those under `jobs:`
/// indented deeper than the job's own key.
fn job_lines(text : String, name : String) -> Array[String]? {
  let mut jobs = false
  let mut key = 0
  let mut found : Array[String]? = None
  for line in text.split("\n") {
    let line = line.trim_end().to_owned()
    let body = line.trim_start()
    if body == "" || body.has_prefix("#") {
      continue
    }
    let indent = line.length() - body.length()
    if indent == 0 {
      jobs = line == "jobs:"
      key = 0
      continue
    }
    if !jobs {
      continue
    }
    if key == 0 {
      key = indent
    }
    if indent == key {
      if found is Some(_) {
        break
      }
      if body == "\{name}:" {
        found = Some([])
      }
    } else if found is Some(lines) {
      lines.push(line)
    }
  }
  found
}
