defmodule World.Compress do
  @moduledoc """
  A GLB of World in fewer bytes (plan 0023, R5): the key `"compress":
  "meshopt"` of an order or a set (`World.Orders`).

  `glb/1` takes a GLB and gives a GLB with the same nodes, meshes, clips
  and images, and two extensions of glTF: `EXT_meshopt_compression` (the
  streams of `World.Meshopt`) and `KHR_mesh_quantization` (the normals in
  numbers of 16 bits). An app must know the two.

  - **The points** stay floats, at the steps of a grid: the largest power
    of 2 that is 1/16384 of the longest side of the meshes of the file
    or less, and 1/1024 m at the most. Two points at one place in two
    meshes stay at one place. The error is half of a step: 0.03 mm for a
    person, 0.1 mm for a car. The moves of the shapes have steps of 1/16384 m or less.
  - **The normals and the tangents** have 10 bits for each of two numbers
    (the octahedron): the error is less than 0.3 degrees.
  - **The UVs** are floats at steps of 1/8192, the length of the fur at
    steps of 1/16384 m.
  - **The colors** of the points have 16 bits, the weights and the indices
    of the bones 8 bits (16 for more than 256 bones). The four weights of
    a point have the sum 1.
  - **The clips.** A turn has 14 bits for each of three numbers, a place
    steps of 1/16384 m, a time steps of 1/8192 s.
  - The triangles keep their order; a triangle can start at another of its
    corners.

  A list that is not smaller this way (the one key of a bone that does not
  move) stays as it is.
  """
  import Bitwise
  alias World.Meshopt

  @names ["EXT_meshopt_compression", "KHR_mesh_quantization"]
  @bits 10
  @turn_bits 14

  @doc "The GLB with its meshes and its clips compressed."
  def glb(<<"glTF", 2::little-32, _::32, size::little-32, "JSON", json::binary-size(size), rest::binary>>) do
    json = JSON.decode!(json)

    case rest do
      <<n::little-32, "BIN", 0, bin::binary-size(n)>> -> json |> compress(bin) |> join()
      <<>> -> json |> compress(<<>>) |> join()
    end
  end

  defp compress(json, bin) do
    {views, accessors} = {Map.get(json, "bufferViews", []), Map.get(json, "accessors", [])}
    grid = grid(json)
    uses = uses(json)
    # The accessor of each view, with what the list in it is.
    owners =
      for {acc, i} <- Enum.with_index(accessors), use = Map.get(uses, i), {view, part} <- parts(acc), into: %{} do
        {view, {part, i, use}}
      end

    data = fn view -> binary_part(bin, Map.get(view, "byteOffset", 0), view["byteLength"]) end
    list = fn i -> data.(Enum.at(views, Enum.at(accessors, i)["bufferView"])) end
    state = %{bin: [], size: 0, wide: 0, accessors: Map.new(Enum.with_index(accessors, &{&2, &1}))}

    {views, s} =
      views
      |> Enum.with_index()
      |> Enum.map_reduce(state, fn {view, v}, s ->
        data = data.(view)

        with {part, i, {use, weights}} <- owners[v],
             # (The bones of a point need its weights.)
             more = if(weights, do: list.(weights), else: grid),
             %{} = new <- stream(part, use, s.accessors[i], data, more) do
          put(view, data, new, i, s)
        else
          _ -> copy(view, data, s)
        end
      end)

    if s.wide == 0 do
      {json, bin}
    else
      bin = IO.iodata_to_binary(Enum.reverse(s.bin))
      wide = %{"byteLength" => s.wide, "extensions" => %{hd(@names) => %{"fallback" => true}}}

      json =
        json
        |> Map.merge(%{
          "bufferViews" => views,
          "accessors" => for(i <- 0..(map_size(s.accessors) - 1), do: s.accessors[i]),
          "buffers" => [%{"byteLength" => byte_size(bin)}, wide]
        })
        |> Map.update("extensionsUsed", @names, &Enum.sort(&1 ++ @names))
        |> Map.update("extensionsRequired", @names, &Enum.sort(&1 ++ @names))

      {json, bin}
    end
  end

  # The views of an accessor: its list, or the two lists of the points that a shape moves.
  defp parts(%{"sparse" => %{"indices" => i, "values" => v}}),
    do: [{i["bufferView"], :places}, {v["bufferView"], :moves}]

  defp parts(%{"bufferView" => view}), do: [{view, :all}]
  defp parts(_accessor), do: []

  # What each accessor is: its name, and for the bones of the points the accessor of their weights.
  defp uses(json) do
    meshes =
      for m <- Map.get(json, "meshes", []), p <- m["primitives"] do
        attributes =
          for {name, i} <- p["attributes"], do: {i, {name, if(name == "JOINTS_0", do: p["attributes"]["WEIGHTS_0"])}}

        shapes = for t <- Map.get(p, "targets", []), {name, i} <- t, do: {i, {"MOVE_" <> name, nil}}
        [{p["indices"], {"INDICES", nil}} | attributes ++ shapes]
      end

    clips =
      for a <- Map.get(json, "animations", []), %{"sampler" => k, "target" => target} <- a["channels"] do
        s = Enum.at(a["samplers"], k)
        [{s["input"], {"TIME", nil}}, {s["output"], {target["path"], nil}}]
      end

    copies =
      for n <- json["nodes"], %{"attributes" => list} <- [get_in(n, ["extensions", "EXT_mesh_gpu_instancing"])] do
        for {name, i} <- list, name in ~w(TRANSLATION ROTATION), do: {i, {String.downcase(name), nil}}
      end

    [meshes, clips, copies] |> List.flatten() |> Map.new()
  end

  # The power of 2 of the steps of the points.
  defp grid(json) do
    sides =
      for m <- Map.get(json, "meshes", []), p <- m["primitives"] do
        acc = Enum.at(json["accessors"], p["attributes"]["POSITION"])
        Enum.zip_with(acc["max"], acc["min"], &(&1 - &2)) |> Enum.max()
      end

    longest = Enum.max([1.0e-3 | sides])
    min(floor(:math.log2(longest)) - 14, -10)
  end

  # --- The lists --------------------------------------------------------------------

  # The stream of a list: its data (`raw`) with its mode, its filter and the bytes of an element, and the
  # new keys of its accessor. Nil for a list that stays.
  defp stream(:places, _use, _acc, data, _grid) do
    numbers = for <<x::little-32 <- data>>, do: x
    %{mode: "INDICES", stream: Meshopt.sequence(numbers), stride: 4, count: length(numbers), keys: %{}}
  end

  defp stream(:moves, use, acc, data, grid) do
    new = floats(tuples(data, 3), if(use == "MOVE_POSITION", do: min(grid, -14), else: -10), %{})
    # (The points that the shape does not move are at 0.)
    if Map.has_key?(acc, "min"), do: %{new | keys: bounds([{0.0, 0.0, 0.0} | new.rounded])}, else: new
  end

  defp stream(:all, "INDICES", acc, data, _grid) do
    {size, numbers} =
      case acc["componentType"] do
        5123 -> {2, for(<<x::little-16 <- data>>, do: x)}
        5125 -> {4, for(<<x::little-32 <- data>>, do: x)}
      end

    %{mode: "TRIANGLES", stream: Meshopt.triangles(numbers), stride: size, count: length(numbers), keys: %{}}
  end

  defp stream(:all, "POSITION", _acc, data, grid) do
    %{keys: keys} = new = floats(tuples(data, 3), grid, %{})
    %{new | keys: Map.merge(keys, bounds(new.rounded))}
  end

  defp stream(:all, use, acc, data, _grid) when use in ["NORMAL", "TANGENT"] do
    raw = data |> tuples(width(acc)) |> Meshopt.octahedral(@bits)
    numbers(raw, 8, "OCTAHEDRAL", %{"componentType" => 5122, "normalized" => true})
  end

  defp stream(:all, "TEXCOORD_" <> _, _acc, data, _grid), do: floats(tuples(data, 2), -13, %{})

  defp stream(:all, "COLOR_0", acc, data, _grid) do
    raw =
      for t <- tuples(data, width(acc)), into: <<>> do
        {r, g, b, a} = if tuple_size(t) == 4, do: t, else: Tuple.insert_at(t, 3, 0.0)
        <<short(r)::little-16, short(g)::little-16, short(b)::little-16, short(a)::little-16>>
      end

    numbers(raw, 8, "NONE", %{"componentType" => 5123, "normalized" => true})
  end

  defp stream(:all, "WEIGHTS_0", _acc, data, _grid) do
    raw = for t <- tuples(data, 4), into: <<>>, do: t |> weights() |> :binary.list_to_bin()
    raw |> numbers(4, "NONE", %{"componentType" => 5121, "normalized" => true}) |> Map.put(:always, true)
  end

  # (A bone whose weight is 0 in 8 bits is the bone 0, as glTF asks.)
  defp stream(:all, "JOINTS_0", _acc, data, weights) do
    points = for <<a::little-16, b::little-16, c::little-16, d::little-16 <- data>>, do: [a, b, c, d]

    bones =
      Enum.zip_with(points, tuples(weights, 4), fn bones, w ->
        Enum.zip_with(bones, weights(w), &if(&2 == 0, do: 0, else: &1))
      end)

    {size, type} = if Enum.max(Enum.map(bones, &Enum.max/1)) < 256, do: {8, 5121}, else: {16, 5123}
    raw = for list <- bones, b <- list, into: <<>>, do: <<b::little-size(size)>>
    raw |> numbers(div(size, 2), "NONE", %{"componentType" => type}) |> Map.put(:always, true)
  end

  defp stream(:all, use, _acc, data, _grid) when use in ["_FINISH", "_LIGHT"], do: numbers(data, 4, "NONE", %{})
  defp stream(:all, "_FUR", _acc, data, _grid), do: floats(tuples(data, 1), -14, %{})
  defp stream(:all, "_FUR_DIR", _acc, data, _grid), do: floats(tuples(data, 3), -8, %{})

  defp stream(:all, "TIME", _acc, data, _grid) do
    new = floats(tuples(data, 1), -13, %{})
    %{new | keys: bounds(new.rounded)}
  end

  defp stream(:all, "translation", _acc, data, _grid), do: floats(tuples(data, 3), -14, %{})
  defp stream(:all, "weights", _acc, data, _grid), do: floats(tuples(data, 1), -10, %{})

  defp stream(:all, "rotation", _acc, data, _grid) do
    raw = data |> tuples(4) |> Meshopt.quaternion(@turn_bits)
    numbers(raw, 8, "QUATERNION", %{"componentType" => 5122, "normalized" => true})
  end

  # (An attribute that this module does not know stays.)
  defp stream(:all, _use, _acc, _data, _grid), do: nil

  defp floats(tuples, power, keys) do
    {raw, rounded} = Meshopt.exponential(tuples, power)
    raw |> numbers(4 * tuple_size(hd(tuples)), "EXPONENTIAL", keys) |> Map.put(:rounded, rounded)
  end

  defp numbers(raw, stride, filter, keys) do
    %{
      mode: "ATTRIBUTES",
      filter: filter,
      stream: Meshopt.attributes(raw, stride),
      stride: stride,
      count: div(byte_size(raw), stride),
      keys: keys
    }
  end

  defp width(acc), do: %{"SCALAR" => 1, "VEC2" => 2, "VEC3" => 3, "VEC4" => 4}[acc["type"]]

  defp tuples(data, 1), do: for(<<x::little-float-32 <- data>>, do: {x})
  defp tuples(data, 2), do: for(<<x::little-float-32, y::little-float-32 <- data>>, do: {x, y})

  defp tuples(data, 3),
    do: for(<<x::little-float-32, y::little-float-32, z::little-float-32 <- data>>, do: {x, y, z})

  defp tuples(data, 4) do
    for <<x::little-float-32, y::little-float-32, z::little-float-32, w::little-float-32 <- data>>, do: {x, y, z, w}
  end

  defp short(x), do: round(min(max(x, 0.0), 1.0) * 65_535)

  # Four weights in bytes with the sum 255: the largest takes the rest.
  defp weights(four) do
    bytes = for w <- Tuple.to_list(four), do: round(w * 255)
    most = Enum.find_index(bytes, &(&1 == Enum.max(bytes)))
    List.update_at(bytes, most, &(&1 + 255 - Enum.sum(bytes)))
  end

  defp bounds(tuples) do
    columns = tuples |> Enum.map(&Tuple.to_list/1) |> Enum.zip_with(& &1)
    %{"min" => Enum.map(columns, &Enum.min/1), "max" => Enum.map(columns, &Enum.max/1)}
  end

  # --- The buffers ------------------------------------------------------------------

  # A view with its stream in the buffer of the file. Its `buffer` is the
  # one of an app that has undone the streams: it is not in the file.
  defp put(view, data, new, i, s) do
    wide = new.stride * new.count

    # (The keys of a view take about 100 bytes of the file, in gzip less.)
    if byte_size(new.stream) + 64 >= byte_size(data) and not Map.has_key?(new, :always) do
      copy(view, data, s)
    else
      extension =
        %{
          "buffer" => 0,
          "byteOffset" => s.size,
          "byteLength" => byte_size(new.stream),
          "byteStride" => new.stride,
          "count" => new.count,
          "mode" => new.mode
        }
        |> Map.merge(if(new[:filter] in [nil, "NONE"], do: %{}, else: %{"filter" => new.filter}))

      out =
        %{"buffer" => 1, "byteOffset" => s.wide, "byteLength" => wide, "extensions" => %{hd(@names) => extension}}
        |> Map.merge(Map.take(view, ["target"]))
        |> Map.merge(if(view["target"] == 34_962, do: %{"byteStride" => new.stride}, else: %{}))

      s = add(s, new.stream)
      {out, %{s | wide: pad(s.wide + wide), accessors: Map.update!(s.accessors, i, &Map.merge(&1, new.keys))}}
    end
  end

  defp copy(view, data, s), do: {Map.merge(view, %{"buffer" => 0, "byteOffset" => s.size}), add(s, data)}

  defp add(s, data) do
    size = byte_size(data)
    %{s | bin: [:binary.copy(<<0>>, pad(size) - size), data | s.bin], size: s.size + pad(size)}
  end

  defp pad(n), do: n + 3 &&& bnot(3)

  defp join({json, bin}) do
    json = JSON.encode!(json)
    json = json <> :binary.copy(" ", pad(byte_size(json)) - byte_size(json))
    chunk = if bin == <<>>, do: <<>>, else: <<byte_size(bin)::little-32, "BIN", 0, bin::binary>>

    <<"glTF", 2::little-32, 20 + byte_size(json) + byte_size(chunk)::little-32, byte_size(json)::little-32, "JSON",
      json::binary, chunk::binary>>
  end
end
