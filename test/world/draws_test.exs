defmodule World.DrawsTest do
  # A model in one draw call (plan 0023, R1).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias World.{Atlas, Catalog, Detail, Draws, Frame, GLB, GLBHelper, PNG, Scene, Vec}
  alias World.Scene.{Node, Primitive}

  @roles [:paint, :tire, :chrome, :rubber]

  # A triangle of a role, not the same for two numbers.
  defp triangle(role, k, more \\ %{}) do
    points = [{0.1 * k, 0.0, 0.0}, {0.1 * k, 0.3, 0.1}, {0.0, 0.1 * k, 0.4}]
    [a, b, c] = points
    n = Vec.norm(Vec.cross(Vec.sub(b, a), Vec.sub(c, a)))
    struct(%Primitive{material: role, positions: points, normals: [n, n, n], indices: [0, 1, 2]}, more)
  end

  # Each triangle of a scene in the axes of the model, at the pose of its
  # nodes: its points, and the side that its normals and its corners show.
  defp triangles(scene) do
    frames = Scene.world_frames(scene)

    for {n, i} <- Enum.with_index(scene.nodes), p <- n.primitives, copy <- n.instances || [%Frame{}] do
      p = Scene.unpack(p)
      at = points(p, n, Frame.compose(frames[i], copy), scene, frames)

      for [a, b, c] <- Enum.chunk_every(p.indices, 3) do
        [x, y, z] = for k <- [a, b, c], do: elem(at, k)
        [x, y, z] |> Enum.map(&rounded/1) |> Enum.sort()
      end
    end
    |> Enum.concat()
    |> Enum.sort()
  end

  defp points(p, %{skin: nil}, frame, _scene, _frames),
    do: p.positions |> Enum.map(&Frame.point(frame, &1)) |> List.to_tuple()

  defp points(p, %{skin: skin}, _frame, scene, frames) do
    skin = Enum.at(scene.skins, skin)
    bones = skin.joints |> Enum.zip_with(skin.inverse_bind, &Frame.compose(frames[&1], &2)) |> List.to_tuple()

    for {point, js, ws} <- Enum.zip([p.positions, p.joints, p.weights]) do
      for(
        {j, w} <- Enum.zip(Tuple.to_list(js), Tuple.to_list(ws)),
        do: Vec.scale(Frame.point(elem(bones, j), point), w)
      )
      |> Enum.reduce(&Vec.add/2)
    end
    |> List.to_tuple()
  end

  defp rounded({x, y, z}), do: {round(x * 1.0e4), round(y * 1.0e4), round(z * 1.0e4)}

  # The two lists of triangles, each point at 0.2 mm of the other.
  defp same?(a, b) do
    length(a) == length(b) and
      Enum.zip(a, b)
      |> Enum.all?(fn {s, t} -> Enum.zip(s, t) |> Enum.all?(fn {p, q} -> Vec.len(Vec.sub(p, q)) <= 2 end) end)
  end

  defp draws(scene), do: scene.nodes |> Enum.map(&length(&1.primitives)) |> Enum.sum()

  # A pose: each node that moves turns by its name.
  defp pose(scene, turns) do
    nodes =
      for n <- scene.nodes do
        case turns[n.name] do
          nil -> n
          deg -> %{n | frame: Frame.compose(n.frame, Frame.turn({0.3, 1.0, 0.2}, deg))}
        end
      end

    %{scene | nodes: nodes}
  end

  # A model of `n` nodes: each on a node before it, with a joint or with
  # none, with a mirror, a scale or copies.
  defp model do
    node =
      gen all parent <- integer(0..100),
              deg <- integer(-90..90),
              at <- {integer(-5..5), integer(-5..5), integer(-5..5)},
              joint? <- boolean(),
              scale <- member_of([1.0, 1.0, {-1.0, 1.0, 1.0}, 0.5]),
              copies <- member_of([nil, nil, [%Frame{}, Frame.move({0.5, 0, 0})]]),
              roles <- list_of(member_of(@roles), max_length: 3) do
        {parent, Frame.turn({0.0, 0.6, 0.8}, deg, Vec.scale(at, 0.1)), joint?, scale, copies, roles}
      end

    gen all nodes <- list_of(node, min_length: 2, max_length: 7) do
      nodes =
        for {{parent, frame, joint?, scale, copies, roles}, i} <- Enum.with_index(nodes, 1) do
          %Node{
            name: "n#{i}",
            parent: rem(parent, i),
            frame: frame,
            scale: scale,
            instances: copies,
            extras: if(joint?, do: %{"kind" => "hinge"}, else: %{}),
            primitives: for({r, k} <- Enum.with_index(roles, 1), do: triangle(r, i + k))
          }
        end

      %Scene{
        name: "model",
        nodes: [%Node{name: "model", primitives: [triangle(:paint, 9), triangle(:tire, 8)]} | nodes]
      }
    end
  end

  property "one mesh with the same triangles, at rest and when each joint turns" do
    check all scene <- model(), degs <- list_of(integer(-60..60), length: 8), max_runs: 60 do
      one = Draws.one(scene)
      assert draws(one) == 1
      joints = for n <- scene.nodes, n.extras["kind"], do: n
      assert length(one.skins) == if(joints == [], do: 0, else: 1)
      # Each joint is there, with its extras.
      for j <- joints, do: assert(Enum.any?(one.nodes, &(&1.name == j.name and &1.extras == j.extras)))
      # A node that had only a mesh is not there.
      assert length(one.nodes) <= length(scene.nodes) + 1
      assert same?(triangles(one), triangles(scene))
      turns = Map.new(Enum.zip(for(j <- joints, do: j.name), degs))
      assert same?(triangles(pose(one, turns)), triangles(pose(scene, turns)))
      # The corners of each face go round its normal (a mirror turns them over).
      [p] = Enum.flat_map(one.nodes, & &1.primitives)
      at = List.to_tuple(p.positions)

      for [a, b, c] <- Enum.chunk_every(p.indices, 3) do
        n = Vec.cross(Vec.sub(elem(at, b), elem(at, a)), Vec.sub(elem(at, c), elem(at, a)))
        assert Vec.dot(n, Enum.at(p.normals, a)) > 0
      end
    end
  end

  test "the color of a role goes to the points, and each finish is a square of the image" do
    scene = %Scene{
      nodes: [
        %Node{name: "m", primitives: [triangle(:paint, 1), triangle(:chrome, 2)]},
        %Node{
          name: "copy",
          parent: 0,
          extras: %{"tint" => "#ff0000"},
          primitives: [triangle(:paint, 3, %{colors: List.duplicate({255, 255, 255}, 3)})]
        }
      ],
      materials: %{
        paint: %{"color" => [200, 100, 50], "roughness" => 0.4, "metalness" => 0.0},
        chrome: %{color: [220, 220, 220], roughness: 0.1, metalness: 1.0}
      }
    }

    one = Draws.one(scene)
    [%{name: "m", primitives: [p]}] = one.nodes
    assert Enum.dedup(p.colors) == [{200, 100, 50}, {220, 220, 220}, {200, 0, 0}]
    %{opaque: %{"color" => [255, 255, 255], "roughness" => 1.0, "metalness" => 1.0} = spec} = one.materials
    refute Map.has_key?(spec, "image")
    {"image/png", png} = spec["finish_image"]
    {8, 8, 3, rows} = PNG.decode(png)

    finish = fn {u, v} -> binary_part(elem(rows, floor(v * 8)), 3 * floor(u * 8), 3) end
    assert Enum.map(p.uvs, finish) |> Enum.dedup() == [<<255, 102, 0>>, <<255, 26, 255>>, <<255, 102, 0>>]

    # One finish: its numbers are in the material, with no image and no UV.
    plain = Draws.one(%{scene | materials: Map.put(scene.materials, :chrome, scene.materials.paint)})
    [%{primitives: [%{uvs: nil}]}] = plain.nodes

    assert plain.materials.opaque == %{
             "color" => [255, 255, 255],
             "double_sided" => false,
             "roughness" => 0.4,
             "metalness" => 0.0
           }
  end

  test "glass is a second primitive, holes make the material a mask, and white needs no color at the points" do
    scene = %Scene{
      nodes: [
        %Node{
          name: "m",
          primitives: for({r, k} <- Enum.with_index([:glass, :hair, :paint, :white], 1), do: triangle(r, k))
        }
      ],
      materials: %{
        glass: %{"color" => [255, 255, 255], "alpha" => 0.3, "roughness" => 0.1, "metalness" => 0.0},
        hair: %{
          "color" => [0, 0, 0],
          "alpha_mode" => "MASK",
          "double_sided" => true,
          "roughness" => 0.1,
          "metalness" => 0.0
        },
        paint: %{"color" => [255, 255, 255], "roughness" => 0.1, "metalness" => 0.0},
        white: %{"color" => [255, 255, 255], "roughness" => 0.1, "metalness" => 0.0}
      }
    }

    one = Draws.one(scene)
    [%{primitives: [opaque, glass]}] = one.nodes
    assert {opaque.material, glass.material} == {:opaque, :transparent}

    assert Enum.uniq(glass.colors) == [{255, 255, 255, 0.3}] and
             Enum.uniq(opaque.colors) == [{0, 0, 0, 1.0}, {255, 255, 255, 1.0}]

    assert one.materials.opaque["alpha_mode"] == "MASK" and one.materials.opaque["double_sided"]
    assert one.materials.transparent["alpha_mode"] == "BLEND"

    two = Draws.one(put_in(scene.nodes, [%Node{name: "m", primitives: [triangle(:paint, 1), triangle(:white, 2)]}]))
    assert [%{primitives: [%{colors: nil}]}] = two.nodes
  end

  test "a photo gives its color to the points: at its place, or its mean when it repeats" do
    # The left half is red, the right half is blue with no cover.
    row = :binary.copy(<<255, 0, 0, 255>>, 32) <> :binary.copy(<<0, 0, 255, 0>>, 32)
    image = {"image/png", PNG.encode(List.duplicate(row, 64), 4)}
    base = %{"color" => [255, 255, 255], "roughness" => 0.5, "metalness" => 0.0, "alpha_mode" => "MASK"}

    scene = fn more, uvs ->
      %Scene{
        nodes: [%Node{name: "m", primitives: [triangle(:skin, 1, %{uvs: uvs}), triangle(:skin, 2, %{uvs: uvs})]}],
        materials: %{skin: base |> Map.put("image", image) |> Map.merge(more)}
      }
    end

    colors = fn scene ->
      scene |> Draws.one() |> then(fn %{nodes: [%{primitives: [p]}]} -> Enum.take(p.colors, 3) end)
    end

    uvs = [{0.25, 0.5}, {0.75, 0.5}, {1.25, 0.1}]
    assert colors.(scene.(%{}, uvs)) == [{255, 0, 0, 1.0}, {0, 0, 255, 0.0}, {255, 0, 0, 1.0}]
    panel = %{"image_transform" => %{"scale" => [0.5, 1.0], "offset" => [0.5, 0.0]}}
    assert colors.(scene.(panel, uvs)) == [{0, 0, 255, 0.0}, {0, 0, 255, 0.0}, {255, 0, 0, 1.0}]
    # (The mean of the texels that cover: red.)
    assert colors.(scene.(%{"image_scale" => 4}, uvs)) == List.duplicate({255, 0, 0, 0.5}, 3)
    assert colors.(scene.(%{"image_transform" => %{"scale" => [4, 4]}}, uvs)) == List.duplicate({255, 0, 0, 0.5}, 3)

    # Gray, with an alpha and with none, and a JPEG file.
    gray = fn type, texel ->
      raw = :binary.copy(<<0>> <> :binary.copy(texel, 8), 8)
      part = fn name, data -> <<byte_size(data)::32, name::binary, data::binary, 0::32>> end

      <<137, 80, 78, 71, 13, 10, 26, 10>> <>
        part.("IHDR", <<8::32, 8::32, 8, type, 0, 0, 0>>) <> part.("IDAT", :zlib.compress(raw)) <> part.("IEND", <<>>)
    end

    for {file, color} <- [
          {{"image/png", gray.(0, <<90>>)}, {90, 90, 90, 1.0}},
          {{"image/png", gray.(4, <<90, 51>>)}, {90, 90, 90, 0.2}}
        ] do
      assert hd(colors.(scene.(%{"image" => file}, uvs))) == color
    end

    jpg = {"image/jpeg", File.read!("priv/textures/relief_magi.jpg")}
    [{r, r, r, 1.0} | _] = colors.(scene.(%{"image" => jpg}, uvs))
    assert r in 120..240
  end

  test "the images of a bake go into the atlas with the finishes" do
    png = fn color -> {"image/png", PNG.encode(List.duplicate(:binary.copy(color, 16), 16), 3)} end

    baked = %{
      "color" => [255, 255, 255],
      "roughness" => 1.0,
      "metalness" => 1.0,
      "atlas" => true,
      "occlusion" => true,
      "image" => png.(<<10, 200, 30>>),
      "normal_image" => png.(<<128, 128, 255>>)
    }

    uvs = [{0.1, 0.1}, {0.9, 0.1}, {0.5, 0.9}]

    scene = %Scene{
      nodes: [%Node{name: "m", primitives: [triangle(:wall, 1, %{uvs: uvs}), triangle(:paint, 2), triangle(:glass, 3)]}],
      materials: %{wall: baked}
    }

    one = Draws.one(scene)
    [%{primitives: [p, glass]}] = one.nodes
    {"image/png", image} = one.materials.opaque["image"]
    {side, side, 3, rows} = PNG.decode(image)
    at = fn {u, v} -> binary_part(elem(rows, floor(v * side)), 3 * floor(u * side), 3) end
    assert Enum.map(p.uvs, at) == List.duplicate(<<10, 200, 30>>, 3) ++ List.duplicate(<<255, 255, 255>>, 3)
    assert Enum.map(glass.uvs, at) == List.duplicate(<<255, 255, 255>>, 3)

    assert one.materials.opaque["occlusion"]
    for map <- ~w(finish_image normal_image), do: assert(is_map_key(one.materials.opaque, map))
    # The JSON has one texture for each map, for the two materials.
    assert length(GLBHelper.json(GLB.encode(one))["images"]) == 3
  end

  test "the light and the finish of each point stay, and a point with none has the finish of its role" do
    lit = %{finish: [{10, 20, {1, 2, 3}}, {10, 20, {0, 0, 0}}, {nil, nil, {9, 9, 9}}]}
    scene = %Scene{nodes: [%Node{name: "m", primitives: [triangle(:paint, 1, lit), triangle(:gold, 2)]}]}

    scene = %{
      scene
      | materials: %{
          paint: %{"color" => [1, 2, 3], "roughness" => 1.0, "metalness" => 0.0},
          gold: %{"color" => [9, 9, 9]}
        }
    }

    [%{primitives: [p]}] = Draws.one(scene).nodes

    assert p.finish ==
             [{10, 20, {1, 2, 3}}, {10, 20, {0, 0, 0}}, {255, 0, {9, 9, 9}}] ++ List.duplicate({153, 0, {0, 0, 0}}, 3)
  end

  test "the shapes of two faces: the name of the second has its node, and a clip moves both" do
    face = fn name, at, moves ->
      %Node{
        name: name,
        parent: 0,
        frame: Frame.move(at),
        primitives: [triangle(:skin, 1, %{targets: [{"blink", moves}]}), triangle(:eye, 2)]
      }
    end

    up = {0.0, 0.0, 0.1}
    zero = {0.0, 0.0, 0.0}

    channel = fn node, times, values -> %{node: node, path: :weights, times: times, values: values} end

    scene = %Scene{
      name: "two",
      nodes: [
        %Node{name: "two"},
        face.("a", {0, 0, 0}, [zero, up, zero]),
        face.("b", {1, 0, 0}, %{2 => up}),
        %Node{
          name: "c",
          parent: 0,
          primitives: [triangle(:skin, 3, %{targets: [{"smile", [up, zero, zero], [zero, up, zero]}]})]
        }
      ],
      animations: [
        %{name: "blink", channels: [channel.(1, [0.0, 1.0], [[0.0], [1.0]]), channel.(2, [0.5, 2.0], [[1.0], [0.0]])]},
        %{
          name: "turn",
          channels: [%{node: 1, path: :rotation, times: [0.0, 1.0], values: [%Frame{}, Frame.turn({0, 0, 1}, 90)]}]
        }
      ]
    }

    one = Draws.one(scene)
    [%{name: "two"}, %{name: "a"}, %{name: "two_mesh", primitives: [p]}] = one.nodes

    assert [{"blink", %{1 => ^up}}, {"b/blink", %{8 => ^up}}, {"smile", %{12 => ^up}, %{13 => ^up}}] = p.targets

    [blink, turn] = one.animations
    assert [%{node: 2, path: :weights, times: times, values: values}] = blink.channels
    assert times == [0.0, 0.5, 1.0, 2.0]

    for {row, expected} <- Enum.zip(values, [[0, 1, 0], [0.5, 1, 0], [1, 2 / 3, 0], [1, 0, 0]]),
        {v, e} <- Enum.zip(row, expected),
        do: assert_in_delta(v, e, 1.0e-9)

    assert length(values) == 4
    assert [%{node: 1, path: :rotation}] = turn.channels

    assert GLBHelper.json(GLB.encode(one))["meshes"] |> hd() |> get_in(["extras", "targetNames"]) == [
             "blink",
             "b/blink",
             "smile"
           ]

    # With no node that moves: no skin, the mesh is on the root.
    still = Draws.one(%{scene | animations: [hd(scene.animations)]})
    assert [%{name: "two", primitives: [%{joints: nil}]}] = still.nodes
    assert [%{channels: [%{node: 0}]}] = still.animations
  end

  test "a model with one draw call, with no mesh, or with only boxes for the collision stays as it is" do
    box = %Node{name: "a-colonly", parent: 0, extras: %{"collision" => "box"}, primitives: [triangle(:collision, 1)]}
    one = %Scene{nodes: [%Node{name: "m", primitives: [triangle(:paint, 1)]}, box]}
    assert Draws.one(one) == one
    assert Draws.one(%{one | nodes: tl(one.nodes)}) == %{one | nodes: tl(one.nodes)}
    # The box stays when the others join.
    two = Draws.one(%{one | nodes: [%Node{name: "m", primitives: [triangle(:paint, 1), triangle(:tire, 1)]}, box]})
    assert List.last(two.nodes) == box and draws(two) == 2
  end

  test "a cart with a seller and a dog at far: 2 draw calls in place of 25, and each clip stays" do
    {"banh_mi_cart", make} = List.keyfind(Catalog.models(), "banh_mi_cart", 0)

    scene =
      Detail.with(:far, fn ->
        case make.() do
          %Scene{} = s -> s
          item -> World.Build.scene(item, level: :far)
        end
      end)

    one = Draws.one(scene)
    assert draws(scene) == 25 and draws(one) == 2
    assert Scene.triangles(one) == Scene.triangles(scene)
    assert same?(triangles(one), triangles(scene))
    turns = %{"wheel_l" => 40, "door" => -30, "spine_02" => 20, "neck_01" => 15, "tail_01" => 25}
    assert same?(triangles(pose(one, turns)), triangles(pose(scene, turns)))
    refute same?(triangles(pose(one, turns)), triangles(scene))

    # Each clip moves the same nodes.
    moved = fn s ->
      for a <- s.animations,
          c <- a.channels,
          c.path != :weights,
          do: {a.name, Enum.at(s.nodes, c.node).name, c.path, c.values}
    end

    assert moved.(one) == moved.(scene)
    json = GLBHelper.json(GLB.encode(one))
    assert length(json["images"]) == 1 and Enum.map(json["materials"], & &1["name"]) == ["opaque", "transparent"]
    assert Atlas.scene(one) |> draws() == 2
  end
end
