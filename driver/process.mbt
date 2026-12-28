///|
#borrow(command, dir, log, more)
extern "c" fn launch(
  command : Bytes,
  dir : Bytes,
  log : Bytes,
  more : Bytes,
) -> Int32 = "rollcall_launch"

///|
extern "c" fn exited(pid : Int32) -> Bool = "rollcall_exited"

///|
#borrow(out)
extern "c" fn reap(pid : Int32, out : FixedArray[Int64]) -> Bool = "rollcall_reap"

///|
/// The shell's processes as `process.c` follows them.
#external
priv type Followed

///|
extern "c" fn follow(root : Int32) -> Followed = "rollcall_tree"

///|
extern "c" fn forget(tree : Followed) -> Unit = "rollcall_forget"

///|
#borrow(rows)
extern "c" fn living(
  tree : Followed,
  rows : FixedArray[Int64],
  cap : Int32,
) -> Int32 = "rollcall_living"

///|
#borrow(mark)
extern "c" fn find_marked(tree : Followed, mark : Bytes) -> Unit = "rollcall_find_marked"

///|
#borrow(buf)
extern "c" fn args(pid : Int32, buf : FixedArray[Byte], cap : Int32) -> Int32 = "rollcall_args"

///|
extern "c" fn kill(pid : Int32, force : Bool) -> Unit = "rollcall_kill"

///|
fn c_string(text : String) -> Bytes {
  @utf8.encode(text + "\u0000")
}

///|
/// A live process. Its number may go to another once it ends, its `id` never.
priv struct Process {
  pid : Int32
  id : Int64
  parent : Int64
}

///|
/// A shell started here, and all it started, however far they moved away.
priv struct Tree {
  root : Int32
  followed : Followed
  /// What every process under it has in its environment.
  mark : Bytes
  mut code : Int32
  mut cpu_seconds : Double
  mut reaped : Bool
}

///|
fn Tree::living(self : Tree) -> Array[Process] {
  let mut cap = 4096
  for ;; {
    let rows : FixedArray[Int64] = FixedArray::make(cap * 4, 0)
    let n = living(self.followed, rows, cap)
    if n > cap {
      cap = cap * 2
      continue
    }
    return Array::makei(n, i => {
      pid: rows[i * 4].to_int(),
      id: rows[i * 4 + 2],
      parent: rows[i * 4 + 3],
    })
  }
}

///|
/// A process that started no other: what a stuck check was in.
priv struct Leaf {
  /// Its program's name without the directory: all a record may hold, since
  /// arguments can carry a secret and records travel.
  program : String
  /// The whole command line, for the log on this machine alone.
  line : String
}

///|
fn Tree::leaves(self : Tree) -> Array[Leaf] {
  let living = self.living()
  let parents = Map(living.map(one => (one.parent, ())))
  let buf : FixedArray[Byte] = FixedArray::make(65536, b'\x00')
  let leaves = []
  for one in living {
    guard !parents.contains(one.id) else { continue }
    let n = args(one.pid, buf, buf.length())
    let words = @utf8.decode_lossy(Bytes::makei(n, i => buf[i]))
      .split("\u0000")
      .map(word => word.to_owned())
      .collect()
    guard words is [path, .. rest] && path != "" else { continue }
    let program = match path.rev_find("/") {
      Some(at) => path[at + 1:].to_owned()
      None => path
    }
    leaves.push({ program, line: rest.join(" ").trim().to_owned(), })
  }
  leaves
}

///|
const WATCH_MS : Int64 = 20

///|
const GRACE_MS : Int64 = 1000

///|
/// Ends every process of the tree, KILL following TERM after `GRACE_MS`, and
/// only then reaps its shell: until then the shell's number is not free, so
/// no stranger can be taken for one of the tree.
async fn Tree::end(self : Tree) -> Unit {
  if self.reaped {
    return
  }
  find_marked(self.followed, self.mark)
  for force in [false, true] {
    let until = @async.now() + GRACE_MS
    let told : Map[Int64, Unit] = Map([])
    for ;; {
      let living = self.living()
      if living.is_empty() {
        break
      }
      for one in living {
        if !told.contains(one.id) {
          kill(one.pid, force)
          told[one.id] = ()
        }
      }
      if @async.now() >= until {
        break
      }
      @async.sleep(10)
    }
  }
  let out : FixedArray[Int64] = [0, 0]
  if reap(self.root, out) {
    self.code = out[0].to_int()
    self.cpu_seconds = out[1].to_double() / 1000000.0
  }
  forget(self.followed)
  self.reaped = true
}

///|
/// What one shell line did.
priv struct Shell {
  code : Int32
  /// Set when its limit ended it: the programs it was in.
  stuck : Array[String]?
  seconds : Double
  cpu_seconds : Double
}

///|
/// Runs `command` with `sh` in `root`, all it prints going to `log`, for at
/// most `limit` seconds. Nothing it started is left when this returns, raises
/// or is cancelled.
async fn shell(
  command : String,
  root~ : String,
  env~ : Map[String, String],
  limit~ : Int32,
  log~ : String,
) -> Shell {
  with_tmp(tmp => {
    let entries = StringBuilder()
    let env = env.copy()
    env["TMPDIR"] = tmp
    for name, value in env {
      entries.write_string("\{name}=\{value}\u0000")
    }
    for text in [command, root, log, ..env.keys(), ..env.values()] {
      if text.contains("\u0000") {
        raise Failed("a NUL character in a command or its environment")
      }
    }
    let began = @async.now()
    let root_pid = launch(
      c_string(command),
      c_string(root),
      c_string(log),
      c_string(entries.to_string()),
    )
    if root_pid <= 0 {
      raise Failed(
        "cannot start sh in \{root} logging to \{log} (error \{-root_pid})",
      )
    }
    let tree = {
      root: root_pid,
      mark: @utf8.encode(tmp),
      followed: follow(root_pid),
      code: 128 + 9,
      cpu_seconds: 0,
      reaped: false,
    }
    defer @async.protect_from_cancel(() => tree.end())
    let mut stuck = None
    let mut watched = 0L
    while !exited(root_pid) {
      let now = @async.now()
      if now - began >= limit.to_int64() * 1000 {
        stuck = Some(tree.leaves())
        break
      }
      if now - watched >= WATCH_MS {
        ignore(tree.living())
        watched = now
      }
      @async.sleep(10)
    }
    let seconds = (@async.now() - began).to_double() / 1000.0
    @async.protect_from_cancel(() => tree.end())
    if stuck is Some(leaves) {
      let said = leaves.map(leaf => {
        "\nrollcall: past \{limit} s, in: \{leaf.line}"
      })
      @fs.write_text(log, said.join("") + "\n", append=true)
    }
    let stuck = stuck.map(leaves => leaves.map(leaf => leaf.program))
    { code: tree.code, stuck, seconds, cpu_seconds: tree.cpu_seconds, }
  })
}
