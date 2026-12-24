defmodule World.JPEG do
  @moduledoc """
  A JPEG file that World reads at 1/8 of its size (plan 0023, R1): the
  skin of a person, or a photo, when a look needs only the color at each
  point.

  A JPEG file has blocks of 8 by 8 texels, and the first number of each
  block is the mean of its texels. `small/1` reads only these numbers and
  steps over the others: no transform, and one texel for each block. It
  reads the files of World: baseline (`SOF0`), 8 bits, 1 component (gray)
  or 3 (YCbCr), with each count of blocks for a component.
  """
  import Bitwise

  @doc """
  The image at 1/8 of its size: `{width, height, 3, rows}`, as
  `World.PNG.decode/1` (the rows a tuple of binaries from the top row).
  """
  def small(<<0xFF, 0xD8, rest::binary>>), do: segment(rest, %{quant: %{}, huffman: %{}, restart: 0})

  # The segments before the scan: the tables, the frame, and the count of
  # units between two restarts.
  defp segment(<<0xFF, 0xDB, len::16, data::binary-size(len - 2), rest::binary>>, s),
    do: segment(rest, %{s | quant: quant(data, s.quant)})

  defp segment(<<0xFF, 0xC4, len::16, data::binary-size(len - 2), rest::binary>>, s),
    do: segment(rest, %{s | huffman: huffman(data, s.huffman)})

  defp segment(<<0xFF, 0xC0, _len::16, 8, h::16, w::16, n, data::binary-size(3 * n), rest::binary>>, s) do
    parts = for <<id, across::4, down::4, q <- data>>, do: %{id: id, across: across, down: down, quant: q}
    segment(rest, Map.merge(s, %{width: w, height: h, parts: parts}))
  end

  defp segment(<<0xFF, 0xDD, 4::16, every::16, rest::binary>>, s), do: segment(rest, %{s | restart: every})

  defp segment(<<0xFF, 0xDA, _len::16, n, data::binary-size(2 * n), _::binary-3, scan::binary>>, s) do
    tables = for <<id, dc::4, ac::4 <- data>>, into: %{}, do: {id, {s.huffman[{0, dc}], s.huffman[{1, ac}]}}
    parts = for p <- s.parts, do: Map.put(p, :tables, tables[p.id])
    image(%{s | parts: parts}, scan)
  end

  defp segment(<<0xFF, _, len::16, _::binary-size(len - 2), rest::binary>>, s), do: segment(rest, s)

  # The step of the first number of a block, for each table.
  defp quant(<<0::4, id::4, first, _::binary-63, rest::binary>>, acc), do: quant(rest, Map.put(acc, id, first))
  defp quant(<<>>, acc), do: acc

  # The codes of a table: a map of `{bits, code}` to the symbol. The codes
  # of one length follow each other; the next length starts at two times
  # the next code.
  defp huffman(<<class::4, id::4, counts::binary-16, rest::binary>>, acc) do
    total = counts |> :binary.bin_to_list() |> Enum.sum()
    <<symbols::binary-size(^total), rest::binary>> = rest

    {codes, _} =
      for {count, bits} <- Enum.with_index(:binary.bin_to_list(counts), 1), reduce: {[], {0, 0}} do
        {codes, {code, at}} ->
          new = for k <- 0..(count - 1)//1, do: {{bits, code + k}, :binary.at(symbols, at + k)}
          {new ++ codes, {(code + count) <<< 1, at + count}}
      end

    huffman(rest, Map.put(acc, {class, id}, Map.new(codes)))
  end

  defp huffman(<<>>, acc), do: acc

  # The units of the scan, left to right and top to bottom: a unit has
  # `across` by `down` blocks of each component.
  defp image(%{parts: parts} = s, scan) do
    {most_x, most_y} = {parts |> Enum.map(& &1.across) |> Enum.max(), parts |> Enum.map(& &1.down) |> Enum.max()}
    columns = ceil(s.width / (8 * most_x))
    units = columns * ceil(s.height / (8 * most_y))
    lasts = List.duplicate(0, length(parts))
    # (Between two restarts the bits start at a new byte, and each component starts at 0.)
    every = if s.restart == 0, do: units, else: s.restart

    {means, _, _} =
      Enum.reduce(0..(units - 1), {%{}, bits(scan), lasts}, fn unit, {means, bits, last} ->
        {bits, last} = if unit > 0 and rem(unit, every) == 0, do: {next(bits), lasts}, else: {bits, last}

        {last, {means, bits}} =
          parts
          |> Enum.zip(last)
          |> Enum.with_index()
          |> Enum.map_reduce({means, bits}, fn {{part, last}, c}, acc ->
            for y <- 0..(part.down - 1), x <- 0..(part.across - 1), reduce: {last, acc} do
              {last, {means, bits}} ->
                {move, bits} = block(bits, part.tables)
                at = {c, rem(unit, columns) * part.across + x, div(unit, columns) * part.down + y}
                {last + move, {Map.put(means, at, (last + move) * s.quant[part.quant] / 8 + 128), bits}}
            end
          end)

        {means, bits, last}
      end)

    {w, h} = {ceil(s.width / 8), ceil(s.height / 8)}

    rows =
      for y <- 0..(h - 1) do
        for x <- 0..(w - 1), into: <<>> do
          parts
          |> Enum.with_index(fn p, c -> means[{c, div(x * p.across, most_x), div(y * p.down, most_y)}] end)
          |> rgb()
        end
      end

    {w, h, 3, List.to_tuple(rows)}
  end

  # The parts of the scan between two restarts, with no byte of filling
  # after a byte 0xFF.
  defp bits(scan) do
    [first | rest] =
      Regex.split(~r/\xFF[\xD0-\xD7]/, scan) |> Enum.map(&:binary.replace(&1, <<0xFF, 0>>, <<0xFF>>, [:global]))

    {first, rest}
  end

  defp next({_, [first | rest]}), do: {first, rest}

  # A block: the move of its mean, and the bits after it.
  defp block({bits, rest}, {dc, ac}) do
    {size, bits} = symbol(bits, dc, 0, 0)
    {move, bits} = value(bits, size)
    {move, {skip(bits, ac, 1), rest}}
  end

  defp symbol(<<bit::1, rest::bitstring>>, codes, count, code) do
    {count, code} = {count + 1, code <<< 1 ||| bit}

    case codes do
      %{{^count, ^code} => symbol} -> {symbol, rest}
      _ -> symbol(rest, codes, count, code)
    end
  end

  # A value of `size` bits: with a first bit 0 it is negative.
  defp value(bits, 0), do: {0, bits}

  defp value(bits, size) do
    <<v::size(^size), rest::bitstring>> = bits
    {if(v < 1 <<< (size - 1), do: v - (1 <<< size) + 1, else: v), rest}
  end

  # Over the other 63 numbers of a block: a symbol is a run of zeros and
  # the size of the number after them; 0 ends the block.
  defp skip(bits, _ac, k) when k > 63, do: bits

  defp skip(bits, ac, k) do
    case symbol(bits, ac, 0, 0) do
      {0, rest} ->
        rest

      {symbol, rest} ->
        size = symbol &&& 15
        <<_::size(^size), rest::bitstring>> = rest
        skip(rest, ac, k + (symbol >>> 4) + 1)
    end
  end

  defp rgb([y]), do: rgb([y, 128, 128])

  defp rgb([y, cb, cr]) do
    {cb, cr} = {cb - 128, cr - 128}
    <<byte(y + 1.402 * cr), byte(y - 0.344136 * cb - 0.714136 * cr), byte(y + 1.772 * cb)>>
  end

  defp byte(v), do: v |> round() |> max(0) |> min(255)
end
