defmodule ApproveExactlyOnce.MixProject do
  use Mix.Project

  def project do
    [
      app: :approve_exactly_once,
      version: "0.1.0",
      elixir: "~> 1.20",
      deps: [{:postgrex, "~> 0.23"}]
    ]
  end

  def application, do: [extra_applications: [:logger]]
end
