defmodule Mix.Tasks.World.SetTest do
  # (Not async: a test changes the store of the orders and the memory of the factory, in the application
  # environment.)
  use ExUnit.Case, async: false

  alias World.{GLBHelper, Orders}

  @dir Path.join(System.tmp_dir!(), "world_set_test")
  @moduletag timeout: 600_000

  setup do
    File.rm_rf!(@dir)
    File.mkdir_p!(@dir)
    Mix.shell(Mix.Shell.Process)
    store = Application.get_env(:world, Orders.Store, [])

    on_exit(fn ->
      Mix.shell(Mix.Shell.IO)
      Application.put_env(:world, Orders.Store, store)
      Application.delete_env(:world, :memory_mb)
    end)

    :ok
  end

  defp set(json) do
    path = Path.join(@dir, "set.json")
    File.write!(path, JSON.encode!(json))
    path
  end

  defp person(age), do: %{"blueprint" => "person", "options" => %{"gender" => 0.0, "age" => age}}

  test "writes the files of a set of two people at mid and far: the same bytes as the factory, and the hash" do
    body = %{"orders" => [person(30), person(62)], "atlas" => true}
    out = Path.join(@dir, "out")
    Mix.Tasks.World.Set.run([set(body), out, "mid", "far", "far"])
    {:ok, answer} = Orders.Set.place(body, "https://world.mkfifo.com")
    hash = answer["set"]
    assert_received {:mix_shell, :info, ["Wrote the files of the set " <> ^hash <> " in " <> _]}

    # The answer of POST /sets, at the origin of the factory.
    assert JSON.decode!(File.read!(Path.join(out, hash <> ".json"))) == answer
    assert hd(answer["variants"])["atlas"]["mid.glb"] == "https://world.mkfifo.com/s/#{hash}/0.mid.glb"

    # Each file of the factory at each level, with the same bytes: the GLB of each variant, the images
    # of the atlas, and the photos (one file for the two levels).
    written = for path <- Path.wildcard(Path.join(out, "**/*.*")), not String.ends_with?(path, ".json"), do: path

    factory =
      for level <- ~w(mid far), {:ok, files} = Orders.Set.files(hash, level), file <- files, into: %{}, do: file

    assert length(written) == map_size(factory)
    for {name, bytes} <- factory, do: assert(File.read!(Path.join(out, name)) == bytes, name)
    assert File.exists?(Path.join([out, hash, "1.far.glb"])) and Enum.any?(written, &(&1 =~ ".photo."))

    # Each image of a GLB is a file next to it, by its URL.
    for level <- ~w(mid far), i <- [0, 1] do
      glb = Path.join([out, hash, "#{i}.#{level}.glb"])

      for image <- GLBHelper.json(File.read!(glb))["images"],
          do: assert(File.exists?(Path.expand(image["uri"], Path.dirname(glb))), image["uri"])
    end

    # With another origin, at one level.
    Mix.Tasks.World.Set.run([set(%{"orders" => [person(30)], "atlas" => true}), out, "far", "--origin", "http://x"])
    {:ok, one} = Orders.Set.place(%{"orders" => [person(30)], "atlas" => true}, "http://x")
    assert JSON.decode!(File.read!(Path.join(out, one["set"] <> ".json"))) == one
  end

  test "a wrong call, a level that is not a level, a set that is not correct, a set with no atlas: errors" do
    assert_raise Mix.Error, ~r/Give a file, a folder and one level or more/, fn -> Mix.Tasks.World.Set.run([]) end
    assert_raise Mix.Error, ~r/Give a file/, fn -> Mix.Tasks.World.Set.run([set(%{}), @dir]) end
    assert_raise Mix.Error, ~r/high is not a level/, fn -> Mix.Tasks.World.Set.run([set(%{}), @dir, "far", "high"]) end

    # The errors of POST /sets.
    assert_raise Mix.Error, ~r/The set is not correct:\n- orders: must be a list of 1 to/, fn ->
      Mix.Tasks.World.Set.run([set(%{"orders" => []}), @dir, "far"])
    end

    assert_raise Mix.Error, ~r/orders.0.blueprint/, fn ->
      Mix.Tasks.World.Set.run([set(%{"orders" => [%{"blueprint" => "none"}], "atlas" => true}), @dir, "far"])
    end

    assert_raise Mix.Error, ~r/The set has no atlas/, fn ->
      Mix.Tasks.World.Set.run([set(%{"orders" => [person(30)]}), @dir, "far"])
    end
  end

  test "a set that needs more memory than the factory has, and a store that fails: errors" do
    Application.put_env(:world, :memory_mb, 1)

    assert_raise Mix.Error, ~r/The set is not correct:\n- : needs more memory than the factory has/, fn ->
      Mix.Tasks.World.Set.run([set(%{"orders" => [person(33)], "atlas" => true}), @dir, "far"])
    end

    Application.delete_env(:world, :memory_mb)
    Application.put_env(:world, Orders.Store, program: "/no/such/program")

    assert_raise Mix.Error, ~r/The store of the orders failed/, fn ->
      Mix.Tasks.World.Set.run([set(%{"orders" => [person(34)], "atlas" => true}), @dir, "far"])
    end
  end
end
