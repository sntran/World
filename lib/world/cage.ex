defmodule World.Cage do
  @moduledoc """
  A thin copy of the cage of a skin (`World.Rig.figure/2`): the same body
  in fewer triangles, for the level far (`docs/plans/0023-cheap-to-draw-and-fast-to-make.md`,
  R2).

  The skin of an animal is a cage (a mesh of a few thousand faces) and
  steps of smoothing. A lower level has fewer steps, but no level has
  fewer triangles than the cage. `thin/2` makes the edge collapse of
  `World.Simplify` on the cage. Each role and each part of the UV map is
  a material of the collapse, so the eyes, the hooves and the coat keep
  their borders. Each point that stays keeps its place, so its weights,
  its color, its fur, its normal and its moves in the shapes are the
  same.

  The points of an open edge stay (the base of a beak in the head), and
  so do the points of a role with few triangles (the white of an eye):
  they cost little, and the eye looks at them first. A point has one UV
  in each part of the UV map.
  """
  alias World.Simplify

  # A role with less than this part of the triangles stays as it is.
  @few 1 / 32

  # The data of a mesh with one value for each point.
  @by_point [:colors, :fur, :fur_dirs, :fade, :normals]

  @doc """
  The mesh of a skin (as the option `mesh` of `World.Rig.figure/2`) with
  at most the part `part` of its triangles, or as few as its roles and
  its UV map permit.
  """
  def thin(%{points: points, faces: faces, weights: weights} = mesh, part) do
    roles = Map.get(mesh, :roles) || List.duplicate(nil, length(faces))
    uvs = Map.get(mesh, :uvs) || Enum.map(faces, &List.duplicate(nil, length(&1)))

    tris =
      [faces, uvs, roles]
      |> Enum.zip()
      |> Enum.flat_map(fn {f, u, r} -> for t <- fan(Enum.zip(f, u)), do: {t, r} end)

    parts = tris |> Enum.map(&elem(&1, 0)) |> Simplify.parts()
    kinds = for {{t, r}, i} <- Enum.with_index(tris), do: {t, {r, parts[i]}}

    uv = for {t, kind} <- kinds, {p, at} <- t, reduce: %{}, do: (acc -> Map.put_new(acc, {p, kind}, at))

    %{faces: new, ids: ids} =
      Simplify.collapse(
        points,
        for({t, kind} <- kinds, do: {Enum.map(t, &elem(&1, 0)), kind}),
        round(length(tris) * part),
        ends: true,
        fixed: rim(tris) ++ few(tris)
      )

    old = List.to_tuple(ids)
    index = ids |> Enum.with_index() |> Map.new()
    keep = fn list -> list && list |> List.to_tuple() |> then(fn t -> Enum.map(ids, &elem(t, &1)) end) end

    corners = fn {t, kind} -> Enum.map(t, fn k -> uv[{elem(old, k), kind}] end) end

    mesh
    |> Map.merge(%{
      points: keep.(points),
      faces: Enum.map(new, &elem(&1, 0)),
      weights: Map.new(weights, fn {bone, list} -> {bone, for({p, w} <- list, i = index[p], do: {i, w})} end),
      uvs: if(Map.get(mesh, :uvs), do: Enum.map(new, corners)),
      roles: if(Map.get(mesh, :roles), do: Enum.map(new, fn {_, {r, _}} -> r end)),
      shapes: for({name, moves} <- Map.get(mesh, :shapes) || [], do: {name, keep.(moves)})
    })
    |> then(fn mesh ->
      for key <- @by_point, is_map_key(mesh, key), reduce: mesh do
        acc -> Map.put(acc, key, keep.(mesh[key]))
      end
    end)
  end

  # The points of the open edges (an edge of one face only: the base of a
  # beak in the head): with no plane that holds them, the edge would go back.
  defp rim(tris) do
    edges =
      for {[{a, _}, {b, _}, {c, _}], _} <- tris, {x, y} <- [{a, b}, {b, c}, {c, a}], reduce: %{} do
        acc -> Map.update(acc, {min(x, y), max(x, y)}, 1, &(&1 + 1))
      end

    for {{x, y}, 1} <- edges, p <- [x, y], uniq: true, do: p
  end

  # The points of the roles with few triangles.
  defp few(tris) do
    for {_, list} <- Enum.group_by(tris, &elem(&1, 1), &elem(&1, 0)),
        length(list) < @few * length(tris),
        t <- list,
        {p, _} <- t,
        uniq: true,
        do: p
  end

  defp fan([a | rest]), do: rest |> Enum.chunk_every(2, 1, :discard) |> Enum.map(fn [b, c] -> [a, b, c] end)
end
