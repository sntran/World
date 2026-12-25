defmodule World.CompressTest do
  # A GLB in fewer bytes (plan 0023, R5).
  use ExUnit.Case, async: true
  alias World.{Compress, Frame, GLB, GLBHelper, MeshoptUndo, Orders, Scene}
  alias World.Scene.{Node, Primitive}

  @fixtures Path.expand("../js/fixtures/meshopt", __DIR__)

  # The most that each attribute can move.
  @most %{
    "POSITION" => 1.2e-4,
    "NORMAL" => 0.006,
    "TANGENT" => 0.006,
    "TEXCOORD_0" => 1.0e-4,
    "COLOR_0" => 2.0e-5,
    "WEIGHTS_0" => 0.008,
    "_FUR" => 4.0e-5,
    "_FUR_DIR" => 0.005,
    "_FINISH" => 0.0,
    "_LIGHT" => 0.0,
    "MOVE_POSITION" => 6.0e-5,
    "MOVE_NORMAL" => 0.001,
    "time" => 7.0e-5,
    "rotation" => 5.0e-4,
    "translation" => 6.0e-5,
    "weights" => 0.001
  }

  # A tube of 16 rings with two bones, a color, UVs, a fur, a finish and a
  # light at each point; a shape that moves its top; a clip; and a wall of
  # one box at 40 places.
  def thing do
    {rings, sides} = {16, 12}
    at = fn r, s -> r * sides + rem(s, sides) end

    points =
      for r <- 0..rings, s <- 0..(sides - 1) do
        a = 2 * :math.pi() * s / sides
        k = 0.1 + 0.03 * :math.sin(r * 0.7)
        {{k * :math.cos(a), k * :math.sin(a), 0.05 * r}, {:math.cos(a), :math.sin(a), 0.0}, r / rings, s / sides}
      end

    indices =
      for r <- 0..(rings - 1), s <- 0..(sides - 1) do
        [at.(r, s), at.(r, s + 1), at.(r + 1, s), at.(r, s + 1), at.(r + 1, s + 1), at.(r + 1, s)]
      end

    tube = %Primitive{
      material: :skin,
      positions: for({p, _, _, _} <- points, do: p),
      normals: for({_, n, _, _} <- points, do: n),
      indices: List.flatten(indices),
      uvs: for({_, _, u, v} <- points, do: {v, u}),
      colors: for({_, _, u, v} <- points, do: {round(255 * u), 120, round(255 * v)}),
      joints: for(_ <- points, do: {0, 1, 0, 0}),
      weights: for({_, _, u, _} <- points, do: {1 - u, u, 0.0, 0.0}),
      fur: for({_, _, u, _} <- points, do: 0.02 * u),
      fur_dirs: for(_ <- points, do: {0.0, 0.0, 1.0}),
      finish: for({_, _, u, _} <- points, do: {round(255 * u), 0, {round(90 * u), 0, 0}}),
      targets: [
        {"wide",
         for({{{x, y, _}, _, u, _}, i} <- Enum.with_index(points), u > 0.5, into: %{}, do: {i, {x * u, y * u, 0.0}}),
         for({{_, _, u, _}, i} <- Enum.with_index(points), u > 0.5, into: %{}, do: {i, {0.0, 0.0, 0.1 * u}})}
      ]
    }

    corners = for x <- [0, 1], y <- [0, 1], z <- [0, 1], do: {x / 4, y / 8, z / 16}
    faces = [{0, 1, 3, 2}, {4, 6, 7, 5}, {0, 4, 5, 1}, {2, 3, 7, 6}, {0, 2, 6, 4}, {1, 5, 7, 3}]

    box = %Primitive{
      material: :brick,
      positions: for({a, b, c, d} <- faces, i <- [a, b, c, d], do: Enum.at(corners, i)),
      normals:
        for(
          n <- [{-1.0, 0.0, 0.0}, {1.0, 0.0, 0.0}, {0.0, -1.0, 0.0}, {0.0, 1.0, 0.0}, {0.0, 0.0, -1.0}, {0.0, 0.0, 1.0}],
          _ <- 1..4,
          do: n
        ),
      indices: for(f <- 0..5, i <- [0, 1, 2, 0, 2, 3], do: 4 * f + i)
    }

    %Scene{
      name: "thing",
      materials: %{
        skin: %{"color" => [255, 255, 255], "roughness" => 0.7, "metalness" => 0.0},
        brick: %{"color" => [160, 64, 32], "roughness" => 0.9, "metalness" => 0.0}
      },
      nodes: [
        %Node{name: "thing"},
        %Node{name: "low", parent: 0},
        %Node{name: "high", parent: 1, frame: %Frame{at: {0.0, 0.0, 0.4}}},
        %Node{name: "tube", parent: 0, primitives: [tube], skin: 0},
        %Node{
          name: "wall",
          parent: 0,
          primitives: [box],
          instances: for(i <- 0..39, do: %Frame{at: {0.27 * rem(i, 8), 1.0, 0.07 * div(i, 8)}})
        }
      ],
      skins: [%{joints: [1, 2], inverse_bind: [%Frame{}, %Frame{at: {0.0, 0.0, -0.4}}]}],
      animations: [
        %{
          name: "bend",
          channels: [
            clip(2, :rotation, &Frame.turn({1.0, 0.0, 0.0}, 30 * :math.sin(&1 / 12 * :math.pi()))),
            clip(1, :translation, &{0.0, 0.0, 0.01 * :math.sin(&1 / 4)}),
            clip(3, :weights, &[(&1 / 24) ** 2])
          ]
        }
      ]
    }
  end

  defp clip(node, path, value),
    do: %{node: node, path: path, times: for(i <- 0..24, do: i / 24), values: for(i <- 0..24, do: value.(i))}

  test "a file with bones, a shape, a clip and copies: smaller, with the same lists, and the extensions" do
    a = GLB.encode(thing())
    b = Compress.glb(a)
    same!(a, b)
    json = GLBHelper.json(b)
    names = ["EXT_meshopt_compression", "KHR_mesh_quantization"]
    assert names -- json["extensionsRequired"] == [] and names -- json["extensionsUsed"] == []
    # (The copies need their extension as before.)
    assert "EXT_mesh_gpu_instancing" in json["extensionsUsed"]
    # The second buffer has the size of the lists that an app undoes, and no bytes in the file.
    assert [
             %{"byteLength" => size},
             %{"byteLength" => wide, "extensions" => %{"EXT_meshopt_compression" => %{"fallback" => true}}}
           ] = json["buffers"]

    assert size < byte_size(b) and wide > 1.5 * size
    assert byte_size(b) < 0.62 * byte_size(a)

    copies = Enum.find(json["nodes"], &(&1["name"] == "wall"))["extensions"]["EXT_mesh_gpu_instancing"]["attributes"]
    for {name, i} <- copies, name in ~w(TRANSLATION ROTATION), do: near!(String.downcase(name), a, b, i)

    # test/js/meshopt.test.js reads the same two files with the loader and the decoder that three.js has.
    # (`FIXTURES=1 mix test test/world/compress_test.exs` writes them again.)
    for {name, bytes} <- [{"thing.glb", a}, {"thing.meshopt.glb", b}] do
      path = Path.join(@fixtures, name)
      if System.get_env("FIXTURES"), do: File.write!(path, bytes)
      assert File.read!(path) == bytes
    end
  end

  test "the files of the catalog: a fur, a photo, tangents, glass, shapes of a face, and large numbers of points" do
    for name <- ~w(cow.far sandal_vn.far woman.far egg_chair_person.mid),
        path = "priv/models/#{name}.glb",
        File.exists?(path) do
      a = File.read!(path)
      b = Compress.glb(a)
      same!(a, b)
      assert byte_size(b) < byte_size(a)
    end
  end

  test "a file with no mesh stays, and a short list stays as it is" do
    empty = GLB.encode(%Scene{name: "empty", nodes: [%Node{name: "empty"}]})
    assert Compress.glb(empty) == empty

    # An attribute that is not known stays too.
    other = thing() |> GLB.encode() |> :binary.replace(~s("_FUR_DIR"), ~s("_FUX_DIR"))
    small = Compress.glb(other)
    i = hd(hd(GLBHelper.json(small)["meshes"])["primitives"])["attributes"]["_FUX_DIR"]
    assert MeshoptUndo.accessor(small, i) == MeshoptUndo.accessor(other, i)

    refute Enum.at(GLBHelper.json(small)["bufferViews"], Enum.at(GLBHelper.json(small)["accessors"], i)["bufferView"])[
             "extensions"
           ]

    p = %Primitive{
      material: :paint,
      positions: [{0.0, 0.0, 0.0}, {1.0, 0.0, 0.0}, {0.0, 1.0, 0.0}],
      normals: List.duplicate({0.0, 0.0, 1.0}, 3),
      indices: [0, 1, 2]
    }

    one =
      GLB.encode(%Scene{
        name: "one",
        nodes: [%Node{name: "one", primitives: [p]}],
        materials: %{paint: %{"color" => [255, 255, 255], "roughness" => 1.0, "metalness" => 0.0}}
      })

    assert Compress.glb(one) == one
  end

  test "more than 65,535 points, and more than 256 bones" do
    n = 70_000
    points = for i <- 0..(n - 1), do: {rem(i, 300) / 100, div(i, 300) / 100, 0.0}
    bones = for i <- 0..299, do: %Node{name: "bone_#{i}", parent: 0}

    p = %Primitive{
      material: :paint,
      positions: points,
      normals: List.duplicate({0.0, 0.0, 1.0}, n),
      indices: Enum.flat_map(0..999, &[&1, &1 + 1, n - 1 - &1]),
      joints: for(i <- 0..(n - 1), do: {rem(i, 300) + 1, 0, 0, 0}),
      weights: List.duplicate({1.0, 0.0, 0.0, 0.0}, n)
    }

    a =
      GLB.encode(%Scene{
        name: "many",
        nodes: [%Node{name: "many", primitives: [p], skin: 0} | bones],
        skins: [%{joints: Enum.to_list(0..300), inverse_bind: List.duplicate(%Frame{}, 301)}],
        materials: %{paint: %{"color" => [255, 255, 255], "roughness" => 1.0, "metalness" => 0.0}}
      })

    same!(a, Compress.glb(a))
  end

  test "the key compress of an order and of a set" do
    order = %{"blueprint" => "catalog", "options" => %{"name" => "sandal_vn"}}
    {:ok, plain} = Orders.check(order)
    assert Orders.check(Map.put(order, "compress", "none")) == {:ok, plain}
    small = Map.put(order, "compress", "meshopt")
    assert {:ok, %{"compress" => "meshopt"} = full} = Orders.check(small)
    assert Orders.hash(full) != Orders.hash(plain)
    assert {:error, [%{"path" => "compress"}]} = Orders.check(Map.put(order, "compress", "zip"))

    {:ok, a} = Orders.build(order, "far", "glb")
    {:ok, b} = Orders.build(small, "far", "glb")
    assert Compress.glb(a) == b and a != b

    # With the other keys: one draw call and images of KTX2.
    all = %{"options" => %{"name" => "honda_vision_110"}, "draws" => "one", "images" => "ktx2"}
    {:ok, glb} = small |> Map.merge(all) |> Orders.build("far", "glb")
    json = GLBHelper.json(glb)
    assert json["extensionsRequired"] == ["EXT_meshopt_compression", "KHR_mesh_quantization", "KHR_texture_basisu"]
    assert [%{"primitives" => [_]}] = json["meshes"]

    # (Each order of a set can have the key too.)
    {:ok, placed} = Orders.Set.place(%{"orders" => [order, small], "atlas" => true}, "https://w")
    {:ok, files} = Orders.Set.files(placed["set"], "far")

    used = fn files, set, i ->
      GLBHelper.json(elem(List.keyfind(files, "#{set}/#{i}.far.glb", 0), 1))["extensionsUsed"] || []
    end

    refute "EXT_meshopt_compression" in used.(files, placed["set"], 0)
    assert "EXT_meshopt_compression" in used.(files, placed["set"], 1)

    set = %{"orders" => [order], "atlas" => true, "compress" => "meshopt"}
    {:ok, placed} = Orders.Set.place(set, "https://w")
    assert [%{"order" => %{"compress" => "meshopt"}}] = placed["variants"]
    {:ok, files} = Orders.Set.files(placed["set"], "far")
    assert "EXT_meshopt_compression" in used.(files, placed["set"], 0)
    assert {:error, [%{"path" => "compress"}]} = Orders.Set.place(Map.put(set, "compress", 1), "https://w")
  end

  # Each list of the two files, at the limits of `@most`.
  defp same!(a, b) do
    {x, y} = {GLBHelper.json(a), GLBHelper.json(b)}
    for key <- ~w(nodes skins materials scenes images textures), do: assert(x[key] == y[key], key)

    for {m, n} <- Enum.zip(x["meshes"] || [], y["meshes"] || []),
        {p, q} <- Enum.zip(m["primitives"], n["primitives"]) do
      # (The numbers of the accessors stay.)
      assert p == q
      assert triangles(a, p["indices"]) == triangles(b, p["indices"])
      for {name, i} <- p["attributes"], name != "JOINTS_0", do: near!(name, a, b, i)
      for t <- p["targets"] || [], {name, i} <- t, do: near!("MOVE_" <> name, a, b, i)
      if i = p["attributes"]["JOINTS_0"], do: bones!(a, b, i, p["attributes"]["WEIGHTS_0"])

      # The limits of the points are those of the points that an app gets.
      acc = Enum.at(y["accessors"], p["attributes"]["POSITION"])
      points = Enum.zip_with(MeshoptUndo.accessor(b, p["attributes"]["POSITION"]), & &1)
      assert acc["min"] == Enum.map(points, &Enum.min/1) and acc["max"] == Enum.map(points, &Enum.max/1)
    end

    for clip <- x["animations"] || [], %{"sampler" => k, "target" => %{"path" => path}} <- clip["channels"] do
      s = Enum.at(clip["samplers"], k)
      near!("time", a, b, s["input"])
      near!(path, a, b, s["output"])
    end
  end

  defp near!(name, a, b, i) do
    for {p, q} <- Enum.zip(MeshoptUndo.accessor(a, i), MeshoptUndo.accessor(b, i)) do
      # (A color with 16 bits has four numbers. A turn and its negative are the same turn.)
      q = if name == "rotation" and Enum.zip_reduce(p, q, 0, &(&1 * &2 + &3)) < 0, do: Enum.map(q, &(-&1)), else: q
      d = p |> Enum.zip(q) |> Enum.map(fn {x, y} -> abs(x - y) end) |> Enum.max()
      assert d <= Map.fetch!(@most, name), "#{name}: #{d}"
    end
  end

  defp bones!(a, b, joints, weights) do
    for {j, w, k, v} <-
          Enum.zip([
            MeshoptUndo.accessor(a, joints),
            MeshoptUndo.accessor(a, weights),
            MeshoptUndo.accessor(b, joints),
            MeshoptUndo.accessor(b, weights)
          ]) do
      assert_in_delta Enum.sum(v), 1, 1.0e-9

      for {bone, x} <- Enum.zip(j, w),
          x > 0.003,
          do:
            assert({bone, true} == {bone, Enum.any?(Enum.zip(k, v), fn {c, y} -> c == bone and abs(x - y) < 0.01 end)})

      for {c, y} <- Enum.zip(k, v), y == 0, do: assert(c == 0)
    end
  end

  # (A triangle can start at another of its corners.)
  defp triangles(glb, i) do
    for t <- glb |> MeshoptUndo.accessor(i) |> List.flatten() |> Enum.chunk_every(3) do
      [p, q, r] = t
      Enum.min([[p, q, r], [q, r, p], [r, p, q]])
    end
  end
end
