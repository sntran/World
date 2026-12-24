defmodule World.Draws do
  @moduledoc """
  A model in one draw call (plan 0023, R1): the key `"draws": "one"` of
  an order or a set (`World.Orders`).

  A model has a mesh for each node and a primitive for each role, so a
  game can hide or color each of them, and it pays a draw call for each:
  35 for a scooter with its rider. In a crowd at far nobody looks at the
  parts. `one/1` gives the same scene with one mesh:

  - **The mesh.** One primitive has all the opaque parts (`opaque`), and a
    second one the parts that an eye sees through, when there are some
    (`transparent`). A model that has no more than that stays as it is.
  - **The nodes.** Each node that moves (a joint, a bone, a node of a
    clip) stays, with its name, its place and its extras, and is a bone of
    the one skin of the mesh. So `front_wheel` turns as before, and each
    clip works. A part that does not move follows the nearest node over it
    that moves. A node that had only a mesh is not there. A model with no
    node that moves has no skin.
  - **The color** is at the points (`COLOR_0`): the color of the role,
    times the color of the point, times the tint of the copy. A photo or a
    texture that repeats (the skin of a person, the coat of an animal) is
    not in the file: each point has its color from it. So the look is for
    the levels mid and far.
  - **The finish** (the roughness and the metal of each role) is in one
    small image, with a square of #{4} texels on a side for each finish:
    each engine shows the chrome and the rubber with its own material. The
    images of a bake go into the same atlas (`World.Atlas`). A model with
    one finish has no image.
  - **The shapes** of a face stay, with their names. When two meshes have a
    shape of one name, the name of the second is `NODE/NAME`.

  The fur (`_FUR`), the second UVs and the data for a shader are not in
  this look. The boxes for the collision stay as they are.
  """
  alias World.{Atlas, Frame, GLB, JPEG, PNG, Scene, Tint, Vec}
  alias World.Scene.Primitive

  @maps ~w(image normal_image finish_image glow_image)
  @white [255, 255, 255]
  # The side of the square of a finish: a block of the formats of a GPU.
  @side 4

  @doc """
  The scene with one mesh, or the same scene when it has only one draw
  call for each kind. With `atlas: true` (a set with an atlas), its
  materials have the images for the atlas also when it has one finish.
  """
  def one(%Scene{nodes: nodes} = scene, opts \\ []) do
    atlas? = Keyword.get(opts, :atlas, false)
    shown = for {%{primitives: [_ | _]} = n, i} <- Enum.with_index(nodes), not collision?(n), do: {n, i}
    looks = looks(scene, shown, atlas?)

    case shown do
      [{%{instances: nil, primitives: prims}, _}] when not atlas? and length(prims) <= map_size(looks.materials) ->
        scene

      [] ->
        scene

      _ ->
        join(scene, shown, looks)
    end
  end

  @doc """
  The scenes of a set after `one/2`, with the same values in the material
  of each kind: when the clothes of one person show their two sides, the
  material of each person does. So the atlas has one material for all.
  A scene that `one/2` did not change stays as it is.
  """
  def alike(scenes) do
    for scene <- scenes do
      materials =
        for {kind, spec} <- scene.materials, kind in [:opaque, :transparent], into: %{} do
          others = for s <- scenes, other = s.materials[kind], do: other
          same = for key <- ~w(double_sided occlusion mipmaps), Enum.any?(others, & &1[key]), into: %{}, do: {key, true}
          {kind, spec |> Map.merge(same) |> Map.merge(mode(kind, others))}
        end

      %{scene | materials: Map.merge(scene.materials, materials)}
    end
  end

  defp collision?(node), do: is_map_key(node.extras, "collision")

  # --- The materials ------------------------------------------------------------

  # The look of each role: its kind, its material before the atlas, and
  # its color at a point. `materials` has one entry for each kind.
  defp looks(scene, shown, atlas?) do
    specs =
      for {n, _} <- shown,
          p <- n.primitives,
          uniq: true,
          into: %{},
          do: {p.material, GLB.spec(scene.materials, p.material)}

    baked = for {role, %{"atlas" => true, "image" => {"image/png", _}}} <- specs, do: role
    finishes = for {role, spec} <- specs, role not in baked, uniq: true, do: finish(spec)
    images? = atlas? or baked != [] or length(finishes) > 1

    materials =
      for {kind, specs} <- Enum.group_by(Map.values(specs), &kind/1), into: %{} do
        {kind,
         %{"color" => @white, "double_sided" => Enum.any?(specs, & &1["double_sided"])}
         |> Map.merge(if(images?, do: %{"atlas" => true}, else: %{}))
         |> Map.merge(for(key <- ~w(occlusion mipmaps), Enum.any?(specs, & &1[key]), into: %{}, do: {key, true}))
         |> Map.merge(mode(kind, specs))}
      end

    roles =
      for {role, spec} <- specs, into: %{} do
        {roughness, metalness} = finish(spec)
        own = %{"roughness" => roughness, "metalness" => metalness}

        own =
          cond do
            role in baked -> Map.merge(own, Map.take(spec, @maps))
            images? -> Map.put(own, "finish_image", {"image/png", square(roughness, metalness)})
            true -> own
          end

        {role,
         %{
           kind: kind(spec),
           spec: Map.merge(materials[kind(spec)], own),
           baked: role in baked,
           color: spec["color"] |> Enum.map(&linear/1) |> List.to_tuple(),
           alpha: Map.get(spec, "alpha", 1.0) / 1,
           image: if(role not in baked, do: image(spec)),
           finish: {round(roughness * 255), round(metalness * 255), {0, 0, 0}}
         }}
      end

    %{roles: roles, materials: materials, images: images?}
  end

  # An eye sees through glass and through the soft strands of a brow.
  defp kind(spec),
    do: if(spec["alpha_mode"] == "BLEND" or Map.get(spec, "alpha", 1.0) < 1.0, do: :transparent, else: :opaque)

  defp mode(:transparent, _specs), do: %{"alpha_mode" => "BLEND"}

  defp mode(:opaque, specs),
    do: if(Enum.any?(specs, &(&1["alpha_mode"] == "MASK")), do: %{"alpha_mode" => "MASK"}, else: %{})

  defp finish(spec), do: {Map.get(spec, "roughness", 0.6) / 1, Map.get(spec, "metalness", 0.0) / 1}

  defp square(roughness, metalness) do
    row = :binary.copy(<<255, round(roughness * 255), round(metalness * 255)>>, @side)
    PNG.encode(List.duplicate(row, @side), 3)
  end

  # --- The color of a photo at a point --------------------------------------------

  # The texels of the image of a role, and its transform.
  defp image(spec) do
    texels =
      case spec["image"] do
        nil -> nil
        {"image/png", png} -> PNG.decode(png)
        {"image/jpeg", jpg} -> JPEG.small(jpg)
      end

    move =
      case spec["image_transform"] || spec["image_scale"] do
        nil -> {1.0, 1.0, 0.0, 0.0}
        %{"scale" => [a, b]} = t -> List.to_tuple([a, b | Map.get(t, "offset", [0.0, 0.0])])
        s -> {s, s, 0.0, 0.0}
      end

    texels && {texels, move}
  end

  # The color of an image at each UV of a primitive, linear, with its
  # alpha: the mean of a small square of the image, or of the full image
  # when it repeats on the primitive.
  defp samples(nil, _uvs, count), do: List.duplicate({1.0, 1.0, 1.0, 1.0}, count)

  defp samples({texels, {a, b, u0, v0}}, uvs, _count) do
    uvs = for {u, v} <- uvs, do: {u * a + u0, v * b + v0}
    {{lu, hu}, {lv, hv}} = uvs |> Enum.unzip() |> then(fn {us, vs} -> {Enum.min_max(us), Enum.min_max(vs)} end)

    if hu - lu > 1.5 or hv - lv > 1.5 do
      List.duplicate(mean(texels, {0.5, 0.5}, 1.0, 16), length(uvs))
    else
      {out, _} =
        Enum.map_reduce(uvs, %{}, fn uv, seen ->
          seen = Map.put_new_lazy(seen, uv, fn -> mean(texels, uv, 1 / 32, 4) end)
          {seen[uv], seen}
        end)

      out
    end
  end

  # The mean of `n` by `n` texels in a square of the side `side` round a
  # UV. A texel with a small alpha has a small part in the color.
  defp mean({w, h, channels, rows}, {u, v}, side, n) do
    at = fn x, size -> x |> Kernel.*(size) |> floor() |> Integer.mod(size) end

    texels =
      for i <- 0..(n - 1), j <- 0..(n - 1) do
        row = elem(rows, at.(v + ((j + 0.5) / n - 0.5) * side, h))
        texel(binary_part(row, at.(u + ((i + 0.5) / n - 0.5) * side, w) * channels, channels))
      end

    alpha = texels |> Enum.map(&elem(&1, 3)) |> Enum.sum()

    sum = fn k ->
      if alpha > 0,
        do: Enum.sum(for t <- texels, do: elem(t, k) * elem(t, 3)) / alpha,
        else: Enum.sum(for t <- texels, do: elem(t, k)) / length(texels)
    end

    {sum.(0), sum.(1), sum.(2), alpha / length(texels)}
  end

  defp texel(<<v>>), do: texel(<<v, v, v, 255>>)
  defp texel(<<v, a>>), do: texel(<<v, v, v, a>>)
  defp texel(<<r, g, b>>), do: texel(<<r, g, b, 255>>)
  defp texel(<<r, g, b, a>>), do: {linear(r), linear(g), linear(b), a / 255}

  defp linear(c) when c <= 10.31475, do: c / 3294.6
  defp linear(c), do: :math.pow((c / 255 + 0.055) / 1.055, 2.4)

  # The color of a point as the other colors of the points: sRGB, 0 to 255.
  defp srgb(c) when c <= 0.0031308, do: round(c * 3294.6)
  defp srgb(c), do: min(255, round((1.055 * :math.pow(c, 1 / 2.4) - 0.055) * 255))

  # The color at each point of a primitive: the role, the image, the point and the tint of the copy.
  defp colors(p, look, tint) do
    {r, g, b} = look.color
    {tr, tg, tb} = Tint.linear(tint)
    count = length(p.positions)
    points = p.colors || List.duplicate({255, 255, 255}, count)
    texels = samples(if(p.uvs, do: look.image), p.uvs, count)

    Enum.zip_with(points, texels, fn point, {ir, ig, ib, ia} ->
      {pr, pg, pb, pa} = if tuple_size(point) == 4, do: point, else: Tuple.insert_at(point, 3, 1.0)

      {srgb(r * tr * ir * linear(pr)), srgb(g * tg * ig * linear(pg)), srgb(b * tb * ib * linear(pb)),
       Float.round(look.alpha * ia * pa, 3)}
    end)
  end

  # --- The mesh -------------------------------------------------------------------

  defp join(%Scene{nodes: nodes} = scene, shown, looks) do
    frames = Scene.world_frames(scene)
    moving = moving(scene)
    skinned? = moving != []

    # The bones: each node that moves, and the root of the parts that do
    # not. A bone of a skin keeps its frame at rest; the others are at
    # rest as the scene is.
    by = List.to_tuple(nodes)
    anchors = for {%{skin: nil}, i} <- shown, skinned?, into: %{}, do: {i, anchor(by, moving, i)}
    joints = (moving ++ Map.values(anchors)) |> Enum.uniq() |> Enum.sort()
    old = for s <- scene.skins, {j, bind} <- Enum.zip(s.joints, s.inverse_bind), into: %{}, do: {j, bind}
    binds = for j <- joints, into: %{}, do: {j, old[j] || inverse(frames[j])}

    # From the axes of a node to the axes of the mesh: of the model, or
    # of the skin at rest for a part on a bone of a skin.
    home = fn i ->
      case anchors[i] do
        nil -> Frame.compose(inverse(frames[0]), frames[i])
        a -> Frame.compose(Frame.compose(inverse(binds[a]), inverse(frames[a])), frames[i])
      end
    end

    index = joints |> Enum.with_index() |> Map.new()
    names = names(shown)
    lit? = Enum.any?(shown, fn {n, _} -> Enum.any?(n.primitives, & &1.finish) end)

    pieces =
      for {n, i} <- shown, {copy, tint} <- copies(n), p <- n.primitives do
        p = Scene.unpack(p)
        look = looks.roles[p.material]

        placed =
          if n.skin,
            do: on_bones(p, Enum.at(scene.skins, n.skin).joints, index),
            else: at_place(p, Frame.compose(home.(i), copy), index[anchors[i]])

        %{
          placed
          | colors: colors(p, look, tint),
            uvs: if(looks.images, do: if(look.baked, do: p.uvs, else: List.duplicate({0.5, 0.5}, length(p.positions)))),
            finish: if(lit?, do: finishes(p, look)),
            targets: renamed(placed.targets, names[i]),
            uvs2: nil,
            data: nil,
            fur: nil,
            fur_dirs: nil
        }
      end

    shapes = names |> Enum.sort() |> Enum.flat_map(fn {_, list} -> Enum.map(list, &elem(&1, 1)) end)
    {primitives, materials} = merge(pieces, looks, shapes)

    # The nodes that had only a mesh go away. The mesh is on a node of its
    # own with the skin, or on the root of a model with no skin.
    {kept, moved} = keep(nodes, shown, if(skinned?, do: joints, else: [0]))
    mesh_at = if skinned?, do: length(kept), else: 0

    {kept, skins} =
      if skinned? do
        skin = %{name: scene.name, joints: Enum.map(joints, &moved[&1]), inverse_bind: Enum.map(joints, &binds[&1])}
        {kept ++ [%Scene.Node{name: scene.name <> "_mesh", skin: 0, primitives: primitives}], [skin]}
      else
        {List.update_at(kept, 0, &%{&1 | primitives: primitives}), []}
      end

    animations = Enum.map(scene.animations, &clip(&1, moved, mesh_at, names))
    %{scene | nodes: kept, skins: skins, animations: animations, materials: materials}
  end

  # The nodes that move: the bones of the skins, the nodes of the clips,
  # and the joints of the model.
  defp moving(scene) do
    bones = Enum.flat_map(scene.skins, & &1.joints)
    clips = for a <- scene.animations, c <- a.channels, c.path != :weights, do: c.node
    joints = for {n, i} <- Enum.with_index(scene.nodes), is_map_key(n.extras, "kind"), do: i
    Enum.uniq(bones ++ clips ++ joints)
  end

  # The node that a part follows: itself, or the nearest node over it that moves, or its root.
  defp anchor(nodes, moving, i) do
    parent = elem(nodes, i).parent
    if i in moving or parent == nil, do: i, else: anchor(nodes, moving, parent)
  end

  # The copies of a node, each with its tint.
  defp copies(%{instances: nil} = n), do: [{Frame.identity(), n.extras["tint"]}]
  defp copies(n), do: Enum.zip(n.instances, n.tints || List.duplicate(nil, length(n.instances)))

  # The bones of the points of a skin in the new skin (a bone with no weight is 0, as glTF asks).
  defp on_bones(p, joints, index) do
    at = joints |> Enum.map(&index[&1]) |> List.to_tuple()
    bone = fn j, w -> if w == 0, do: 0, else: elem(at, j) end

    joints =
      Enum.zip_with(p.joints, p.weights, fn {a, b, c, d}, {i, j, k, l} ->
        {bone.(a, i), bone.(b, j), bone.(c, k), bone.(d, l)}
      end)

    %{p | joints: joints}
  end

  # A primitive at its place in the axes of the mesh, on one bone (or on none, with nil).
  defp at_place(p, frame, bone) do
    {turn, sign} = normals(frame)
    count = length(p.positions)

    %{
      p
      | positions: Enum.map(p.positions, &Frame.point(frame, &1)),
        normals: Enum.map(p.normals, &unit(Frame.dir(turn, &1))),
        # (A mirror turns each face over.)
        indices:
          if(sign > 0,
            do: p.indices,
            else: p.indices |> Enum.chunk_every(3) |> Enum.flat_map(fn [a, b, c] -> [a, c, b] end)
          ),
        joints: bone && List.duplicate({bone, 0, 0, 0}, count),
        weights: bone && List.duplicate({1.0, 0.0, 0.0, 0.0}, count),
        targets:
          p.targets &&
            for(
              t <- p.targets,
              do:
                t
                |> Tuple.to_list()
                |> then(fn [name | moves] -> [name | Enum.map(moves, &turned(&1, frame))] end)
                |> List.to_tuple()
            )
    }
  end

  defp turned(moves, frame) when is_map(moves), do: Map.new(moves, fn {i, m} -> {i, Frame.dir(frame, m)} end)
  defp turned(moves, frame), do: Enum.map(moves, &Frame.dir(frame, &1))

  # The rows of the inverse of the 3 by 3 matrix of a frame, and its determinant.
  defp rows(%Frame{x: x, y: y, z: z}) do
    det = Vec.dot(x, Vec.cross(y, z))
    {Vec.scale(Vec.cross(y, z), 1 / det), Vec.scale(Vec.cross(z, x), 1 / det), Vec.scale(Vec.cross(x, y), 1 / det), det}
  end

  # The frame that undoes a frame with a scale of its own on each axis (a mirror).
  defp inverse(frame) do
    {{a, b, c}, {d, e, f}, {g, h, i}, _} = rows(frame)
    turn = %Frame{x: {a, d, g}, y: {b, e, h}, z: {c, f, i}}
    %{turn | at: Vec.neg(Frame.dir(turn, frame.at))}
  end

  # The turn of the normals of a frame (the transpose of its inverse).
  defp normals(frame) do
    {x, y, z, det} = rows(frame)
    {%Frame{x: x, y: y, z: z}, det}
  end

  defp unit(n), do: if(Vec.len(n) > 0, do: Vec.norm(n), else: n)

  defp finishes(%{finish: nil} = p, look), do: List.duplicate(look.finish, length(p.positions))

  defp finishes(p, %{finish: {roughness, metalness, _}}),
    do: for({r, m, light} <- p.finish, do: {r || roughness, m || metalness, light})

  # --- The shapes and the clips -----------------------------------------------------

  # The shapes of each node: `{its name, its name in the mesh}`.
  defp names(shown) do
    {names, _} =
      Enum.flat_map_reduce(shown, MapSet.new(), fn {n, i}, seen ->
        case Enum.find_value(n.primitives, & &1.targets) do
          nil ->
            {[], seen}

          targets ->
            list =
              for t <- targets, name = elem(t, 0), do: {name, if(name in seen, do: "#{n.name}/#{name}", else: name)}

            {[{i, list}], MapSet.union(seen, MapSet.new(list, &elem(&1, 1)))}
        end
      end)

    Map.new(names)
  end

  defp renamed(nil, _names), do: %{}

  defp renamed(targets, names) do
    names = Map.new(names)

    for t <- targets,
        into: %{},
        do: {names[elem(t, 0)], t |> Tuple.delete_at(0) |> Tuple.to_list() |> Enum.map(&sparse/1)}
  end

  defp sparse(moves) when is_map(moves), do: moves
  defp sparse(moves), do: for({m, i} <- Enum.with_index(moves), Vec.len(m) > 0, into: %{}, do: {i, m})

  # A clip with the new places of its nodes. The shapes of all the meshes
  # of the model are in one channel: at each time of one of them, each
  # has its value.
  defp clip(clip, moved, mesh_at, names) do
    {shapes, others} = Enum.split_with(clip.channels, &(&1.path == :weights))
    others = for c <- others, do: %{c | node: moved[c.node]}

    if shapes == [] do
      %{clip | channels: others}
    else
      times = shapes |> Enum.flat_map(& &1.times) |> Enum.uniq() |> Enum.sort()

      values =
        for t <- times do
          Enum.flat_map(Enum.sort(names), fn {i, list} ->
            case Enum.find(shapes, &(&1.node == i)) do
              nil -> Enum.map(list, fn _ -> 0.0 end)
              c -> value(Enum.zip(c.times, c.values), t)
            end
          end)
        end

      %{clip | channels: others ++ [%{hd(shapes) | node: mesh_at, times: times, values: values}]}
    end
  end

  # The value of a channel at a time, on the line between two keys.
  defp value([{_, v}], _t), do: v
  defp value([{t0, v} | _], t) when t <= t0, do: v

  defp value([{t0, a}, {t1, b} | _], t) when t <= t1,
    do: Enum.zip_with(a, b, fn x, y -> x + (y - x) * (t - t0) / (t1 - t0) end)

  defp value([_ | rest], t), do: value(rest, t)

  # --- The merge ------------------------------------------------------------------

  # The pieces as one primitive for each kind, and their materials.
  defp merge(pieces, looks, shapes) do
    specs = for {role, look} <- looks.roles, into: %{}, do: {role, look.spec}
    scene = %Scene{nodes: [%Scene.Node{primitives: pieces}], materials: specs}
    %{nodes: [%{primitives: pieces}], materials: specs} = if looks.images, do: Atlas.scene(scene), else: scene
    kind = fn p -> if(specs[p.material]["alpha_mode"] == "BLEND", do: :transparent, else: :opaque) end

    primitives =
      for {kind, list} <- pieces |> Enum.group_by(kind) |> Enum.sort(), do: %{fuse(list, shapes) | material: kind}

    materials = for {kind, [p | _]} <- Enum.group_by(pieces, kind), into: %{}, do: {kind, specs[p.material]}

    {for(p <- primitives, do: %{p | colors: plain(p.colors, materials[p.material])}), materials}
  end

  defp fuse(list, shapes) do
    {_, starts} = Enum.reduce(list, {0, []}, fn p, {at, acc} -> {at + length(p.positions), [at | acc]} end)
    placed = Enum.zip(list, Enum.reverse(starts))
    cat = fn field -> if Map.get(hd(list), field), do: Enum.flat_map(list, &Map.fetch!(&1, field)) end

    %Primitive{
      positions: cat.(:positions),
      normals: cat.(:normals),
      indices: Enum.flat_map(placed, fn {p, at} -> Enum.map(p.indices, &(&1 + at)) end),
      colors: cat.(:colors),
      uvs: cat.(:uvs),
      finish: cat.(:finish),
      joints: cat.(:joints),
      weights: cat.(:weights),
      targets: if(shapes != [], do: for(name <- shapes, do: shape(name, placed)))
    }
  end

  # A shape of the mesh: the moves of the points (and of the normals) of each piece that has it.
  defp shape(name, placed) do
    parts = for {%{targets: %{^name => moves}}, at} <- placed, do: {moves, at}
    full = for k <- 0..1, do: for({moves, at} <- parts, {i, m} <- Enum.at(moves, k, %{}), into: %{}, do: {i + at, m})

    case full do
      [moves, normals] when normals == %{} -> {name, moves}
      [moves, normals] -> {name, moves, normals}
    end
  end

  # The colors with an alpha only when the material uses it, and none when each one is white.
  defp plain(colors, spec) do
    colors = if spec["alpha_mode"], do: colors, else: Enum.map(colors, &Tuple.delete_at(&1, 3))
    if Enum.all?(colors, &(&1 in [{255, 255, 255}, {255, 255, 255, 1.0}])), do: nil, else: colors
  end

  # The nodes that stay, and the new place of each: a node that had only a mesh goes away.
  defp keep(nodes, shown, joints) do
    parents = MapSet.new(nodes, & &1.parent)
    shown = MapSet.new(shown, &elem(&1, 1))
    kept = for {n, i} <- Enum.with_index(nodes), i not in shown or i in joints or i in parents, do: {n, i}
    moved = kept |> Enum.with_index() |> Map.new(fn {{_, i}, new} -> {i, new} end)

    nodes =
      for {n, i} <- kept do
        n = if i in shown, do: %{n | primitives: [], skin: nil, mesh: nil, instances: nil, tints: nil}, else: n
        %{n | parent: moved[n.parent]}
      end

    {nodes, moved}
  end
end
