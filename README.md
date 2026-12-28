# approve-exactly-once

Work in progress, no results yet.

One human approval arrives.
16 workers all try to act on it.
How many times does the action happen?

<!-- results:start -->
<!-- results:end -->

## By construction and measured

Some numbers follow from the code.
The run checks them, but a different result there would mean a bug in the harness.

| True by construction | Measured |
| --- | --- |
| One process for each approval fires once when nothing is killed. | How often read then act fires twice, for each action window. |
| A claim never fires twice while the uniqueness constraint holds. | Whether the split gives two live processes with the same `:global` name. |
| Two split nodes without kills give two effects. | What random-time kills break. |
| Scripted kills give counts that equal the schedule. | Speed. |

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
| Concurrent resumes | LangGraph 1.2.9 on SQLite and live Postgres, k = 2, 3, 4, 8, 16 racers, four arrival delays, 10 repetitions per cell. The share of racers that fired was 1.0 in 36 of 40 cells and never below 0.933. | Read then act with 16 workers, written for this experiment. | We do not run LangGraph. |
| Width of the race | The window follows the run time of the gated step (k = 4). | Four action windows from 0 to 20 ms. | Different windows and code. |
| Repair | A claim with one `INSERT` under a uniqueness constraint. One effect in 10 of 10 runs on each store, with 2 racers. | The same kind of claim with 16 workers and 10,000 approvals. | Our claim is new code, not the paper's library. |
| Crash after the claim | The paper kills processes in other tests. I found no kill test of this claim. | Scripted and random-time kills. | One killed process per approval, no power loss. |
| Partition | Stated as unmeasured. | Two BEAM nodes that lose each other and keep Postgres. | No partition between a node and the store. |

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

## Limits

- The action is a fake with a short sleep and one database write.
- Both nodes run on one machine, and the split is a disconnect of Erlang distribution.
- No Postgres crash, power loss or lost disk write.
- The kill share of 20% is a choice, not a measured crash rate.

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
