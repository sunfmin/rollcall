///|
/// One line as `log show --style compact` prints it, ending in `rest`.
fn prompting(rest : String) -> String {
  "2026-03-01 09:00:00.296 Df tccd[640:6ec5] [com.apple.TCC:access] AUTHREQ_PROMPTING: msgID=661.169, \{rest}"
}

///|
test "each prompt is named once by its service and the program it asked for" {
  let probe = "service=kTCCServiceSystemPolicyRemovableVolumes, subject=Sub:{com.example.Lantern}Resp:{TCCDProcess: identifier=Lantern, pid=328, auid=502, euid=502, responsible_path=/Users/ann/My Apps/Lantern.app/Contents/MacOS/Lantern, binary_path=/Users/ann/My Apps/Lantern.app/Contents/MacOS/Lantern},"
  let log = [
    "Timestamp               Ty Process[PID:TID]",
    prompting(probe),
    "2026-03-01 09:00:01.000 Df tccd[640:6ec5] [com.apple.TCC:access] AUTHREQ_RESULT: msgID=661.169, service=kTCCServiceCamera, subject=Sub:{com.example.Other}",
    prompting(
      "service=kTCCServiceScreenCapture, subject=Sub:{/opt/tools/bin/snap shot}Resp:{},",
    ),
    prompting(probe),
    "",
  ].join("\n")
  assert_eq(@verdict.prompts(log), [
    "Removable Volumes for com.example.Lantern", "Screen Capture for snap shot",
  ])
  assert_eq(@verdict.prompts(""), [])
}

///|
test "a program macOS keeps private is looked for elsewhere in the line" {
  let of = (subject : String) => {
    @verdict.prompts(prompting("service=kTCCServiceMediaLibrary, \{subject}"))
  }
  let expected = ["Media Library for Lantern"]
  assert_eq(
    of(
      "subject=Sub:{<private>}Resp:{TCCDProcess: identifier=x, pid=3, binary_path=/Apps/Lantern}, more",
    ),
    expected,
  )
  assert_eq(of("subject=Sub:{}, client=/Apps/Lantern"), expected)
  assert_eq(
    of("binary_path=<private>, client=<private>, identifier=Lantern}"),
    expected,
  )
  // Nothing to say of one whose program or service is nowhere told.
  assert_eq(of("subject=Sub:{<private>}Resp:{identifier=<private>, pid=3}"), [])
  assert_eq(@verdict.prompts(prompting("client=Lantern")), [])
  assert_eq(@verdict.prompts(prompting("service=<private>, client=Lantern")), [])
}
