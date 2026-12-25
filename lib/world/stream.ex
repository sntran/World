defmodule World.Stream do
  @moduledoc """
  A stream of events over HTTP, as server-sent events
  (`docs/plans/0001-people-build-on-demand.md`, R17 and R19): one event
  of the log of the node (`World.Log.Server`) in each message, with its
  id, so a client that comes back with `Last-Event-ID` gets the events
  after it. A comment each #{15} s (`:ping` of the application
  environment for this module) keeps the connection open, and tells when
  the client went away.

  `open/2` watches first, and `follow/4` sends the events of the past
  and then each new event: no event falls between the two.
  """
  import Plug.Conn

  @doc "Watch `key` (the id of a construction, or `:world`), and open the stream of the response."
  def open(conn, key) do
    World.watch(key)
    Process.set_label({:stream, key})

    conn
    |> put_resp_header("content-type", "text/event-stream")
    |> put_resp_header("cache-control", "no-cache")
    |> send_chunked(200)
  end

  @doc """
  Send the events of `key` after the id `after_id`: the events of the
  past from the log of the node, then each new event, until `last?` is
  true for an event (the end of a construction), or the client goes
  away.
  """
  def follow(conn, key, after_id, last? \\ fn _ -> false end) do
    past =
      Enum.reduce_while(World.Log.Server.past(after_id), {:cont, {conn, after_id}}, fn e, {_, {conn, seen}} ->
        if key == :world or e["order"] == key do
          {next, _} = sent = send_event(conn, e, seen, last?)
          {next, sent}
        else
          {:cont, {:cont, {conn, seen}}}
        end
      end)

    # (A stream can stay open for hours: the memory of the past goes now.)
    :erlang.garbage_collect()
    live(past, last?)
  end

  # Wait for the next event, or for the time of a ping, until the stream
  # ends. The watchers of `key` get only the events of `key`; an event that
  # the past had already comes again live, and goes.
  defp live({:halt, {conn, _seen}}, _last?), do: conn

  defp live({:cont, {conn, seen}}, last?) do
    receive do
      {:world, %{"id" => id} = e} when id > seen -> conn |> send_event(e, seen, last?) |> live(last?)
      {:world, _} -> live({:cont, {conn, seen}}, last?)
    after
      ping() -> conn |> send_event(:ping, seen, last?) |> live(last?)
    end
  end

  # Send one event: `{:cont, {conn, seen}}`, or `:halt` after the last one, or when the client is not there.
  defp send_event(conn, e, seen, last?) do
    case chunk(conn, frame(e)) do
      {:ok, conn} when e == :ping -> {:cont, {conn, seen}}
      {:ok, conn} -> {if(last?.(e), do: :halt, else: :cont), {conn, e["id"]}}
      {:error, _} -> {:halt, {conn, seen}}
    end
  end

  defp frame(:ping), do: ": ping\n\n"
  defp frame(e), do: "id: #{e["id"]}\ndata: #{JSON.encode!(e)}\n\n"

  defp ping, do: Keyword.get(Application.get_env(:world, __MODULE__, []), :ping, 15_000)
end
