// Generated from the manual by `ROLLCALL_REQUEST=write moon test --target native -p rollcall/cmd/main`: never edit it by hand.

///|
/// A command, as data: what the binary parsed, one variant per command of
/// the manual, each field declared by an argument of the command.
#derive(Eq, Debug)
pub(all) enum Request {
  /// `run`, as `--help` says.
  Run(check~ : String?, also~ : Array[String], category~ : String?, round~ : String?, missing~ : Bool)
  /// `check`, as `--help` says.
  Check
  /// `status`, as `--help` says.
  Status(commit~ : String?)
  /// `list`, as `--help` says.
  List
  /// `times`, as `--help` says.
  Times(check~ : String?)
  /// `fetch`, as `--help` says.
  Fetch(commit~ : String?)
  /// `export`, as `--help` says.
  Export(round~ : String?)
  /// `import`, as `--help` says.
  Import(document~ : String)
  /// `doctor`, as `--help` says.
  Doctor
  /// `changes`, as `--help` says.
  Changes(since~ : String?)
  /// `db`, as `--help` says.
  Db(DbVerb)
}

///|
/// The verbs of `db`.
#derive(Eq, Debug)
pub(all) enum DbVerb {
  /// `db export`: The whole store as JSON.
  Export
}

///|
/// The request as JSON: its command under `command`, its verb under `verb`,
/// its fields beside them, an optional field `null` when `None`.
pub impl ToJson for Request with fn to_json(self) {
  match self {
    Run(check~, also~, category~, round~, missing~) =>
      @help.tagged("run", [("check", @help.nullable(check)), ("also", ToJson::to_json(also)), ("category", @help.nullable(category)), ("round", @help.nullable(round)), ("missing", ToJson::to_json(missing))])
    Check => @help.tagged("check", [])
    Status(commit~) =>
      @help.tagged("status", [("commit", @help.nullable(commit))])
    List => @help.tagged("list", [])
    Times(check~) => @help.tagged("times", [("check", @help.nullable(check))])
    Fetch(commit~) =>
      @help.tagged("fetch", [("commit", @help.nullable(commit))])
    Export(round~) => @help.tagged("export", [("round", @help.nullable(round))])
    Import(document~) =>
      @help.tagged("import", [("document", ToJson::to_json(document))])
    Doctor => @help.tagged("doctor", [])
    Changes(since~) =>
      @help.tagged("changes", [("since", @help.nullable(since))])
    Db(Export) => @help.tagged("db", [], verb="export")
  }
}

///|
/// The request `json` holds, every key known: what [ToJson] writes, an
/// optional field or a flag also left out.
pub impl @json.FromJson for Request with fn from_json(json, path) {
  let fields = @help.Fields::new(json, path)
  let request : Request = match (fields.command(), fields.verb()) {
    ("run", None) =>
      Run(check=fields.optional("check"), also=fields.need("also"), category=fields.optional("category"), round=fields.optional("round"), missing=fields.or("missing", false))
    ("check", None) => Check
    ("status", None) => Status(commit=fields.optional("commit"))
    ("list", None) => List
    ("times", None) => Times(check=fields.optional("check"))
    ("fetch", None) => Fetch(commit=fields.optional("commit"))
    ("export", None) => Export(round=fields.optional("round"))
    ("import", None) => Import(document=fields.need("document"))
    ("doctor", None) => Doctor
    ("changes", None) => Changes(since=fields.optional("since"))
    ("db", Some("export")) => Db(Export)
    (command, verb) => raise fields.unknown(command, verb)
  }
  fields.end()
  request
}
