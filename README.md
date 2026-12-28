# approve-exactly-once

Work in progress, no results yet.

One human approval arrives.
16 workers all try to act on it.
How many times does the action happen?

<!-- results:start -->
<!-- results:end -->

## Registered before the first full run

This section was committed before the first full run.
It does not change afterwards.

- Number: actions per approval with 16 workers over 10,000 approvals, target 1.00, for the claim rows. Lost actions are counted separately.
- Baseline: read then act.
- Failure: any approval that fires twice in a claim row.
- Setup: seed 20261228, action window 5 ms, two approvals in flight. The seed kills the performer before the effect for about 10% of approvals and after the effect for about 10%.
- Second kill mode, added before the first full run: random time. A separate process kills the performer of the same approvals after a delay from the seed. The delay is between 0 and the measured usual time of one performance (action window plus writes). This mode runs for read then act, one process on one node, and the claim on one node and split.

Small smoke runs with 200 approvals run in the tests before the full run.

## Words used in the table

These four words are the same here and in [act-once-gate](https://github.com/danielpuri1901/act-once-gate).

- **fired once** (`fired_once`): the effect ledger holds exactly one effect for the approval.
- **fired twice** (`fired_twice`): the effect ledger holds two or more effects. The maximum is next to it.
- **lost** (`lost`): the effect ledger holds zero effects at the end, and nothing will try again.
- **unknown** (`unknown`): the system's own records cannot say whether the action happened. This is about what the system knows, not about the truth, so it overlaps with the three words above.
