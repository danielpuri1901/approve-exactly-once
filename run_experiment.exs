# Runs one cell and writes results/cells/NN.json: mix run run_experiment.exs 0
# Cells 0 to 15 are the main table. Cells 16 to 19 are the window sweep.
# CI gives each cell its own runner, so no cell competes with another for time.
seed = 20_261_228

designs = [
  {:read_then_act, :one},
  {:process, :one},
  {:process, :connected},
  {:process, :split},
  {:claim, :one},
  {:claim, :split}
]

# The rows that also get random-time kills.
random = [{:read_then_act, :one}, {:process, :one}, {:claim, :one}, {:claim, :split}]

table =
  for {design, nodes} <- designs,
      kill <- [:none, :scripted] ++ if({design, nodes} in random, do: [:random], else: []),
      do: {"table", design, nodes, kill, 5, 10_000}

windows = for ms <- [0, 1, 5, 20], do: {"windows", :read_then_act, :one, :none, ms, 1_000}

index = System.argv() |> hd() |> String.to_integer()
{part, design, nodes, kill, ms, approvals} = Enum.at(table ++ windows, index)

cluster = Experiment.start()
kill_delay_max_us = Experiment.usual_action_us(5)

spec = %{
  run: "#{design}-#{nodes}-#{kill}-#{ms}ms",
  design: design,
  nodes: nodes,
  kill: kill,
  seed: seed,
  ms: ms,
  approvals: approvals,
  kill_delay_max_us: kill_delay_max_us
}

result = Map.merge(spec, Experiment.run(cluster, spec))

[[postgres]] = Designs.query!("SHOW server_version").rows
otp = File.read!(Path.join([:code.root_dir(), "releases", System.otp_release(), "OTP_VERSION"]))

meta = %{
  commit: System.get_env("GITHUB_SHA"),
  run_url:
    "#{System.get_env("GITHUB_SERVER_URL")}/#{System.get_env("GITHUB_REPOSITORY")}/actions/runs/#{System.get_env("GITHUB_RUN_ID")}",
  seed: seed,
  workers_per_approval: 16,
  elixir: System.version(),
  otp: String.trim(otp),
  postgres: postgres,
  postgrex: to_string(Application.spec(:postgrex, :vsn))
}

json = JSON.encode!(%{index: index, part: part, meta: meta, result: result})
IO.puts(json)
File.mkdir_p!("results/cells")
File.write!("results/cells/#{String.pad_leading("#{index}", 2, "0")}.json", json)

if part == "table" and design == :claim and not Experiment.claim_holds?(result),
  do: raise("a claim cell fired twice: #{spec.run}")
