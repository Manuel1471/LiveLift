defmodule LiveLiftDemo.MixProject do
  use Mix.Project

  def project do
    [
      app: :live_lift_demo,
      version: "0.1.0",
      elixir: "~> 1.17",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      compilers: [:phoenix_live_view] ++ Mix.compilers(),
      listeners: [Phoenix.CodeReloader]
    ]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [
      mod: {LiveLiftDemo.Application, []},
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  def cli do
    [
      preferred_envs: [precommit: :test]
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      {:live_lift, path: "../.."},
      {:phoenix, "~> 1.8.16"},
      {:phoenix_html, "~> 4.1"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:phoenix_live_view, "~> 1.2.17"},
      {:lazy_html, ">= 0.1.0", only: :test},
      {:esbuild, "~> 0.10", runtime: Mix.env() == :dev},
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      {:jason, "~> 1.2"},
      {:dns_cluster, "~> 0.3.1"},
      {:bandit, "~> 1.5"}
    ]
  end

  defp inspector_flag do
    if Mix.env() == :dev, do: " --define:LIVE_LIFT_INSPECT=true", else: ""
  end

  defp remove_development_maps(_args) do
    # This directory is owned by the demo's esbuild output.
    output = "priv/static/assets/js"
    external = Path.wildcard("#{output}/**/*.{map,map.gz,map.br}")

    inline =
      "#{output}/**/*.{js,css}"
      |> Path.wildcard()
      |> Enum.filter(fn path ->
        Regex.match?(~r/^(?:\/\/|\/\*)# sourceMappingURL=data:/m, File.read!(path))
      end)
      |> Enum.flat_map(fn path -> [path | Path.wildcard("#{path}.{gz,br}")] end)

    Enum.each(external ++ inline, &File.rm!/1)
  end

  # Aliases are shortcuts or tasks specific to the current project.
  # For example, to install project dependencies and perform other setup tasks, run:
  #
  #     $ mix setup
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      setup: ["deps.get", "assets.setup", "assets.build"],
      "assets.setup": ["esbuild.install --if-missing"],
      "assets.build": [
        "compile",
        "live_lift.compile --split --output assets/js/generated_views.js",
        "esbuild live_lift_demo --sourcemap=external#{inspector_flag()}"
      ],
      "assets.deploy": [
        "live_lift.compile --split --output assets/js/generated_views.js",
        "esbuild live_lift_demo --minify",
        &remove_development_maps/1,
        "phx.digest"
      ],
      precommit: ["compile --warnings-as-errors", "deps.unlock --unused", "format", "test"]
    ]
  end
end
