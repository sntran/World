defmodule World.People.Fit do
  @moduledoc """
  The fit of an asset of MakeHuman to the body (`World.People.Data`, the files
  `.mhclo` and `.proxy`), in packed binaries (as `World.People.Mesh`, and for
  the same reason).

  - `scales`: a map of `"x_scale"`, `"y_scale"` and `"z_scale"` to two points
    of the body and their distance in the base mesh: `{a, b, d}`.
  - `refs`: for each point of the asset, three points of the body with their
    weights and an offset (54 bytes: 3 indices of 2 bytes, then 6 floats). A
    point that is on one point of the body has no second and no third index.
  - `delete`: the points of the body that the asset hides (2 bytes each).
  """

  defstruct scales: %{}, refs: "", delete: ""

  @type t :: %__MODULE__{scales: map(), refs: binary(), delete: binary()}
  @type ref :: {[non_neg_integer()], [float()], {float(), float(), float()}}

  @none 0xFFFF
  @bytes 54

  @doc """
  A reference in its packed form: `{points, weights, offset}`, with three
  points or with one.

      iex> refs = for r <- [{[1, 2, 3], [0.5, 0.25, 0.25], {0.0, 0.1, 0.0}}, {[7], [1.0], {0.0, 0.0, 0.0}}], into: "", do: World.People.Fit.pack(r)
      iex> fit = %World.People.Fit{refs: refs}
      iex> {World.People.Fit.size(fit), World.People.Fit.ref(fit, 0), World.People.Fit.ref(fit, 1)}
      {2, {[1, 2, 3], [0.5, 0.25, 0.25], {0.0, 0.1, 0.0}}, {[7], [1.0], {0.0, 0.0, 0.0}}}
  """
  def pack({[a, b, c], [u, v, w], {x, y, z}}) do
    <<a::little-16, b::little-16, c::little-16, u::float-little, v::float-little, w::float-little, x::float-little,
      y::float-little, z::float-little>>
  end

  def pack({[a], [w], offset}), do: pack({[a, @none, @none], [w, 0.0, 0.0], offset})

  @doc "The number of the references (the points of the asset)."
  def size(%__MODULE__{refs: b}), do: div(byte_size(b), @bytes)

  @doc "The reference of a point of the asset."
  def ref(%__MODULE__{refs: b}, i), do: b |> binary_part(i * @bytes, @bytes) |> unpack()

  @doc "All the references, in a list."
  def refs(%__MODULE__{refs: b}), do: for(<<r::binary-size(@bytes) <- b>>, do: unpack(r))

  @doc """
  The points of the body of each reference, in a list (with no weights and
  no offsets).

      iex> refs = for r <- [{[1, 2, 3], [0.5, 0.25, 0.25], {0.0, 0.1, 0.0}}, {[7], [1.0], {0.0, 0.0, 0.0}}], into: "", do: World.People.Fit.pack(r)
      iex> World.People.Fit.points(%World.People.Fit{refs: refs})
      [[1, 2, 3], [7]]
  """
  def points(%__MODULE__{refs: b}) do
    for <<a::little-16, b::little-16, c::little-16, _::binary-size(@bytes - 6) <- b>>,
      do: if(b == @none, do: [a], else: [a, b, c])
  end

  defp unpack(<<a::little-16, @none::little-16, _::16, w::float-little, _::128, d::binary>>), do: {[a], [w], offset(d)}

  defp unpack(
         <<a::little-16, b::little-16, c::little-16, u::float-little, v::float-little, w::float-little, d::binary>>
       ),
       do: {[a, b, c], [u, v, w], offset(d)}

  defp offset(<<x::float-little, y::float-little, z::float-little>>), do: {x, y, z}

  @doc "The points of the body that the asset hides, in a set."
  def hidden(%__MODULE__{delete: b}), do: for(<<v::little-16 <- b>>, into: MapSet.new(), do: v)
end
