defmodule World.MeshoptTest do
  # The streams of EXT_meshopt_compression (plan 0023, R5).
  use ExUnit.Case, async: true
  use ExUnitProperties
  alias World.{Meshopt, MeshoptUndo}

  property "the bytes of the elements come back" do
    check all(
            stride <- member_of([4, 8, 12, 16, 20, 256]),
            count <- integer(0..40),
            # (Small steps, large steps and equal elements: each number of bits.)
            top <- member_of([0, 1, 3, 20, 255]),
            bytes <- list_of(integer(0..top), length: count * stride)
          ) do
      bin = :binary.list_to_bin(bytes)
      bin = if bin == <<>>, do: :binary.copy(<<7>>, stride), else: bin
      n = div(byte_size(bin), stride)
      assert bin |> Meshopt.attributes(stride) |> MeshoptUndo.attributes(n, stride) == bin
    end
  end

  test "elements that go up by a step take few bytes, over the end of a block too" do
    for {stride, count} <- [{4, 1000}, {16, 700}, {64, 300}] do
      bin = for i <- 1..count, _ <- 1..div(stride, 4), into: <<>>, do: <<i::little-32>>
      stream = Meshopt.attributes(bin, stride)
      assert MeshoptUndo.attributes(stream, count, stride) == bin
      assert byte_size(stream) < byte_size(bin) / 8
    end
  end

  property "the triangles come back, each from one of its corners" do
    check all(
            corners <- list_of({integer(0..60), integer(0..60), integer(0..60)}, max_length: 80),
            top <- member_of([0, 300, 70_000])
          ) do
      corners =
        Enum.uniq_by([{0, 1, 2}, {2, 1, 3}, {top, 3, 1} | corners] ++ [{0, 1, 2}], & &1) ++ [{0, 1, 2}, {5, 0, 1}]

      list = for {a, b, c} <- corners, x <- [a, b, c], do: x
      assert same?(list |> Meshopt.triangles() |> MeshoptUndo.triangles(length(list)), list)
    end
  end

  test "the triangles of a grid take little more than one byte each" do
    n = 30
    at = fn x, y -> y * (n + 1) + x end

    list =
      for y <- 0..(n - 1),
          x <- 0..(n - 1),
          t <- [[at.(x, y), at.(x + 1, y), at.(x, y + 1)], [at.(x + 1, y), at.(x + 1, y + 1), at.(x, y + 1)]],
          i <- t,
          do: i

    # (The points in the order of their first use, as `World.GLB` writes them.)
    names = list |> Enum.uniq() |> Enum.with_index() |> Map.new()
    list = Enum.map(list, &names[&1])
    stream = Meshopt.triangles(list)
    assert same?(MeshoptUndo.triangles(stream, length(list)), list)
    assert byte_size(stream) < 1.7 * length(list) / 3
  end

  defp same?(a, b) do
    Enum.zip(Enum.chunk_every(a, 3), Enum.chunk_every(b, 3))
    |> Enum.all?(fn {t, [i, j, k]} -> t in [[i, j, k], [j, k, i], [k, i, j]] end) and length(a) == length(b)
  end

  property "the numbers of a sequence come back" do
    check all(list <- list_of(one_of([integer(0..50), integer(0..2_000_000)]))) do
      assert list |> Meshopt.sequence() |> MeshoptUndo.sequence(length(list)) == list
    end
  end

  property "the filters: the floats at half of a step, and the vectors and the turns near the first ones" do
    check all(
            list <-
              list_of(
                tuple({float(min: -1, max: 1), float(min: -1, max: 1), float(min: -1, max: 1), float(min: -1, max: 1)}),
                min_length: 1
              ),
            power <- integer(-16..-6)
          ) do
      {bin, rounded} = Meshopt.exponential(list, power)
      assert MeshoptUndo.exponential(bin) == Enum.flat_map(rounded, &Tuple.to_list/1)
      near!(rounded, list, :math.pow(2, power - 1) * 2 + 1.0e-9)

      units =
        for t <- list,
            t = Tuple.to_list(t),
            l = :math.sqrt(Enum.sum_by(t, &(&1 * &1))),
            l > 0.01,
            do: t |> Enum.map(&(&1 / l)) |> List.to_tuple()

      turns = units |> Meshopt.quaternion(14) |> MeshoptUndo.quaternion()

      for {q, r} <- Enum.zip(units, turns),
          do: assert(abs(Enum.zip_reduce(Tuple.to_list(q), Tuple.to_list(r), 0, &(&1 * &2 + &3))) > 1 - 1.0e-6)

      units =
        for {x, y, z, w} <- list,
            l = :math.sqrt(x * x + y * y + z * z),
            l > 0.01,
            do: {x / l, y / l, z / l, if(w < 0, do: -1.0, else: 1.0)}

      near!(units |> Meshopt.octahedral(10) |> MeshoptUndo.octahedral(), units, 0.006)
      flat = for {x, y, z, _} <- units, do: {x, y, z}

      for {x, y, z, w} <- flat |> Meshopt.octahedral(10) |> MeshoptUndo.octahedral(),
          do: assert(w == 0 and abs(x * x + y * y + z * z - 1) < 1.0e-9)
    end

    # (A vector with no length: the decoder gives a vector up.)
    assert [{x, y, z, _}] = [{0.0, 0.0, 0.0}] |> Meshopt.octahedral(8) |> MeshoptUndo.octahedral()
    assert {x, y, z} == {0.0, 0.0, 1.0}
  end

  defp near!(a, b, most) do
    assert length(a) == length(b)

    for {p, q} <- Enum.zip(a, b) do
      d = Enum.zip_reduce(Tuple.to_list(p), Tuple.to_list(q), 0, fn x, y, s -> s + (x - y) * (x - y) end)
      assert :math.sqrt(d) <= most
    end
  end
end
