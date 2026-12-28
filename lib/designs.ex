defmodule Designs do
  @moduledoc """
  Ways to act on one approval that 16 workers receive.
  Every function here runs on one node. The experiment calls it on each node.
  """

  @db_options [hostname: "localhost", username: "postgres", password: "postgres", database: "postgres"]

  @doc "Starts the database pool and the two supervisors of a node."
  def start_node do
    {:ok, _} = Application.ensure_all_started(:postgrex)

    # Supervisors restart what dies. The high limit lets thousands of kills through.
    supervisor = [strategy: :one_for_one, max_restarts: 1_000_000, max_seconds: 1]

    {:ok, pid} =
      Supervisor.start_link(
        [
          {Postgrex, [name: :db, pool_size: 40] ++ @db_options},
          {DynamicSupervisor, [name: :workers] ++ supervisor},
          {DynamicSupervisor, [name: :servers] ++ supervisor}
        ],
        strategy: :one_for_one
      )

    # The node must outlive the short process that started it (a :peer call).
    Process.unlink(pid)
    :ok
  end

  def query!(sql, params \\ []), do: Postgrex.query!(:db, sql, params)

  @doc "Delivers one approval to `count` supervised workers and waits until all of them finish."
  def deliver(cell, approval, count) do
    caller = self()
    ref = make_ref()

    for _ <- 1..count do
      task = fn ->
        work(cell.design, cell, approval)
        send(caller, ref)
      end

      # :transient means: restart after a crash or a kill, not after a normal end.
      {:ok, _} =
        DynamicSupervisor.start_child(:workers, %{
          id: :worker,
          start: {Task, :start_link, [task]},
          restart: :transient
        })
    end

    for _ <- 1..count do
      receive do
        ^ref -> :ok
      after
        60_000 -> raise "a worker did not finish: #{cell.run} approval #{approval}"
      end
    end

    # The other nodes this node can see. It must stay empty while the nodes are split.
    Node.list()
  end

  # Baseline: read shared state, act if it is not done, then record it.
  defp work(:read_then_act, cell, approval) do
    key = [cell.run, approval]

    if query!("SELECT 1 FROM done WHERE run = $1 AND approval = $2", key).num_rows == 0 do
      act(cell, approval)
      query!("INSERT INTO done VALUES ($1, $2) ON CONFLICT DO NOTHING", key)
    end
  end

  # Claim first. Only the worker whose INSERT wins may act.
  defp work(:claim, cell, approval) do
    key = [cell.run, approval]

    claim = "INSERT INTO claims (run, approval) VALUES ($1, $2) ON CONFLICT DO NOTHING RETURNING 1"

    if query!(claim, key).num_rows == 1 do
      act(cell, approval)
      query!("UPDATE claims SET done = true WHERE run = $1 AND approval = $2", key)
    end
  end

  # One process per approval. The worker asks it to act.
  defp work(:process, cell, approval) do
    case DynamicSupervisor.start_child(:servers, {ApprovalServer, {cell, approval}}) do
      {:ok, _pid} -> :ok
      # Another worker or another node already runs it.
      :ignore -> :ok
    end

    try do
      GenServer.call(ApprovalServer.name(cell, approval), :approve, 30_000)
    catch
      # The server was killed. Ask again, as a client of a supervised server does.
      :exit, {reason, _} when reason in [:noproc, :killed] ->
        Process.sleep(1)
        work(:process, cell, approval)
    end
  end

  @doc """
  The scripted fake action. It writes one row to the effect ledger.
  No design reads the ledger, and the ledger has no uniqueness constraint.
  """
  def act(cell, approval) do
    Process.sleep(cell.ms)
    kill_if_scheduled(cell, approval, :before)
    query!("INSERT INTO effects VALUES ($1, $2)", [cell.run, approval])
    kill_if_scheduled(cell, approval, :after)
  end

  @doc "Where the seed kills the performer of this approval: :before, :after or nil."
  def kill_point(seed, approval) do
    case :erlang.phash2({seed, approval}, 100) do
      n when n < 10 -> :before
      n when n < 20 -> :after
      _ -> nil
    end
  end

  # One kill for each scheduled approval, also across nodes. The `kills` table
  # belongs to the harness. No design reads it.
  defp kill_if_scheduled(%{kill: true} = cell, approval, point) do
    if kill_point(cell.seed, approval) == point do
      first = "INSERT INTO kills VALUES ($1, $2, $3) ON CONFLICT DO NOTHING RETURNING 1"

      if query!(first, [cell.run, approval, Atom.to_string(point)]).num_rows == 1,
        do: Process.exit(self(), :kill)
    end
  end

  defp kill_if_scheduled(_cell, _approval, _point), do: :ok

  @doc "Stops this node's server for an approval. Returns true if the node had one."
  def stop_server(cell, approval) do
    {:global, name} = ApprovalServer.name(cell, approval)
    pid = :global.whereis_name(name)

    is_pid(pid) and node(pid) == node() and
      DynamicSupervisor.terminate_child(:servers, pid) == :ok
  end
end
