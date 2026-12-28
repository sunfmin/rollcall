///|
/// `path`'s text; empty for a file git tracks that is gone.
async fn text(path : String) -> String {
  if @fs.exists(path) {
    @utf8.decode_lossy(@fs.read_binary(path))
  } else {
    ""
  }
}

///|
/// What `rollcall check` finds: tests nothing claims, claims that match
/// nothing, and CI rounds their workflow does not run.
async fn check() -> @wire.Answer {
  let project = project()
  let paths = @driver.tracked(".")
  let files = []
  for path in paths {
    let text = if @claims.reads(path) { text(path) } else { "" }
    files.push(@claims.File::new(path, text))
  }
  let judged = @claims.judge(files, project)
  let findings = judged.unclaimed.map(test_ => @core.Finding::{
    finding: "no check covers the test `\{test_}`",
    fix: "name it under `covers` of the check that runs it, or under `[left-out]` with the reason",
  })
  for claim in judged.idle {
    let (home, what) = match claim.home {
      Covers(check) => ("`covers` of the check `\{check}`", "test")
      LeftOut => ("`[left-out]`", "test")
      Written => ("`[written]`", "tracked file")
    }
    findings.push({
      finding: "`\{claim.glob}` in \{home} matches no \{what}",
      fix: "correct it, or take it out",
    })
  }
  let workflows = []
  for path in paths {
    if path.has_prefix(".github/workflows/") {
      workflows.push(text(path))
    }
  }
  findings.append(@github.unrun(project.rounds, workflows))
  found(findings, code=@wire.UNCLAIMED)
}
