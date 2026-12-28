///|
test "a failure outweighs a pass, a pass a skip, and no run is none" {
  assert_eq(@rules.settle([Skip, Pass, Fail, Pass]), Some(Fail))
  assert_eq(@rules.settle([Skip, Pass, Skip]), Some(Pass))
  assert_eq(@rules.settle([Skip, Skip]), Some(Skip))
  assert_eq(@rules.settle([]), None)
}

///|
test "each check is counted under what became of it" {
  assert_eq(
    @rules.tally([
      Some(Pass),
      Some(Pass),
      Some(Pass),
      Some(Fail),
      None,
      Some(Skip),
      Some(Skip),
      None,
      None,
      None,
    ]),
    { passed: 3, failed: 1, not_checked: 2, never_ran: 4, },
  )
}
