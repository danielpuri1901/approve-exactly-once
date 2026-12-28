defmodule ClaimTest do
  use ExUnit.Case

  @approvals 200
  @moduletag timeout: 300_000

  setup_all do
    %{cluster: Experiment.start()}
  end

  setup do
    Experiment.create_tables(true)
    :ok
  end

  defp run(cluster, design, nodes, kill) do
    Experiment.run(cluster, %{
      run: "#{design}-#{nodes}-#{kill}",
      design: design,
      nodes: nodes,
      kill: kill,
      seed: 20_261_228,
      ms: 5,
      kill_delay_max_us: Experiment.usual_action_us(5),
      approvals: @approvals
    })
  end

  defp scheduled(point),
    do: Enum.count(1..@approvals, &(Designs.kill_point(20_261_228, &1) == point))

  test "claim with kills never fires twice, and shows what it does not know", %{cluster: c} do
    result = run(c, :claim, :one, :scripted)

    assert Experiment.claim_holds?(result)
    assert result.kills_before_effect == scheduled(:before)
    assert result.kills_after_effect == scheduled(:after)
    assert result.lost == scheduled(:before)
    assert result.unknown == scheduled(:before) + scheduled(:after)
    assert result.unknown_fired == scheduled(:after)
    assert result.unknown_lost == scheduled(:before)
  end

  test "claim with random-time kills never fires twice", %{cluster: c} do
    result = run(c, :claim, :one, :random)

    assert Experiment.claim_holds?(result)
    assert result.kills_tried == scheduled(:before) + scheduled(:after)
    assert result.kills_hit > 0
    # Every lost approval is visible as a claim without a done mark.
    assert result.lost == result.unknown_lost
    assert result.fired_once + result.lost == @approvals
  end

  test "planted bug: without the uniqueness constraint the same check fails", %{cluster: c} do
    Experiment.create_tables(false)
    result = run(c, :claim, :one, :none)

    refute Experiment.claim_holds?(result)
    assert result.fired_twice == @approvals
  end

  test "one process per approval fires again when killed after the effect", %{cluster: c} do
    result = run(c, :process, :one, :scripted)

    assert result.lost == 0
    assert result.fired_twice == scheduled(:after)
  end

  test "split nodes: each has its own :global process, the claim still holds", %{cluster: c} do
    process = run(c, :process, :split, :none)
    assert process.approvals_with_a_server_on_each_node == @approvals
    assert process.fired_twice == @approvals

    claim = run(c, :claim, :split, :none)
    assert Experiment.claim_holds?(claim)
    assert claim.nodes_seen_by_first_at_end == []

    connected = run(c, :process, :connected, :none)
    assert connected.approvals_with_a_server_on_each_node == 0
    assert connected.fired_once == @approvals
  end
end
