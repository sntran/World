defmodule World.HullsTest do
  # The shapes of a model for the physics of a game (plan 0023, R6).
  use ExUnit.Case, async: true
  use ExUnitProperties
  alias World.{Frame, GLBHelper, Hulls, Mesh, Orders, Scene, Shape, Vec}
  alias World.Scene.Node

  defp box({x, y, z}, {w, d, h}, role \\ :paint),
    do: Scene.primitive(role, Mesh.triangles(Shape.box({x, y, z}, {x + w, y + d, z + h}, role)))

  defp hulls(scene), do: Enum.filter(Hulls.scene(scene).nodes, & &1.extras["collision"])

  # The volume in a closed mesh whose triangles show their outer side.
  defp volume(triangles), do: Enum.sum_by(triangles, fn {a, b, c} -> Vec.dot(a, Vec.cross(b, c)) / 6 end)

  defp triangles(%Node{primitives: [p]}) do
    at = List.to_tuple(p.positions)
    for [a, b, c] <- Enum.chunk_every(p.indices, 3), do: {elem(at, a), elem(at, b), elem(at, c)}
  end

  # The largest distance of a point to the outside of a hull.
  defp outside(triangles, points) do
    planes = for {a, b, c} <- triangles, n = Vec.norm(Vec.cross(Vec.sub(b, a), Vec.sub(c, a))), do: {n, Vec.dot(n, a)}
    Enum.max(for p <- points, {n, h} <- planes, do: Vec.dot(n, p) - h)
  end

  property "a hull holds each of its points, is closed, and its corners are points" do
    check all(
            points <-
              uniq_list_of(tuple({integer(-9..9), integer(-9..9), integer(-9..9)}), min_length: 4, max_length: 40)
          ) do
      points = [{-10, -10, -10}, {10, -10, -10}, {0, 10, -10}, {0, 0, 10} | points]
      hull = Hulls.hull(points)
      # (A point can be out by about 1 % of the length, which is 23 or more.)
      assert outside(hull, points) < 0.03 * 23
      assert volume(hull) > 0
      edges = for {a, b, c} <- hull, e <- [{a, b}, {b, c}, {c, a}], do: e
      assert length(edges) == length(Enum.uniq(edges))
      assert Enum.all?(edges, fn {a, b} -> {b, a} in edges end)
      assert Enum.all?(hull, fn {a, b, c} -> a in points and b in points and c in points end)
    end
  end

  test "a table: a hull for the top and for each leg, on the root, with the name that Godot knows" do
    legs = for x <- [0, 1.1], y <- [0, 0.7], do: box({x, y, 0}, {0.05, 0.05, 0.7})

    table = %Scene{
      name: "table",
      nodes: [%Node{name: "table", primitives: [box({0, 0, 0.7}, {1.15, 0.75, 0.03}) | legs]}]
    }

    hulls = hulls(table)
    assert Enum.map(hulls, & &1.name) == for(i <- 1..5, do: "table_#{i}-convcolonly")
    assert Enum.all?(hulls, &(&1.parent == 0 and &1.extras == %{"collision" => "hull"}))
    volumes = hulls |> Enum.map(&volume(triangles(&1))) |> Enum.sort()

    for {v, w} <- Enum.zip(volumes, List.duplicate(0.05 * 0.05 * 0.7, 4) ++ [1.15 * 0.75 * 0.03]),
        do: assert_in_delta(v, w, 1.0e-6)

    # The triangles and the box of the model do not count them.
    assert Scene.triangles(Hulls.scene(table)) == Scene.triangles(table)
    assert Scene.bounds(Hulls.scene(table)) == Scene.bounds(table)
  end

  test "a building with two wings is cut in two, and a sheet gets a thickness" do
    # One mesh in the form of an L: the points of the corner are the same.
    plan = [{0, 0}, {10, 0}, {10, 2}, {2, 2}, {2, 10}, {0, 10}]

    {n, at} =
      {6,
       fn i, z ->
         {x, y} = Enum.at(plan, rem(i, 6))
         {x / 1, y / 1, z / 1}
       end}

    sides =
      for i <- 0..(n - 1),
          t <- [[at.(i, 0), at.(i + 1, 0), at.(i + 1, 3)], [at.(i, 0), at.(i + 1, 3), at.(i, 3)]],
          do: t

    caps =
      for z <- [0, 3], {a, b, c} <- [{0, 1, 2}, {0, 2, 3}, {0, 3, 4}, {0, 4, 5}], do: [at.(a, z), at.(b, z), at.(c, z)]

    corners = for t <- sides ++ caps, p <- t, do: {p, {0.0, 0.0, 1.0}}
    wings = %Scene{nodes: [%Node{name: "wings", primitives: [Scene.primitive(:paint, corners)]}]}
    # (The wings have 108 m3, and one hull has 204 m3. The place of a cut is at an eighth of the length.)
    hulls = hulls(wings)
    assert length(hulls) in 2..3
    assert_in_delta Enum.sum_by(hulls, &volume(triangles(&1))), 108, 6

    sheet = %{
      wings
      | nodes: [
          %Node{
            name: "sheet",
            primitives: [Scene.primitive(:paint, for(p <- [at.(0, 0), at.(1, 0), at.(2, 0)], do: {p, {0.0, 0.0, 1.0}}))]
          }
        ]
    }

    assert [%{name: "sheet-convcolonly"} = hull] = hulls(sheet)
    assert_in_delta volume(triangles(hull)), 0.1, 0.02
  end

  test "each part that moves has its hull on its node, at its scale; a very small one goes with its parent" do
    turn = Frame.turn({0.0, 0.0, 1.0}, 90, {0.0, 0.0, 0.0})

    scene = %Scene{
      nodes: [
        %Node{name: "cart", primitives: [box({0, 0, 0.5}, {2, 1, 1})]},
        %Node{
          name: "door",
          parent: 0,
          frame: %{turn | at: {3.0, 0.0, 0.0}},
          scale: {-1.0, 1.0, 1.0},
          primitives: [box({0, 0, 0}, {1, 0.1, 2})],
          extras: %{"role" => "hinge"}
        },
        %Node{name: "panel", parent: 1, primitives: [box({0.2, 0.1, 1}, {0.5, 0.1, 0.5}, :glass)]},
        %Node{
          name: "lever",
          parent: 0,
          primitives: [box({0, 0, 1.5}, {0.02, 0.02, 0.1})],
          extras: %{"role" => "lever"}
        },
        %Node{
          name: "fan",
          parent: 0,
          frame: %Frame{at: {1.0, 0.5, 2.0}},
          primitives: [box({-0.5, -0.1, 0}, {1, 0.2, 0.1})]
        }
      ],
      animations: [%{name: "spin", channels: [%{node: 4, path: :rotation, times: [0.0], values: [%Frame{}]}]}]
    }

    hulls = hulls(scene)

    # (The panel is on the outside of the door: it has a hull of its own.)
    assert hulls |> Enum.map(&{hd(String.split(&1.name, ["_", "-"])), &1.parent}) |> Enum.uniq() ==
             [{"cart", 0}, {"door", 1}, {"fan", 4}]

    door = hulls |> Enum.filter(&(&1.parent == 1)) |> Enum.max_by(&volume(triangles(&1)))
    fan = List.last(hulls)
    # The points are in the axes of the node: each hull holds the points of its part, and its sides show the outside.
    assert volume(triangles(door)) > 0.199 and volume(triangles(door)) < 0.35
    assert outside(triangles(door), Enum.at(scene.nodes, 1).primitives |> hd() |> Map.fetch!(:positions)) < 0.011
    assert_in_delta volume(triangles(fan)), 0.02, 1.0e-6
  end

  test "a wall of bricks has few hulls, and a model with boxes of its own keeps them" do
    bricks = for x <- 0..39, z <- 0..9, do: %Frame{at: {0.21 * x, 0.0, 0.08 * z}}
    wall = %Scene{nodes: [%Node{name: "wall", primitives: [box({0, 0, 0}, {0.2, 0.1, 0.07})], instances: bricks}]}
    assert [hull] = hulls(wall)
    assert_in_delta volume(triangles(hull)), 8.39 * 0.1 * 0.79, 1.0e-6

    own = %Node{
      name: "wall-colonly",
      parent: 0,
      primitives: [box({0, 0, 0}, {1, 1, 1})],
      extras: %{"collision" => "box"}
    }

    house = %{wall | nodes: wall.nodes ++ [own]}
    assert Hulls.scene(house) == house
    empty = %Scene{nodes: [%Node{name: "empty"}]}
    assert Hulls.scene(empty) == empty

    # Sixteen hulls at the most: many posts far from each other.
    posts = %{
      wall
      | nodes: [
          %{hd(wall.nodes) | instances: for(x <- 0..6, y <- 0..5, do: %Frame{at: {3.0 * x + 0.3 * y, 2.0 * y, 0.0}})}
        ]
    }

    assert length(hulls(posts)) == 16
  end

  test "a wire and a dot get a thickness of 1 cm" do
    shape = fn points ->
      %Scene{
        nodes: [%Node{name: "a", primitives: [Scene.primitive(:paint, for(p <- points, do: {p, {0.0, 0.0, 1.0}}))]}]
      }
    end

    assert [wire] = hulls(shape.([{0.0, 0.0, 0.0}, {0.0, 0.0, 2.0}, {0.0, 0.0, 1.0}]))
    assert_in_delta volume(triangles(wire)), 0.01 * 0.01 * 2, 1.0e-6
    assert [dot] = hulls(shape.([{1.0, 0.0, 0.0}, {1.0, 0.0, 0.0}, {1.0, 0.0, 0.0}]))
    assert_in_delta volume(triangles(dot)), 1.0e-6, 1.0e-8
  end

  test "a person has one hull for each bone that is not very small" do
    {:ok, glb} =
      Orders.build(%{"blueprint" => "catalog", "options" => %{"name" => "woman"}, "collision" => "hulls"}, "far", "glb")

    json = GLBHelper.json(glb)

    hulls =
      for n <- json["nodes"], n["extras"]["collision"] == "hull", do: String.trim_trailing(n["name"], "-convcolonly")

    assert length(hulls) in 15..26
    assert Enum.uniq(hulls) == hulls
    for bone <- ~w(head thigh_l calf_r upperarm_l hand_r foot_l pelvis), do: assert(bone in hulls)
    refute Enum.any?(hulls, &(&1 =~ "pinky" or &1 =~ "index"))
  end

  test "the key collision of an order and of a set, with one draw call" do
    order = %{"blueprint" => "catalog", "options" => %{"name" => "honda_vision_110"}}
    {:ok, plain} = Orders.check(order)
    assert Orders.check(Map.put(order, "collision", "own")) == {:ok, plain}
    order = Map.put(order, "collision", "hulls")
    assert {:ok, %{"collision" => "hulls"}} = Orders.check(order)
    assert {:error, [%{"path" => "collision"}]} = Orders.check(Map.put(order, "collision", true))

    shapes = fn glb ->
      json = GLBHelper.json(glb)

      parents =
        for n <- json["nodes"], c <- n["children"] || [], into: %{}, do: {Enum.at(json["nodes"], c)["name"], n["name"]}

      for n <- json["nodes"], n["extras"]["collision"] == "hull", do: {n["name"], parents[n["name"]]}
    end

    {:ok, each} = Orders.build(order, "far", "glb")
    {:ok, one} = Orders.build(Map.merge(order, %{"draws" => "one", "images" => "ktx2"}), "far", "glb")

    assert Enum.any?(shapes.(each), fn {name, parent} ->
             name =~ ~r/^front_wheel(_1)?-convcolonly$/ and parent == "front_wheel"
           end)

    assert Enum.sort(shapes.(one)) == Enum.sort(shapes.(each))

    set = %{"orders" => [Map.delete(order, "collision")], "atlas" => true, "collision" => "hulls"}
    {:ok, placed} = Orders.Set.place(set, "https://w")
    assert [%{"order" => %{"collision" => "hulls"}}] = placed["variants"]
    {:ok, files} = Orders.Set.files(placed["set"], "far")
    assert Enum.sort(shapes.(elem(List.keyfind(files, "#{placed["set"]}/0.far.glb", 0), 1))) == Enum.sort(shapes.(each))
    assert {:error, [%{"path" => "collision"}]} = Orders.Set.place(Map.put(set, "collision", 1), "https://w")
  end
end
