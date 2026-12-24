defmodule World.OrdersAtlasTest do
  # (Not async: some tests change the wait of a build and the store, in the application environment.)
  use ExUnit.Case, async: false
  import Plug.Test

  alias World.{GLBHelper, Orders}
  alias World.Orders.{Set, Store}

  # A ball and a box with a bake at mid and far, in a color of its own.
  defp ball(color) do
    data = %{
      "edits" => [
        %{"shape" => "ball", "size" => [0.3], "color" => color},
        %{"shape" => "box", "size" => [0.2, 0.2, 0.2], "at" => [0, 0.3, 0], "color" => "#405060"}
      ],
      "cells" => %{"far" => 0.05, "mid" => 0.05},
      "budget" => %{"far" => 300, "mid" => 300},
      "bake" => %{"far" => 128, "mid" => 128}
    }

    drawing = %{"name" => "ball", "kind" => "item", "nodes" => [%{"name" => "ball", "skill" => %{"sculpt" => data}}]}
    %{"blueprint" => "drawing", "options" => %{"drawing" => drawing}}
  end

  defp call(conn), do: World.Service.call(conn, World.Service.init([]))

  # A hash that no other test has: the store of the tests keeps its files, and other tests ask for hashes
  # that it must not have.
  defp fresh, do: Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)

  setup do
    wait = Application.get_env(:world, :part_wait)
    store = Application.get_env(:world, World.Orders.Store, [])

    on_exit(fn ->
      if wait, do: Application.put_env(:world, :part_wait, wait), else: Application.delete_env(:world, :part_wait)
      Application.put_env(:world, World.Orders.Store, store)
    end)
  end

  test "the keys atlas and images of an order: in the full order only when they change the files" do
    order = ball("#c08020")
    {:ok, plain} = Orders.check(order)
    refute Map.has_key?(plain, "atlas") or Map.has_key?(plain, "images")
    assert Orders.check(Map.merge(order, %{"atlas" => false, "images" => "png"})) == {:ok, plain}

    assert {:ok, %{"atlas" => true, "images" => "ktx2"} = full} =
             Orders.check(Map.merge(order, %{"atlas" => true, "images" => "ktx2"}))

    assert Orders.hash(full) != Orders.hash(plain)
    assert {:error, [%{"path" => "atlas"}]} = Orders.check(Map.put(order, "atlas", "yes"))
    assert {:error, [%{"path" => "images"}]} = Orders.check(Map.put(order, "images", "webp"))
  end

  test "the GLB of an order with an atlas, and with KTX2: the people build it, then its images are packed (R14, R16)" do
    json = fn order ->
      {:ok, glb} = Orders.build(order, "far", "glb")
      GLBHelper.json(glb)
    end

    plain = json.(ball("#c08020"))
    atlas = json.(Map.put(ball("#c08020"), "atlas", true))
    assert length(atlas["materials"]) <= length(plain["materials"]) and length(atlas["images"]) == 3
    assert Enum.any?(atlas["materials"], &String.starts_with?(&1["name"], "atlas"))

    assert length(for(m <- atlas["meshes"], p <- m["primitives"], do: p)) <=
             length(for(m <- plain["meshes"], p <- m["primitives"], do: p))

    packed = json.(Map.put(ball("#c08020"), "images", "ktx2"))

    assert packed["extensionsRequired"] == ["KHR_texture_basisu"] and
             length(packed["images"]) == length(plain["images"])

    both = json.(Map.merge(ball("#c08020"), %{"atlas" => true, "images" => "ktx2"}))
    assert Enum.all?(both["images"], &(&1["mimeType"] == "image/ktx2"))

    assert {:ok, %World.Scene{}} = Orders.scene(ball("#c08020"), "far")
    assert {:error, [%{"path" => "level"}]} = Orders.scene(ball("#c08020"), "high")
  end

  test "a set with an atlas: the store keeps it, and each variant has the URLs of its files with the atlas (D12)" do
    orders = [ball("#c08020"), ball("#2080c0")]
    {:ok, placed} = Set.place(%{"orders" => orders, "atlas" => true}, "https://w")
    hash = placed["set"]
    assert placed["atlas"] == true and placed["images"] == "png"

    for {v, i} <- Enum.with_index(placed["variants"]) do
      assert v["atlas"] == %{
               "glb" => "https://w/s/#{hash}/#{i}.glb",
               "mid.glb" => "https://w/s/#{hash}/#{i}.mid.glb",
               "far.glb" => "https://w/s/#{hash}/#{i}.far.glb"
             }

      assert v["files"]["far.glb"] == "https://w/o/#{v["hash"]}.far.glb"
    end

    {:ok, json} = Store.get_key(Store.set(hash))

    assert JSON.decode!(json) == %{
             "set" => Enum.map(placed["variants"], & &1["hash"]),
             "atlas" => true,
             "images" => "png"
           }

    # With no atlas: another hash, and no URLs of an atlas. With KTX2 and no atlas: each order has the key.
    {:ok, plain} = Set.place(%{"orders" => orders}, "https://w")
    assert plain["set"] != hash and not Map.has_key?(plain, "atlas")
    {:ok, ktx2} = Set.place(%{"orders" => orders, "images" => "ktx2"}, "https://w")
    assert Enum.all?(ktx2["variants"], &(&1["order"]["images"] == "ktx2")) and ktx2["set"] != plain["set"]

    assert {:error, [%{"path" => "atlas"}]} = Set.place(%{"orders" => orders, "atlas" => 1}, "https://w")
    assert {:error, [%{"path" => "images"}]} = Set.place(%{"orders" => orders, "images" => "gif"}, "https://w")
  end

  test "the key draws of an order and of a set: one mesh for each model, and one material for a set with an atlas" do
    order = ball("#c08020")
    {:ok, plain} = Orders.check(order)
    assert Orders.check(Map.put(order, "draws", "each")) == {:ok, plain}
    assert {:ok, %{"draws" => "one"} = full} = Orders.check(Map.put(order, "draws", "one"))
    assert Orders.hash(full) != Orders.hash(plain)
    assert {:error, [%{"path" => "draws"}]} = Orders.check(Map.put(order, "draws", 1))

    scooter = %{"blueprint" => "catalog", "options" => %{"name" => "honda_vision_110"}}

    meshes = fn order ->
      {:ok, glb} = Orders.build(order, "far", "glb")
      json = GLBHelper.json(glb)

      {json,
       json["nodes"]
       |> Enum.filter(& &1["mesh"])
       |> Enum.map(&length(Enum.at(json["meshes"], &1["mesh"])["primitives"]))
       |> Enum.sum()}
    end

    {_, many} = meshes.(scooter)
    {json, 1} = meshes.(Map.put(scooter, "draws", "one"))
    assert many > 20
    assert Enum.any?(json["nodes"], &(&1["name"] == "front_wheel"))
    {json, 1} = meshes.(Map.merge(scooter, %{"draws" => "one", "images" => "ktx2"}))
    assert [%{"mimeType" => "image/ktx2"}] = json["images"]

    set = %{"orders" => [scooter, order], "atlas" => true, "draws" => "one"}
    {:ok, placed} = Set.place(set, "https://w")
    assert Enum.all?(placed["variants"], &(&1["order"]["draws"] == "one"))
    {:ok, files} = Set.files(placed["set"], "far")

    for i <- [0, 1] do
      json = GLBHelper.json(List.keyfind(files, "#{placed["set"]}/#{i}.far.glb", 0) |> elem(1))
      assert [%{"primitives" => [_]}] = json["meshes"]
      assert [%{"name" => "atlas"}] = json["materials"]

      assert json["images"] |> Enum.map(& &1["uri"]) |> Enum.sort() ==
               for(m <- ~w(color finish normal), do: "../#{placed["set"]}.far.#{m}.png")
    end

    assert {:error, [%{"path" => "draws"}]} = Set.place(Map.put(set, "draws", "two"), "https://w")
  end

  test "the files of a set with an atlas at a level: a GLB for each variant with no image, and the images one time" do
    {:ok, placed} = Set.place(%{"orders" => [ball("#c08020"), ball("#2080c0")], "atlas" => true}, "https://w")
    hash = placed["set"]
    {:ok, files} = Set.files(hash, "far")
    names = for {name, _} <- files, do: name

    assert names -- ["#{hash}/0.far.glb", "#{hash}/1.far.glb"] ==
             for(m <- ~w(finish color normal), do: "#{hash}.far.#{m}.png")

    for i <- [0, 1] do
      json = GLBHelper.json(List.keyfind(files, "#{hash}/#{i}.far.glb", 0) |> elem(1))

      assert Enum.sort(for(img <- json["images"], do: img["uri"])) ==
               for(m <- ~w(color finish normal), do: "../#{hash}.far.#{m}.png")
    end

    # One variant at one time, or each at the same time: the same files (plan 0023, R3).
    assert Set.files(hash, "far", at_once: 1) == {:ok, files}
    assert Set.files(hash, "far", at_once: 4) == {:ok, files}

    for name <- names, do: assert(Set.name(name) == {:ok, hash, "far"})
    assert Set.name("#{hash}/3.glb") == {:ok, hash, "near"} and Set.name("#{hash}.mid.glow.ktx2") == {:ok, hash, "mid"}
    assert Set.name("#{hash}.far.color.gif") == :error and Set.name("#{hash}/0.high.glb") == :error
    sha = String.duplicate("ab", 32)
    assert Set.name("#{hash}.photo.#{sha}.jpg") == {:ok, hash, :photo}
    assert Set.name("#{hash}.photo.#{sha}.ktx2") == {:ok, hash, :photo}
    assert Set.name("#{hash}.far.photo.#{sha}.png") == :error and Set.name("#{hash}.photo.ab.jpg") == :error
    assert Set.photo_levels() == ~w(far mid near)

    # No such set; a set with a variant that the store does not have; a variant whose order is not good.
    assert Set.files(fresh(), "far") == :none
    lost = fresh()

    :ok =
      Store.put_key(
        Store.set(lost),
        Orders.encode(%{"set" => [fresh()], "atlas" => true, "images" => "png"})
      )

    assert Set.files(lost, "far") == :none
    {bad, order} = {fresh(), fresh()}
    :ok = Store.put(order, ~s({"blueprint": "none"}))

    :ok =
      Store.put_key(
        Store.set(bad),
        Orders.encode(%{"set" => [order], "atlas" => true, "images" => "png"})
      )

    for n <- [1, 2], do: assert({:error, [%{"path" => "blueprint"}]} = Set.files(bad, "far", at_once: n))

    # With KTX2.
    {:ok, ktx2} = Set.place(%{"orders" => [ball("#c08020")], "atlas" => true, "images" => "ktx2"}, "https://w")
    {:ok, files} = Set.files(ktx2["set"], "far")
    assert Enum.count(files, fn {name, _} -> String.ends_with?(name, ".ktx2") end) == 3
    assert GLBHelper.json(elem(hd(files), 1))["extensionsRequired"] == ["KHR_texture_basisu"]
  end

  test "people as a set with one atlas (plan 0021, R7): each GLB keeps its skin and its clips, and the atlas" do
    person = fn options -> %{"blueprint" => "person", "options" => Map.put(options, "animations", ["walk", "idle"])} end
    orders = [person.(%{"gender" => 1.0, "age" => 30}), person.(%{"gender" => 0.0, "age" => 62})]
    {:ok, placed} = Set.place(%{"orders" => orders, "atlas" => true}, "https://w")
    hash = placed["set"]
    {:ok, files} = Set.files(hash, "far")
    glbs = for {name, bin} <- files, String.ends_with?(name, ".glb"), do: bin
    # (The maps of the atlas, each one time for the set.)
    pngs = for {name, _} <- files, String.ends_with?(name, ".png"), do: name
    assert length(glbs) == 2 and "#{hash}.far.color.png" in pngs
    assert Enum.all?(pngs, &(&1 =~ ~r/^#{hash}\.far\.(color|normal|finish|glow)\.png$/))

    # (The photo of the skin is a JPEG: not in the atlas, but a file of the set, plan 0022, D3.)
    photos = for {name, _} <- files, name =~ ~r/^#{hash}\.photo\.[0-9a-f]{64}\.jpg$/, do: name
    assert photos != [] and length(files) == 2 + length(pngs) + length(photos)

    for bin <- glbs do
      json = GLBHelper.json(bin)
      assert [_] = json["skins"]
      assert ["walk", "idle"] -- Enum.map(json["animations"], & &1["name"]) == []
      # Each image of the GLB is a file of the set: no image in the GLB.
      assert Enum.all?(json["images"], &(String.replace_prefix(&1["uri"] || "", "../", "") in (pngs ++ photos)))
      assert Enum.any?(json["images"], &(&1["mimeType"] == "image/jpeg"))
    end
  end

  test "an image out of the atlas is one file of the set: two members with the same photo, one file and two URIs (0022, R3)" do
    # Two women of 30 and 31 years: the same photo of the skin.
    person = fn age -> %{"blueprint" => "person", "options" => %{"gender" => 0.0, "age" => age}} end
    {:ok, placed} = Set.place(%{"orders" => [person.(30), person.(31)], "atlas" => true}, "https://w")
    hash = placed["set"]

    for level <- ~w(mid far) do
      {:ok, files} = Set.files(hash, level)
      photos = for {name, bytes} <- files, name =~ ~r/^#{hash}\.photo\./, do: {name, bytes}
      assert [{photo, bytes}] = photos
      # (The name has the SHA-256 of the bytes, and the type of the file.)
      assert photo == "#{hash}.photo.#{Base.encode16(:crypto.hash(:sha256, bytes), case: :lower)}.jpg"
      assert Set.name(photo) == {:ok, hash, :photo}

      uris =
        for {name, bin} <- files, String.ends_with?(name, ".glb"), img <- GLBHelper.json(bin)["images"] do
          # No image in a GLB: each one is a URI of a file of the set.
          assert Map.has_key?(img, "uri") and not Map.has_key?(img, "bufferView")
          img["uri"]
        end

      assert Enum.count(uris, &(&1 == "../" <> photo)) == 2
    end
  end

  @tag timeout: 600_000
  test "the people of the catalog in a set: no material of the atlas is a full metal with no finish image (0022, R2)" do
    # Two sets: the people with no finish image (in the atlas of main, each of its parts in the atlas
    # was a full metal), and the people with a hat from edits (it has a finish image: the factors 1).
    for names <- [~w(traveler man woman honda_vision_110_rider), ~w(woman_non_la man_helmet)],
        orders = for(n <- names, do: %{"blueprint" => "catalog", "options" => %{"name" => n}}),
        {:ok, placed} = Set.place(%{"orders" => orders, "atlas" => true}, "https://w"),
        level <- ~w(mid far) do
      {:ok, files} = Set.files(placed["set"], level)

      atlas =
        for {name, bin} <- files,
            String.ends_with?(name, ".glb"),
            m <- GLBHelper.json(bin)["materials"],
            String.starts_with?(m["name"], "atlas"),
            do: {name, m}

      # (The aluminum of the scooter of the rider is a metal: it is not in the atlas.)
      assert atlas != []

      for {name, m} <- atlas, pbr = m["pbrMetallicRoughness"], pbr["metallicFactor"] == 1.0 do
        assert Map.has_key?(pbr, "metallicRoughnessTexture"), "#{name}: #{m["name"]} is a full metal"
      end
    end
  end

  test "POST /set for the Worker, and GET /s/ of the server on a computer" do
    {:ok, placed} = Set.place(%{"orders" => [ball("#c08020"), ball("#2080c0")], "atlas" => true}, "https://w")
    hash = placed["set"]

    # The Worker: all of the files of the level in one answer, with their names and sizes.
    conn = call(conn(:post, "/set?name=#{hash}/1.far.glb", ""))
    assert conn.status == 200
    [index] = Plug.Conn.get_resp_header(conn, "x-world-files")

    sizes =
      for pair <- String.split(index, ","), [name, size] = String.split(pair, " "), do: {name, String.to_integer(size)}

    assert length(sizes) == 5 and Enum.sum(for {_, s} <- sizes, do: s) == byte_size(conn.resp_body)
    assert call(conn(:post, "/set?name=nothing", "")).status == 404

    # The server on a computer: each file, then from the files of the node.
    glb = call(conn(:get, "/s/#{hash}/0.far.glb"))
    assert glb.status == 200 and Plug.Conn.get_resp_header(glb, "content-type") == ["model/gltf-binary"]
    png = call(conn(:get, "/s/#{hash}.far.color.png"))
    assert png.status == 200 and Plug.Conn.get_resp_header(png, "content-type") == ["image/png"]
    assert call(conn(:get, "/s/#{hash}/0.far.glb")).resp_body == glb.resp_body
    assert call(conn(:get, "/s/#{hash}.far.glow.png")).status == 404
    assert call(conn(:get, "/s/#{fresh()}/0.far.glb")).status == 404
    assert call(conn(:get, "/s/nothing.glb")).status == 404

    # A variant whose order is not good: 422.
    {bad, order} = {fresh(), fresh()}
    :ok = Store.put(order, ~s({"blueprint": "none"}))

    :ok =
      Store.put_key(
        Store.set(bad),
        Orders.encode(%{"set" => [order], "atlas" => true, "images" => "png"})
      )

    assert call(conn(:post, "/set?name=#{bad}/0.far.glb", "")).status == 422
    assert call(conn(:get, "/s/#{bad}/0.far.glb")).status == 422

    # A photo that no level of the set has (the balls have no photo): 404, after each level.
    photo = "#{hash}.photo.#{String.duplicate("ab", 32)}.jpg"
    assert call(conn(:post, "/set?name=#{photo}", "")).status == 404
    assert call(conn(:get, "/s/#{photo}")).status == 404
    assert call(conn(:post, "/set?name=#{bad}.photo.#{String.duplicate("ab", 32)}.png", "")).status == 422
  end

  test "POST /set and GET /s/ of a photo of a set: the files of the first level that has it (0022, R3)" do
    person = %{"blueprint" => "person", "options" => %{"gender" => 0.0, "age" => 30}}
    {:ok, placed} = Set.place(%{"orders" => [person], "atlas" => true}, "https://w")
    hash = placed["set"]
    {:ok, files} = Set.files(hash, "far")
    [{photo, bytes}] = for {name, bytes} <- files, name =~ ~r/\.photo\./, do: {name, bytes}

    # The Worker: the files of the level far, with the photo.
    conn = call(conn(:post, "/set?name=#{photo}", ""))
    assert conn.status == 200
    [index] = Plug.Conn.get_resp_header(conn, "x-world-files")
    assert index =~ "#{hash}/0.far.glb " and index =~ "#{photo} #{byte_size(bytes)}"

    # The server on a computer: the photo, as a JPEG file; then from the files of the node.
    got = call(conn(:get, "/s/#{photo}"))
    assert got.status == 200 and Plug.Conn.get_resp_header(got, "content-type") == ["image/jpeg"]
    assert got.resp_body == bytes
    assert call(conn(:get, "/s/#{photo}")).resp_body == bytes
  end

  test "the files of a set build one time for all of their requests: 202 while they build, 500 when the build stops" do
    {:ok, placed} = Set.place(%{"orders" => [ball("#c08020")], "atlas" => true}, "https://w")
    hash = placed["set"]

    # (A build of the files of the level that waits: each request joins it.)
    {:new, builder} = World.Elements.start({:set, hash, "mid"}, fn -> receive(do: (:never -> :ok)) end)
    Application.put_env(:world, :part_wait, 0)
    conn = call(conn(:get, "/s/#{hash}/0.mid.glb"))
    assert conn.status == 202 and Plug.Conn.get_resp_header(conn, "retry-after") == ["15"]
    assert call(conn(:post, "/set?name=#{hash}.mid.color.png", "")).status == 202

    Application.put_env(:world, :part_wait, 600_000)
    request = Task.async(fn -> call(conn(:get, "/s/#{hash}/0.mid.glb")) end)
    # (When the request waits for the build, the build stops.)
    assert Enum.find(1..2000, fn _ ->
             Process.info(builder, :monitored_by) |> elem(1) != [] or (Process.sleep(5) && false)
           end)

    Process.exit(builder, :kill)
    assert Task.await(request).status == 500

    # A new request builds the files again.
    assert call(conn(:get, "/s/#{hash}/0.mid.glb")).status == 200
  end

  test "the files of a set that need more memory than the factory has: 422, and the VM goes on" do
    {:ok, placed} = Set.place(%{"orders" => [ball("#c08020")], "atlas" => true}, "https://w")
    memory = Application.get_env(:world, :memory_mb)
    Application.put_env(:world, :memory_mb, 1)

    on_exit(fn ->
      if memory, do: Application.put_env(:world, :memory_mb, memory), else: Application.delete_env(:world, :memory_mb)
    end)

    assert {:error, [%{"message" => "needs more memory than the factory has (1 MB)" <> _}]} =
             Set.files(placed["set"], "far")

    Application.delete_env(:world, :memory_mb)
    assert {:ok, [_, _, _, _]} = Set.files(placed["set"], "far")
  end

  test "the store fails: 503" do
    {:ok, placed} = Set.place(%{"orders" => [ball("#c08020")], "atlas" => true}, "https://w")
    Application.put_env(:world, World.Orders.Store, program: "/no/such/program")
    assert Set.place(%{"orders" => [ball("#2080c0")], "atlas" => true}, "https://w") == {:error, :store}
    assert Set.files(placed["set"], "far") == {:error, :store}
    assert call(conn(:post, "/set?name=#{placed["set"]}/0.far.glb", "")).status == 503
    assert call(conn(:get, "/s/#{placed["set"]}/0.near.glb")).status == 404
    assert call(conn(:get, "/s/#{placed["set"]}/0.glb")).status == 503
  end
end
