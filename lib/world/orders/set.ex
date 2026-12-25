defmodule World.Orders.Set do
  @moduledoc """
  A set of orders: one list gives a set of variants (Vũng Tàu, W19: 30
  tube houses of 4 m, by seed). The game makes a library from the set,
  and picks one variant by the size of its lot.

  A set is a map (from JSON), one of:

  - `"orders"`: a list of orders (`World.Orders`);
  - `"order"` (an order: the base of each variant), `"count"` (1 to
    #{64}), `"seed"` (an integer: the seed of the set) and `"vary"` (an
    option name to a list of its values): each variant `i` has the
    options of the base, a value of each list of `vary` (the set seed
    and `i` pick it), and the option `seed` (when the blueprint has
    one and the base and `vary` do not give it) `seed * 1000 + i`.

  The same set gives the same orders, so the same files.

  Two keys of a set change the images of its files (plan 0020), one its
  draw calls, one its shapes for the physics, and one its size (plan
  0023, R1, R6 and R5):

  - `"atlas"`: true puts the images of the bakes of all the variants
    into one atlas (D12, `World.Atlas`), at each level. The set is then
    in the store (`sets/SET.json`), and each variant has its files with
    the atlas at `/s/SET/I.glb` (and `.mid.glb`, `.far.glb`): the GLB
    has no image of its own, and refers to the images of the set at
    its level (`/s/SET.color.png`, `/s/SET.far.normal.png`, ...) by
    their URLs. A game loads each image one time, and draws the parts
    of all the variants with one material. The files of the order of
    each variant (`/o/HASH...`) stay as they are.
  - `"images"`: `"png"` (the default) or `"ktx2"` (D14, `World.KTX2`):
    the images of the atlas, or with no atlas the images of the files
    of each variant (its order gets `"images": "ktx2"`).
  - `"draws"`: `"each"` (the default) or `"one"`: the order of each
    variant gets `"draws": "one"` (`World.Draws`). With `"atlas"`, all the
    variants have one material: a crowd of 64 persons is one mesh for each
    person and one texture for all.
  - `"collision"`: `"own"` (the default) or `"hulls"`: the order of each
    variant gets `"collision": "hulls"` (`World.Hulls`).
  - `"compress"`: `"none"` (the default) or `"meshopt"`: the order of each
    variant gets `"compress": "meshopt"` (`World.Compress`), and the GLB
    with the atlas is compressed too.
  """
  alias World.{Atlas, GLB, Orders}
  alias World.Orders.{Blueprints, Store}

  @max 64

  @doc "The most variants in a set."
  def max, do: @max

  @doc """
  The full orders of a set: `{:ok, orders}`, or `{:error, errors}` (each
  with its `"path"` in the set and its `"message"`).
  """
  def check(%{"orders" => orders}) when is_list(orders) and orders != [] and length(orders) <= @max do
    orders
    |> Enum.with_index()
    |> Enum.map(fn {o, i} -> {i, Orders.check(o)} end)
    |> collect("orders")
  end

  def check(%{"orders" => _}), do: error("orders", "must be a list of 1 to #{@max} orders")

  def check(%{"order" => base} = set) when is_map(base) do
    count = Map.get(set, "count", 1)
    seed = Map.get(set, "seed", 1)
    vary = Map.get(set, "vary", %{})

    cond do
      not (is_integer(count) and count in 1..@max) ->
        error("count", "must be an integer from 1 to #{@max}")

      not is_integer(seed) ->
        error("seed", "must be an integer")

      not (is_map(vary) and Enum.all?(vary, fn {_, v} -> is_list(v) and v != [] end)) ->
        error("vary", "must map each option to a list of its values")

      true ->
        0..(count - 1) |> Enum.map(&{&1, Orders.check(variant(base, seed, vary, &1))}) |> collect("variants")
    end
  end

  def check(_set), do: error("", "must have \"orders\", or \"order\" with \"count\", \"seed\" and \"vary\"")

  # The order of the variant `i`: the base, a value of each list of
  # `vary`, and a seed of its own.
  defp variant(base, seed, vary, i) do
    options = Map.get(base, "options", %{})

    picked =
      for {key, values} <- Enum.sort(vary), into: %{} do
        <<n::unsigned-32, _::binary>> = :crypto.hash(:sha256, "#{seed}/#{i}/#{key}")
        {key, Enum.at(values, rem(n, length(values)))}
      end

    options = Map.merge(options, picked)

    options =
      if seeded?(base) and not Map.has_key?(options, "seed"),
        do: Map.put(options, "seed", seed * 1000 + i),
        else: options

    Map.put(base, "options", options)
  end

  defp seeded?(%{"blueprint" => name}) do
    case Blueprints.fetch(name) do
      {:ok, b} -> Enum.any?(b.options, &(&1.name == "seed"))
      :error -> false
    end
  end

  defp seeded?(_), do: false

  defp collect(results, prefix) do
    case for {i, {:error, errors}} <- results, e <- errors, do: %{e | "path" => join("#{prefix}.#{i}", e["path"])} do
      [] -> {:ok, for({_, {:ok, full}} <- results, do: full)}
      errors -> {:error, errors}
    end
  end

  defp join(a, ""), do: a
  defp join(a, b), do: a <> "." <> b

  defp error(path, message), do: {:error, [%{"path" => path, "message" => message}]}

  @doc """
  Place each order of a set (`World.Orders.place/2`). Gives `{:ok,
  %{"set", "variants"}}`: the hash of the set (of the hashes of its
  orders, in their order), and for each variant its hash, its full
  order, the URLs of its files, and `lot` (`width` and `depth`, when its
  options have them: a house on a lot), so that the game picks a variant
  by the size of a lot. Else `{:error, errors}`, or `{:error, :store}`.
  """
  def place(set, origin) do
    with {:ok, atlas, images, more} <- look(set),
         {:ok, orders} <- check(set),
         orders = if(images == "ktx2" and not atlas, do: Enum.map(orders, &Map.put(&1, "images", "ktx2")), else: orders),
         orders = Enum.map(orders, &Map.merge(&1, more)),
         {:ok, hash} <- keep(orders, atlas, images) do
      placed = orders |> Enum.with_index() |> Enum.map(fn {o, i} -> {i, Orders.place(o, origin)} end)

      cond do
        Enum.any?(placed, &match?({_, {:error, :store}}, &1)) ->
          {:error, :store}

        Enum.any?(placed, &match?({_, {:error, _}}, &1)) ->
          collect(placed, "variants")

        true ->
          variants =
            for {_, {:ok, p}} <- placed, do: Map.merge(Map.take(p, ["hash", "order", "files"]), lot(p["order"]))

          if atlas,
            do:
              {:ok, %{"set" => hash, "atlas" => true, "images" => images, "variants" => urls(variants, hash, origin)}},
            else: {:ok, %{"set" => hash, "variants" => variants}}
      end
    end
  end

  # The keys `atlas` and `images` of a set, and those that each order gets.
  defp look(set) do
    atlas = Map.get(set, "atlas", false)

    with true <- is_boolean(atlas),
         {:ok, images} <- Orders.images(Map.get(set, "images", "png"), "images"),
         {:ok, draws} <- Orders.draws(Map.get(set, "draws", "each"), "draws"),
         {:ok, collision} <- Orders.collision(Map.get(set, "collision", "own"), "collision"),
         {:ok, compress} <- Orders.compress(Map.get(set, "compress", "none"), "compress") do
      keys = [{"draws", draws, "one"}, {"collision", collision, "hulls"}, {"compress", compress, "meshopt"}]
      {:ok, atlas, images, for({key, value, value} <- keys, into: %{}, do: {key, value})}
    else
      false -> error("atlas", "must be true or false")
      {:error, [{path, message}]} -> error(path, message)
    end
  end

  # The hash of a set (of the hashes of its full orders); a set with an
  # atlas has its keys in it too, and goes into the store.
  defp keep(orders, false, _images), do: {:ok, Orders.hash(%{"set" => Enum.map(orders, &Orders.hash/1)})}

  defp keep(orders, true, images) do
    set = %{"set" => Enum.map(orders, &Orders.hash/1), "atlas" => true, "images" => images}
    hash = Orders.hash(set)
    if Store.put_key(Store.set(hash), Orders.encode(set)) == :ok, do: {:ok, hash}, else: {:error, :store}
  end

  # The URLs of the files of each variant with the atlas of the set.
  defp urls(variants, hash, origin) do
    for {v, i} <- Enum.with_index(variants) do
      Map.put(v, "atlas", %{
        "glb" => "#{origin}/s/#{hash}/#{i}.glb",
        "mid.glb" => "#{origin}/s/#{hash}/#{i}.mid.glb",
        "far.glb" => "#{origin}/s/#{hash}/#{i}.far.glb"
      })
    end
  end

  @doc """
  The hash and the level of a file of a set with an atlas (`/s/NAME`):
  `{:ok, hash, level}` for the GLB of a variant (`SET/I.glb`,
  `SET/I.mid.glb`, `SET/I.far.glb`) or an image of the atlas
  (`SET.color.png`, `SET.far.glow.ktx2`, ...); `{:ok, hash, :photo}` for
  an image out of the atlas (`SET.photo.SHA.EXT`, plan 0022, D3), which
  the files of each level that has it give; else `:error`.
  """
  def name(name) do
    glb = Regex.run(~r"\A([0-9a-f]{32})/\d{1,2}(?:\.(mid|far))?\.glb\z", name)
    image = Regex.run(~r"\A([0-9a-f]{32})(?:\.(mid|far))?\.(?:color|normal|finish|glow)\.(?:png|ktx2)\z", name)
    photo = Regex.run(~r"\A([0-9a-f]{32})\.photo\.[0-9a-f]{64}\.(?:png|jpg|ktx2)\z", name)

    case {glb || image, photo} do
      {nil, [_, hash]} -> {:ok, hash, :photo}
      {[_, hash], _} -> {:ok, hash, "near"}
      {[_, hash, level], _} -> {:ok, hash, level}
      {nil, nil} -> :error
    end
  end

  @doc "The levels whose files can have a photo, in the order to build them (the least work first)."
  def photo_levels, do: ~w(far mid near)

  @doc """
  The files of a set with an atlas at a level (`"near"`, `"mid"` or
  `"far"`): the scene of each variant (`World.Orders.scene/2`), with the
  images of all of them in one atlas (`World.Atlas.scenes/2`). Gives
  `{:ok, files}` (each `{name, bytes}`, with the names of `name/1`),
  `:none` when the store has no such set, `{:error, :store}` when the
  store failed, or `{:error, errors}` (also when the build needs more
  memory than the guard of the memory gives, `World.Guard`).

  The option `at_once`: the variants that are made at one time, by
  default one for each core. The files are the same (plan 0023, R3). A
  variant is made in a process that is linked to this one, as a task of
  `World.Crew`.
  """
  def files(hash, level, opts \\ []) do
    at_once = Keyword.get_lazy(opts, :at_once, &System.schedulers_online/0)

    # (In the guard of the memory: a set of many houses at near can need more than the edge has.)
    case World.Guard.run(fn -> files_now(hash, level, at_once) end) do
      {:ok, result} -> result
      {:error, :memory} -> {:error, World.Guard.errors()}
    end
  end

  defp files_now(hash, level, at_once) do
    suffix = if level == "near", do: "", else: ".#{level}"

    with {:ok, json} <- Store.get_key(Store.set(hash)),
         %{"set" => hashes, "images" => images} = JSON.decode!(json),
         {:ok, made} <- scenes(hashes, level, at_once) do
      {scenes, orders} = Enum.unzip(made)
      # (A GLB of a variant is at /s/SET/I.LEVEL.glb, an image at /s/SET.LEVEL.MAP.EXT.)
      # (A photo, an image out of the atlas, is at /s/SET.photo.SHA.EXT with no level: one file for the
      # levels that have it.)
      name = fn
        {:photo, sha}, ext -> "#{hash}.photo.#{sha}.#{ext}"
        m, ext -> "#{hash}#{suffix}.#{Atlas.names()[m]}.#{ext}"
      end

      {scenes, maps} = Atlas.scenes(World.Draws.alike(scenes), images: images, uri: &("../" <> name.(&1, &2)))

      glbs =
        for {{scene, order}, i} <- scenes |> Enum.zip(orders) |> Enum.with_index() do
          glb = GLB.encode(scene)
          {"#{hash}/#{i}#{suffix}.glb", if(order["compress"] == "meshopt", do: World.Compress.glb(glb), else: glb)}
        end

      pictures = for {m, {mime, bytes}} <- Enum.sort(maps), do: {name.(m, Atlas.ext(mime)), bytes}

      {:ok, glbs ++ pictures}
    else
      :error -> {:error, :store}
      other -> other
    end
  end

  # The scene of each variant at a level with its full order in the store (in one draw call when the order
  # says so): `at_once` at one time. (With one at one time, as at the edge, in this process: a scene that
  # goes to another process is a copy.)
  defp scenes(hashes, level, at_once) do
    scene = fn h ->
      with {:ok, json} <- Store.get(h),
           order = JSON.decode!(json),
           {:ok, scene} <- Orders.scene(order, level),
           do: {:ok, {Orders.arrange(scene, order, atlas: true), order}}
    end

    made =
      if at_once == 1,
        do: Stream.map(hashes, scene),
        else:
          hashes |> Task.async_stream(scene, max_concurrency: at_once, timeout: :infinity) |> Stream.map(&elem(&1, 1))

    # (The first error ends the work.)
    Enum.reduce_while(made, {:ok, []}, fn
      {:ok, scene}, {:ok, acc} -> {:cont, {:ok, acc ++ [scene]}}
      other, _ -> {:halt, other}
    end)
  end

  defp lot(%{"options" => %{"width" => w, "depth" => d}}), do: %{"lot" => %{"width" => w, "depth" => d}}
  defp lot(_order), do: %{}
end
