defmodule World.ConstructionTest do
  use ExUnit.Case, async: true

  alias World.{Assembly, Build, BuildSpec, Catalog, Construction, Detail, Log, Mesh, Part, Port}

  @moduletag :tmp_dir

  # A job of a model of the catalog, with an id of its own.
  defp job(name, opts) do
    {:ok, fun} = Catalog.fetch(name)
    id = "#{name}-#{System.unique_integer([:positive])}"
    Map.merge(%{id: id, item: fn level -> Detail.with(level, fun) end}, Map.new(opts))
  end

  defp glb(name, level) do
    {:ok, fun} = Catalog.fetch(name)
    Detail.with(level, fun) |> Build.glb(level: level)
  end

  defp kinds(log), do: Enum.map(Log.events(log), & &1.kind)

  # A part of a fine sphere: its triangles need about 7.6 MB of heap.
  defp heavy do
    sphere = Detail.with(:near, fn -> World.Shape.sphere(1.0, :concrete, rings: 48, sides: 48) end)
    Part.new("heavy", :part, [sphere], [Port.new("o", {0.0, 0.0, 0.0}, {0, 0, 1})])
  end

  # The most tasks that ran at one time in a log.
  defp most(log) do
    {_, most} =
      Enum.reduce(Log.events(log), {0, 0}, fn
        %{kind: "task_started"}, {n, m} -> {n + 1, max(m, n + 1)}
        %{kind: "task_done"}, {n, m} -> {n - 1, m}
        _, acc -> acc
      end)

    most
  end

  # The memory of the edge is 128 MB for all of the VM (docs/factory.md): a construction that is done,
  # and the result that it sends, keep no model. (A person at near is 13 MB of terms; the construction
  # kept them for its 5 minutes after its end, and its reply copied them.)
  test "a construction that is done keeps no model: its result and the construction that lingers have the plan with the names only" do
    item = heavy()
    id = "heavy-#{System.unique_integer([:positive])}"
    {:ok, ^id} = World.build(%{id: id, item: fn _level -> item end})
    assert {:ok, r} = World.await(id)
    assert r.plan.tasks != [] and Enum.all?(r.plan.tasks, &is_binary(&1.item))
    # (With the item in it, the plan is as large as the item.)
    {model, plan} = {:erts_debug.flat_size(item), :erts_debug.flat_size(r.plan)}
    assert plan * 100 < model, "#{plan} words, and the model #{model}"

    # It lingers for the elements of a watcher that comes late, with its heap collected.
    [{pid, _}] = Registry.lookup(World.Names, {:elements, id})
    s = :sys.get_state(pid)
    assert s.over and s.item == nil and s.plan == r.plan
    {:memory, bytes} = Process.info(pid, :memory)
    assert bytes < 2_000_000, "#{bytes} B"
  end

  test "the people build the wall of bricks element by element: the bytes of a build with no world, with one worker and with eight",
       %{tmp_dir: dir} do
    expected = glb("wall_brick_sample", :near)
    {:ok, fun} = Catalog.fetch("wall_brick_sample")
    elements = length(Build.elements(fun.(), :near))

    for workers <- [1, 8] do
      {:ok, id} = World.build(job("wall_brick_sample", budget: %{"workers" => workers}))
      assert {:ok, r} = World.await(id)
      assert r.glb == expected and r.level == :near
      assert Log.check(r.log) == :ok
      kinds = kinds(r.log)
      assert hd(kinds) == "requested" and Enum.take(kinds, -2) == ["done", "run_done"]
      assert Enum.count(kinds, &(&1 == "element")) == elements
      assert Enum.count(kinds, &(&1 == "task_done")) == length(r.plan.tasks)
      assert Enum.count(kinds, &(&1 == "hired")) in 1..workers
      assert most(r.log) <= workers
      # Each part of the wall has its GLB once: the bricks share one.
      assert map_size(r.glbs) < elements
      assert BuildSpec.replay([r.log], Path.join(dir, "#{workers}")) == :ok
    end
  end

  test "the replay fails on a log with an event less, and on a task made again in the fault model", %{tmp_dir: dir} do
    {:ok, id} = World.build(job("wall_brick_sample", budget: %{"workers" => 1}))
    {:ok, %{log: log}} = World.await(id)
    events = Log.events(log)
    with_events = fn list -> %{log | events: Enum.reverse(list)} end

    # With no end of the first task, its person is still busy at its next task.
    first = Enum.find_index(events, &(&1.kind == "task_done"))

    assert {:error, {:diverged, %{kind: "task_started"}}} =
             BuildSpec.replay([with_events.(List.delete_at(events, first))], Path.join(dir, "less"))

    # The first task again, after its end: the fault model lets it start.
    # The copies have the wall time of the end that they follow: the
    # replay takes the events in the order of their wall time.
    at = Enum.at(events, first)

    again =
      for e <- Enum.take(Enum.filter(events, &(&1.kind in ["task_started", "task_done"])), 2),
          do: %{e | wall: at.wall, at: at.at}

    {head, tail} = Enum.split(events, first + 1)
    twice = with_events.(head ++ again ++ tail)
    assert {:error, {:violated, "MadeOnce", _}} = BuildSpec.replay([twice], Path.join(dir, "twice"), guard: false)
  end

  test "with a budget of one person, a construction gives back its free person for a task of another trade", %{
    tmp_dir: dir
  } do
    o = Port.new("o", {0, 0, 0}, {0, 0, 1})
    box = fn name -> Part.new(name, :part, [World.Shape.box({0, 0, 0}, {0.1, 0.1, 0.1}, :steel)], [o]) end
    wheel = %{Assembly.new("wheel", box.("rim"), root: "rim") | kind: :wheel}

    van =
      %{Assembly.new("van", box.("body"), root: "body") | kind: :vehicle}
      |> Assembly.add("wheel", wheel, at: "o", port: "o")
      |> Assembly.add("door", box.("door"), at: "o", port: "o")

    {:ok, id} =
      World.build(%{id: "van-#{System.unique_integer([:positive])}", item: fn _ -> van end, budget: %{"workers" => 1}})

    assert {:ok, r} = World.await(id)
    assert r.glb == Build.glb(van)

    # The mechanic, then the wheelwright in its place, then a mechanic again.
    trades = for %{kind: "hired", data: %{"trade" => t}} <- Log.events(r.log), do: t
    assert trades == ["mechanic", "wheelwright", "mechanic"]
    assert "released" in kinds(r.log)
    assert BuildSpec.replay([r.log], dir) == :ok
  end

  test "two constructions at one time share the people, and each gives its bytes", %{tmp_dir: dir} do
    expected = glb("wall_brick_sample", :near)
    jobs = for _ <- 1..2, do: job("wall_brick_sample", budget: %{"workers" => 2})
    ids = for j <- jobs, do: elem(World.build(j), 1)

    for {id, i} <- Enum.with_index(ids) do
      assert {:ok, r} = World.await(id)
      assert r.glb == expected
      assert BuildSpec.replay([r.log], Path.join(dir, "#{i}")) == :ok
    end
  end

  @tag timeout: 300_000
  test "the statue on Núi Nhỏ at the level far: the bytes of a build with no world" do
    {:ok, id} = World.build(job("tuong_chua_kito_vua_cong_truong", level: :far))
    assert {:ok, r} = World.await(id)
    assert r.glb == glb("tuong_chua_kito_vua_cong_truong", :far)
  end

  test "the budget of triangles: the level that fits, or a stop" do
    {:ok, fun} = Catalog.fetch("wall_brick_sample")
    near = Construction.estimate(Detail.with(:near, fun), :near)
    mid = Construction.estimate(Detail.with(:mid, fun), :mid)
    assert mid < near

    {:ok, id} = World.build(job("wall_brick_sample", budget: %{"triangles" => near - 1}))
    assert {:ok, %{level: :mid} = r} = World.await(id)
    assert r.glb == glb("wall_brick_sample", :mid)

    {:ok, id} = World.build(job("wall_brick_sample", budget: %{"triangles" => 1}))
    assert World.await(id) == {:error, {:stopped, "triangles"}}
  end

  test "the budget of seconds: the construction stops at its deadline, with no model, and its log replays",
       %{tmp_dir: dir} do
    World.watch(:world)
    {:ok, id} = World.build(job("wall_brick_sample", budget: %{"seconds" => 0}))
    assert World.await(id) == {:error, {:stopped, "seconds"}}

    # The events of the construction from the stream of the world, as a log.
    events = collect(id, [])
    assert %{kind: "stopped", data: %{"reason" => "seconds"}} = List.last(events)
    log = %Log{clock: World.Clock.new(), events: Enum.reverse(events)}
    assert BuildSpec.replay([log], dir) == :ok
  end

  # The events of a construction from the stream of the world, to its stop.
  defp collect(id, events) do
    receive do
      {:world, %{"order" => ^id, "id" => n} = e} when is_integer(n) ->
        events =
          events ++
            [%Log.Event{at: e["at"], wall: e["wall"], kind: e["kind"], order: id, who: e["who"], data: e["data"]}]

        if e["kind"] == "stopped", do: events, else: collect(id, events)
    after
      5_000 -> flunk("no stop")
    end
  end

  test "a task that fails stops the construction with its message" do
    bad = %Mesh{points: [], faces: [[0, 1, 2]], material: :paint}
    o = Port.new("o", {0, 0, 0}, {0, 0, 1})

    item =
      Assembly.new("bad", Part.new("base", :part, [], [o]), root: "base")
      |> Assembly.add("p", Part.new("p", :part, [bad], [o]), at: "o", port: "o")

    {:ok, id} = World.build(%{id: "bad-#{System.unique_integer()}", item: fn _ -> item end})
    assert {:error, {:failed, message}} = World.await(id)
    assert is_binary(message)
  end

  test "the budget of memory: each person has its part for the heap of a task, and a task over it fails" do
    {:ok, id} = World.build(job("wall_brick_sample", budget: %{"workers" => 2, "memory_mb" => 256}))
    assert {:ok, r} = World.await(id)
    assert r.glb == glb("wall_brick_sample", :near)

    big = fn _ -> Assembly.new("heavy", heavy(), root: "heavy") end

    {:ok, id} =
      World.build(%{id: "heavy-#{System.unique_integer([:positive])}", item: big, budget: %{"memory_mb" => 1}})

    assert World.await(id, 60_000) == {:error, {:failed, "memory"}}
  end

  test "a person that stops gives its task back, and another person makes it" do
    j = job("wall_brick_sample", budget: %{"workers" => 1})
    World.watch(j.id)
    {:ok, id} = World.build(j)
    # (The first task can start after the 100 ms of assert_receive when other work is on the cores.)
    assert_receive {:world, %{"kind" => "task_started", "who" => who}}, 10_000
    Process.exit(:erlang.list_to_pid(String.to_charlist(who)), :kill)
    assert {:ok, r} = World.await(id)
    assert r.glb == glb("wall_brick_sample", :near)
  end

  test "the result of a person that stopped after it sent it does not count: another person makes the task" do
    j = job("wall_brick_sample", budget: %{"workers" => 1})
    {:ok, id} = World.build(j)
    [{pid, _}] = Registry.lookup(World.Names, id)
    send(pid, {:done, spawn(fn -> :ok end), "origin", %{triangles: %{}, glbs: %{}}})
    assert {:ok, r} = World.await(id)
    assert r.glb == glb("wall_brick_sample", :near)
  end

  test "a second job of the same build gets the same result; a person that it does not need goes back" do
    j = job("wall_brick_sample", budget: %{"workers" => 1})
    {:ok, id} = World.build(j)
    [{pid, _}] = Registry.lookup(World.Names, id)
    assert Process.get_label(pid) == {:construction, id}
    me = self()
    spawn(fn -> send(me, {:second, World.build(j), World.await(id)}) end)

    # A person that comes with no request goes back to the census.
    ref = World.Person.hire(:joiner)
    assert_receive {:hired, ^ref, p}
    send(pid, {:hired, make_ref(), p})

    assert {:ok, r} = World.await(id)
    assert_receive {:second, {:ok, ^id}, {:ok, ^r}}, 10_000
    World.Person.release(p)
  end

  test "a build whose construction ends at the join is built again" do
    id = "gone-#{System.unique_integer([:positive])}"
    me = self()

    # A process with the name of the build that ends when the job asks to join.
    spawn(fn ->
      Registry.register(World.Names, id, nil)
      send(me, :named)

      receive do
        {:"$gen_call", _, _} -> exit(:normal)
      end
    end)

    assert_receive :named
    {:ok, fun} = Catalog.fetch("wall_brick_sample")
    assert {:ok, ^id} = World.build(%{id: id, item: fn level -> Detail.with(level, fun) end})
    assert {:ok, _} = World.await(id)
  end

  test "after its end, a construction keeps its elements for a time, and a deadline then changes nothing" do
    # (The test sends the deadline, the cancel and the end of the time
    # itself, in this order, so the speed of the computer changes nothing:
    # the timers of the budget and of the time are long.)
    Application.put_env(:world, Construction, linger: 3_600_000)
    on_exit(fn -> Application.delete_env(:world, Construction) end)
    {:ok, id} = World.build(job("wall_brick_sample", level: :far, budget: %{"seconds" => 3_600}))
    assert {:ok, %{glbs: glbs}} = World.await(id)
    [{pid, _}] = Registry.lookup(World.Names, {:elements, id})
    [key | _] = Map.keys(glbs)
    assert Construction.element(id, key) == {:ok, glbs[key]}
    assert Construction.element(id, 999) == :none

    # The deadline and a cancel come after the end: the construction keeps
    # its elements until its time.
    send(pid, :deadline)
    send(pid, :cancel)
    _ = :sys.get_state(pid)
    assert Process.alive?(pid)
    assert Construction.element(id, key) == {:ok, glbs[key]}

    # The end of its time (the message of its timer).
    ref = Process.monitor(pid)
    send(pid, :close)
    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}
    assert Construction.element(id, 0) == :none
  end

  test "a second build of the same id ends at once when the first one keeps the elements" do
    # At near, with one worker: the second build still runs at its lookup.
    j = job("wall_brick_sample", level: :near, budget: %{"workers" => 1})
    {:ok, id} = World.build(j)
    assert {:ok, first} = World.await(id)
    [{keeper, _}] = Registry.lookup(World.Names, {:elements, id})

    {:ok, ^id} = World.build(j)
    [{second, _}] = Registry.lookup(World.Names, id)
    ref = Process.monitor(second)
    assert {:ok, again} = World.await(id)
    assert again.glb == first.glb
    assert_receive {:DOWN, ^ref, :process, ^second, :normal}
    assert [{^keeper, _}] = Registry.lookup(World.Names, {:elements, id})
  end

  test "an element of a construction that ends at the request is not there" do
    id = "ends-#{System.unique_integer([:positive])}"
    me = self()

    spawn(fn ->
      Registry.register(World.Names, id, nil)
      send(me, :named)

      receive do
        {:"$gen_call", _, _} -> exit(:normal)
      end
    end)

    assert_receive :named
    assert Construction.element(id, 0) == :none
  end

  test "await gives a timeout when no result comes" do
    assert World.await("nothing", 0) == {:error, :timeout}
  end

  test "the work of the construction grows with the tasks, not with their square (plan 0007, R3)" do
    work = fn length ->
      id = "row-#{length}-#{System.unique_integer([:positive])}"

      item = fn level ->
        World.Detail.with(level, fn -> World.Buildings.masonry_wall("row", "brick_vn", length, 1.5) end)
      end

      {:ok, ^id} = World.build(%{id: id, item: item, budget: %{"workers" => 4}})
      {:ok, %{log: log}} = World.await(id, 120_000)
      events = World.Log.events(log)
      tasks = Enum.count(events, &(&1.kind == "task_started"))
      {tasks, List.last(events).data["reductions"]}
    end

    {n, small} = work.(1.0)
    {n8, big} = work.(8.0)
    assert n8 >= 6 * n and n > 20
    # Linear work: the ratio of the work is about the ratio of the tasks
    # (the work of a walk of each waiting task at each event was 15 times
    # for 7 times the tasks).
    assert big / small < 1.5 * n8 / n
  end

  test "tasks of three trades, one person at a time: each trade gets its tasks in the order of the plan (plan 0023, R4)",
       %{
         tmp_dir: dir
       } do
    o = Port.new("o", {0, 0, 0}, {0, 0, 1})
    box = fn name -> Part.new(name, :part, [World.Shape.box({0, 0, 0}, {0.1, 0.1, 0.1}, :steel)], [o]) end
    root = %{Assembly.new("yard", box.("body"), root: "body") | kind: :vehicle}

    yard =
      for i <- 1..12, reduce: root do
        yard ->
          kind = Enum.at([:wheel, :vehicle, :furniture], rem(i, 3))
          thing = %{Assembly.new("thing", box.("rim"), root: "rim") | kind: kind}
          Assembly.add(yard, "thing_#{String.pad_leading("#{i}", 2, "0")}", thing, at: "o", port: "o")
      end

    for workers <- [1, 2, 8] do
      id = "yard-#{workers}-#{System.unique_integer([:positive])}"
      {:ok, ^id} = World.build(%{id: id, item: fn _ -> yard end, budget: %{"workers" => workers, "clock" => "fast"}})
      assert {:ok, r} = World.await(id)
      assert r.glb == Build.glb(yard)
      events = Log.events(r.log)
      [%{data: %{"tasks" => tasks}}] = Enum.filter(events, &(&1.kind == "plan_made"))
      started = for %{kind: "task_started", data: d} <- events, do: d["task"]
      assert Enum.sort(started) == Enum.sort(Enum.map(tasks, & &1["id"]))

      # The rims wait for no other trade: in each trade they start in the order of the plan.
      for {_trade, of_trade} <- Enum.group_by(tasks, & &1["trade"]) do
        ids = for t <- of_trade, t["id"] =~ ~r"^thing_.*/rim$", do: t["id"]
        assert Enum.filter(started, &(&1 in ids)) == ids
      end

      assert most(r.log) <= workers
      assert BuildSpec.replay([r.log], dir) == :ok
    end
  end

  test "the drafter makes the model in a process of its own: a cancel stops it at once, a pause waits for the plan, a crash fails the build" do
    wall = fn level -> World.Detail.with(level, fn -> World.Buildings.masonry_wall("row", "brick_vn", 0.5, 0.5) end) end

    # A model that takes long to make: the construction takes the cancel.
    id = "draft-#{System.unique_integer([:positive])}"
    {:ok, ^id} = World.build(%{id: id, item: fn _ -> Process.sleep(:infinity) end})
    # (The model never ends: only the cancel ends the construction.)
    :ok = World.cancel(id)
    assert {:error, {:stopped, "cancelled"}} = World.await(id, 30_000)

    # A pause while the drafter works comes after the plan.
    id = "draft-#{System.unique_integer([:positive])}"
    World.watch(id)
    {:ok, ^id} = World.build(%{id: id, item: fn level -> Process.sleep(100) && wall.(level) end})
    :ok = World.pause(id)
    assert_receive {:world, %{"kind" => "plan_made"}}, 5_000
    assert_receive {:world, %{"kind" => "paused"}}, 5_000
    :ok = World.resume(id)
    assert {:ok, %{log: log}} = World.await(id, 30_000)
    assert World.Log.check(log) == :ok

    # A model that raises: the build fails with its message.
    id = "draft-#{System.unique_integer([:positive])}"
    {:ok, ^id} = World.build(%{id: id, item: fn _ -> raise "no drawing" end})
    assert {:error, {:failed, "no drawing"}} = World.await(id, 30_000)
    id = "draft-#{System.unique_integer([:positive])}"
    {:ok, ^id} = World.build(%{id: id, item: fn _ -> exit(:gone) end})
    assert {:error, {:failed, ":gone"}} = World.await(id, 30_000)
    # A deadline while the drafter works.
    id = "draft-#{System.unique_integer([:positive])}"
    {:ok, ^id} = World.build(%{id: id, item: fn _ -> Process.sleep(:infinity) end, budget: %{"seconds" => 0.05}})
    assert {:error, {:stopped, "seconds"}} = World.await(id, 30_000)
  end

  test "the joiner joins the model in a process of its own: a crash fails the build, a cancel stops it, a pause waits for its end" do
    wall = fn level -> World.Detail.with(level, fn -> World.Buildings.masonry_wall("row", "brick_vn", 0.5, 0.5) end) end

    # The construction while its joiner works.
    joining = fn id ->
      [{pid, _}] = Registry.lookup(World.Names, id)

      wait = fn wait ->
        if Map.get(:sys.get_state(pid), :joiner),
          do: pid,
          else:
            (
              Process.sleep(5)
              wait.(wait)
            )
      end

      wait.(wait)
    end

    # A scene that raises: the build fails with its message.
    id = "join-#{System.unique_integer([:positive])}"
    {:ok, ^id} = World.build(%{id: id, item: wall, scene: fn _, _ -> raise "no scene" end})
    assert {:error, {:failed, message}} = World.await(id, 30_000)
    assert message =~ "no scene"

    # A cancel while the joiner works stops it at once.
    id = "join-#{System.unique_integer([:positive])}"
    {:ok, ^id} = World.build(%{id: id, item: wall, scene: fn _, _ -> Process.sleep(:infinity) end})
    joining.(id)
    :ok = World.cancel(id)
    assert {:error, {:stopped, "cancelled"}} = World.await(id, 30_000)

    # A pause while the joiner works waits for its end, and changes nothing after it.
    id = "join-#{System.unique_integer([:positive])}"

    {:ok, ^id} =
      World.build(%{id: id, item: wall, scene: fn item, opts -> Process.sleep(200) && Build.scene(item, opts) end})

    pid = joining.(id)
    :ok = World.pause(id)
    assert {:ok, %{glb: <<"glTF", _::binary>>}} = World.await(id, 30_000)
    assert Enum.find(1..2000, fn _ -> Map.get(:sys.get_state(pid), :deferred) == [] or (Process.sleep(5) && false) end)
    assert Process.alive?(pid)
  end
end
