///|
/// The machine or git did not do what was asked, and why.
#derive(Eq, Debug)
pub(all) suberror Failed {
  Failed(String)
}

///|
#borrow(path)
extern "c" fn mkdtemp(path : FixedArray[Byte]) -> Bool = "rollcall_mkdtemp"

///|
/// The load of the last minute for each core.
extern "c" fn busy() -> Double = "rollcall_busy"

///|
/// `body` on a new, empty directory, which is gone when `body` ends, however
/// it ends.
pub async fn[T] with_tmp(body : async (String) -> T) -> T {
  let base = match @env.get_env_var("TMPDIR") {
    None | Some("") => "/tmp"
    Some(dir) => dir.trim_end(chars="/").to_owned()
  }
  let path = c_string("\{base}/rollcall.XXXXXXXX").to_fixedarray()
  if !mkdtemp(path) {
    raise Failed("cannot make a directory in \{base}")
  }
  let dir = @utf8.decode_lossy(Bytes::from_array(path[:path.length() - 1]))
  defer @async.protect_from_cancel(() => remove(dir))
  body(dir)
}

///|
/// A cache may hold directories nobody may write, so it asks for leave when
/// `rm` was refused. What still stays is no reason to fail a check.
async fn remove(dir : String) -> Unit {
  let script = "rm -rf \"$1\" || { chmod -R u+rwx \"$1\"; rm -rf \"$1\"; }"
  ignore(
    @process.run(
      "/bin/sh",
      ["-c", script, "sh", dir],
      stdout=Discard,
      stderr=Discard,
      accepted_exit_code=_ => true,
    ),
  )
}

///|
/// One check as this process just met it: what `@roll.Run` holds beside the
/// commit and the machine.
#derive(Eq, Debug)
pub(all) struct Ran {
  /// Each need asked, and whether it was there.
  needs : Map[String, Bool]
  /// Those of them whose probe gave no answer in `PROBE_LIMIT` seconds.
  silent : Array[String]
  did : @verdict.Did
  /// When it started, Unix milliseconds.
  at : Int64
  seconds : Double
  /// Of the shell and every process that was waited for in its tree.
  cpu_seconds : Double
  busy : Double
}

///|
/// Asks the needs of `check` now, in this process's own session, and starts
/// it only when all are there. It runs in `root` with `env` over this
/// process's environment, a `TMPDIR` of its own and no input, and prints to
/// the file `log`. `needs` are the project's own.
///
/// At its limit the check is ended. Whatever ends this, cancelling included,
/// no process the check started is left. Any number may run side by side.
pub async fn run(
  check : @roll.Check,
  needs~ : Array[@roll.Need],
  root~ : String,
  env~ : Map[String, String],
  log~ : String,
) -> Ran {
  let answers = @async.all(
    check.needs.map(word => () => ask(word, needs~, root~, env~)),
  )
  let asked = Map([])
  let silent = []
  for i, word in check.needs {
    asked[word] = answers[i] is There
    if answers[i] is Silent {
      silent.push(word)
    }
  }
  let at = @async.now()
  let busy = busy()
  if !@verdict.missing(check, asked).is_empty() {
    return {
      needs: asked,
      silent,
      did: NotStarted,
      at,
      seconds: 0,
      cpu_seconds: 0,
      busy,
    }
  }
  let shell = shell(check.run, root~, env~, limit=check.limit, log~)
  let did = match shell.stuck {
    Some(leaves) =>
      @verdict.PastLimit(leaves~, prompts=prompts(since=at, root~, env~))
    None => Exited(code=shell.code, lines=lines(@fs.read_binary(log)))
  }
  {
    needs: asked,
    silent,
    did,
    at,
    seconds: shell.seconds,
    cpu_seconds: shell.cpu_seconds,
    busy,
  }
}

///|
/// Seconds macOS's log has to answer.
const LOG_LIMIT : Int32 = 10

///|
/// The permissions macOS asked a person for since the time `since`, or up to
/// a minute before it. None on another system, and none when its log does not
/// answer in `LOG_LIMIT` seconds.
async fn prompts(
  since~ : Int64,
  root~ : String,
  env~ : Map[String, String],
) -> Array[String] {
  let minutes = (@async.now() - since) / 60000 + 1
  let ask = "[ \"$(uname -s)\" = Darwin ] && log show --predicate 'subsystem == \"com.apple.TCC\"' --last \{minutes}m --info --style compact"
  with_tmp(tmp => {
    let log = "\{tmp}/log"
    if shell(ask, root~, env~, limit=LOG_LIMIT, log~).stuck is Some(_) {
      []
    } else {
      @verdict.prompts(@utf8.decode_lossy(@fs.read_binary(log)))
    }
  })
}

///|
fn lines(printed : Bytes) -> Array[String] {
  let lines = @utf8.decode_lossy(printed)
    .split("\n")
    .map(line => line.trim_end(chars="\r").to_owned())
    .collect()
  if lines.last() is Some("") {
    ignore(lines.pop())
  }
  lines
}
