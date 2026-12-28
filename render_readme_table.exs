# Writes the README tables from results/experiment.json.
# With --check it writes nothing and fails if README and file disagree.
labels = %{
  {"read_then_act", "one"} => "1. read then act",
  {"process", "one"} => "2. one process, one node",
  {"process", "connected"} => "3. one `:global` process, two nodes connected",
  {"process", "split"} => "4. one `:global` process, two nodes split",
  {"claim", "one"} => "5. claim, one node",
  {"claim", "split"} => "6. claim, two nodes split"
}

row = fn cells -> "| " <> Enum.join(cells, " | ") <> " |" end
decimal = fn x -> :erlang.float_to_binary(x / 1, decimals: 4) end

counts = fn r ->
  [decimal.(r["actions_per_approval"])] ++
    Enum.map(~w(fired_once fired_twice max_fired lost unknown unknown_fired unknown_lost), &r[&1])
end

render = fn
  nil ->
    ""

  %{"meta" => meta, "table" => table, "windows" => windows} ->
    head = [
      "actions per approval",
      "fired once",
      "fired twice",
      "max",
      "lost",
      "unknown",
      "unknown, had fired",
      "unknown, lost"
    ]

    main_head =
      ["design", "kills"] ++
        head ++ ["kills that hit / tried", "before / after effect", "seconds"]

    main =
      for r <- table do
        hit = "#{r["kills_hit"]} / #{r["kills_tried"]}"

        points =
          case r["kills_before_effect"] do
            "not recorded" -> "not recorded"
            before -> "#{before} / #{r["kills_after_effect"]}"
          end

        kill = %{"none" => "none", "scripted" => "scripted", "random" => "random time"}[r["kill"]]

        row.(
          [labels[{r["design"], r["nodes"]}], kill] ++
            counts.(r) ++ [hit, points, round(r["seconds"])]
        )
      end

    window_head = ["action window (ms)", "approvals"] ++ Enum.take(head, 5)

    window =
      for r <- windows, do: row.([r["ms"], r["approvals"]] ++ Enum.take(counts.(r), 5))

    Enum.join(
      [row.(main_head), row.(Enum.map(main_head, fn _ -> "---" end))] ++
        main ++
        ["", "Row 1 for other action windows, without kills:", ""] ++
        [row.(window_head), row.(Enum.map(window_head, fn _ -> "---" end))] ++
        window ++
        [
          "",
          "Source: [`results/experiment.json`](results/experiment.json), " <>
            "[CI run](#{meta["run_url"]}), commit `#{String.slice(meta["commit"], 0, 7)}`, " <>
            "seed #{meta["seed"]}, Elixir #{meta["elixir"]}, OTP #{meta["otp"]}, " <>
            "Postgres #{meta["postgres"]}, Postgrex #{meta["postgrex"]}."
        ],
      "\n"
    )
end

results =
  case File.read("results/experiment.json") do
    {:ok, text} -> JSON.decode!(text)
    {:error, :enoent} -> nil
  end

readme = File.read!("README.md")
[top, rest] = String.split(readme, "<!-- results:start -->\n")
[_old, bottom] = String.split(rest, "<!-- results:end -->")

table = render.(results)
table = if table == "", do: "", else: table <> "\n"
new = top <> "<!-- results:start -->\n" <> table <> "<!-- results:end -->" <> bottom

cond do
  "--check" not in System.argv() -> File.write!("README.md", new)
  new != readme -> raise "README table and results/experiment.json disagree"
  true -> :ok
end
