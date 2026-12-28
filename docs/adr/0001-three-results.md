# Three results, and one path to a pass

A check that printed "cannot run here" and exited 0 was read as a pass for months. A gate with two results reads both the same way.

- A check passes, fails, or is not checked. Not checked is never shown or counted as a pass.
- A check whose need is missing is never started. It is not checked, with the reason.
- A check says so itself with a line `NOT CHECKED: <reason>`. Such a line outweighs exit 0 with all its evidence, since a part was left out. With evidence missing the check failed. With exit 75 it checked nothing.
- A run past its limit, any other exit, exit 75 without that line, and evidence missing or repeated are failures.
- Past its limit on macOS, a failure names the permissions macOS was asking a person for meanwhile: a check once hung for its whole limit behind a prompt nobody saw. The system's log is asked only then, and has 10 s to answer. A run that ends in time costs nothing more.
- A local round stays green with checks not checked, and names each at its end. A need the round lists under `must` fails it instead.
- A CI round fails on a check not checked, unless its `lacks` names the need or the check with a reason. A runner that loses what it had is noticed the same day.
