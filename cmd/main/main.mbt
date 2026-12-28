///|
/// The help library reads one value for a positional. Every name after
/// `run`'s first becomes its `--also`, option values left as they are.
fn expand(argv : Array[String]) -> Array[String] {
  let args = []
  let mut value = false
  let mut names = 0
  let mut run = false
  for word in argv {
    if value {
      value = false
    } else if word.has_prefix("-") {
      value = word is ("--db" | "--also" | "--category" | "--round")
    } else if run {
      names += 1
      if names > 1 {
        args.push("--also")
      }
    } else if word == "run" {
      run = true
    } else {
      return argv
    }
    args.push(word)
  }
  args
}

///|
/// Prints `answer`, in words or as its one JSON object, and exits with its
/// code.
fn finish(answer : @wire.Answer, json : Bool) -> Unit {
  if json {
    @output.answer(answer.json)
  } else {
    @output.words(answer.words)
  }
  if answer.code != 0 {
    @env.exit(answer.code)
  }
}

///|
/// Entry point: parse argv into a `Request`, carry it to `handle`, print its
/// `Answer` and exit with its code.
async fn main {
  let argv = expand(@env.args()[1:].to_owned())
  if argv == ["--version"] {
    @output.markdown("\{@core.binary} \{version}")
    return
  }
  let manual = manual()
  let json = manual.json(argv)
  let named = manual.command_named(argv)
  let usage = (why, command : String?) => {
    let refusal = @core.Answer::usage(why, command?)
    finish(@wire.Answer::core(refusal), json)
  }
  match manual.parse(argv, env=@env.get_env_vars()) {
    Answer(text) => @output.markdown(text)
    Refused(why) => usage(why, named)
    Run(Help, args) => {
      let page = try {
        match args.values.get("topic") {
          Some([topic, ..]) => manual.topic_help(topic)
          _ => manual.index()
        }
      } catch {
        Faults(faults) => return usage(faults.join("; "), None)
      }
      @output.markdown(page)
    }
    Run(command, args) => {
      let request : @wire.Request = match manual.request(command, args) {
        Ok(object) =>
          @json.from_json(object) catch {
            error => return usage(error.to_string(), named)
          }
        Err(why) => return usage(why, named)
      }
      let db = args.values.get("db").unwrap_or([]).get(0).unwrap_or("")
      let db = @db.path(db, name=@core.binary, env=@env.get_env_vars())
      finish(@commands.handle(request, db~), json)
    }
  }
}
