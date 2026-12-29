# approve-exactly-once

**One approval, 16 workers, and some of them crash. Does the action happen exactly once?**

A person approves something, for example a payment.
16 programs see the approval at the same time.
The payment should happen once, not twice and not never.
This project tries that with 10,000 approvals, and it crashes the worker in about 2,000 of them.

**Result:** no design got it right when workers crashed.

| Design | What goes wrong |
|---|---|
| Each worker checks first, then acts | the action happens 16 times |
| One process does the work and restarts after a crash | 133 to 1,032 actions happen twice |
| Workers first claim the approval in a database | nothing happens twice, but 1,001 to 1,808 actions never happen |

What helps is a tool that remembers an ID for each action.
[act-once-gate](https://github.com/danielpuri1901/act-once-gate) tests that.

**Why Elixir:** Elixir runs on the machinery of Erlang, a language made for telephone networks that must not stop.
It restarts crashed programs by itself.
This test shows that a restart alone does not make an action happen once.

**Limit:** the action is a fake, and everything runs on one machine.

<details>
<summary>How to run it, all numbers, and how it was tested</summary>

One human approval arrives.
16 workers all try to act on it.
How many times does the action happen?

## Result

A claim in Postgres never fired an approval twice, in any of its six cells of 10,000 approvals.
With kills it missed the registered target of 1.00 actions per approval.
It reached 0.8999 with scripted kills, a miss of 0.1001.
It reached 0.8234 on one node and 0.8192 on split nodes with random-time kills, a miss of 0.1766 and 0.1808.
The missing actions are lost.
A claim is at-most-once: when the claim holder dies before the action, no other worker may take it.
Without kills the claim reached exactly 1.00.

One supervised process on one node makes the opposite trade.
It lost nothing, but it fired twice for 133 approvals with random-time kills and for 1,032 with scripted kills.

Read then act fired 16.00 times for each approval.
One `:global` process fired once while the nodes were connected, and twice for every approval while they were split.

<!-- results:start -->
| design | kills | actions per approval | fired once | fired twice | max | lost | unknown | unknown, had fired | unknown, lost | kills that hit / tried | before / after effect | seconds |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1. read then act | none | 16.0000 | 0 | 10000 | 16 | 0 | not recorded | not recorded | not recorded | 0 / 0 | 0 / 0 | 82 |
| 1. read then act | scripted | 15.9568 | 0 | 10000 | 17 | 0 | not recorded | not recorded | not recorded | 2033 / 2033 | 1001 / 1032 | 95 |
| 1. read then act | random time | 16.0032 | 0 | 10000 | 17 | 0 | not recorded | not recorded | not recorded | 2030 / 2033 | not recorded | 54 |
| 2. one process, one node | none | 1.0000 | 10000 | 0 | 1 | 0 | not recorded | not recorded | not recorded | 0 / 0 | 0 / 0 | 44 |
| 2. one process, one node | scripted | 1.1032 | 8968 | 1032 | 2 | 0 | not recorded | not recorded | not recorded | 2033 / 2033 | 1001 / 1032 | 39 |
| 2. one process, one node | random time | 1.0133 | 9867 | 133 | 2 | 0 | not recorded | not recorded | not recorded | 1843 / 2033 | not recorded | 41 |
| 3. one `:global` process, two nodes connected | none | 1.0000 | 10000 | 0 | 1 | 0 | not recorded | not recorded | not recorded | 0 / 0 | 0 / 0 | 329 |
| 3. one `:global` process, two nodes connected | scripted | 1.1032 | 8968 | 1032 | 2 | 0 | not recorded | not recorded | not recorded | 2033 / 2033 | 1001 / 1032 | 335 |
| 4. one `:global` process, two nodes split | none | 2.0000 | 0 | 10000 | 2 | 0 | not recorded | not recorded | not recorded | 0 / 0 | 0 / 0 | 35 |
| 4. one `:global` process, two nodes split | scripted | 2.1032 | 0 | 10000 | 3 | 0 | not recorded | not recorded | not recorded | 2033 / 2033 | 1001 / 1032 | 47 |
| 5. claim, one node | none | 1.0000 | 10000 | 0 | 1 | 0 | 0 | 0 | 0 | 0 / 0 | 0 / 0 | 35 |
| 5. claim, one node | scripted | 0.8999 | 8999 | 0 | 1 | 1001 | 2033 | 1032 | 1001 | 2033 / 2033 | 1001 / 1032 | 35 |
| 5. claim, one node | random time | 0.8234 | 8234 | 0 | 1 | 1766 | 1944 | 178 | 1766 | 2001 / 2033 | not recorded | 39 |
| 6. claim, two nodes split | none | 1.0000 | 10000 | 0 | 1 | 0 | 0 | 0 | 0 | 0 / 0 | 0 / 0 | 50 |
| 6. claim, two nodes split | scripted | 0.8999 | 8999 | 0 | 1 | 1001 | 2033 | 1032 | 1001 | 2033 / 2033 | 1001 / 1032 | 61 |
| 6. claim, two nodes split | random time | 0.8192 | 8192 | 0 | 1 | 1808 | 1964 | 156 | 1808 | 2014 / 2033 | not recorded | 44 |

Row 1 for other action windows, without kills:

| action window (ms) | approvals | actions per approval | fired once | fired twice | max | lost |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | 1000 | 15.0930 | 0 | 1000 | 16 | 0 |
| 1 | 1000 | 15.9960 | 0 | 1000 | 16 | 0 |
| 5 | 1000 | 16.0000 | 0 | 1000 | 16 | 0 |
| 20 | 1000 | 16.0000 | 0 | 1000 | 16 | 0 |

Source: [`results/experiment.json`](results/experiment.json), [CI run](https://github.com/danielpuri1901/approve-exactly-once/actions/runs/52266629539), commit `27ffb2e`, seed 20261228, Elixir 1.20.5, OTP 29.2.1, Postgres 16.16 (Ubuntu 16.16-1.pgdg24.04+1), Postgrex 0.23.1.
<!-- results:end -->

## By construction and measured

Some numbers follow from the code.
The run checks them, but a different result there would mean a bug in the harness.

| True by construction | Measured |
| --- | --- |
| One process for each approval fires once when nothing is killed. | Read then act fired 15.09 times at a 0 ms window and 16.00 times at 5 ms and 20 ms. |
| A claim never fires twice while the uniqueness constraint holds. | After the split, all 10,000 approvals had a live `:global` process on each node. Connected, none did. |
| Two split nodes without kills give two effects. | Random-time kills made one process fire twice for 133 approvals, against 1,032 with scripted kills. |
| Scripted kills give counts that equal the schedule. | Random-time kills lost 1,766 claims on one node. 178 more fired but have no done mark. |
| | Connected `:global` cells took 329 and 335 seconds. The one-node process cells took 39 to 44 seconds. |

The 0 ms window still holds one database write between the read and the record.

A claim whose owner was killed stays in the store, without a done mark.
The store cannot say whether that action happened.
In each scripted claim cell, 2,033 claims were unknown: 1,032 had fired and 1,001 were lost.

## The six rows

1. **Read then act.** A worker reads the state in Postgres. If the approval is not done, the worker acts and then records it.
2. **One process.** A `GenServer` holds the state of one approval in memory.
3. **`:global`, connected.** The same process, with one name over two real BEAM nodes.
4. **`:global`, split.** The nodes are disconnected and stay disconnected. This is a network partition: two machines run but cannot talk.
5. **Claim.** `INSERT ... ON CONFLICT DO NOTHING` under a uniqueness constraint. Only the winner acts.
6. **Claim, split.** Both nodes still reach Postgres. A node that cannot reach the store can only refuse. This experiment does not test that case.

In the split rows, 8 workers run on each side.

## Exact terms

- **Consume-once:** one approval is used by at most one resume.
- **At-most-once:** the action can be lost, but it does not repeat.
- **At-least-once:** the action is tried until it happens, so it can repeat.
- **Idempotency key:** an ID sent with the action, so the tool can ignore a repeat.

A claim is at-most-once.
The process design is at-least-once after a crash.
Neither is exactly once when the crash comes between the effect and the record.
An idempotency key that the tool honours closes that gap.
[act-once-gate](https://github.com/danielpuri1901/act-once-gate) is about that.

## Run it

You need Elixir 1.20, OTP 29 and Postgres 16 on `localhost` with user and password `postgres`.

```sh
export ERL_AFLAGS="-kernel dist_auto_connect never"
mix deps.get
mix test
for cell in $(seq 0 19); do mix run run_experiment.exs $cell; done
elixir merge_results.exs
elixir render_readme_table.exs
```

In CI each of the 20 cells runs on its own runner.

The flag matters.
Without it, the first message to a disconnected node connects it again, and the split is gone.

## The paper

[Resume Means Resume](https://arxiv.org/abs/2608.03836) by Sajjad Khan measures what agent frameworks do when a paused run resumes.

| Item | Paper | Ours | Gap |
| --- | --- | --- | --- |
| Concurrent resumes | LangGraph 1.2.9 on SQLite and live Postgres, k = 2, 3, 4, 8, 16 racers, four arrival delays, 10 repetitions per cell. The share of racers that fired was 1.0 in 36 of 40 cells and never below 0.933. | Read then act with 16 workers. The share that fired was 0.943 at 0 ms and 1.0 at 5 ms and 20 ms. | We do not run LangGraph. |
| Width of the race | The window follows the run time of the gated step (k = 4). | Four action windows from 0 to 20 ms. | Different windows and code. |
| Repair | A claim with one `INSERT` under a uniqueness constraint. One effect in 10 of 10 runs on each store, with 2 racers. | The same kind of claim with 16 workers. No approval fired twice in six cells of 10,000. | Our claim is new code, not the paper's library. |
| Crash after the claim | The paper kills processes in other tests. I found no kill test of this claim. | Claim on one node: 1,001 lost with scripted kills and 1,766 with random-time kills. | One kill per approval, and none during the claim itself. |
| Partition | Stated as unmeasured. | Two BEAM nodes that lose each other and keep Postgres. The claim fired no approval twice. | No partition between a node and the store. |

## What Elixir made easier

OTP already has the parts this experiment needs, such as a supervised restart and a second node.

```elixir
DynamicSupervisor.start_child(:workers, %{
  id: :worker,
  start: {Task, :start_link, [task]},
  restart: :transient
})
```

`:transient` restarts a worker that was killed and leaves a finished one alone.
`:peer` starts the second node from inside the experiment.

## Where it did not help

A supervisor gives restart and isolation.
It does not give saved state or exactly-once actions.
A restarted `GenServer` starts empty and does not know that it acted.
`:global` allows one name among connected nodes only.
After a split, each side can register the same name.
Keeping one name over two nodes also cost time: the connected cells were the slowest by far.

## Limits

- The action is a fake with a short sleep and one database write.
- Both nodes run on one machine, and the split is a disconnect of Erlang distribution.
- No Postgres crash, power loss or lost disk write.
- The kill share of 20% is a choice, not a measured crash rate.
- Each scheduled approval is killed once. A restarted worker is not killed again.
- Kills target only the process that performs the action, after it has the claim. No kill lands during the claim itself.
- A scripted kill is the performer calling `Process.exit(self(), :kill)`. A random-time kill comes from another process.
- The longest random delay is measured in each cell, from 6.0 to 7.0 ms. The same approvals are killed in every row, but not at the same microsecond.
- Rows 3 and 4 have no random-time kills.
- Each cell ran on its own GitHub runner. Runners can differ, so compare seconds roughly.

## Related projects

This experiment is a small measurement, not a library.

- [sagents](https://github.com/sagents-ai/sagents) builds AI agents on OTP with human approval steps.
- [durable](https://github.com/wavezync/durable) is a workflow engine that saves each step in Postgres.
- [Continuum](https://github.com/Yyeger/Continuum) is a durable execution engine that replays a journal. Its README says that an interrupted activity may run again and recommends an idempotency key.
- [Jido](https://github.com/agentjido/jido) is an agent framework. It is not a row here because a Jido agent is a process, so it would repeat row 2.

## License

MIT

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

</details>
