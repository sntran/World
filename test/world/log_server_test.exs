defmodule World.Log.ServerTest do
  # The log of the node and its store. The store of the log is in the
  # environment of the application, so these tests do not run at one
  # time with the others.
  use ExUnit.Case, async: false

  alias World.Log.{Server, Store}
  alias World.{Clock, Log}

  @moduletag :tmp_dir
  @script Path.expand("../../scripts/log-store.mjs", __DIR__)

  defp with_store(file) do
    Application.put_env(:world, Store, program: @script, file: file)
    on_exit(fn -> Application.delete_env(:world, Store) end)
  end

  defp server(opts) do
    name = :"log_#{System.unique_integer([:positive])}"
    start_supervised!({Server, [name: name] ++ opts}, id: name)
    name
  end

  # The events after an id, as one list.
  defp past(after_id, server), do: Enum.to_list(Server.past(after_id, server))

  # An event of the construction `order`, of a kind.
  defp event(order, kind, n \\ 0) do
    {:ok, log} = Log.add(Log.new(Clock.new(start: 0)), kind, wall: n, order: order, who: "<0.1.0>")
    hd(log.events)
  end

  test "each event gets the next id, goes to the watchers of its construction and of the world, and stays in the memory" do
    s = server(store: false)
    order = "b#{System.unique_integer([:positive])}"
    World.watch(order)
    World.watch(:world)
    assert Server.last(s) == 0 and past(0, s) == []

    Server.publish(event(order, "requested"), s)
    Server.publish(event(order, "plan_made", 1), s)
    assert_receive {:world, %{"id" => 1, "kind" => "requested", "order" => ^order}}
    assert_receive {:world, %{"id" => 1, "kind" => "requested"}}
    assert_receive {:world, %{"id" => 2, "kind" => "plan_made"}}
    assert Server.last(s) == 2
    assert [%{"id" => 1}, %{"id" => 2}] = past(0, s)
    assert [%{"id" => 2}] = past(1, s)
    assert past(2, s) == []
    # The last events: the id before them.
    assert Server.tail(1, s) == 1 and Server.tail(2, s) == 0 and Server.tail(9, s) == 0
  end

  test "the memory keeps the last 2,000 events; with no store, the older events are not there" do
    s = server(store: false)
    for n <- 1..2_001, do: Server.publish(event("many", "requested", n), s)
    history = past(0, s)
    assert length(history) == 2_000 and hd(history)["id"] == 2
  end

  test "a publish takes the same work with 10 events in the log or 10,000 (plan 0007, R7)" do
    s = server(store: false)
    pid = Process.whereis(s)

    # The publishes are casts: a call first, so the work before is done.
    work = fn n ->
      Server.last(s)
      {:reductions, r0} = Process.info(pid, :reductions)
      for i <- 1..n, do: Server.publish(event("work", "requested", i), s)
      Server.last(s)
      {:reductions, r1} = Process.info(pid, :reductions)
      (r1 - r0) / n
    end

    for _ <- 1..10, do: Server.publish(event("work", "requested"), s)
    small = work.(200)
    for _ <- 1..10_000, do: Server.publish(event("work", "requested"), s)
    large = work.(200)
    assert large < small * 1.5
  end

  test "the store keeps each event in batches; a new log goes on from the last id, and reads the older events from the store",
       %{tmp_dir: dir} do
    with_store(Path.join(dir, "log.jsonl"))
    assert Store.on?()
    s = server([])

    # The log starts after 50 ids, and puts its start into the store.
    assert [%{"id" => 50, "kind" => "started"}] = past(0, s)

    # 60 events: a batch of 50 at once, and 10 after the time of a batch.
    for n <- 1..60, do: Server.publish(event("kept", "requested", n), s)
    assert Server.last(s) == 110
    assert Enum.find(1..2000, fn _ -> match?({:ok, [_]}, Store.read(109, 10)) or (Process.sleep(5) && false) end)

    stop_supervised!(s)
    again = server([])
    assert Server.last(again) == 160
    # The memory of the new log has its start only: the events come from the store.
    assert length(past(0, again)) == 62
    assert [%{"id" => 110}, %{"id" => 160, "kind" => "started"}] = past(109, again)
    assert Server.tail(3, again) == 108 and Server.tail(62, again) == 0

    # An event in the buffer goes into the store before a read of the store.
    Server.publish(event("kept", "done", 61), again)
    assert length(past(0, again)) == 63
  end

  # The log of a VM from a memory image (plan 0025, D1): it does not start,
  # and its state is older than the store. Here, the log `image` is the one
  # of the first VM, and the log `after` the one of a VM after it.
  test "a log from a memory image opens the store again before its first event or read: no id comes two times, and no event is hidden",
       %{tmp_dir: dir} do
    with_store(Path.join(dir, "log.jsonl"))
    image = server(check: 0)
    read = server(check: 0)
    assert Server.last(read) == 100
    later = server([])
    for n <- 1..60, do: Server.publish(event("later", "requested", n), later)
    assert length(past(0, later)) == 63 and Server.last(later) == 210

    # An event: the watchers get the new start, then the event after it.
    World.watch(:world)
    Server.publish(event("image", "requested"), image)
    assert_receive {:world, %{"id" => 260, "kind" => "started"}}
    assert_receive {:world, %{"id" => 261, "order" => "image"}}
    ids = Enum.map(past(0, image), & &1["id"])
    assert ids == [50, 100, 150] ++ Enum.to_list(151..210) ++ [260, 261]

    # A read: the events of the other VMs are there.
    assert Enum.map(past(200, read), & &1["id"]) == Enum.to_list(201..210) ++ [260, 261, 311]
  end

  test "in the time that an answer of the store holds, a log from a memory image writes over no event of the store", %{
    tmp_dir: dir
  } do
    with_store(Path.join(dir, "log.jsonl"))
    image = server(check: 3_600_000)
    later = server([])
    Server.publish(event("later", "requested"), later)
    assert Server.last(later) == 101 and length(past(0, later)) == 3

    # Its event has the id 51, and the store does not take it: the log opens the store again.
    Server.publish(event("image", "requested"), image)
    assert Enum.map(past(0, image), & &1["id"]) == [50, 100, 101, 151]
    Server.publish(event("image", "done"), image)
    assert %{"id" => 152, "kind" => "done"} = List.last(past(0, image))
  end

  test "the past comes in pages of the store with no gap, also when the memory of the log goes on during the read; the log keeps none of it",
       %{tmp_dir: dir} do
    file = Path.join(dir, "log.jsonl")
    line = &JSON.encode!(%{"id" => &1, "kind" => "requested", "order" => "old", "data" => %{}})
    File.write!(file, Enum.map_join(1..1_000, &(line.(&1) <> "\n")))
    with_store(file)
    s = server([])
    assert Server.last(s) == 1_050

    # Two full pages, then the memory. (One read with a limit gave the oldest events and the
    # memory: the events between them were not there.)
    ids = Enum.map(past(0, s), & &1["id"])
    assert ids == Enum.to_list(1..1_000) ++ [1_050]
    assert Enum.map(past(700, s), & &1["id"]) == Enum.to_list(701..1_000) ++ [1_050]

    # After the first event, the log gets more events than its memory keeps.
    ids =
      for e <- Server.past(0, s) do
        if e["id"] == 1, do: for(n <- 1..2_100, do: Server.publish(event("new", "requested", n), s))
        e["id"]
      end

    assert ids == Enum.to_list(1..1_000) ++ Enum.to_list(1_050..3_150)

    # The process of the log has no copy of the past.
    assert Process.info(Process.whereis(s), :total_heap_size) |> elem(1) < 10_000
  end

  test "a store that fails gives no older events, and the log goes on" do
    Application.put_env(:world, Store, program: "/bin/false")
    on_exit(fn -> Application.delete_env(:world, Store) end)
    assert Store.open("a") == :error and Store.check("a") == :error
    assert Store.tail(5) == :error
    assert Store.read(0, 10) == :error and Store.append("a", ["{}"]) == :error
    assert Store.append("a", []) == :ok

    s = server([])
    assert Server.last(s) == 0 and Server.tail(5, s) == 0 and past(0, s) == []
    Server.publish(event("lost", "requested"), s)
    assert [%{"id" => 1}] = past(0, s)

    # The memory does not keep the first event, and the store cannot give it.
    for n <- 1..2_000, do: Server.publish(event("lost", "requested", n), s)
    assert length(past(0, s)) == 2_000
  end

  test "with no program, the node has no store" do
    refute Store.on?()
  end
end
