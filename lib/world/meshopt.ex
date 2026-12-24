defmodule World.Meshopt do
  @moduledoc """
  The encoder of the streams of `EXT_meshopt_compression` (plan 0023, R5),
  the bit streams of meshoptimizer that each viewer of the extension
  reads: https://github.com/KhronosGroup/glTF/tree/main/extensions/2.0/Vendor/EXT_meshopt_compression

  - `attributes/2` (the mode `ATTRIBUTES`): the points of a mesh, or the
    keys of a clip. Each byte of an element is a column of its own, each
    value is the difference to the element before it, and 16 of them have
    0, 2, 4 or 8 bits each.
  - `triangles/1` (the mode `TRIANGLES`): the corners of the triangles. A
    triangle at an edge that the stream had not long ago takes one byte.
  - `sequence/1` (the mode `INDICES`): a list of numbers in any order,
    each as the difference to one of the two numbers before it.

  The filters make numbers with few bits from floats, and the viewer
  undoes them: `exponential/2` (floats at the steps of a grid),
  `octahedral/2` (unit vectors) and `quaternion/2` (turns). `World.Compress`
  puts the streams into a GLB.
  """
  import Bitwise

  # --- The attributes ------------------------------------------------------------

  @group 16

  @doc """
  The stream of elements of `stride` bytes each (a multiple of 4, 256 at
  the most).
  """
  def attributes(bin, stride) when rem(stride, 4) == 0 and stride <= 256 and rem(byte_size(bin), stride) == 0 do
    first = binary_part(bin, 0, stride)
    most = min(div(8192, stride) &&& bnot(@group - 1), 256)
    # (The last element, padded to 32 bytes, is the first one of the data: the start of the differences.)
    tail = [:binary.copy(<<0>>, max(32 - stride, 0)), first]
    IO.iodata_to_binary([0xA0, blocks(bin, stride, most * stride, first), tail])
  end

  defp blocks(<<>>, _stride, _size, _before), do: []

  defp blocks(bin, stride, size, before) do
    size = min(size, byte_size(bin))
    <<block::binary-size(^size), rest::binary>> = bin
    # Each element next to the one before it.
    shifted = before <> binary_part(block, 0, size - stride)
    columns = for k <- 0..(stride - 1), do: column(block, shifted, k, stride - k - 1)
    [columns | blocks(rest, stride, size, binary_part(block, size - stride, stride))]
  end

  # One byte of each element of a block: the bits of each group of 16, then the groups.
  defp column(block, shifted, k, after_k) do
    now = for <<_::binary-size(^k), x, _::binary-size(^after_k) <- block>>, do: x
    old = for <<_::binary-size(^k), x, _::binary-size(^after_k) <- shifted>>, do: x

    {modes, groups} =
      now
      |> Enum.zip_with(old, &elem(zigzags(), &1 - &2 &&& 255))
      |> Enum.chunk_every(@group, @group, Stream.cycle([0]))
      |> Enum.map(&group/1)
      |> Enum.unzip()

    head =
      for four <- Enum.chunk_every(modes, 4, 4, [0, 0, 0]),
          do: four |> Enum.zip_reduce([0, 2, 4, 6], 0, &(&1 <<< &2 ||| &3))

    [head, groups]
  end

  @zigzag List.to_tuple(for v <- 0..255, do: if(v >= 128, do: 2 * (256 - v) - 1, else: 2 * v))
  defp zigzags, do: @zigzag

  # A group of 16 differences in the fewest bytes: with 2 or 4 bits each, a
  # difference that needs more has all its bits at 1, and is a byte after the group.
  defp group(values) do
    {over2, over4, any} =
      Enum.reduce(values, {0, 0, 0}, fn v, {a, b, c} ->
        {if(v >= 3, do: a + 1, else: a), if(v >= 15, do: b + 1, else: b), c ||| v}
      end)

    cond do
      any == 0 -> {0, []}
      4 + over2 <= 8 + over4 and 4 + over2 < 16 -> {1, short(values, 2, 3)}
      8 + over4 < 16 -> {2, short(values, 4, 15)}
      true -> {3, values}
    end
  end

  defp short(values, bits, most),
    do: [for(v <- values, into: <<>>, do: <<min(v, most)::size(bits)>>), for(v <- values, v >= most, do: v)]

  # --- The triangles ----------------------------------------------------------------

  # The pairs of the corners b and c that take 4 bits (the table of meshoptimizer).
  @pairs [0x00, 0x76, 0x87, 0x56, 0x67, 0x78, 0xA9, 0x86, 0x65, 0x89, 0x68, 0x98, 0x01, 0x69, 0, 0]
  @pair_at @pairs |> Enum.take(14) |> Enum.with_index() |> Map.new()

  @doc """
  The stream of the corners of triangles (a list of indices, three for
  each triangle). A triangle can start at another of its corners in the
  data that a viewer gets; its side stays.
  """
  def triangles(indices) do
    state = %{edges: [], points: [], next: 0, last: 0}
    {codes, data, _} = indices |> Enum.chunk_every(3) |> Enum.reduce({[], [], state}, &triangle/2)
    IO.iodata_to_binary([0xE1, Enum.reverse(codes), Enum.reverse(data), @pairs])
  end

  defp triangle([a, b, c], {codes, data, s}) do
    case edge(s.edges, a, b, c, 0) do
      {at, a, b, c} -> on_edge({at, a, b, c}, codes, data, s)
      nil -> free(turn(a, b, c, s.next), codes, data, s)
    end
  end

  # The place of an edge of the triangle in the last 15 edges, the newest
  # first, and the triangle from that edge.
  defp edge([], _a, _b, _c, _at), do: nil
  defp edge(_, _a, _b, _c, 15), do: nil
  defp edge([{a, b} | _], a, b, c, at), do: {at, a, b, c}
  defp edge([{b, c} | _], a, b, c, at), do: {at, b, c, a}
  defp edge([{c, a} | _], a, b, c, at), do: {at, c, a, b}
  defp edge([_ | rest], a, b, c, at), do: edge(rest, a, b, c, at + 1)

  # A triangle on an edge: its third corner is the next new point, a point
  # of the last ones, the one before or after the last free one, or a free one.
  defp on_edge({at, a, b, c}, codes, data, s) do
    place = point(s.points, c, 0)

    {code, data, s} =
      cond do
        place in 1..12 -> {place, data, s}
        c == s.next -> {0, data, %{s | next: s.next + 1}}
        c + 1 == s.last -> {13, data, %{s | last: c}}
        c == s.last + 1 -> {14, data, %{s | last: c}}
        true -> {15, [index(c, s.last) | data], %{s | last: c}}
      end

    s = if code == 0 or code >= 13, do: push_point(s, c), else: s
    {[at <<< 4 ||| code | codes], data, push_edges(s, [{c, b}, {a, c}])}
  end

  # A triangle with no edge of the last ones: a new start when it has the points 0, 1 and 2 again.
  defp free({a, b, c}, codes, data, s) do
    again? = {a, b, c} == {0, 1, 2} and s.next > 0
    s = if again?, do: %{s | next: 0, points: []}, else: s
    {in_b, in_c} = {point(s.points, b, 0), point(s.points, c, 0)}

    {code_a, s} = if a == s.next, do: {0, %{s | next: s.next + 1}}, else: {15, s}
    {code_b, s} = corner(in_b, b, s)
    {code_c, s} = corner(in_c, c, s)
    pair = code_b <<< 4 ||| code_c

    {code, data} =
      case @pair_at do
        %{^pair => at} when code_a == 0 and not again? -> {0xF0 ||| at, data}
        _ -> {0xFE ||| code_a, [pair | data]}
      end

    {data, s} =
      for {15, x} <- [{code_a, a}, {code_b, b}, {code_c, c}], reduce: {data, s} do
        {data, s} -> {[index(x, s.last) | data], %{s | last: x}}
      end

    s = for {k, x} <- [{code_a, a}, {code_b, b}, {code_c, c}], k in [0, 15], reduce: s, do: (s -> push_point(s, x))
    {[code | codes], data, push_edges(s, [{b, a}, {c, b}, {a, c}])}
  end

  defp corner(place, _x, s) when place in 0..13, do: {place + 1, s}
  defp corner(_place, x, %{next: x} = s), do: {0, %{s | next: x + 1}}
  defp corner(_place, _x, s), do: {15, s}

  # The triangle from its corner that is the next new point.
  defp turn(a, b, c, b), do: {b, c, a}
  defp turn(a, b, c, c), do: {c, a, b}
  defp turn(a, b, c, _next), do: {a, b, c}

  defp point([], _x, _at), do: nil
  defp point([x | _], x, at), do: at
  defp point([_ | rest], x, at), do: point(rest, x, at + 1)

  # (The last 16 points and edges, the newest first.)
  defp push_point(s, x), do: %{s | points: Enum.take([x | s.points], 16)}
  defp push_edges(s, new), do: %{s | edges: Enum.take(Enum.reverse(new) ++ s.edges, 16)}

  # A free index: its difference to the last free one.
  defp index(x, last), do: varint(zigzag(x - last))

  defp zigzag(d), do: if(d < 0, do: -2 * d - 1, else: 2 * d)

  defp varint(v) when v < 128, do: <<v>>
  defp varint(v), do: <<1::1, v::7, varint(v >>> 7)::binary>>

  # --- The sequence -----------------------------------------------------------------

  @doc "The stream of a list of numbers from 0 (the points that a shape moves)."
  def sequence(numbers) do
    {out, _} =
      Enum.map_reduce(numbers, {0, 0, 0}, fn x, {which, one, two} ->
        # (A large difference goes to the other of the two last numbers.)
        which = if abs(x - if(which == 0, do: one, else: two)) >= 30, do: 1 - which, else: which
        code = zigzag(x - if(which == 0, do: one, else: two)) <<< 1 ||| which
        {varint(code), if(which == 0, do: {which, x, two}, else: {which, one, x})}
      end)

    IO.iodata_to_binary([0xD1, out, <<0, 0, 0, 0>>])
  end

  # --- The filters --------------------------------------------------------------------

  @doc """
  The numbers of a list of tuples at the steps of a grid (`2 ** power`),
  for the filter `EXPONENTIAL`: `{data, rounded}`, `rounded` the tuples
  that a viewer gets.
  """
  def exponential(tuples, power) do
    step = :math.pow(2, power)

    rounded =
      for t <- tuples do
        for x <- Tuple.to_list(t), do: round(x / step)
      end

    data = for t <- rounded, m <- t, into: <<>>, do: <<m::little-signed-24, power::signed-8>>
    {data, for(t <- rounded, do: t |> Enum.map(&(&1 * step)) |> List.to_tuple())}
  end

  @doc """
  Unit vectors (`{x, y, z}`, or `{x, y, z, w}` with w -1 or 1) with
  `bits` bits for each of the two numbers of the octahedron, for the
  filter `OCTAHEDRAL` with elements of 8 bytes.
  """
  def octahedral(vectors, bits) do
    one = (1 <<< (bits - 1)) - 1

    for v <- vectors, into: <<>> do
      {x, y, z, w} = if tuple_size(v) == 4, do: v, else: Tuple.insert_at(v, 3, 0.0)
      sum = abs(x) + abs(y) + abs(z)
      {x, y} = if sum > 0, do: {x / sum, y / sum}, else: {0.0, 0.0}
      {u, v} = if z >= 0, do: {x, y}, else: {(1 - abs(y)) * sign(x), (1 - abs(x)) * sign(y)}

      <<round(u * one)::little-signed-16, round(v * one)::little-signed-16, one::little-signed-16,
        round(w * 32_767)::little-signed-16>>
    end
  end

  defp sign(x), do: if(x >= 0, do: 1, else: -1)

  @doc """
  Turns (unit quaternions `{x, y, z, w}`) with `bits` bits for each of the
  three smaller numbers, for the filter `QUATERNION`.
  """
  def quaternion(turns, bits) do
    one = (1 <<< (bits - 1)) - 1

    for q <- turns, into: <<>> do
      most = Enum.max_by(0..3, &abs(elem(q, &1)))
      side = sign(elem(q, most)) * :math.sqrt(2) * one
      part = fn k -> (elem(q, rem(most + k, 4)) * side) |> round() |> max(-one) |> min(one) end

      <<part.(1)::little-signed-16, part.(2)::little-signed-16, part.(3)::little-signed-16,
        (one &&& bnot(3)) ||| most::little-signed-16>>
    end
  end
end
