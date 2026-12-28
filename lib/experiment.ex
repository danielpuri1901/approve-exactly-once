defmodule Experiment do
  @moduledoc "Runs one cell of the table on one or two real BEAM nodes and counts the effect ledger."

  # Approvals in flight at the same time. 2 x 16 workers fit in the pool of 40,
  # so no worker waits for a database connection.
  @in_flight 2

  @doc "Makes this VM a node, starts a second node, and creates the tables."
  def start(options \\ []) do
    # Without this flag a message to a disconnected node reconnects it silently.
    :never = Application.fetch_env!(:kernel, :dist_auto_connect)
    {_, 0} = System.cmd("epmd", ["-daemon"])

    unless Node.alive?(),
      do: {:ok, _} = :net_kernel.start(:experiment, %{name_domain: :shortnames})

    # :standard_io gives a control channel that stays up while the nodes are split.
    {:ok, peer, peer_node} =
      :peer.start_link(%{name: :peer.random_name(), connection: :standard_io})

    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(peer, :application, :ensure_all_started, [:elixir])
    :never = :peer.call(peer, :application, :get_env, [:kernel, :dist_auto_connect, :unset])
    :ok = :peer.call(peer, Designs, :start_node, [])
    :ok = Designs.start_node()
    create_tables(Keyword.get(options, :unique_claims, true))
    %{peer: peer, node: peer_node}
  end

  def create_tables(unique_claims) do
    key = if unique_claims, do: ", PRIMARY KEY (run, approval)", else: ""

    for sql <- [
          "DROP TABLE IF EXISTS effects, done, claims, kills",
          # The effect ledger: a plain index, no uniqueness constraint.
          "CREATE TABLE effects (run text, approval int)",
          "CREATE INDEX ON effects (run, approval)",
          "CREATE TABLE done (run text, approval int, PRIMARY KEY (run, approval))",
          "CREATE TABLE claims (run text, approval int, done boolean DEFAULT false#{key})",
          "CREATE INDEX ON claims (run, approval)",
          "CREATE TABLE kills (run text, approval int, point text, hit boolean, " <>
            "PRIMARY KEY (run, approval))"
        ],
        do: Designs.query!(sql)
  end

  @doc """
  `cell` has :run, :design, :nodes (:one, :connected or :split), :kill (:none, :scripted or :random),
  :seed, :ms and :approvals. Random kills also need :kill_delay_max_us.
  Every approval goes to 16 workers: 16 on one node, or 8 on each of two nodes.
  """
  def run(cluster, cell) do
    split_or_connect(cluster, cell.nodes)
    started = System.monotonic_time(:millisecond)

    both_had_server =
      1..cell.approvals
      |> Task.async_stream(&approval(cluster, cell, &1),
        max_concurrency: @in_flight,
        timeout: 120_000,
        ordered: false
      )
      |> Enum.count(fn {:ok, both} -> both end)

    seconds = (System.monotonic_time(:millisecond) - started) / 1000
    wait_for_killers(cell)

    cell
    |> count()
    |> Map.merge(%{seconds: seconds})
    |> Map.merge(evidence(cluster, cell, both_had_server))
  end

  defp approval(_cluster, %{nodes: :one} = cell, approval) do
    Designs.deliver(cell, approval, 16)
    if cell.design == :process, do: Designs.stop_server(cell, approval)
    false
  end

  defp approval(%{peer: peer}, cell, approval) do
    there = Task.async(fn -> :peer.call(peer, Designs, :deliver, [cell, approval, 8], 90_000) end)
    seen_here = Designs.deliver(cell, approval, 8)
    seen_there = Task.await(there, 100_000)

    if cell.nodes == :split, do: {[], []} = {seen_here, seen_there}

    if cell.design == :process do
      # Two true values mean two live processes held the same global name.
      here = Designs.stop_server(cell, approval)
      there = :peer.call(peer, Designs, :stop_server, [cell, approval])
      here and there
    else
      false
    end
  end

  defp split_or_connect(_cluster, :one), do: :ok

  defp split_or_connect(%{node: node}, :connected) do
    true = Node.connect(node)
    :ok = :global.sync()
  end

  defp split_or_connect(%{node: node, peer: peer}, :split) do
    # First connect, so that the split is a real disconnect of a live cluster.
    true = Node.connect(node)
    :ok = :global.sync()
    true = Node.disconnect(node)
    [] = Node.list()
    [] = :peer.call(peer, Node, :list, [])
  end

  defp evidence(_cluster, %{nodes: :one}, _), do: %{}

  defp evidence(%{peer: peer}, cell, both_had_server) do
    %{
      nodes_seen_by_first_at_end: Enum.map(Node.list(), &to_string/1),
      nodes_seen_by_second_at_end: Enum.map(:peer.call(peer, Node, :list, []), &to_string/1),
      prevent_overlapping_partitions:
        Application.get_env(:kernel, :prevent_overlapping_partitions, true),
      approvals_with_a_server_on_each_node: if(cell.design == :process, do: both_had_server)
    }
  end

  @doc """
  The usual time of one performance in microseconds: the action window plus the
  ledger write and the done mark. Median of 200. Random kill delays fall below it.
  """
  def usual_action_us(ms) do
    times =
      for i <- 1..200 do
        {us, _} =
          :timer.tc(fn ->
            Process.sleep(ms)
            Designs.query!("INSERT INTO effects VALUES ('timing', $1)", [i])
            Designs.query!("INSERT INTO done VALUES ('timing', $1) ON CONFLICT DO NOTHING", [i])
          end)

        us
      end

    times |> Enum.sort() |> Enum.at(100)
  end

  # A killer can report a moment after the last worker finished.
  defp wait_for_killers(cell, tries \\ 500) do
    open = "SELECT count(*) FROM kills WHERE run = $1 AND hit IS NULL"

    case Designs.query!(open, [cell.run]).rows do
      [[0]] ->
        :ok

      _ when tries > 0 ->
        Process.sleep(10)
        wait_for_killers(cell, tries - 1)
    end
  end

  @doc "Counts the effect ledger, the kills, and for claims the records without a done mark."
  def count(cell) do
    ledger = """
    SELECT count(*) FILTER (WHERE n = 1), count(*) FILTER (WHERE n >= 2),
           count(*) FILTER (WHERE n = 0), max(n), sum(n)::bigint
    FROM (SELECT a, count(e.approval) AS n
          FROM generate_series(1, $2::int) AS a
          LEFT JOIN effects e ON e.run = $1 AND e.approval = a
          GROUP BY a) AS per_approval
    """

    [[once, twice, lost, max, total]] = Designs.query!(ledger, [cell.run, cell.approvals]).rows

    kills = """
    SELECT count(*), count(*) FILTER (WHERE hit),
           count(*) FILTER (WHERE point = 'before'), count(*) FILTER (WHERE point = 'after')
    FROM kills WHERE run = $1
    """

    [[tried, hit, before, later]] = Designs.query!(kills, [cell.run]).rows

    # A random kill has no known point, so before and after are not recorded.
    {before, later} =
      if cell.kill == :random, do: {"not recorded", "not recorded"}, else: {before, later}

    Map.merge(unknown(cell), %{
      actions_per_approval: total / cell.approvals,
      fired_once: once,
      fired_twice: twice,
      max_fired: max,
      lost: lost,
      kills_tried: tried,
      kills_hit: hit,
      kills_before_effect: before,
      kills_after_effect: later
    })
  end

  # A claim without a done mark: the store cannot say whether the action happened.
  defp unknown(%{design: :claim} = cell) do
    sql = """
    SELECT count(*), count(*) FILTER (WHERE fired), count(*) FILTER (WHERE NOT fired)
    FROM (SELECT DISTINCT approval,
                 EXISTS (SELECT 1 FROM effects e
                         WHERE e.run = c.run AND e.approval = c.approval) AS fired
          FROM claims c WHERE run = $1 AND NOT done) AS open_claims
    """

    [[unknown, fired, lost]] = Designs.query!(sql, [cell.run]).rows
    %{unknown: unknown, unknown_fired: fired, unknown_lost: lost}
  end

  defp unknown(_cell) do
    %{unknown: "not recorded", unknown_fired: "not recorded", unknown_lost: "not recorded"}
  end

  @doc "The registered failure rule for a claim cell: no approval fires twice."
  def claim_holds?(result), do: result.fired_twice == 0
end
