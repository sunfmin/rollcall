///|
let running : String = "Running checks"

///|
let asking : String = "Asking what ran"

///|
let machines : String = "Bringing runs together"

///|
let upkeep : String = "Upkeep"

///|
/// The binary's commands, each answering its help.
enum Command {
  Run
  List
  Check
  Status
  Times
  Fetch
  Export
  Import
  Doctor
  Changes
  Db
  Help
}

///|
let commit : @help.Arg = @help.Arg::positional(
  "commit",
  help="A commit, branch or tag. The files as they are now, uncommitted ones included, when not given.",
  required=false,
  field=Optional(Text),
)

///|
impl @help.Command for Command with fn help(self) {
  match self {
    Run =>
      @help.CommandHelp::new(
        "run",
        group=running,
        text=(
          #|Runs checks here, each only where what it needs is there, and records every run.
          #|
          #|Say which in one way: names (`rollcall run Lint Units`), `--category`, `--round`, or `--missing`. Of a round, as many start at once as its `jobs` says, 1 when it says nothing; otherwise one at a time. A check waits for those it names under `after` that were asked for too, and the `alone` ones run last, one at a time. A `beside` check starts at once and takes none of the `jobs`: no `alone` one waits for it.
          #|
          #|A check with `by-name` is started by its name and in no other way: `--category` and `--missing` name it as not checked with its reason, and hold nothing back for it. An agent names it only when a person asked for that check.
          #|
          #|Progress goes to stderr, a failed check's output whole. Each check has a `TMPDIR` of its own, and its output goes to a log in `logs/` beside the store. A check past its `limit` is ended with every process it started. To wait for a quiet machine or a shared device, queue the whole command, such as `greenlight run 'rollcall run --round gate'`.
          #|
          #|Answers `{"green": true, "lines": ["…"], "runs": [{"check": "…", "result": "passed" | "failed" | "not_checked", "reasons": ["…"], "at": …, "seconds": …, …}]}`: `lines` name each check not checked with its reason, and how it ended; a run has the fields `rollcall export` gives it. Exits {const:FAILED} when a check failed or the round is not green, and {const:NOT_CHECKED} when nothing failed and a check was not checked. Only a round can be green with checks not checked. [What counts as what](help:results).
          #|
          #|A run during which the project's files changed is kept, and counts for no commit: `lines` name the check and the files. Declare a file that checks only write under `[written]` ([the file](help:file)).
        ),
        args=[
          @help.Arg::positional(
            "check",
            help="A check of `rollcall.toml`; more may follow it.",
            required=false,
            field=Optional(Text),
          ),
          @help.Arg::option(
            "also",
            help="Another check: what each name after the first is read as.",
            value_name="CHECK",
            repeatable=true,
            field=List(Text),
          ),
          @help.Arg::option(
            "category",
            help="Every check of this category.",
            value_name="CATEGORY",
            field=Optional(Text),
          ),
          @help.Arg::option(
            "round",
            help="Every check of this round: what a gate or a CI job starts.",
            value_name="ROUND",
            field=Optional(Text),
          ),
          @help.Arg::flag(
            "missing",
            help="Every check with no pass for the files as they are now. Exits 0 once all but those only a person starts have one.",
            field=Switch,
          ),
        ],
      )
    List =>
      @help.CommandHelp::new(
        "list",
        group=asking,
        text=(
          #|Lists the project's checks by category: what each protects, needs, and which rounds start it.
          #|
          #|Reads `rollcall.toml` alone and starts nothing. A check whose only evidence is its exit code is marked so, the weaker proof.
          #|
          #|Answers `{"project": "…", "checks": [{"check": "…", "category": "…", "protects": "…", "run": "…", "evidence": ["…"] | "exit", "needs": ["…"], "rounds": ["…"], "by_hand": "…" | null, "by_name": "…" | null, "no_ci": "…" | null}]}`.
        ),
      )
    Check =>
      @help.CommandHelp::new(
        "check",
        group=running,
        text=(
          #|Fails on a test no check claims, a claim that matches nothing, and a CI round its workflow does not run. A static gate step: starts no check.
          #|
          #|It reads the files git tracks and `.github/workflows`. A test is claimed by a check's `covers`, or explained under `[left-out]` ([the file](help:file)). An entry of `[written]` that matches no tracked file is found too. That a check really runs what it claims cannot be read from scripts: the claim is only made visible.
          #|
          #|Answers `{"findings": [{"finding": "…", "fix": "…"}]}`, and exits {const:UNCLAIMED} when there is one.
        ),
      )
    Status =>
      @help.CommandHelp::new(
        "status",
        group=asking,
        text=(
          #|Answers for a commit which checks passed, failed, were not checked or never ran, on which machine, when and for how long.
          #|
          #|A run counts when it tested the same files as the commit's, so a pass before the commit, or before an amend that changed no file, counts. An older pass is shown as older and never counted. Of one machine the newest run counts; across machines a failure outweighs a pass, and a pass outweighs not checked. `could run on` comes from the needs each machine had in its latest runs.
          #|
          #|A check only a person starts (`by-name`) is not checked, with that reason, until somebody did. `next:` never stands for it alone.
          #|
          #|Without a commit it answers for the files as they are now, and says second how many differ from the commit and which: they explain a list of checks that never ran. Files under `[written]` are no part of the comparison.
          #|
          #|It knows the runs of this machine's store: `rollcall fetch` adds CI's, `rollcall import` another machine's. It exits 0 whatever it found.
        ),
        args=[commit],
      )
    Times =>
      @help.CommandHelp::new(
        "times",
        group=asking,
        text=(
          #|Shows how long checks take, for each machine by itself: the median, the last runs, the slowest checks, and those that got slower.
          #|
          #|Only passes count. Times of two machines are never compared. Seconds are the clock's; CPU seconds are the check's whole process tree's, and say more on a busy machine. A check got slower when the median CPU seconds of its last 3 passes are at least 1.3 times, and 2 s more than, those of the 10 before. That is a notice and fails nothing.
        ),
        args=[
          @help.Arg::positional(
            "check",
            help="One check; every one when not given.",
            required=false,
            field=Optional(Text),
          ),
        ],
      )
    Fetch =>
      @help.CommandHelp::new(
        "fetch",
        group=machines,
        text=(
          #|Adds CI's runs for a commit to this machine's store, from the artifacts GitHub keeps.
          #|
          #|Runs `gh run list` and `gh run download` with the login `gh` has, so the commit must be pushed. It reads the artifacts named `rollcall…` ([how CI makes them](help:ci)). Fetching again adds only what is new.
          #|
          #|Answers `{"commit": "…", "new": 3, "ci": [{"run": "…", "workflow": "…", "state": "success", "records": 3, "fault": null}]}`: one entry per run of a workflow, a queued, cancelled or failed one among them. `records` 0 means it left none: its checks never ran as far as anyone knows. `fault` says why its records could not be read.
        ),
        args=[
          @help.Arg::positional(
            "commit",
            help="A pushed commit, branch or tag; `HEAD` when not given.",
            required=false,
            field=Optional(Text),
          ),
        ],
      )
    Export =>
      @help.CommandHelp::new(
        "export",
        group=machines,
        text=(
          #|Prints this project's runs as one JSON document, for `rollcall import` elsewhere: `rollcall export | ssh other rollcall import -`.
          #|
          #|Answers `{"kind": "rollcall.runs", "version": 1, "project": "…", "runs": [{"check": "…", "commit": "…", "tree": "…" | null, "result": "passed" | "failed" | "not_checked", "reasons": ["…"], "at": <Unix milliseconds>, "seconds": …, "cpu_seconds": …, "busy": <load per core at the start>, "place": "…", "os": "…", "round": "…" | null, "ci_run": "…" | null, "needs": {"login": true}}]}`. `tree` is git's hash of the files tested, null when they changed meanwhile.
          #|
          #|It holds no output, environment or path. A reason is a line a check printed after `NOT CHECKED:`: GitHub masks secrets in logs and not in artifacts, so such a line must hold none.
        ),
        args=[
          @help.Arg::option(
            "round",
            help="Only the runs this round started.",
            value_name="ROUND",
            field=Optional(Text),
          ),
        ],
        json=true,
      )
    Import =>
      @help.CommandHelp::new(
        "import",
        group=machines,
        text=(
          #|Adds the runs of a document `rollcall export` wrote to this machine's store; importing it twice changes nothing.
          #|
          #|A document with a fault is refused whole, every fault named. It may be of any project.
          #|
          #|Answers `{"project": "…", "runs": 3, "new": 1}`: how many the document holds, and how many the store did not.
        ),
        args=[
          @help.Arg::positional(
            "document",
            help="The document's file, or `-` for stdin.",
            field=Text,
          ),
        ],
      )
    Doctor =>
      @help.CommandHelp::new(
        "doctor",
        group=upkeep,
        text=(
          #|Says whether this machine can run `rollcall`: opens the store, migrating it, looks for `git` and `gh`, and changes nothing else.
          #|
          #|Answers `{"findings": [{"finding": "…", "fix": "…"}]}`, empty when there is nothing to fix. Only `rollcall fetch` needs `gh`.
        ),
      )
    Changes =>
      @help.CommandHelp::new(
        "changes",
        group=upkeep,
        text=(
          #|Lists the store's changes after a cursor: reads the store, changes nothing.
          #|
          #|Each run kept is one change of the kind `run`, in the transaction that kept it. `rollcall changes --since <cursor>` goes on from the cursor the last one answered, missing none and showing none twice.
          #|
          #|Answers `{"changes": [{"cursor": "…", "at": "…", "kind": "…", "id": "…", "from": … | null, "to": … | null}], "cursor": "…"}`. Changes are kept 30 days, the runs themselves for good; an older `--since` is refused `cursor_expired`.
        ),
        args=[
          @help.Arg::option(
            "since",
            help="A cursor `rollcall` answered; opaque. Every change kept when not given.",
            value_name="CURSOR",
            field=Optional(Text),
          ),
        ],
        json=true,
      )
    Db =>
      @help.CommandHelp::new(
        "db",
        group=upkeep,
        text=(
          #|Answers the store whole, so it is never a file only `rollcall` understands: reads it, changes nothing.
          #|
          #|`rollcall db export` answers `{"version": 1, "tables": {"<table>": [{"<column>": …}]}}`, `version` the schema's, every project's runs among them.
        ),
        args=[
          @help.Arg::positional("verb", help="What of the store.", values=[
            ("export", "The whole store as JSON."),
          ]),
        ],
        json=true,
      )
    Help =>
      @help.CommandHelp::new(
        "help",
        group=upkeep,
        text="Shows one topic of this manual, or all of it.",
        args=[
          @help.Arg::positional(
            "topic",
            help="The topic, or `all` for the whole manual; none answers the index.",
            required=false,
          ),
        ],
        request=false,
      )
  }
}

