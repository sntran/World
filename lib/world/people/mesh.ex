defmodule World.People.Mesh do
  @moduledoc """
  A mesh of MakeHuman (`World.People.Data`) in packed binaries: its points,
  its UVs and its faces by group.

  The data of a person stays in the memory of the VM between two builds. As
  terms, the base mesh takes 3.6 MB at the edge (6.3 MB on a computer) and
  the clothes, the hair and the shoes of one person 4.6 MB more; the edge has
  60 MB for all of the VM (`World.Guard`, plan 0024). In this form they take
  a third of that or less, and a build makes a term only for the part that it
  works on. Each number is a float of 64 bits, so it is the same number as in
  the file.

  - `points`: three floats for each point (24 bytes).
  - `uvs`: two floats for each UV (16 bytes).
  - `groups`: a map of the name of each group to its faces. A face is the
    number of its corners (one byte), then for each corner the index of its
    point and of its UV (2 bytes each, from 0; #{0xFFFF} for no UV).
  """

  defstruct points: "", uvs: "", groups: %{}

  @type t :: %__MODULE__{points: binary(), uvs: binary(), groups: %{String.t() => binary()}}
  @type face :: [{non_neg_integer(), non_neg_integer() | nil}]

  @none 0xFFFF

  @doc """
  A mesh from its points `{x, y, z}`, its UVs `{u, v}` and its groups (a map
  of a name to a list of faces, each a list of `{point, uv}`).

      iex> m = World.People.Mesh.new([{0.0, 0.5, 1.0}, {1.0, 0.0, 0.0}], [{0.25, 0.75}], %{"a" => [[{0, 0}, {1, nil}, {0, 0}]]})
      iex> {World.People.Mesh.point(m, 1), World.People.Mesh.uv(m, 0), World.People.Mesh.faces(m, "a")}
      {{1.0, 0.0, 0.0}, {0.25, 0.75}, [[{0, 0}, {1, nil}, {0, 0}]]}
  """
  def new(points, uvs, groups) do
    %__MODULE__{
      points: for({x, y, z} <- points, into: "", do: <<x::float-little, y::float-little, z::float-little>>),
      uvs: for({u, v} <- uvs, into: "", do: <<u::float-little, v::float-little>>),
      groups: Map.new(groups, fn {name, faces} -> {name, for(f <- faces, into: "", do: pack(f))} end)
    }
  end

  @doc """
  A face in its packed form. An index is less than #{0xFFFF}: a mesh with
  more points or UVs raises an `ArgumentError`.
  """
  def pack(face) do
    for {v, t} <- face, into: <<length(face)>>, do: <<index(v)::little-16, uv_index(t)::little-16>>
  end

  defp uv_index(nil), do: @none
  defp uv_index(t), do: index(t)

  defp index(i) when i < @none, do: i
  defp index(i), do: raise(ArgumentError, "a mesh of a person has at most #{@none} points and UVs, not #{i + 1}")

  @doc "The number of the points."
  def size(%__MODULE__{points: b}), do: div(byte_size(b), 24)

  @doc "A point by its index: `{x, y, z}`."
  def point(%__MODULE__{points: b}, i) do
    <<x::float-little, y::float-little, z::float-little>> = binary_part(b, i * 24, 24)
    {x, y, z}
  end

  @doc "All the points, in a list."
  def points(%__MODULE__{points: b}),
    do: for(<<x::float-little, y::float-little, z::float-little <- b>>, do: {x, y, z})

  @doc "A UV by its index: `{u, v}`."
  def uv(%__MODULE__{uvs: b}, i) do
    <<u::float-little, v::float-little>> = binary_part(b, i * 16, 16)
    {u, v}
  end

  @doc "All the UVs, in a list."
  def uvs(%__MODULE__{uvs: b}), do: for(<<u::float-little, v::float-little <- b>>, do: {u, v})

  @doc "The faces of all the groups, in one list."
  def faces(%__MODULE__{groups: groups}), do: Enum.flat_map(groups, fn {_, b} -> unpack(b) end)

  @doc "The faces of a group."
  def faces(%__MODULE__{groups: groups}, name), do: groups |> Map.fetch!(name) |> unpack()

  defp unpack(<<n, corners::binary-size(n * 4), rest::binary>>), do: [corners(corners) | unpack(rest)]
  defp unpack(<<>>), do: []

  defp corners(b),
    do: for(<<v::little-16, t::little-16 <- b>>, do: {v, if(t != @none, do: t)})

  @doc """
  The value of `fun.(point, acc)` for the point of each corner of the faces of
  a group, one after the other, from `acc`: with no list of the faces.

      iex> m = World.People.Mesh.new([], [], %{"a" => [[{0, 0}, {1, 0}, {2, 0}], [{2, 0}, {1, 0}, {3, nil}]]})
      iex> World.People.Mesh.reduce(m, "a", [], &[&1 | &2])
      [3, 1, 2, 2, 1, 0]
  """
  def reduce(%__MODULE__{groups: groups}, name, acc, fun), do: groups |> Map.fetch!(name) |> each(acc, fun)

  defp each(<<n, corners::binary-size(n * 4), rest::binary>>, acc, fun) do
    each(rest, for(<<v::little-16, _::16 <- corners>>, reduce: acc, do: (acc -> fun.(v, acc))), fun)
  end

  defp each(<<>>, acc, _fun), do: acc
end
