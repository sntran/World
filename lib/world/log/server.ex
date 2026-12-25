defmodule World.Log.Server do
  @moduledoc """
  The log of the node (`docs/plans/0001-people-build-on-demand.md`, D18):
  each event of each construction, in the order that it comes, with an id
  that grows by one (the id of the event in the stream, for
  `Last-Event-ID`). It sends each event to the watchers of its
  construction and of the world (`World.Events`): `{:world, event}`,
  with the event as data (`World.Log.data/1` and its `"id"`).

  It keeps the last #{2_000} events in its memory (a table, ETS, ordered by
  id: a publish adds one event and takes away the oldest one, so it takes
  the same work with 10 events in the log or 10,000; plan 0007, D7, R7),
  and each event in the
  store of the log when the node has one (`World.Log.Store`), in
  batches: so a watcher that comes later gets the events of the past
  (`past/2`, `specs/Stream.tla`). A stop of the VM loses the events of the batch (fewer
  than #{50}), so a new log leaves #{50} ids after the last id of the
  store, and puts its first id into the store at once (the event
  `started`): an id never names two events (`specs/LogStore.tla`).

  A start of the VM does not always start this process: the runtime of the
  edge starts each new VM from a memory image of the first VM of its
  deploy, and the log in it has the last id of that VM. So the log asks
  the store if it is the log that opened it, before an event or a read
  that comes #{1_000} ms or more after the last answer of the store. When
  it is not, it opens the store again, as a new log does (plan 0025, D1).
  """
  use GenServer

  alias World.Log
  alias World.Log.Store

  @keep 2_000
  @batch 50
  @every 200
  # The time in ms that an answer of the store holds.
  @check 1_000
  # The events of one read of the store (150 KB).
  @page 500

  @doc """
  Start the log of the node. The options: `name` (`World.Log.Server` by
  default), `store` (keep the events in the store of the log;
  `World.Log.Store.on?/0` by default) and `check` (the time in ms that an
  answer of the store holds, #{1_000} by default).
  """
  def start_link(opts) do
    {name, opts} = Keyword.pop(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @doc "An event of a construction (a `World.Log.Event`) into the log of the node."
  def publish(event, server \\ __MODULE__), do: GenServer.cast(server, {:publish, event})

  @doc """
  The events after the id `after_id` (0: from the start), in the order of
  their ids, as a lazy stream: from the store in pages of #{@page} events, up
  to the events that the memory keeps, then from the memory. (A store that
  fails gives no events.)

  The process that calls reads the store, and it has one page at a time: as
  one list in the process of the log, a log of 10,000 events took 11 MB of
  the 60 MB of the VM at the edge, and kept them.
  """
  def past(after_id, server \\ __MODULE__) do
    Stream.resource(fn -> {:ask, after_id} end, &part(&1, server), fn _ -> :ok end)
  end

  # The next part of the past, and what comes after it.
  defp part({:ask, after_id}, server) do
    case GenServer.call(server, {:past, after_id}) do
      {:store, oldest} -> {[], {:store, after_id, oldest}}
      {:memory, events} -> {events, :end}
    end
  end

  defp part({:store, after_id, oldest}, _server) do
    lines = with :error <- Store.read(after_id, @page), do: {:ok, []}
    events = for line <- elem(lines, 1), e = JSON.decode!(line), e["id"] < oldest, do: e

    # (Fewer events than a page: the store has no more of them. The memory can keep fewer of the old events now.)
    if length(events) == @page,
      do: {events, {:store, List.last(events)["id"], oldest}},
      else: {events, {:ask, oldest - 1}}
  end

  defp part(:end, _server), do: {:halt, :end}

  @doc "The id of the last event."
  def last(server \\ __MODULE__), do: GenServer.call(server, :last)

  @doc """
  The id after which the last `count` events come (0 for fewer events), for
  `past/2`. (An event that is not in the store yet comes more: the past can
  have some events over `count`.)
  """
  def tail(count, server \\ __MODULE__) when count > 0 do
    with :store <- GenServer.call(server, {:tail, count}),
         :error <- Store.tail(count) do
      0
    else
      {:ok, id} -> id
      id -> id
    end
  end

  @impl true
  def init(opts) do
    store = Keyword.get_lazy(opts, :store, &Store.on?/0)
    Process.set_label(:log)

    s = %{last: 0, recent: :ets.new(:log_recent, [:ordered_set, :private]), buffer: [], timer: nil, store: store}
    {:ok, open(Map.merge(s, %{token: nil, checked: nil, check: Keyword.get(opts, :check, @check)}))}
  end

  # Open the store: the log goes on #{@batch} ids after the last id of the
  # store, with the event `started`, and its memory has only that event. (A
  # store that fails: the log goes on in its memory.)
  defp open(%{store: false} = s), do: s

  defp open(s) do
    token = Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)
    s = %{s | token: token, checked: now(), buffer: []}

    case Store.open(token) do
      {:ok, n} ->
        id = n + @batch
        started = %{"id" => id, "kind" => "started", "at" => 0, "wall" => World.Clock.wall()}
        started = Map.merge(started, %{"order" => nil, "who" => nil, "data" => %{}})
        Store.append(token, [JSON.encode!(started)])
        :ets.delete_all_objects(s.recent)
        :ets.insert(s.recent, {id, started})
        send_to(:world, started)
        %{s | last: id}

      _ ->
        s
    end
  end

  # The log as it is for the store now: a log from a memory image opens the store again.
  defp current(%{store: false} = s), do: s

  defp current(s) do
    if abs(now() - s.checked) < s.check do
      s
    else
      case Store.check(s.token) do
        :other -> open(s)
        _ -> %{s | checked: now()}
      end
    end
  end

  # (The time of the system: it goes on in a VM from a memory image.)
  defp now, do: System.system_time(:millisecond)

  @impl true
  def handle_cast({:publish, event}, s) do
    s = current(s)
    id = s.last + 1
    data = event |> Log.data() |> Map.put("id", id)
    for key <- [data["order"], :world], do: send_to(key, data)

    :ets.insert(s.recent, {id, data})
    if :ets.info(s.recent, :size) > @keep, do: :ets.delete(s.recent, :ets.first(s.recent))
    {:noreply, keep(%{s | last: id}, data)}
  end

  defp send_to(key, data) do
    Registry.dispatch(World.Events, key, fn watchers -> for {pid, _} <- watchers, do: send(pid, {:world, data}) end)
  end

  @impl true
  def handle_call({:past, after_id}, _from, s) do
    s = current(s)

    # The events that the memory does not keep are in the store, after the
    # events of the buffer go into it.
    if s.store and after_id + 1 < oldest(s) do
      s = flush(s)
      {:reply, {:store, oldest(s)}, s}
    else
      recent = :ets.select(s.recent, [{{:"$1", :"$2"}, [{:>, :"$1", after_id}], [:"$2"]}])
      # (The log gives the memory of this copy back at once.)
      {:reply, {:memory, recent}, s, :hibernate}
    end
  end

  def handle_call(:last, _from, s) do
    s = current(s)
    {:reply, s.last, s}
  end

  def handle_call({:tail, count}, _from, s) do
    s = current(s)

    cond do
      s.store ->
        {:reply, :store, s}

      :ets.info(s.recent, :size) <= count ->
        {:reply, 0, s}

      true ->
        {:reply,
         s.recent |> :ets.select_reverse([{{:"$1", :_}, [], [:"$1"]}], count) |> elem(0) |> List.last() |> Kernel.-(1),
         s}
    end
  end

  @impl true
  def handle_info(:flush, s), do: {:noreply, flush(%{s | timer: nil})}

  # The id of the oldest event that the memory keeps.
  defp oldest(s) do
    case :ets.first(s.recent) do
      :"$end_of_table" -> s.last + 1
      id -> id
    end
  end

  # An event for the store: in a batch of #{@batch}, or after #{@every} ms.
  defp keep(s, data) do
    if s.store do
      s = %{s | buffer: [JSON.encode!(data) | s.buffer]}

      cond do
        length(s.buffer) >= @batch ->
          flush(s)

        s.timer == nil ->
          %{s | timer: Process.send_after(self(), :flush, @every)}

        true ->
          s
      end
    else
      s
    end
  end

  # The buffer into the store. A store that another log opened keeps no
  # event of this one: the ids of the buffer can be the ids of other events
  # there, so the events of the buffer are lost, as at a stop of the VM.
  defp flush(%{buffer: []} = s), do: s

  defp flush(s) do
    case Store.append(s.token, Enum.reverse(s.buffer)) do
      :other -> open(s)
      :ok -> %{s | buffer: [], checked: now()}
      :error -> %{s | buffer: []}
    end
  end
end
