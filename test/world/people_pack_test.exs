defmodule World.People.PackTest do
  @moduledoc """
  The packed data of the persons (plan 0024): each form gives back the terms
  that went in, and a target on packed data is the same sum as on terms.
  """
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias World.People.{Data, Fit, Mesh, Weights}

  doctest World.People.Mesh
  doctest World.People.Fit
  doctest World.People.Weights

  defp vec, do: tuple({float(), float(), float()})

  # A mesh as terms: its points, its UVs and its groups (faces of 3 or 4 corners, some with no UV).
  defp terms do
    gen all(
          points <- list_of(vec(), min_length: 1, max_length: 30),
          uvs <- list_of(tuple({float(), float()}), min_length: 1, max_length: 30),
          corner = tuple({integer(0..(length(points) - 1)), one_of([nil, integer(0..(length(uvs) - 1))])}),
          faces = list_of(list_of(corner, min_length: 3, max_length: 4), max_length: 10),
          groups <- map_of(string(:alphanumeric, min_length: 1), faces, max_length: 3)
        ) do
      {points, uvs, groups}
    end
  end

  property "a mesh gives back its points, its UVs and its faces" do
    check all({points, uvs, groups} <- terms()) do
      m = Mesh.new(points, uvs, groups)
      assert Mesh.size(m) == length(points)
      assert Mesh.points(m) == points and Mesh.uvs(m) == uvs
      assert for(i <- 0..(length(points) - 1), do: Mesh.point(m, i)) == points
      assert for(i <- 0..(length(uvs) - 1), do: Mesh.uv(m, i)) == uvs
      assert Enum.sort(Mesh.faces(m)) == groups |> Map.values() |> Enum.concat() |> Enum.sort()

      for {name, faces} <- groups do
        assert Mesh.faces(m, name) == faces
        assert m |> Mesh.reduce(name, [], &[&1 | &2]) |> Enum.reverse() == for(f <- faces, {v, _} <- f, do: v)
      end
    end
  end

  property "the text of an OBJ file gives the mesh of its terms" do
    check all({points, uvs, groups} <- terms()) do
      corner = fn {v, t} -> if t, do: "#{v + 1}/#{t + 1}", else: "#{v + 1}" end

      text =
        IO.iodata_to_binary([
          for({x, y, z} <- points, do: "v #{x} #{y} #{z}\n"),
          for({u, v} <- uvs, do: "vt #{u} #{v}\n"),
          for({name, fs} <- groups, do: ["g #{name}\n", for(f <- fs, do: "f #{Enum.map_join(f, " ", corner)}\n")])
        ])

      m = Data.parse_obj(text)
      assert Mesh.points(m) == points and Mesh.uvs(m) == uvs
      # (A group with no face is not in the mesh.)
      full = Map.reject(groups, fn {_, faces} -> faces == [] end)
      assert Map.new(m.groups, fn {name, _} -> {name, Mesh.faces(m, name)} end) == full
    end
  end

  test "a mesh with too many points for its indices raises an error" do
    assert Mesh.pack([{65_534, 0}, {1, 65_534}, {2, nil}]) != ""
    assert_raise ArgumentError, ~r/at most 65535 points and UVs, not 65536/, fn -> Mesh.pack([{65_535, 0}]) end
    assert_raise ArgumentError, ~r/at most 65535/, fn -> Mesh.pack([{0, 65_535}]) end
  end

  property "a fit gives back its references" do
    index = integer(0..19_157)

    ref =
      one_of([
        tuple({list_of(index, length: 3), list_of(float(), length: 3), vec()}),
        map(index, &{[&1], [1.0], {0.0, 0.0, 0.0}})
      ])

    check all(refs <- list_of(ref, max_length: 20), delete <- list_of(index, max_length: 20)) do
      fit = %Fit{
        refs: for(r <- refs, into: "", do: Fit.pack(r)),
        delete: for(v <- delete, into: "", do: <<v::little-16>>)
      }

      assert Fit.size(fit) == length(refs)
      assert Fit.refs(fit) == refs
      assert Fit.points(fit) == Enum.map(refs, &elem(&1, 0))
      assert for({_, i} <- Enum.with_index(refs), do: Fit.ref(fit, i)) == refs
      assert Fit.hidden(fit) == MapSet.new(delete)
    end
  end

  property "the weights of a point: at most four bones, the largest first, with the sum 1" do
    names = ~w(a b c d e f)

    weight = tuple({integer(0..9), float(min: 0.0, max: 1.0)})

    check all(lists <- list_of(list_of(weight, max_length: 10), length: length(names))) do
      # (One weight of a bone for a point, as in the file.)
      pairs = Map.new(Enum.zip(names, lists), fn {k, ps} -> {k, ps |> Map.new() |> Enum.map(&Tuple.to_list/1)} end)
      w = Weights.new(pairs, names, 10)

      for v <- 0..9 do
        ws = Weights.at(w, v)
        own = for {name, b} <- Enum.with_index(names), [^v, x] <- Map.get(pairs, name, []), do: {b, x}
        assert ws == Weights.top4(own)
        assert length(ws) in 1..4
        assert_in_delta ws |> Enum.map(&elem(&1, 1)) |> Enum.sum(), 1.0, 1.0e-9
        assert ws == Enum.sort_by(ws, fn {b, x} -> {-x, b} end)
      end

      for {_, b} <- Enum.with_index(names) do
        assert Weights.on(w, b) == for(v <- 0..9, {^b, x} <- Weights.at(w, v), x >= 0.5, do: v)
      end
    end
  end

  test "a blend of points: the weights of each point times its part" do
    w = Weights.new(%{"a" => [[0, 1.0]], "b" => [[1, 1.0]]}, ["a", "b"], 2)
    assert Weights.blend(w, [{0, 0.25}, {1, 0.75}]) == [{1, 0.75}, {0, 0.25}]
    assert Weights.blend(w, [{0, -1.0}]) == [{0, 1.0}]
  end

  test "a target moves the points of the base mesh: the same numbers as the sum with its terms" do
    points = Mesh.points(Data.base())

    for name <- ["asian-male-young", "breast/nipple-point-decr", "universal-female-baby-averagemuscle-averageweight"],
        k <- [1.0, 0.3, -0.7] do
      moves = Map.new(Data.target(name))

      by_terms =
        for {{x, y, z}, i} <- Enum.with_index(points) do
          {dx, dy, dz} = Map.get(moves, i, {0.0, 0.0, 0.0})
          if is_map_key(moves, i), do: {x + k * dx, y + k * dy, z + k * dz}, else: {x, y, z}
        end

      assert Data.move(points, name, k) == by_terms
    end
  end

  test "the packed data of a person takes less than a third of the memory of its terms" do
    size = fn t -> :erts_debug.flat_size(t) * 8 + bytes(t) end
    suit = Data.asset("clothes", "male_casualsuit01")

    for m <- [Data.base(), suit.mesh] do
      groups = Map.new(m.groups, fn {name, _} -> {name, Mesh.faces(m, name)} end)
      terms = {List.to_tuple(Mesh.points(m)), List.to_tuple(Mesh.uvs(m)), groups}
      assert size.(m) < :erts_debug.flat_size(terms) * 8 / 3
    end

    assert size.(suit.fit) < :erts_debug.flat_size(List.to_tuple(Fit.refs(suit.fit))) * 8 / 3

    # No binary is a part of a larger one (the text of its file).
    for %Mesh{} = m <- [Data.base(), suit.mesh],
        b <- [m.points, m.uvs | Map.keys(m.groups) ++ Map.values(m.groups)] do
      assert :binary.referenced_byte_size(b) == byte_size(b)
    end
  end

  defp bytes(b) when is_binary(b), do: byte_size(b)
  defp bytes(%_{} = s), do: bytes(Map.from_struct(s))
  defp bytes(m) when is_map(m), do: Enum.sum(for {k, v} <- m, do: bytes(k) + bytes(v))
  defp bytes(_), do: 0
end
