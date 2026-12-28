defmodule ApprovalServer do
  @moduledoc """
  One process for one approval. It remembers in memory that it acted.
  `:global` allows one such process for each name among connected nodes.
  """
  use GenServer, restart: :transient

  def name(cell, approval), do: {:global, {cell.run, approval}}

  def start_link({cell, approval} = arg) do
    case GenServer.start_link(__MODULE__, arg, name: name(cell, approval)) do
      {:error, {:already_started, pid}} ->
        if node(pid) == node() and not Process.alive?(pid) do
          # A restart came before :global removed the dead process. Try again.
          Process.sleep(1)
          start_link(arg)
        else
          :ignore
        end

      started ->
        started
    end
  end

  @impl true
  def init({cell, approval}), do: {:ok, %{cell: cell, approval: approval, done: false}}

  @impl true
  def handle_call(:approve, _from, state) do
    unless state.done, do: Designs.act(state.cell, state.approval)
    {:reply, :ok, %{state | done: true}}
  end
end
