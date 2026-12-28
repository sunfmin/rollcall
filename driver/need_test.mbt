///|
async fn there(
  dir : String,
  word : String,
  needs~ : Array[@roll.Need] = [],
) -> Bool {
  let ran = ran(dir, check("true", needs=[word]), needs~)
  ran.needs[word]
}

///|
async test "a program is looked up in the check's PATH, its name never run" {
  @scratch.with_dir("program", dir => {
    assert_true(there(dir, "program:git"))
    assert_false(there(dir, "program:no-such-program"))
    assert_false(there(dir, "program:x'; touch 'ran"))
    assert_false(@fs.exists("\{dir}/ran"))
    @fs.write_text("\{dir}/kettle", "#!/bin/sh\n", permission=0o755)
    let env = { "PATH": "\{dir}:/usr/bin:/bin" }
    let ran = ran(dir, check("kettle", needs=["program:kettle"]), env~)
    assert_eq(ran.did, Exited(code=0, lines=[]))
  })
}

///|
async test "a library is asked of pkg-config" {
  @scratch.with_dir("library", dir => {
    let script =
      #|#!/bin/sh
      #|[ "$1 $2" = "--exists libtea" ]
    @fs.write_text("\{dir}/pkg-config", script, permission=0o755)
    let env = { "PATH": "\{dir}:/usr/bin:/bin" }
    let sample = check("true", needs=["library:libtea", "library:libcoffee"])
    let ran = ran(dir, sample, env~)
    assert_eq(ran.needs, { "library:libtea": true, "library:libcoffee": false })
  })
}

///|
async test "a word nobody explains is missing" {
  @scratch.with_dir("word", dir => assert_false(there(dir, "teapot")))
}

///|
async test "a probe that does not answer in ten seconds means not there" {
  @scratch.with_dir("silent", dir => {
    let needs : Array[@roll.Need] = [
      { word: "kettle", probe: "exec 9>held; sleep 305", says: "a kettle", },
    ]
    let ran = ran(dir, check("touch started", needs=["kettle"]), needs~)
    assert_eq(ran.needs, { "kettle": false })
    assert_eq(ran.silent, ["kettle"])
    assert_eq(ran.did, NotStarted)
    assert_false(held("\{dir}/held"))
  })
}

///|
/// The answers of other programs. None says what `screen` asks, and none
/// knows the session of this process, only whether a session is there.
async test "the built-in needs agree with the system's own tools" {
  @scratch.with_dir("built-in", dir => {
    let words = ["login", "screen", "rosetta", "xcode"]
    let ran = ran(dir, check("true", needs=words))
    assert_eq(ran.silent, [])
    let script =
      #|[ "$(uname -s)" = Darwin ] || { echo no no no; exit; }
      #|users=$(ioreg -n Root -d1 -a | plutil -extract IOConsoleUsers json -o - -)
      #|login=no rosetta=no xcode=no
      #|case $users in *'SessionOnConsoleKey":true'*) login=yes ;; esac
      #|case $users in *'ScreenIsLocked":true'*) login=no ;; esac
      #|[ "$(uname -m)" = x86_64 ] && rosetta=yes
      #|[ -e /Library/Apple/usr/libexec/oah/libRosettaRuntime ] && rosetta=yes
      #|case $(xcode-select -p) in *.app/*) xcode=yes ;; esac
      #|echo $login $rosetta $xcode
    let said = @process.run("/bin/sh", ["-c", script], stdout=Collect).stdout_text()
    guard said.trim().split(" ").collect() is [login, rosetta, xcode] else {
      fail(said)
    }
    assert_true(login == "yes" || !ran.needs["login"])
    assert_eq(ran.needs["rosetta"], rosetta == "yes")
    assert_eq(ran.needs["xcode"], xcode == "yes")
  })
}

///|
async test "app-launch is there where launchctl names an Aqua session" {
  @scratch.with_dir("app-launch", dir => {
    let script = "launchctl managername 2>/dev/null || echo none"
    let said = @process.run("/bin/sh", ["-c", script], stdout=Collect)
      .stdout_text()
      .trim()
      .to_owned()
    assert_eq(there(dir, "app-launch"), said == "Aqua")
    @fs.write_text(
      "\{dir}/launchctl",
      "#!/bin/sh\n[ $1 = managername ] && echo Aqua\n",
      permission=0o755,
    )
    let env = { "PATH": "\{dir}:/usr/bin:/bin" }
    let ran = ran(dir, check("true", needs=["app-launch"]), env~)
    assert_eq(ran.needs, { "app-launch": true })
  })
}
