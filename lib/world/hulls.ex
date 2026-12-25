defmodule World.Hulls do
  @moduledoc """
  The shapes of a model for the physics of a game (plan 0023, R6): the
  key `"collision": "hulls"` of an order or a set.

  `scene/1` adds nodes with the name `NAME-convcolonly` to a scene: each
  has a convex hull of a part of the model, in the role `collision`. Godot
  makes a convex shape of such a node and shows no mesh; another engine
  takes the points of the mesh.

  - Each part that moves (a joint with a role, a node of a clip, a bone)
    has hulls of its own, on its node: a wheel turns with its hull. A very
    small one (a finger, a lever) goes with the part that holds it.
  - A bone has one hull. Another part has a hull for each piece that is
    apart: the top and the four legs of a table. A piece with much empty
    space in its hull (a hotel with two wings) is cut in two where this
    takes away the most of it, and so on. Two pieces become one when this
    fills little space, and a part has 16 hulls at the most.
  - The corners of a hull are points of the model. A point of the part is
    out of the hull by about 1 % of its length at the most. A sheet of cloth or
    a wire gets a thickness of 1 cm.

  A model with collision boxes of its own (a house with its rooms) keeps
  them, and gets no hull.
  """
  alias World.{Frame, Scene, Vec}
  alias World.Scene.{Node, Primitive}

  # The most hulls of a part; the most pieces that go into the search of the pairs by their boxes, and by
  # their hulls.
  @most 16
  @pieces 128
  @few 24
  # The empty space in the hull of two pieces: this part of the hull of the whole part when it is less than
  # half of the hull of the two (two legs of a table are not one), and else this much smaller part.
  @waste 0.02
  @crumb 0.002
  # A cut must take away this part of the hull of the whole part. A piece is cut at an eighth of its length.
  @gain 0.03
  @places 8
  # A moving part with less than this part of the box of the model goes with the part that holds it.
  @small 0.001
  # A flat piece gets this thickness (m), and a hull has each point within this part of its length.
  @thin 0.01
  @near 0.01

  # Seven sets of three axes at right angles: the axes of the model, and each of them turned by
  # 30 and 60 degrees around each axis; and the other end of each axis.
  {c, s} = {:math.sqrt(3) / 2, 0.5}
  turns = [{c, s}, {s, c}]

  axes =
    [{1.0, 0.0, 0.0}, {0.0, 1.0, 0.0}, {0.0, 0.0, 1.0}] ++
      Enum.flat_map(turns, fn {c, s} -> [{1.0, 0.0, 0.0}, {0.0, c, s}, {0.0, -s, c}] end) ++
      Enum.flat_map(turns, fn {c, s} -> [{0.0, 1.0, 0.0}, {c, 0.0, s}, {-s, 0.0, c}] end) ++
      Enum.flat_map(turns, fn {c, s} -> [{0.0, 0.0, 1.0}, {c, s, 0.0}, {-s, c, 0.0}] end)

  @directions Enum.flat_map(axes, fn {x, y, z} = d -> [d, {-x, -y, -z}] end)

  @doc "The scene with the hulls of its parts."
  def scene(%Scene{} = scene) do
    if Enum.any?(scene.nodes, &is_map_key(&1.extras, "collision")),
      do: scene,
      else: %{scene | nodes: scene.nodes ++ nodes(scene)}
  end

  defp nodes(scene) do
    frames = Scene.world_frames(scene)
    owners = owners(scene)
    names = scene.nodes |> Enum.map(& &1.name) |> List.to_tuple()
    bones = MapSet.new(Enum.flat_map(scene.skins, & &1.joints))

    parts =
      scene.nodes
      |> Enum.with_index()
      |> Enum.flat_map(&pieces(&1, scene, frames, owners))
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> up(scene, owners)

    for {owner, pieces} <- Enum.sort(parts),
        hulls = if(owner in bones, do: [pieces |> whole() |> corners()], else: pieces |> near() |> cut() |> join()),
        {points, i} <- Enum.with_index(hulls, 1) do
      %Node{
        name: elem(names, owner) <> if(length(hulls) == 1, do: "", else: "_#{i}") <> "-convcolonly",
        parent: owner,
        primitives: [mesh(points, frames[owner])],
        extras: %{"collision" => "hull"}
      }
    end
  end

  # --- The parts that move ------------------------------------------------------------

  # The node that each node moves with: itself, when it is a joint, a bone or a node of a clip.
  defp owners(scene) do
    moves =
      MapSet.new(
        Enum.flat_map(scene.skins, & &1.joints) ++
          for(a <- scene.animations, c <- a.channels, c.path != :weights, do: c.node) ++
          for({n, i} <- Enum.with_index(scene.nodes), n.extras["role"], do: i)
      )

    scene.nodes
    |> Enum.with_index()
    |> Enum.reduce(%{}, fn {n, i}, acc ->
      Map.put(acc, i, if(n.parent == nil or i in moves, do: i, else: acc[n.parent]))
    end)
  end

  # The pieces of a very small part go with the part that holds it (the last parts first).
  defp up(parts, _scene, _owners) when parts == %{}, do: parts

  defp up(parts, scene, owners) do
    least = @small * (parts |> Map.values() |> Enum.concat() |> whole() |> box())
    parents = scene.nodes |> Enum.map(& &1.parent) |> List.to_tuple()

    Enum.reduce((tuple_size(parents) - 1)..0//-1, parts, fn i, parts ->
      parent = elem(parents, i)

      if parent != nil and is_map_key(parts, i) and box(whole(parts[i])) < least do
        {pieces, parts} = Map.pop(parts, i)
        Map.update(parts, owners[parent], pieces, &(pieces ++ &1))
      else
        parts
      end
    end)
  end

  # --- The pieces ---------------------------------------------------------------------

  # A piece is `%{far, triangles}`: its farthest distance in each direction, and its triangles (three
  # points each) in the axes of the model. The pieces of a node come each with the part that it moves with.
  defp pieces({%Node{primitives: []}, _i}, _scene, _frames, _owners), do: []

  defp pieces({%Node{skin: nil} = n, i}, _scene, frames, owners) do
    apart = Enum.flat_map(n.primitives, &apart(Scene.positions(&1), &1.indices))

    for copy <- n.instances || [%Frame{}], frame = Frame.compose(frames[i], copy), triangles <- apart do
      {owners[i], piece(for t <- triangles, do: Enum.map(t, &Frame.point(frame, &1)))}
    end
  end

  # The points of a skin, each at its place at rest with the bone that holds it the most.
  defp pieces({%Node{skin: skin} = n, _i}, scene, frames, _owners) do
    %{joints: joints, inverse_bind: inverse} = Enum.at(scene.skins, skin)
    bones = Enum.zip_with(joints, inverse, &{&1, Frame.compose(frames[&1], &2)}) |> List.to_tuple()

    n.primitives
    |> Enum.flat_map(fn p -> Enum.zip([p.positions, p.joints, p.weights]) end)
    |> Enum.group_by(fn {_, js, ws} -> elem(js, Enum.max_by(0..3, &elem(ws, &1))) end, &elem(&1, 0))
    |> Enum.map(fn {j, points} ->
      {bone, frame} = elem(bones, j)
      {bone, piece([Enum.map(points, &Frame.point(frame, &1))])}
    end)
  end

  # The triangles of the pieces of a mesh that are apart: two triangles with a point at one place are together.
  defp apart(positions, indices) do
    places = Enum.map(positions, fn {x, y, z} -> {round(x * 1.0e5), round(y * 1.0e5), round(z * 1.0e5)} end)

    {names, _} =
      Enum.map_reduce(places, %{}, fn p, seen ->
        {Map.get(seen, p, map_size(seen)), Map.put_new(seen, p, map_size(seen))}
      end)

    {names, points} = {List.to_tuple(names), List.to_tuple(positions)}
    triangles = Enum.chunk_every(indices, 3)

    roots =
      Enum.reduce(triangles, %{}, fn [a, b, c], roots ->
        a = elem(names, a)
        roots |> tie(a, elem(names, b)) |> tie(a, elem(names, c))
      end)

    triangles
    |> Enum.group_by(fn [a | _] -> root(roots, elem(names, a)) end, fn t -> Enum.map(t, &elem(points, &1)) end)
    |> Map.values()
  end

  defp tie(roots, a, b) do
    {r, s} = Enum.min_max([root(roots, a), root(roots, b)])
    roots = if r == s, do: roots, else: Map.put(roots, s, r)
    roots |> short(a, r) |> short(b, r)
  end

  defp root(roots, a) do
    case roots do
      %{^a => b} -> root(roots, b)
      _ -> a
    end
  end

  defp short(roots, a, a), do: roots
  defp short(roots, a, root), do: Map.put(roots, a, root)

  defp piece([[first | _] | _] = triangles) do
    far =
      for d <- @directions,
          do: Enum.reduce(triangles, Vec.dot(d, first), &Enum.reduce(&1, &2, fn p, h -> max(h, Vec.dot(d, p)) end))

    %{far: far, triangles: triangles}
  end

  defp union(a, b), do: %{far: Enum.zip_with(a.far, b.far, &max/2), triangles: a.triangles ++ b.triangles}

  # All the pieces as one.
  defp whole([piece | rest]), do: Enum.reduce(rest, piece, &union/2)

  # The smallest of the seven boxes around a piece.
  defp box(%{far: far}), do: least(far, :infinity)

  defp least([], best), do: best
  defp least([a, b, c, d, e, f | rest], best), do: least(rest, min(best, (a + b) * (c + d) * (e + f)))

  # The corners of the hull of a piece.
  defp corners(%{triangles: triangles}), do: triangles |> Enum.concat() |> Enum.uniq() |> solid() |> corners_of()

  defp corners_of(points), do: points |> hull() |> Enum.flat_map(&Tuple.to_list/1) |> Enum.uniq()

  # The pieces of a wall of bricks: those in a cell of a grid are one, with larger cells until there are few.
  defp near(pieces, cells \\ 32)
  defp near(pieces, _cells) when length(pieces) <= @pieces, do: pieces

  defp near(pieces, cells) do
    [a, b, c, d, e, f | _] = whole(pieces).far
    side = Enum.max([a + b, c + d, e + f]) / cells

    pieces
    |> Enum.group_by(fn %{far: [a, b, c, d, e, f | _]} ->
      {floor((a - b) / 2 / side), floor((c - d) / 2 / side), floor((e - f) / 2 / side)}
    end)
    |> Enum.sort()
    |> Enum.map(fn {_, list} -> whole(list) end)
    |> near(cells / 1.5)
  end

  # --- The cut of a piece -----------------------------------------------------------------

  # The corners of the pieces, those with much empty space in halves.
  defp cut(pieces) do
    hulls = Enum.map(pieces, &corners/1)
    gain = @gain * volume(Enum.concat(hulls))

    pieces
    |> Enum.zip(hulls)
    |> Enum.flat_map(fn {piece, corners} ->
      if volume(corners) > gain, do: halves([best(piece.triangles, corners)], gain), else: [corners]
    end)
  end

  # The piece whose cut takes away the most goes first.
  defp halves(pieces, gain) do
    {most, _, triangles, {axis, at}} = first = Enum.max_by(pieces, &elem(&1, 0))

    if most > gain and length(pieces) < @most do
      new =
        for under <- [true, false],
            half = Enum.flat_map(triangles, &half(&1, under, axis, at)),
            do: best(half, corners(%{triangles: half}))

      halves(new ++ (pieces -- [first]), gain)
    else
      Enum.map(pieces, &elem(&1, 1))
    end
  end

  # The best cut of a piece: `{gain, corners, triangles, {axis, at}}`.
  defp best(triangles, corners) do
    volume = volume(corners)
    points = triangles |> Enum.concat() |> Enum.uniq()

    {gain, cut} =
      for axis <- 0..2, reduce: {0.0, {0, 0.0}} do
        most -> max(most, best(volume, points, triangles, axis))
      end

    {gain, corners, triangles, cut}
  end

  # The points in slabs, each with the corners of its hull only.
  defp best(volume, points, triangles, axis) do
    {low, high} = points |> Enum.map(&elem(&1, axis)) |> Enum.min_max()
    step = max(high - low, 1.0e-6) / @places
    slabs = Enum.group_by(points, &min(floor((elem(&1, axis) - low) / step), @places - 1))
    slabs = for i <- 0..(@places - 1), do: slabs |> Map.get(i, []) |> few()

    for i <- 1..(@places - 1),
        at = low + i * step,
        plane = few(crossing(triangles, axis, at)),
        reduce: {0.0, {axis, 0.0}} do
      most ->
        {left, right} = Enum.split(slabs, i)
        [a, b] = for side <- [left, right], do: volume(Enum.concat([plane | side]))
        max(most, {volume - a - b, {axis, at}})
    end
  end

  # (A short list stays: its hull costs more.)
  defp few(points) when length(points) < 40, do: points
  defp few(points), do: points |> solid() |> corners_of()

  defp crossing(triangles, axis, at) do
    Enum.uniq(
      for t <- triangles, {p, q} <- sides(t), elem(p, axis) < at != elem(q, axis) < at, do: between(p, q, axis, at)
    )
  end

  defp sides([a, b, c]), do: [{a, b}, {b, c}, {c, a}]

  # (The same point from the two sides of an edge.)
  defp between(p, q, axis, at) do
    {p, q} = Enum.min_max([p, q])
    Vec.lerp(p, q, (at - elem(p, axis)) / (elem(q, axis) - elem(p, axis)))
  end

  # The part of a triangle on one side of a plane, as triangles.
  defp half(t, under, axis, at) do
    corners =
      Enum.flat_map(sides(t), fn {p, q} ->
        {i, j} = {elem(p, axis) < at == under, elem(q, axis) < at == under}
        if(i, do: [p], else: []) ++ if(i != j, do: [between(p, q, axis, at)], else: [])
      end)

    case corners do
      [] -> []
      [_, _, _] -> [corners]
      [a, b, c, d] -> [[a, b, c], [a, c, d]]
    end
  end

  # --- The join of the pieces -----------------------------------------------------------

  # Two pieces at a time become one, first those that fill the least space for nothing: first by their
  # boxes (fast) until there are few, and then by their hulls. (A piece is the corners of its hull.)
  defp join(pieces) do
    boxes = for points <- pieces, do: piece([points])

    boxes
    |> Enum.map(&{&1, 1.0})
    |> join(&union/2, &box/1, box(whole(boxes)), 0, @few)
    |> Enum.map(fn {%{triangles: lists}, part} -> {lists |> Enum.concat() |> corners_of(), part} end)
    |> join(&corners_of(&1 ++ &2), &volume/1, volume(Enum.concat(pieces)), @waste, @most)
    |> Enum.map(&elem(&1, 0))
  end

  # (Each piece comes and goes with the part of its volume that is full.)
  defp join([one], _add, _volume, _all, _waste, _most), do: [one]

  defp join(pieces, add, volume, all, waste, most) do
    # Two pieces as one: `{piece, full, space, both}`, the part of its volume that the pieces fill, the
    # rest, and all of it. (With little space it is full: the joints of a wall do not add up.)
    both = fn {p, v}, {q, w} ->
      piece = add.(p, q)
      both = volume.(piece)
      full = min(both, v + w)
      {piece, if(both - full <= both / 5, do: both, else: full), both - full, both}
    end

    # Too much space: more than this part of all, or more than half of the two; a crumb is never too much.
    far? = fn {_, _, space, both} -> space > @crumb * all and (space > waste * all or space > both / 2) end
    pieces = pieces |> Enum.with_index() |> Map.new(fn {{p, part}, i} -> {i, {p, part * volume.(p)}} end)
    pairs = for {i, p} <- pieces, {j, q} <- pieces, i < j, into: %{}, do: {{i, j}, both.(p, q)}

    for {_, {p, full}} <- pieces |> pairs(pairs, both, far?, most) |> Enum.sort_by(&elem(&1, 0)),
        do: {p, full / volume.(p)}
  end

  defp pairs(pieces, _pairs, _both, _far?, _most) when map_size(pieces) == 1, do: pieces

  defp pairs(pieces, pairs, both, far?, most) do
    {{i, j}, {piece, full, _, _} = pair} =
      Enum.min_by(pairs, fn {ij, {_, _, space, _} = pair} -> {far?.(pair), space, ij} end)

    if not far?.(pair) or map_size(pieces) > most do
      pieces = Map.drop(pieces, [i, j])
      pairs = Map.reject(pairs, fn {{a, b}, _} -> a in [i, j] or b in [i, j] end)
      more = for {k, r} <- pieces, into: %{}, do: {{min(i, k), max(i, k)}, both.({piece, full}, r)}
      pairs(Map.put(pieces, i, {piece, full}), Map.merge(pairs, more), both, far?, most)
    else
      pieces
    end
  end

  # --- The hull ---------------------------------------------------------------------------

  # The mesh of the hull of points, in the axes of a node. (One normal for each corner: a corner is one
  # time in the file, and the physics reads no normal.)
  defp mesh(points, frame) do
    points = Enum.map(points, &local(frame, &1))
    middle = Vec.mean(points)

    %Primitive{} =
      Scene.primitive(:collision, for({a, b, c} <- hull(points), p <- [a, b, c], do: {p, Vec.norm(Vec.sub(p, middle))}))
  end

  # (The axes of a frame are at right angles, and can have a scale.)
  defp local(%Frame{x: x, y: y, z: z, at: at}, p) do
    d = Vec.sub(p, at)
    {Vec.dot(d, x) / Vec.dot(x, x), Vec.dot(d, y) / Vec.dot(y, y), Vec.dot(d, z) / Vec.dot(z, z)}
  end

  # The volume of the hull of points.
  defp volume([]), do: 0.0

  defp volume([o | _] = points) do
    Enum.sum_by(points |> solid() |> hull(), fn {a, b, c} ->
      Vec.dot(Vec.sub(a, o), Vec.cross(Vec.sub(b, o), Vec.sub(c, o))) / 6
    end)
  end

  # The points of a sheet or a wire with a thickness, so that they have a volume; else the points.
  defp solid(points) do
    [a, b, c, _] = first(points)
    {u, d} = {Vec.sub(b, a), @thin / 2}
    n = Vec.cross(u, Vec.sub(c, a))

    cond do
      Vec.len(u) < @thin / 2 ->
        for {x, y, z} <- points, i <- [-d, d], j <- [-d, d], k <- [-d, d], do: {x + i, y + j, z + k}

      Vec.len(n) < @thin / 2 * Vec.len(u) ->
        points |> wide(Vec.perpendicular(Vec.norm(u)), d) |> solid()

      thin?(points, Vec.norm(n)) ->
        wide(points, Vec.norm(n), d)

      true ->
        points
    end
  end

  defp thin?(points, n) do
    {low, high} = points |> Enum.map(&Vec.dot(n, &1)) |> Enum.min_max()
    high - low < @thin / 2
  end

  defp wide(points, n, d), do: Enum.flat_map(points, &[Vec.add(&1, Vec.scale(n, d)), Vec.sub(&1, Vec.scale(n, d))])

  @doc """
  The triangles of the convex hull of points that are not all in one plane:
  `{a, b, c}`, with the side to the outside. A point can be out of the hull
  by about 1 % of its length and 10 % of its thickness (the way of quickhull: the farthest point out of a
  triangle is the next corner).
  """
  def hull(points) do
    [a, b, c, d] = start = first(points)
    size = Vec.len(Vec.sub(a, b))
    n = Vec.norm(Vec.cross(Vec.sub(b, a), Vec.sub(c, a)))
    # (A door keeps its thickness: 1 % of its length is too much.)
    near = min(@near * size, @near * 10 * abs(Vec.dot(n, Vec.sub(d, a))))
    middle = Vec.mean(start)
    faces = for {a, b, c} <- [{a, b, c}, {a, b, d}, {a, c, d}, {b, c, d}], do: plane(out(a, b, c, middle))
    faces |> give(points, near) |> grow([], near, 1.0e-9 * size)
  end

  # Four points that are far from each other.
  defp first([p | _] = points) do
    a = Enum.max_by(points, &Vec.len(Vec.sub(&1, p)))
    b = Enum.max_by(points, &Vec.len(Vec.sub(&1, a)))
    u = Vec.sub(b, a)
    c = Enum.max_by(points, &Vec.len(Vec.cross(Vec.sub(&1, a), u)))
    n = Vec.cross(u, Vec.sub(c, a))
    [a, b, c, Enum.max_by(points, &abs(Vec.dot(n, Vec.sub(&1, a))))]
  end

  defp out(a, b, c, inside) do
    n = Vec.cross(Vec.sub(b, a), Vec.sub(c, a))
    if Vec.dot(n, Vec.sub(inside, a)) < 0, do: {a, b, c}, else: {a, c, b}
  end

  # A triangle: `{normal, height, corners}`.
  defp plane({a, b, c} = t) do
    n = Vec.norm(Vec.cross(Vec.sub(b, a), Vec.sub(c, a)))
    {n, Vec.dot(n, a), t}
  end

  # The triangles, each with the points that are out of it, the farthest first (a point goes to one of them).
  defp give(faces, points, near) do
    {given, _} =
      Enum.map_reduce(faces, points, fn {n, h, _} = face, points ->
        {out, rest} = points |> Enum.map(&{Vec.dot(n, &1) - h, &1}) |> Enum.split_with(&(elem(&1, 0) > near))
        {{face, out |> Enum.sort(:desc) |> Enum.map(&elem(&1, 1))}, Enum.map(rest, &elem(&1, 1))}
      end)

    given
  end

  # The next corner takes the place of the triangles that it sees.
  defp grow([], done, _near, _least), do: for({{_, _, t}, _} <- done, do: t)
  defp grow([{_, []} = face | rest], done, near, least), do: grow(rest, [face | done], near, least)

  defp grow([{_, [p | _]} | _] = faces, done, near, least) do
    sees? = fn {{n, h, _}, _} -> Vec.dot(n, p) - h > least end
    {seen, faces} = Enum.split_with(faces, sees?)
    {more, done} = Enum.split_with(done, sees?)
    edges = for {{_, _, {a, b, c}}, _} <- seen ++ more, e <- [{a, b}, {b, c}, {c, a}], do: e
    all = MapSet.new(edges)
    new = for {a, b} <- edges, {b, a} not in all, do: plane({a, b, p})
    points = for {_, out} <- seen, q <- out, q != p, do: q
    grow(give(new, points, near) ++ faces, done, near, least)
  end
end
