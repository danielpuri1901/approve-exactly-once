# Joins results/cells/*.json into results/experiment.json.
cells =
  Path.wildcard("results/cells/*.json")
  |> Enum.map(&JSON.decode!(File.read!(&1)))
  |> Enum.sort_by(& &1["index"])

20 = length(cells)
# Every cell must come from the same commit, run and versions.
[meta] = cells |> Enum.map(& &1["meta"]) |> Enum.uniq()

# One cell per line keeps the file readable and its diffs small.
lines = fn part ->
  cells
  |> Enum.filter(&(&1["part"] == part))
  |> Enum.map_join(",\n", &("    " <> JSON.encode!(&1["result"])))
end

File.write!("results/experiment.json", """
{
  "meta": #{JSON.encode!(meta)},
  "table": [
#{lines.("table")}
  ],
  "windows": [
#{lines.("windows")}
  ]
}
""")

broken =
  for %{"result" => r} <- cells, r["design"] == "claim", r["fired_twice"] > 0, do: r["run"]

if broken != [], do: raise("a claim cell fired twice: #{inspect(broken)}")
