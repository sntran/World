defmodule World.MeshoptUndo do
  # A decoder of the streams of EXT_meshopt_compression, written from the
  # text of the extension and not from `World.Meshopt`: the tests read the
  # streams of World with it. (`test/js/meshopt.test.js` reads a file with
  # the decoder of meshoptimizer.)
  import Bitwise

  @doc "The elements of a stream of the mode ATTRIBUTES, as one binary."
  def attributes(<<0xA0, data::binary>>, count, stride) do
    tail = max(stride, 32)
    first = binary_part(data, byte_size(data) - stride, stride)
    body = binary_part(data, 0, byte_size(data) - tail)
    most = min(div(8192, stride) &&& bnot(15), 256)
    {out, <<>>} = blocks(body, count, stride, most, :binary.bin_to_list(first), [])
    IO.iodata_to_binary(out)
  end

  defp blocks(data, 0, _stride, _most, _last, out), do: {Enum.reverse(out), data}

  defp blocks(data, count, stride, most, last, out) do
    n = min(count, most)

    {columns, data} =
      Enum.map_reduce(last, data, fn start, data ->
        groups = div(n + 15, 16)
        {head, data} = split(data, div(groups + 3, 4))
        modes = for <<d::2, c::2, b::2, a::2 <- head>>, m <- [a, b, c, d], do: m
        {deltas, data} = modes |> Enum.take(groups) |> Enum.flat_map_reduce(data, &group/2)

        column =
          deltas |> Enum.take(n) |> Enum.scan(start, fn d, x -> x + bxor(d >>> 1, -(d &&& 1)) &&& 255 end)

        {column, data}
      end)

    rows = Enum.zip_with(columns, & &1)
    blocks(data, count - n, stride, most, List.last(rows), [rows | out])
  end

  defp group(0, data), do: {List.duplicate(0, 16), data}
  defp group(3, <<g::binary-16, data::binary>>), do: {:binary.bin_to_list(g), data}

  defp group(mode, data) do
    bits = 2 * mode
    {g, data} = split(data, 2 * bits)
    most = (1 <<< bits) - 1

    Enum.map_reduce(for(<<x::size(^bits) <- g>>, do: x), data, fn
      ^most, <<x, data::binary>> -> {x, data}
      x, data -> {x, data}
    end)
  end

  defp split(data, n), do: {binary_part(data, 0, n), binary_part(data, n, byte_size(data) - n)}

  @doc "The corners of the triangles of a stream of the mode TRIANGLES."
  def triangles(<<0xE1, data::binary>>, count) do
    n = div(count, 3)
    <<codes::binary-size(^n), rest::binary>> = data
    pairs = binary_part(rest, byte_size(rest) - 16, 16)
    s = %{data: rest, next: 0, last: 0, edges: [], points: []}
    {out, s} = codes |> :binary.bin_to_list() |> Enum.map_reduce(s, &triangle(&1, &2, pairs))
    true = s.data == pairs
    Enum.concat(out)
  end

  defp triangle(code, s, _pairs) when code < 0xF0 do
    {a, b} = Enum.at(s.edges, code >>> 4)

    {c, s} =
      case code &&& 15 do
        0 -> s |> new() |> keep()
        k when k < 13 -> {Enum.at(s.points, k), s}
        13 -> keep({s.last - 1, %{s | last: s.last - 1}})
        14 -> keep({s.last + 1, %{s | last: s.last + 1}})
        15 -> s |> free() |> keep()
      end

    {[a, b, c], edges(s, [{c, b}, {a, c}])}
  end

  defp triangle(code, s, pairs) do
    {pair, s} =
      if code < 0xFE do
        {:binary.at(pairs, code &&& 15), s}
      else
        <<pair, data::binary>> = s.data
        {pair, %{s | data: data}}
      end

    s = if code >= 0xFE and pair == 0, do: %{s | next: 0}, else: s
    {a, s} = if code == 0xFF, do: {nil, s}, else: new(s)
    # (The new points come first, then the free ones; the last points are those before the triangle.)
    before = s.points
    {b, s} = corner(pair >>> 4, before, s)
    {c, s} = corner(pair &&& 15, before, s)
    {a, s} = if a, do: {a, s}, else: free(s)
    {b, s} = if b, do: {b, s}, else: free(s)
    {c, s} = if c, do: {c, s}, else: free(s)
    {_, s} = keep({a, s})
    {_, s} = if (pair >>> 4) in [0, 15], do: keep({b, s}), else: {b, s}
    {_, s} = if (pair &&& 15) in [0, 15], do: keep({c, s}), else: {c, s}
    {[a, b, c], edges(s, [{b, a}, {c, b}, {a, c}])}
  end

  defp corner(0, _points, s), do: new(s)
  defp corner(15, _points, s), do: {nil, s}
  defp corner(k, points, s), do: {Enum.at(points, k - 1), s}

  defp new(s), do: {s.next, %{s | next: s.next + 1}}
  defp keep({x, s}), do: {x, %{s | points: Enum.take([x | s.points], 16)}}
  defp edges(s, new), do: %{s | edges: Enum.take(Enum.reverse(new) ++ s.edges, 16)}

  defp free(s) do
    {v, data} = varint(s.data, 0, 0)
    x = s.last + bxor(v >>> 1, -(v &&& 1))
    {x, %{s | data: data, last: x}}
  end

  defp varint(<<1::1, x::7, data::binary>>, shift, v), do: varint(data, shift + 7, v ||| x <<< shift)
  defp varint(<<0::1, x::7, data::binary>>, shift, v), do: {v ||| x <<< shift, data}

  @doc "The numbers of a stream of the mode INDICES."
  def sequence(<<0xD1, data::binary>>, count) do
    {out, {<<0, 0, 0, 0>>, _}} =
      Enum.map_reduce(1..count//1, {data, %{0 => 0, 1 => 0}}, fn _, {data, last} ->
        {v, data} = varint(data, 0, 0)
        d = v >>> 1
        x = last[v &&& 1] + bxor(d >>> 1, -(d &&& 1))
        {x, {data, %{last | (v &&& 1) => x}}}
      end)

    out
  end

  @doc "The floats of the filter EXPONENTIAL."
  def exponential(bin), do: for(<<m::little-signed-24, e::signed-8 <- bin>>, do: m * :math.pow(2, e))

  @doc "The vectors of the filter OCTAHEDRAL with elements of 8 bytes: `{x, y, z, w}`."
  def octahedral(bin) do
    for <<x::little-signed-16, y::little-signed-16, one::little-signed-16, w::little-signed-16 <- bin>> do
      {x, y} = {x / one, y / one}
      z = 1 - abs(x) - abs(y)
      t = min(z, 0.0)
      {x, y} = {if(x >= 0, do: x + t, else: x - t), if(y >= 0, do: y + t, else: y - t)}
      l = :math.sqrt(x * x + y * y + z * z)
      {x / l, y / l, z / l, w / 32_767}
    end
  end

  @doc "The turns of the filter QUATERNION."
  def quaternion(bin) do
    for <<x::little-signed-16, y::little-signed-16, z::little-signed-16, w::little-signed-16 <- bin>> do
      s = 1 / (:math.sqrt(2) * (w ||| 3))
      {x, y, z} = {x * s, y * s, z * s}
      parts = [:math.sqrt(max(1 - x * x - y * y - z * z, 0.0)), x, y, z]
      for(k <- 0..3, do: Enum.at(parts, rem(k - (w &&& 3) + 4, 4))) |> List.to_tuple()
    end
  end

  @doc "The elements of an accessor of a GLB (compressed or not), each a list of numbers (a normalized one from 0 or -1 to 1)."
  def accessor(<<"glTF", _::binary-8, size::little-32, "JSON", json::binary-size(size), _::binary-8, bin::binary>>, i) do
    json = JSON.decode!(json)
    acc = Enum.at(json["accessors"], i)
    width = %{"SCALAR" => 1, "VEC2" => 2, "VEC3" => 3, "VEC4" => 4, "MAT4" => 16}[acc["type"]]

    all =
      if acc["bufferView"],
        do: view(json, bin, acc["bufferView"], acc, width, acc["count"]),
        else: List.duplicate(List.duplicate(0.0, width), acc["count"])

    case acc["sparse"] do
      nil ->
        all

      %{"count" => n, "indices" => at, "values" => values} ->
        places = json |> view(bin, at["bufferView"], %{"componentType" => at["componentType"]}, 1, n) |> List.flatten()
        moves = places |> Enum.zip(view(json, bin, values["bufferView"], acc, width, n)) |> Map.new()
        for {x, k} <- Enum.with_index(all), do: Map.get(moves, k, x)
    end
  end

  defp view(json, bin, i, acc, width, count) do
    view = Enum.at(json["bufferViews"], i)

    {data, stride} =
      case view["extensions"]["EXT_meshopt_compression"] do
        nil ->
          {binary_part(bin, view["byteOffset"], view["byteLength"]), view["byteStride"]}

        x ->
          # (The view of the app that has undone the stream: its place and its size in the second buffer.)
          true = view["buffer"] == 1 and view["byteLength"] == x["count"] * x["byteStride"]
          true = x["count"] == count or x["mode"] == "TRIANGLES"
          {undo(binary_part(bin, x["byteOffset"], x["byteLength"]), x), x["byteStride"]}
      end

    size = %{5121 => 1, 5122 => 2, 5123 => 2, 5125 => 4, 5126 => 4}[acc["componentType"]]
    stride = stride || size * width

    for k <- 0..(count - 1)//1 do
      element = binary_part(data, k * stride, size * width)
      numbers(element, acc["componentType"], acc["normalized"])
    end
  end

  defp numbers(bin, 5121, n), do: for(<<x <- bin>>, do: if(n, do: x / 255, else: x))
  defp numbers(bin, 5122, true), do: for(<<x::little-signed-16 <- bin>>, do: x / 32_767)
  defp numbers(bin, 5123, n), do: for(<<x::little-16 <- bin>>, do: if(n, do: x / 65_535, else: x))
  defp numbers(bin, 5125, _), do: for(<<x::little-32 <- bin>>, do: x)
  defp numbers(bin, 5126, _), do: for(<<x::little-float-32 <- bin>>, do: x)

  defp undo(stream, %{"mode" => "TRIANGLES", "count" => n, "byteStride" => 2}),
    do: for(x <- triangles(stream, n), into: <<>>, do: <<x::little-16>>)

  defp undo(stream, %{"mode" => "TRIANGLES", "count" => n}),
    do: for(x <- triangles(stream, n), into: <<>>, do: <<x::little-32>>)

  defp undo(stream, %{"mode" => "INDICES", "count" => n}),
    do: for(x <- sequence(stream, n), into: <<>>, do: <<x::little-32>>)

  defp undo(stream, %{"mode" => "ATTRIBUTES", "count" => n, "byteStride" => stride} = x) do
    bin = attributes(stream, n, stride)

    case x["filter"] do
      nil -> bin
      "EXPONENTIAL" -> for f <- exponential(bin), into: <<>>, do: <<f::little-float-32>>
      "OCTAHEDRAL" -> bin |> octahedral() |> shorts()
      "QUATERNION" -> bin |> quaternion() |> shorts()
    end
  end

  defp shorts(tuples),
    do: for(t <- tuples, x <- Tuple.to_list(t), into: <<>>, do: <<round(x * 32_767)::little-signed-16>>)
end
