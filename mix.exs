defmodule World.MixProject do
  use Mix.Project

  def project do
    [
      app: :world,
      version: "0.1.0",
      elixir: "~> 1.20",
      start_permanent: Mix.env() == :prod,
      elixirc_paths: if(Mix.env() == :test, do: ["lib", "test/support"], else: ["lib"]),
      # The core of Wings 3D (wings/, scripts/wings.sh). The parse
      # transform of its texts (intl_tools) compiles first.
      erlc_paths: ["wings/intl_tools", "wings/e3d", "wings/src"],
      erlc_include_path: "wings/src",
      erlc_options: [{:i, ~c"wings/src"}, {:i, ~c"wings/e3d"}, {:i, ~c"wings/intl_tools"}, :nowarn_export_all],
      deps: deps(),
      # The release for the Worker (scripts/edge.sh): the WebAssembly
      # runtime of beam.com has its own ERTS.
      # The files of the catalog (priv/models) and the kit of a person
      # (priv/kit) are static files of the site: the VM does not read
      # them, so the release has none. The files of MakeHuman
      # (priv/makehuman, 35 MB) are static files too: at the edge the VM
      # reads each one that a build needs through a port
      # (World.People.Files), so the module edge.com, which stays in the
      # isolate of 128 MB next to the memory of the VM, does not hold them.
      releases: [
        world: [include_erts: System.get_env("RELEASE_ERTS") != "false", steps: [:assemble, &no_site_files/1]]
      ],
      aliases: aliases(),
      test_coverage: [
        summary: [threshold: 100],
        # The copy of Wings 3D has its own tests upstream. The catalog is a
        # reference of what World made: no test builds its models.
        ignore_modules: [~r/^:?(wings_|e3d|tools$|trace_2d$)/, World.GLBHelper, World.Catalog]
      ]
    ]
  end

  def cli, do: [preferred_envs: [precommit: :test]]

  # The scale of the clock of the world (World.Clock.world/0): one day in
  # a second, and in the tests 1,000 days in a second (a site of a year
  # takes 0.4 s of the wall clock).
  def application,
    do: [
      mod: {World.Application, []},
      extra_applications: [:logger, :crypto],
      env: [scale: if(Mix.env() == :test, do: 86_400_000, else: 86_400)]
    ]

  defp deps do
    [
      {:bandit, "~> 1.14"},
      {:plug, "~> 1.20"},
      {:stream_data, "~> 1.4", only: [:dev, :test]},
      # The order flow of the world in TLA+ (specs/): its model check with
      # the native checker of Accord (no Java), and the replay of the log
      # of a run (the branch feat/native-tla-checker).
      {:accord,
       github: "sntran/accord", ref: "8de06a28c098800ccb57e203b8e199c9dec106d6", only: [:dev, :test], runtime: false}
    ]
  end

  defp aliases do
    [precommit: ["compile --warnings-as-errors", "format", "test --cover"]]
  end

  defp no_site_files(release) do
    for dir <- ~w(models kit makehuman ground terrain),
        do: File.rm_rf!(Path.join([release.path, "lib", "world-#{release.version}", "priv", dir]))

    release
  end
end