///|
let results : String =
  #|A check passes, fails, or is not checked, and not checked is never a pass.
  #|
  #|- **Failed**: past its limit (on macOS its reason names each permission macOS asked a person for meanwhile, such as `macOS was asking a person for Camera for Lantern`: a person must answer before it can pass); an exit other than 0 or 75; exit 75 without a line `NOT CHECKED: <reason>`; or exit 0 with a line of its `evidence` missing or printed twice.
  #|- **Not checked**: something it needs is not here, so it was never started; or it printed a line `NOT CHECKED: <reason>`. Such a line outweighs exit 0 and all the evidence: a part was left out. A check that finds it can test nothing prints one and exits 75.
  #|- **Passed**: everything else.
  #|
  #|## What a round makes of it
  #|
  #|- A local round stays green with checks not checked, and names each at its end. A need under the round's `must` fails it instead.
  #|- A round with `ci` fails on a check not checked, unless its `lacks` names the check or each need that was missing, with a reason. A runner that loses what it had is noticed the same day.

///|
let file : String =
  #|`rollcall.toml`, in the directory `rollcall` is run in, names every check of the project.
  #|
  #|```toml
  #|project = "lantern"                 # names it in the records
  #|categories = ["Core", "Window"]
  #|limit = 600                         # seconds, for a check that gives none
  #|
  #|[env]                               # for every check; {shared} is one directory for the whole run
  #|LANTERN_CACHE = "{shared}/cache"
  #|
  #|[need.lamp]                         # a need of the project's own: one shell line, exit 0 when it is here
  #|probe = "test -e /dev/lamp"
  #|says = "a lamp on the USB port"
  #|
  #|[round.gate]                        # checks started together: a gate, or a CI job
  #|jobs = 4                            # at once; 1 when not given
  #|must = ["program:jq"]               # missing here fails the round
  #|
  #|[round.mac]
  #|jobs = 2
  #|ci = "mac"                          # the job of .github/workflows that runs it
  #|lacks = { lamp = "a runner has no USB port" }
  #|env = { LANTERN_SLOW = "1" }
  #|
  #|[check.Units]
  #|category = "Core"
  #|protects = "the parser and the timer"
  #|run = "sh tests/units.sh"
  #|evidence = ["PASS units"]           # whole lines, each printed exactly once; or "exit"
  #|needs = ["program:jq"]              # may be []
  #|rounds = ["gate", "mac"]
  #|covers = ["tests/test_*.py"]        # the tests it runs
  #|
  #|[check.Glow]
  #|category = "Window"
  #|protects = "how bright the lamp is"
  #|run = "sh tests/glow.sh"
  #|evidence = ["PASS glow"]
  #|needs = ["lamp", "login"]
  #|rounds = ["gate", "mac"]
  #|
  #|[check.Speed]
  #|category = "Core"
  #|protects = "how fast the timer starts"
  #|run = "sh tests/speed.sh"
  #|evidence = "exit"
  #|needs = []
  #|rounds = ["gate"]
  #|no-ci = "a shared runner's speed says nothing"
  #|limit = 60
  #|alone = true                        # last, with none beside it that shares the jobs
  #|after = ["Units"]
  #|
  #|[check.Day]
  #|category = "Core"
  #|protects = "a day of use"
  #|run = "sh tests/day.sh"
  #|evidence = "exit"
  #|needs = []
  #|rounds = ["gate"]
  #|no-ci = "it takes too long there"
  #|beside = true                       # at once, taking none of the round's jobs
  #|
  #|[check.Film]
  #|category = "Window"
  #|protects = "how the window moves"
  #|run = "sh tests/film.sh"
  #|evidence = "exit"
  #|needs = ["login"]
  #|rounds = []
  #|by-name = "it takes over the screen" # only a person starts it: `rollcall run Film`
  #|
  #|[left-out]                          # tests no check runs, each with its reason
  #|"tests/test_by_hand.py" = "a person looks at the lamp"
  #|
  #|[written]                           # files checks write, by path or glob, each with why its content is no input
  #|"docs/timings.txt" = "Speed writes the times it measured, and nothing reads them"
  #|```
  #|
  #|- A check requires `category`, `protects`, `run`, `evidence`, `needs` and `rounds`. `rounds = []` requires `by-hand = "why"` or `by-name = "why"`. In a project with a CI round, a check in local rounds alone requires `no-ci = "why"`; one in no round has none. Nothing is defaulted silently, and a wrong file is refused with every fault at once.
  #|- `[written]` takes a file out of what a pass is held to: its changes, committed or not, take no pass away. So name only a file no check reads. In a glob `*` and `?` stay within a directory and `**` does not.
  #|- The order of the checks in the file is the order they start in. `after` holds between any two.
  #|- `beside = true` is for a check that mostly waits or manages its own parallelism. An `alone` check waits for all that share the jobs and not for those beside, so a check has one of the two at most.
  #|- `by-hand` keeps a check out of the rounds, and `--missing` still starts it. `by-name` keeps it from everything but its name, for one that takes over the screen or the machine.
  #|- Needs built in: `login` (a person's session with windows), `app-launch` (a login session that can start apps, such as Terminal's own window), `screen` (a physical display), `rosetta`, `xcode`, `program:<name>` (on `PATH`), `library:<name>` (known to `pkg-config`). Every other word is the project's `[need.<word>]`.
  #|- `login` says that windows can be shown, `app-launch` that an app can be started, as `xcodebuild test` does to host a suite in one: a terminal multiplexer often has the first and lacks the second.
  #|- A need is asked on every run, in the process that will run the check. A probe has 10 s, and one that does not answer means not here.

