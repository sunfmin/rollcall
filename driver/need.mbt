///|
extern "c" fn window_ask() -> Unit = "rollcall_window_ask"

///|
/// 0 until the window server has answered, then these bits.
extern "c" fn window_answer() -> Int32 = "rollcall_window_answer"

///|
const LOGIN = 2

///|
const SCREEN = 4

///|
/// Seconds a probe has.
pub const PROBE_LIMIT : Int32 = 10

///|
priv enum Answer {
  There
  Missing
  /// No answer within `PROBE_LIMIT`: as good as missing.
  Silent
}

///|
/// Whether this process has what `word` names. A word that is neither built
/// in nor one of `needs` is missing.
async fn ask(
  word : String,
  needs~ : Array[@roll.Need],
  root~ : String,
  env~ : Map[String, String],
) -> Answer {
  let probe = match word {
    "login" => return window(LOGIN)
    "screen" => return window(SCREEN)
    // Launch Services starts apps for an Aqua session alone. A terminal
    // multiplexer may have a window session and still be `Background`.
    "app-launch" => "[ \"$(launchctl managername)\" = Aqua ]"
    // On Intel it runs there as it is, and nothing is lacking.
    "rosetta" => "/usr/bin/arch -x86_64 /usr/bin/true"
    // Without the first, macOS offers a person to install the tools.
    "xcode" => "xcode-select -p && xcodebuild -version"
    [.. "program:", .. name] => "command -v \{quoted(name)}"
    [.. "library:", .. name] => "pkg-config --exists \{quoted(name)}"
    _ =>
      match needs.search_by(need => need.word == word) {
        Some(i) => needs[i].probe
        None => return Missing
      }
  }
  let said = shell(probe, root~, env~, limit=PROBE_LIMIT, log="/dev/null")
  if said.stuck is Some(_) {
    Silent
  } else if said.code == 0 {
    There
  } else {
    Missing
  }
}

///|
/// Asks the window server, which alone knows of a window session: `launchctl
/// managername`, right for `app-launch`, says `Background` to some that have
/// one.
async fn window(bit : Int32) -> Answer {
  window_ask()
  let until = @async.now() + PROBE_LIMIT.to_int64() * 1000
  while window_answer() == 0 {
    if @async.now() >= until {
      return Silent
    }
    @async.sleep(10)
  }
  if (window_answer() & bit) != 0 {
    There
  } else {
    Missing
  }
}

///|
fn quoted(word : StringView) -> String {
  "'\{word.replace_all(old="'", new="'\\''")}'"
}
