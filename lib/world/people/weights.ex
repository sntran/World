defmodule World.People.Weights do
  @moduledoc """
  The weights of the skin of a person: for each point of the base mesh, the
  bones that move it (at most four), each with its weight, in one packed
  binary (as `World.People.Mesh`, and for the same reason: as a map of terms
  they took 3 MB of the 60 MB of the edge in each build of a person).

  A point takes 36 bytes: four times the index of a bone (one byte, #{0xFF}
  for none) and its weight (a float). The weights of a point have the sum 1.
  """

  @none 0xFF
  @bytes 36

  @doc """
  The weights of `n` points from a map of the name of each bone to its pairs
  `[point, weight]` (`World.People.Data.weights/0`), for the bones `names` (the
  index of a bone is its place there).

      iex> w = World.People.Weights.new(%{"a" => [[0, 1.0], [1, 0.5]], "b" => [[1, 1.5]]}, ["a", "b"], 3)
      iex> for v <- 0..2, do: World.People.Weights.at(w, v)
      [[{0, 1.0}], [{1, 0.75}, {0, 0.25}], [{0, 1.0}]]
  """
  def new(pairs, names, n) do
    by =
      for {name, bone} <- Enum.with_index(names), [v, w] <- Map.get(pairs, name, []), reduce: %{} do
        acc -> Map.update(acc, v, [{bone, w}], &[{bone, w} | &1])
      end

    for v <- 0..(n - 1)//1, into: "", do: by |> Map.get(v, []) |> top4() |> pack()
  end

  defp pack(ws) do
    body = for {bone, w} <- ws, into: "", do: <<bone, w::float-little>>
    body <> :binary.copy(<<@none, 0::64>>, 4 - length(ws))
  end

  @doc "The bones of a point with their weights, the largest first: `[{bone, weight}]`."
  def at(weights, v),
    do: for(<<bone, w::float-little <- binary_part(weights, v * @bytes, @bytes)>>, bone != @none, do: {bone, w})

  @doc """
  The points that follow a bone (a weight of 0.5 or more), in their order.

      iex> w = World.People.Weights.new(%{"a" => [[0, 1.0], [1, 0.5]], "b" => [[1, 1.5]]}, ["a", "b"], 2)
      iex> {World.People.Weights.on(w, 0), World.People.Weights.on(w, 1)}
      {[0], [1]}
  """
  def on(weights, bone) do
    # (Along the binary, with no list of the points.)
    for v <- 0..(div(byte_size(weights), @bytes) - 1)//1,
        <<b, w::float-little <- binary_part(weights, v * @bytes, @bytes)>>,
        b == bone and w >= 0.5,
        do: v
  end

  @doc """
  The 4 largest weights of a list of `{bone, weight}`, with the sum 1.
  The weights of a blend can be less than zero: they go. A point with no
  weight follows the root bone.
  """
  def top4(ws) do
    ws = ws |> Enum.filter(&(elem(&1, 1) > 1.0e-4)) |> Enum.sort_by(fn {b, w} -> {-w, b} end) |> Enum.take(4)
    total = ws |> Enum.map(&elem(&1, 1)) |> Enum.sum()
    if ws == [], do: [{0, 1.0}], else: for({b, w} <- ws, do: {b, w / total})
  end

  @doc "The weights of a place on the base mesh, from its points there, each with its part: `[{point, part}]`."
  def blend(weights, refs) do
    refs
    |> Enum.flat_map(fn {v, k} -> for {b, w} <- at(weights, v), do: {b, w * k} end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.map(fn {b, ws} -> {b, Enum.sum(ws)} end)
    |> top4()
  end
end
