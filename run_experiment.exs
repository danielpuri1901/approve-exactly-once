# Runs every cell and writes results/experiment.json.
seed = 20_261_228
cluster = Experiment.start()

designs = [
  {:read_then_act, :one},
  {:process, :one},
  {:process, :connected},
  {:process, :split},
  {:claim, :one},
  {:claim, :split}
]

kill_delay_max_us = Experiment.usual_action_us(5)

cell = fn design, nodes, kill, ms, approvals ->
  run = "#{design}-#{nodes}-#{kill}-#{ms}ms"
  spec = %{run: run, design: design, nodes: nodes, kill: kill, seed: seed, ms: ms}
  spec = Map.merge(spec, %{approvals: approvals, kill_delay_max_us: kill_delay_max_us})
  result = Map.merge(spec, Experiment.run(cluster, spec))
  IO.puts(JSON.encode!(result))
  result
end

# The rows that also get random-time kills.
random = [{:read_then_act, :one}, {:process, :one}, {:claim, :one}, {:claim, :split}]

table =
  for {design, nodes} <- designs,
      kill <- [:none, :scripted] ++ if({design, nodes} in random, do: [:random], else: []),
      do: cell.(design, nodes, kill, 5, 10_000)

windows = for ms <- [0, 1, 5, 20], do: cell.(:read_then_act, :one, :none, ms, 1_000)

[[postgres]] = Designs.query!("SHOW server_version").rows
otp = File.read!(Path.join([:code.root_dir(), "releases", System.otp_release(), "OTP_VERSION"]))

meta = %{
  commit: System.get_env("GITHUB_SHA"),
  run_url:
    "#{System.get_env("GITHUB_SERVER_URL")}/#{System.get_env("GITHUB_REPOSITORY")}/actions/runs/#{System.get_env("GITHUB_RUN_ID")}",
  seed: seed,
  workers_per_approval: 16,
  kill_delay_max_us: kill_delay_max_us,
  elixir: System.version(),
  otp: String.trim(otp),
  postgres: postgres,
  postgrex: to_string(Application.spec(:postgrex, :vsn))
}

# One cell per line keeps the file readable and its diffs small.
lines = fn cells -> Enum.map_join(cells, ",\n", &("    " <> JSON.encode!(&1))) end

File.mkdir_p!("results")

File.write!("results/experiment.json", """
{
  "meta": #{JSON.encode!(meta)},
  "table": [
#{lines.(table)}
  ],
  "windows": [
#{lines.(windows)}
  ]
}
""")

broken = for r <- table, r.design == :claim, not Experiment.claim_holds?(r), do: r.run
if broken != [], do: raise("a claim cell fired twice: #{inspect(broken)}")