///|
let ci : String =
  #|A CI job runs a round, and leaves its runs in an artifact for `rollcall fetch`.
  #|
  #|```yaml
  #|jobs:
  #|  mac:                              # the round's `ci`
  #|    steps:
  #|      - run: rollcall run --round mac
  #|      - if: always()
  #|        run: rollcall export --round mac > rollcall.json
  #|      - if: always()
  #|        uses: actions/upload-artifact@v4
  #|        with: { name: rollcall-mac, path: rollcall.json }
  #|```
  #|
  #|- The artifact's name begins with `rollcall`, and each job's is its own.
  #|- `if: always()` keeps the runs of a red job. A job killed before its upload leaves none, so its checks show as never ran: absence is never a pass.
  #|- A pull request's job tests the merge with its base. Its runs count for the branch's commit only where the files are the same.

///|
/// The binary's manual, assembled from the help written on each type.
fn manual() -> @help.Help[Command] {
  @help.Help::new(
    @core.binary,
    text=(
      #|Calls the roll of a project's checks: which ran, on which machine, and which did not. For whoever must know what a green gate left out.
      #|
      #|A check is a command with a verdict. The project names each in `rollcall.toml`, with what it needs ([the file](help:file)); `rollcall` runs a check only where its needs are there, records every run, and answers for a commit what passed, failed, was not checked or never ran ([the results](help:results)).
      #|
      #|Start with `rollcall list`, then `rollcall status`. `rollcall run --missing` runs what this machine can still add. Run them in the directory of `rollcall.toml`, inside a git repository.
      #|
      #|It keeps every project's runs in one SQLite store on this machine, `$XDG_DATA_HOME/rollcall/rollcall.db` (`~/.local/share` when unset), or `--db`, or `ROLLCALL_DB`. It changes nothing in the repository. It reaches no other machine but GitHub, through `gh`.
      #|
      #|Every command answers in words on stdout, to be read as they are; with `--json`, one JSON object, for a program. A refusal in words is an `error:` and a `fix:` line for each fault; with `--json` it is `{"error": "…", "faults": [{"code": "…", "message": "…", "fix": "…"}]}`, and it exits with a code from 1 to 8. {const:FAILED} is no refusal: a check failed or a round is not green. Nor is {const:UNCLAIMED}, a finding of `rollcall check`, or {const:NOT_CHECKED}, checks not checked outside a round. The codes of a refusal:
      #|
      #|{table:refusal}
      #|{table:project}
    ),
    args=[
      @help.Arg::option(
        "db",
        help="The SQLite store; made, with its directory, when first opened. `$XDG_DATA_HOME/rollcall/rollcall.db` when not given.",
        value_name="PATH",
        env="ROLLCALL_DB",
      ),
    ],
    commands=[
      Run,
      Check,
      Status,
      List,
      Times,
      Fetch,
      Export,
      Import,
      Doctor,
      Changes,
      Db,
      Help,
    ],
  )
  .topic(@help.Topic::new("file", file))
  .topic(@help.Topic::new("results", results))
  .topic(@help.Topic::new("ci", ci))
  .table("refusal", @core.Refusal::all())
  .table("project", @wire.Refusal::all())
  .constant("FAILED", @wire.FAILED)
  .constant("UNCLAIMED", @wire.UNCLAIMED)
  .constant("NOT_CHECKED", @wire.NOT_CHECKED)
}
