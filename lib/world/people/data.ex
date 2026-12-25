defmodule World.People.Data do
  @moduledoc """
  The data of MakeHuman (CC0) in `priv/makehuman`: the base mesh, the
  targets of the body, the skeleton "game_engine" with its weights, and
  the assets (skins, eyes, eyebrows, eyelashes, hair, clothes, low-poly
  bodies). `scripts/makehuman.py` makes the folder.

  The units of MakeHuman are decimeters, with +Y up and the front to +Z.
  Each function reads its file once (`World.People.Files`: from the
  folder, or at the edge from the static files of the site), then keeps
  the data in `:persistent_term`: the meshes and the fits packed
  (`World.People.Mesh`, `World.People.Fit`), because the edge has 60 MB for
  all of the VM (plan 0024).
  """

  alias World.People.{Files, Fit, Mesh}

  @doc "The folder of the data (in `priv/`; the release of the edge has none, `World.People.Files`)."
  def dir, do: Path.join(:code.priv_dir(:world), "makehuman")

  @doc "The base mesh (`World.People.Mesh`), with its groups: the body, the helpers and the joints."
  def base, do: cached(:base, fn -> parse_obj(read_gz("base.obj.gz")) end)

  @doc "The skeleton: a map of each bone to its head, tail, parent and roll."
  def rig, do: cached(:rig, fn -> JSON.decode!(read_gz("rig.json.gz")) end)

  @doc """
  The weights: a map of each bone to a list of `[point, weight]`. Each call
  reads the file: a user keeps only what it makes from them
  (`World.People.Weights`), and as terms they are 1.3 MB at the edge.
  """
  def weights, do: read_gz("weights.json.gz") |> JSON.decode!() |> Map.fetch!("weights")

  @doc """
  The names of the targets of the body (of an adult, of a child and of a
  baby), with the place of each one in `targets.pack`
  (`pack_targets/1`): a map of the name to `{offset, length}`.
  """
  def targets do
    cached(:targets, fn ->
      pack = Path.join(dir(), "targets.pack")
      [<<"XTP1", count::little-32, size::little-32>>] = Files.pread!(pack, [{0, 12}])
      [index] = Files.pread!(pack, [{12, size}])

      {entries, <<>>} =
        Enum.map_reduce(1..count//1, index, fn _,
                                               <<len::little-16, name::binary-size(len), at::little-32, n::little-32,
                                                 rest::binary>> ->
          {{:binary.copy(name), {at, n}}, rest}
        end)

      Map.new(entries)
    end)
  end

  @doc """
  The pack of the targets of a table (`parse_targets/1`): an index of the
  names, then each target compressed alone, so that a person reads only
  its targets (`load_targets/1`). `scripts/targets.exs` writes it.
  """
  def pack_targets(table) do
    names = table |> Map.keys() |> Enum.sort()
    blocks = for name <- names, {idx, dx, dy, dz} = table[name], do: :zlib.compress([idx, dx, dy, dz])
    entry = fn name, at, n -> <<byte_size(name)::little-16, name::binary, at::little-32, n::little-32>> end
    size = names |> Enum.map(&(byte_size(&1) + 10)) |> Enum.sum()

    {index, _} =
      Enum.zip(names, blocks)
      |> Enum.map_reduce(12 + size, fn {name, b}, at -> {entry.(name, at, byte_size(b)), at + byte_size(b)} end)

    IO.iodata_to_binary([<<"XTP1", length(names)::little-32, size::little-32>>, index, blocks])
  end

  @doc """
  Reads the targets of these names that the cache does not have, with one
  open of `targets.pack`, and keeps each one packed (`target/1` decodes
  it at each call). A decoded target is about 1.7 MB of terms and a
  packed one about 107 kB: a group of different people uses some tens of
  targets, and the edge has 128 MB.
  """
  def load_targets(names) do
    missing = for name <- Enum.uniq(names), :persistent_term.get({__MODULE__, {:target, name}}, nil) == nil, do: name

    if missing != [] do
      index = targets()
      blocks = Files.pread!(Path.join(dir(), "targets.pack"), for(name <- missing, do: Map.fetch!(index, name)))

      for {name, block} <- Enum.zip(missing, blocks) do
        data = :zlib.uncompress(block)
        size = div(byte_size(data), 4)
        <<idx::binary-size(^size), dx::binary-size(^size), dy::binary-size(^size), dz::binary-size(^size)>> = data
        :persistent_term.put({__MODULE__, {:target, name}}, {idx, dx, dy, dz})
      end
    end

    :ok
  end

  # The sliders, read when the module compiles (a literal of the module:
  # no read of the file at run time). A new sliders.json compiles the
  # module again.
  @sliders_file Path.expand("../../../priv/makehuman/sliders.json", __DIR__)
  @external_resource @sliders_file
  @sliders (for {group, entry} <- JSON.decode!(File.read!(@sliders_file)), c <- entry["categories"], into: %{} do
              case c["opposites"] do
                nil ->
                  {c["name"], %{group: group, decr: [], incr: Enum.map(c["targets"], &"#{group}/#{&1}")}}

                o ->
                  side = fn sign ->
                    ~w(left right unsided)
                    |> Enum.map(&o["#{sign}-#{&1}"])
                    |> Enum.reject(&(&1 == ""))
                    |> Enum.map(&"#{group}/#{&1}")
                  end

                  {c["name"], %{group: group, decr: side.("negative"), incr: side.("positive")}}
              end
            end)

  @doc """
  The sliders of MakeHuman (`sliders.json`, the file `targets/target.json`
  of MPFB): a map of the name of a slider to its group and to the targets
  at -1 (`decr`) and at 1 (`incr`), both sides for a slider of the left and
  the right. A slider with one target (the shapes of the head) has it at 1,
  and nothing at -1.

      iex> World.People.Data.sliders()["measure-waist-circ-decr-incr"]
      %{group: "torso", decr: ["torso/measure-waist-circ-decr"], incr: ["torso/measure-waist-circ-incr"]}
      iex> World.People.Data.sliders()["lowerarm-fat-decr-incr"].incr
      ["arms/l-lowerarm-fat-incr", "arms/r-lowerarm-fat-incr"]
      iex> World.People.Data.sliders()["head-oval"]
      %{group: "head", decr: [], incr: ["head/head-oval"]}
  """
  def sliders, do: @sliders

  @doc "The units of the expressions of the mouth (`expressions.bin.gz`), as `targets/0`."
  def expressions, do: cached(:expressions, fn -> parse_targets(read_gz("expressions.bin.gz")) end)

  # The list of the assets, read when the module compiles: the macros
  # `asset!/2` and `names!/2` check the names in the code with it.
  @assets_file Path.expand("../../../priv/makehuman/assets.json", __DIR__)
  @external_resource @assets_file
  @assets @assets_file |> File.read!() |> JSON.decode!()

  @doc "The list of the assets (`assets.json`), and the garments of World (`World.Sewing`)."
  def assets, do: cached(:assets, fn -> Map.update!(@assets, "clothes", &Map.merge(&1, World.Sewing.entries())) end)

  @doc """
  True when an asset of the kind has the name: an asset of `assets.json`,
  or a garment of World (`World.Sewing`).

      iex> World.People.Data.known?("clothes", "shoes01")
      true
      iex> World.People.Data.known?("clothes", "world_rain_shell")
      true
      iex> World.People.Data.known?("hair", "mohawk")
      false
  """
  def known?(kind, name),
    do: Map.has_key?(Map.get(@assets, kind, %{}), name) or (kind == "clothes" and name in World.Sewing.names())

  @doc """
  `asset/2` for a kind and a name in the code: a name that no asset has
  stops the compile.
  """
  defmacro asset!(kind, name) when is_binary(kind) and is_binary(name) do
    check!(kind, [name])
    quote do: World.People.Data.asset(unquote(kind), unquote(name))
  end

  @doc """
  A name of an asset of a kind in the code, as it is: a name that no asset
  has stops the compile.
  """
  defmacro name!(kind, name) when is_binary(kind) and is_binary(name) do
    check!(kind, [name])
    name
  end

  @doc """
  A list of names of assets of a kind in the code, as it is: a name that no
  asset has stops the compile.
  """
  defmacro names!(kind, names) when is_binary(kind) and is_list(names) do
    check!(kind, names)
    names
  end

  defp check!(kind, names) do
    for name <- names, not known?(kind, name) do
      raise CompileError, description: "no asset #{kind}/#{name} in assets.json"
    end
  end

  @doc """
  An asset by its kind and name: its mesh (`World.People.Mesh`), its fit
  to the body (`World.People.Fit`), the path of its texture (or nil), the
  mean color of the texture, the mean of a gray texture (`gray`, a hair: its color is the factor of
  its material), and if it is transparent. A garment of World
  (`World.Sewing`) also has its layer (1 for the other clothes), the shape
  that it gives to the body (a list of `{target, weight}`) and its drape
  (`%{points: [index], steps: n}`, or nil).
  """
  def asset(kind, name) do
    cached({:asset, kind, name}, fn ->
      entry = get_in(assets(), [kind, name]) || raise ArgumentError, "no asset #{kind}/#{name}"
      folder = Path.join(dir(), kind)

      %{
        name: name,
        mesh: if(entry["obj"], do: parse_obj(read_gz(Path.join(kind, entry["obj"])))),
        fit: if(entry["fit"], do: parse_fit(read_gz(Path.join(kind, entry["fit"])))),
        texture: if(entry["texture"], do: Path.join(folder, entry["texture"])),
        color: Map.get(entry, "color", [128, 128, 128]),
        gray: entry["gray"],
        transparent: Map.get(entry, "transparent", false),
        layer: Map.get(entry, "layer", 1),
        shape: for([t, w] <- Map.get(entry, "shape", []), do: {t, w}),
        drape:
          with(
            %{"file" => file, "steps" => n} <- entry["drape"],
            do: %{points: JSON.decode!(Files.read!(Path.join(folder, file))), steps: n}
          )
      }
    end)
  end

  @doc """
  The swatch of the texture of an item of clothes of MakeHuman
  (`scripts/swatches.py`: `NAME.swatch.png`, 64 by 64 texels), as
  `World.PNG.decode/1` gives it, or nil (a garment of World has none).
  """
  def swatch(name) do
    cached({:swatch, name}, fn ->
      path = Path.join([dir(), "clothes", name <> ".swatch.png"])
      if Files.exists?(path), do: World.PNG.decode(Files.read!(path))
    end)
  end

  @doc """
  The path of the light map of the texture of an item of clothes of
  MakeHuman (`scripts/lights.py`: `NAME.light.png`, gray, its median 235),
  or nil (a garment of World has none). At near an item with a color in
  its order has it in place of its texture (plan 0022, D5).
  """
  def light(name) do
    cached({:light_map, name}, fn ->
      path = Path.join([dir(), "clothes", name <> ".light.png"])
      if Files.exists?(path), do: path
    end)
  end

  @doc """
  The point of the body under each point of the helpers "tights" and
  "skirt" of the base mesh: the nearest point of the group "body" at
  rest. A cloth that fits only to a helper (`elvs_hooded_sweat_jacket1`)
  covers these points of the body. A map of a helper point to a point of
  the body.

      iex> map = World.People.Data.body_points()
      iex> {map_size(map), Enum.all?(map, fn {h, b} -> h >= 15328 and b < 13380 end)}
      {3394, true}
  """
  def body_points do
    cached(:body_points, fn ->
      mesh = base()
      points = mesh |> Mesh.points() |> List.to_tuple()
      body = mesh |> Mesh.reduce("body", [], &[&1 | &2]) |> Enum.reverse() |> Enum.uniq()
      cell = fn {x, y, z} -> {floor(x / 0.5), floor(y / 0.5), floor(z / 0.5)} end
      grid = Enum.group_by(body, &cell.(elem(points, &1)))

      helpers =
        for g <- ["helper-tights", "helper-skirt"], f <- Mesh.faces(mesh, g), {v, _} <- f, uniq: true, do: v

      Map.new(helpers, fn h -> {h, nearest(points, grid, cell.(elem(points, h)), elem(points, h), 1)} end)
    end)
  end

  # The nearest point of the grid to `p`: the cells within `r` of its
  # cell, else a larger `r`.
  defp nearest(points, grid, {i, j, k}, p, r) do
    near = for a <- -r..r, b <- -r..r, c <- -r..r, v <- Map.get(grid, {i + a, j + b, k + c}, []), do: v

    case near do
      [] -> nearest(points, grid, {i, j, k}, p, r + 1)
      _ -> Enum.min_by(near, &World.Vec.len(World.Vec.sub(elem(points, &1), p)))
    end
  end

  @doc """
  The points of the breasts in the base mesh: the points of the body
  (not of a helper) that the target of the largest cup of MakeHuman
  moves (more than 0.05 dm).
  """
  def breast_points do
    cached(:breast_points, fn ->
      "breast/female-young-averagemuscle-averageweight-maxcup-averagefirmness"
      |> target()
      |> Enum.filter(fn {v, {x, y, z}} -> v < 13380 and x * x + y * y + z * z > 0.0025 end)
      |> Enum.map(&elem(&1, 0))
      |> Enum.sort()
    end)
  end

  @absent {__MODULE__, :absent}

  @doc """
  Drop the data of the items (the clothes, the hair, the eyes and what the
  build made from them) and of the targets: the next person that needs one
  reads it again. The data that each person needs (the base mesh, the
  skeleton, the weights of the skin) stays: its key is an atom, and the key
  of an item is a tuple.

  The data of six persons in different clothes takes 14 MB, and the edge
  has 60 MB for all of the VM: with no end to it, the fourth person had no
  room (plan 0024). `World.Guard` calls this before a build when the VM uses
  much of its limit. A build that has an item at that time keeps it.
  """
  def forget do
    for {{__MODULE__, key} = k, _} <- :persistent_term.get(), is_tuple(key), do: :persistent_term.erase(k)
    :ok
  end

  @doc """
  A value made once and kept (`World.Sewing` keeps its cut with it), until
  `forget/0` when its key is a tuple.

  A parse makes much garbage. A short process parses and puts the
  value in `:persistent_term`: its heap goes at its end, and the caller
  gets the value with no copy. An error in the parse is raised again in
  the caller.
  """
  def cached(key, fun) do
    k = {__MODULE__, key}

    # (A value can be nil: an item with no swatch.)
    case :persistent_term.get(k, @absent) do
      @absent ->
        {pid, ref} =
          spawn_monitor(fn ->
            try do
              :persistent_term.put(k, fun.())
            catch
              kind, reason -> exit({:raise, kind, reason, __STACKTRACE__})
            end
          end)

        # (The garbage of this process goes before the wait: four values, each made from the next one, kept 9 MB
        # each, and the edge has 60 MB for all of the VM. Plan 0023, M7.)
        :erlang.garbage_collect()

        receive do
          # (It looks again: `forget/0` can run before this line.)
          {:DOWN, ^ref, :process, ^pid, :normal} -> cached(key, fun)
          {:DOWN, ^ref, :process, ^pid, {:raise, kind, reason, stack}} -> :erlang.raise(kind, reason, stack)
        end

      value ->
        value
    end
  end

  defp read_gz(path), do: :zlib.gunzip(Files.read!(Path.join(dir(), path)))

  @doc """
  Parse the text of an OBJ file: a `World.People.Mesh` with its points, its UVs
  and its faces by group. It goes line by line into the packed form, with no
  list of the lines: the base mesh has 60,000 of them.
  """
  def parse_obj(text) do
    {ps, uvs, groups, _} =
      lines(text, {"", "", %{}, "default"}, fn line, {ps, uvs, groups, g} = acc ->
        case String.split(line) do
          ["v", x, y, z | _] ->
            {<<ps::binary, num(x)::float-little, num(y)::float-little, num(z)::float-little>>, uvs, groups, g}

          ["vt", u, v | _] ->
            {ps, <<uvs::binary, num(u)::float-little, num(v)::float-little>>, groups, g}

          ["g", name | _] ->
            {ps, uvs, groups, name}

          ["f" | corners] ->
            face = Mesh.pack(face(corners))
            {ps, uvs, Map.update(groups, g, face, &<<&1::binary, face::binary>>), g}

          _ ->
            acc
        end
      end)

    # (A binary that grows has free space at its end, and a name is a part of the text: the copies have none.)
    %Mesh{
      points: :binary.copy(ps),
      uvs: :binary.copy(uvs),
      groups: Map.new(groups, fn {name, faces} -> {:binary.copy(name), :binary.copy(faces)} end)
    }
  end

  # The value of `fun.(line, acc)` for each line of a text, one after the other.
  defp lines(text, acc, fun) do
    case :binary.split(text, "\n") do
      [line, rest] -> lines(rest, fun.(line, acc), fun)
      [line] -> fun.(line, acc)
    end
  end

  defp face(corners) do
    for c <- corners do
      case String.split(c, "/") do
        [v, t | _] when t != "" -> {String.to_integer(v) - 1, String.to_integer(t) - 1}
        [v | _] -> {String.to_integer(v) - 1, nil}
      end
    end
  end

  defp num(s) do
    case Float.parse(s) do
      {f, _} -> f
      :error -> 0.0
    end
  end

  @doc """
  Parse a fit file (`.mhclo` or `.proxy`): a `World.People.Fit` with the three
  scales, a reference for each point of the asset, and the points of the
  body that the asset hides.
  """
  def parse_fit(text) do
    {fit, _} =
      lines(text, {%{scales: %{}, refs: "", delete: []}, :head}, fn line, {fit, mode} ->
        words = String.split(line)

        cond do
          words == [] or String.starts_with?(line, "#") ->
            {fit, mode}

          hd(words) == "verts" ->
            {fit, :verts}

          hd(words) == "delete_verts" ->
            {fit, :delete}

          mode == :head and hd(words) in ["x_scale", "y_scale", "z_scale"] ->
            {put_scale(fit, words), mode}

          mode == :verts and length(words) == 9 ->
            {put_ref(fit, ref9(words)), mode}

          mode == :verts and length(words) == 1 ->
            {put_ref(fit, {[String.to_integer(hd(words))], [1.0], {0.0, 0.0, 0.0}}), mode}

          mode == :delete ->
            {%{fit | delete: [words | fit.delete]}, mode}

          # A line of words between "verts" and the first reference (as
          # "material") does not end the references.
          true ->
            {fit, if(mode == :verts and fit.refs != "", do: :tail, else: mode)}
        end
      end)

    delete = fit.delete |> Enum.reverse() |> List.flatten() |> ranges() |> Enum.uniq() |> Enum.sort()
    %Fit{scales: fit.scales, refs: :binary.copy(fit.refs), delete: for(v <- delete, into: "", do: <<v::little-16>>)}
  end

  defp put_ref(fit, ref), do: %{fit | refs: fit.refs <> Fit.pack(ref)}

  defp put_scale(fit, [axis, a, b, d]),
    # (The name is a part of the text, which must not stay with the fit.)
    do: put_in(fit, [:scales, :binary.copy(axis)], {String.to_integer(a), String.to_integer(b), num(d)})

  defp ref9(words) do
    [v1, v2, v3 | rest] = words
    [w1, w2, w3, d1, d2, d3] = Enum.map(rest, &num/1)
    {[String.to_integer(v1), String.to_integer(v2), String.to_integer(v3)], [w1, w2, w3], {d1, d2, d3}}
  end

  # "1355 - 1388 1393" is 1355 to 1388, and 1393.
  defp ranges(words), do: ranges(words, [])

  defp ranges([a, "-", b | rest], acc),
    do: ranges(rest, Enum.to_list(String.to_integer(a)..String.to_integer(b)) ++ acc)

  defp ranges([a | rest], acc), do: ranges(rest, [String.to_integer(a) | acc])
  defp ranges([], acc), do: acc

  @doc """
  Parse the binary targets (format XTG2 of `scripts/makehuman.py`): a map
  of each name to its columns, not decoded yet. (`scripts/targets.exs`
  packs those of the body, `pack_targets/1`; the expressions stay in this
  format.)
  """
  def parse_targets(<<"XTG2", count::little-32, rest::binary>>) do
    {targets, <<>>} =
      Enum.map_reduce(1..count//1, rest, fn _, <<len::little-16, name::binary-size(len), n::little-32, rest::binary>> ->
        size = 2 * n

        <<idx::binary-size(^size), dx::binary-size(^size), dy::binary-size(^size), dz::binary-size(^size),
          rest::binary>> = rest

        {{name, {idx, dx, dy, dz}}, rest}
      end)

    Map.new(targets)
  end

  @doc "A target by its name: a list of `{point, {dx, dy, dz}}`, in decimeters."
  def target(name) do
    decode(packed_target(name))
  end

  defp packed_target(name) do
    load_targets([name])
    # (Nil: `forget/0` ran between the two steps.)
    :persistent_term.get({__MODULE__, {:target, name}}, nil) || packed_target(name)
  end

  @doc """
  The points (a list of the points of the base mesh) with a target at the
  weight `w`. It goes along the points and the packed target at one time: no
  list of the target, which takes more memory than the points.
  """
  def move(points, name, w) do
    {idx, dx, dy, dz} = packed_target(name)
    # (An index is a step from the index before it: the first one from -1 is 1 more.)
    move(points, 1, idx, dx, dy, dz, w)
  end

  defp move(points, _extra, <<>>, <<>>, <<>>, <<>>, _w), do: points

  defp move(points, extra, <<d::little-16, idx::binary>>, dx, dy, dz, w),
    do: skip(points, d + extra - 1, idx, dx, dy, dz, w)

  defp skip(
         [{x, y, z} | points],
         0,
         idx,
         <<a::little-signed-16, dx::binary>>,
         <<b::little-signed-16, dy::binary>>,
         <<c::little-signed-16, dz::binary>>,
         w
       ),
       do: [{x + w * (a * 0.0025), y + w * (b * 0.0025), z + w * (c * 0.0025)} | move(points, 0, idx, dx, dy, dz, w)]

  defp skip([p | points], n, idx, dx, dy, dz, w), do: [p | skip(points, n - 1, idx, dx, dy, dz, w)]

  @doc "A unit of an expression by its name (`units/ORIGIN/mouth-UNIT`), as `target/1`."
  def expression(name), do: decode(Map.fetch!(expressions(), name))

  # The points and the moves of a packed target: the steps of the indices
  # and the moves on each axis, each in 16 bits.
  defp decode({idx, dx, dy, dz}) do
    indices = Enum.scan(for(<<d::little-16 <- idx>>, do: d), &(&1 + &2))
    [xs, ys, zs] = for b <- [dx, dy, dz], do: for(<<v::little-signed-16 <- b>>, do: v * 0.0025)
    Enum.zip_with([indices, xs, ys, zs], fn [i, x, y, z] -> {i, {x, y, z}} end)
  end
end
