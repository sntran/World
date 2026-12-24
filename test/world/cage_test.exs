defmodule World.CageTest do
  # A thin copy of the cage of a skin, for the level far (plan 0023, R2).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias World.{Animals, Cage, Detail, Rig}

  doctest World.Simplify, only: [parts: 1]

  # A tube along x (n rings of m points, open at its two ends): each point
  # has a number in each kind of data. The half with x > 0 has another role.
  defp tube(n, m) do
    k = fn i, j -> i * m + rem(j, m) end
    rings = for i <- 0..(n - 1), j <- 0..(m - 1), do: {i, j}

    points =
      for {i, j} <- rings,
          a = 2 * :math.pi() * j / m,
          do: {i / (n - 1) - 0.5, 0.1 * :math.cos(a), 0.1 * :math.sin(a)}

    faces = for i <- 0..(n - 2), j <- 0..(m - 1), do: [k.(i, j), k.(i + 1, j), k.(i + 1, j + 1), k.(i, j + 1)]
    ids = Enum.with_index(points)

    %{
      points: points,
      faces: faces,
      roles: for([a | _] <- faces, do: if(a < div(n, 2) * m, do: :fur, else: :dark)),
      uvs: for(f <- faces, do: Enum.map(f, &{:uv, &1})),
      weights: %{
        "a" => for({_, i} <- ids, do: {i, 1 - i / length(ids)}),
        "b" => for({_, i} <- ids, i > 0, do: {i, i / length(ids)})
      },
      colors: Enum.map(ids, fn {_, i} -> {i, 0, 0} end),
      fur: nil,
      shapes: [{"blink", Enum.map(ids, fn {_, i} -> {0.0, 0.0, i * 1.0} end)}]
    }
  end

  defp triangles(mesh), do: mesh.faces |> Enum.map(&(length(&1) - 2)) |> Enum.sum()

  defp triangles_of(primitive), do: primitive.indices |> List.flatten() |> length() |> div(3)

  property "each point that stays keeps its place and its data, and the open ends stay" do
    check all n <- integer(4..12), m <- integer(5..12), part <- float(min: 0.2, max: 1.0), max_runs: 40 do
      mesh = tube(n, m)
      thin = Cage.thin(mesh, part)
      # The collapse stops at the budget; the ends and the roles can hold it.
      assert triangles(thin) <= triangles(mesh)
      assert triangles(thin) >= min(round(triangles(mesh) * part) - 1, triangles(mesh))
      assert Enum.uniq(thin.roles) |> Enum.sort() == [:dark, :fur]
      old = Enum.map(thin.colors, &elem(&1, 0))
      assert thin.points == Enum.map(old, &Enum.at(mesh.points, &1))
      assert [{"blink", moves}] = thin.shapes
      assert Enum.map(moves, &round(elem(&1, 2))) == old
      assert thin.fur == nil

      for {bone, list} <- thin.weights, {i, w} <- list do
        assert {Enum.at(old, i), w} in mesh.weights[bone]
      end

      for {f, u} <- Enum.zip(thin.faces, thin.uvs), {i, {:uv, at}} <- Enum.zip(f, u), do: assert(Enum.at(old, i) == at)
      # Each point of the two open ends.
      assert MapSet.subset?(MapSet.new(Enum.concat(0..(m - 1), ((n - 1) * m)..(n * m - 1))), MapSet.new(old))
    end
  end

  test "a mesh with no roles, no UVs and no shapes" do
    mesh = Map.take(tube(8, 8), [:points, :faces, :weights])
    thin = Cage.thin(mesh, 0.5)
    assert triangles(thin) == 56
    assert {thin.roles, thin.uvs, thin.shapes} == {nil, nil, []}

    bones = [
      %{name: "a", head: {-0.5, 0, 0}, tail: {0, 0, 0}, radius: {{0.1, 0.1}, {0.1, 0.1}}},
      %{name: "b", parent: "a", head: {0, 0, 0}, tail: {0.5, 0, 0}, radius: {{0.1, 0.1}, {0.1, 0.1}}}
    ]

    # Only the level far takes it, when the mesh has the key `far` and no step of smoothing less to give.
    count = fn level, mesh ->
      Detail.with(level, fn ->
        for n <- Rig.figure("tube", bones: bones, mesh: mesh).nodes, p <- n.primitives, reduce: 0 do
          sum -> sum + triangles_of(p)
        end
      end)
    end

    mesh = Map.put(mesh, :material, :fur)
    assert {count.(:mid, mesh), count.(:far, mesh)} == {112, 112}
    mesh = Map.put(mesh, :far, 0.5)
    assert {count.(:near, mesh), count.(:mid, mesh), count.(:far, mesh)} == {112, 112, 56}
    smooth = Map.put(mesh, :smooth, 2)
    assert {count.(:mid, smooth), count.(:far, smooth)} == {448, 112}
  end

  test "an animal at far has about half of the triangles of mid (a pig, with a small cage, has all), and the same bones, clips and roles" do
    for {name, least, most} <- [{"cow", 0.4, 0.62}, {"chicken", 0.4, 0.62}, {"pig", 1.0, 1.0}] do
      [mid, far] =
        for level <- [:mid, :far] do
          Detail.with(level, fn ->
            animal = Animals.animal(name, animations: ["walk"])
            prims = Enum.flat_map(animal.nodes, & &1.primitives)
            triangles = prims |> Enum.map(&triangles_of/1) |> Enum.sum()
            roles = prims |> Enum.map(& &1.material) |> Enum.uniq() |> Enum.sort()
            {triangles, {roles, Enum.map(animal.skeleton.bones, & &1.name), animal.animations}}
          end)
        end

      part = elem(far, 0) / elem(mid, 0)
      assert part >= least and part <= most
      {{roles, bones, clips}, {roles_mid, bones_mid, clips_mid}} = {elem(far, 1), elem(mid, 1)}
      assert roles == roles_mid
      assert bones == bones_mid
      assert clips == clips_mid
    end
  end
end
