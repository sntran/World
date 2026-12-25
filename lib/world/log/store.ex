defmodule World.Log.Store do
  @moduledoc """
  The store of the log of the node (`docs/plans/0001-people-build-on-demand.md`,
  D18): each event as one line of JSON with its id, through a port
  program with the code of `log_store.js`.

  - At the edge, the program is the binding `LOG_STORE` of the object of
    the VM (`/env/LOG_STORE`), on the SQLite of the Durable Object.
    `wrangler.jsonc` gives its path in `WORLD_LOG_STORE`.
  - On this computer, the program is `scripts/log-store.mjs` with a file
    (`WORLD_LOG_FILE`) when the application environment gives it.

  One log writes to the store at one time: the last one that opened it
  (`open/1`, with a token of its own; plan 0025, D1).

  With no program (`WORLD_LOG_STORE` not set and no `program` in the
  application environment of `:world` for this module), the node keeps
  its log in its memory only.
  """

  @doc "The store has a program."
  def on?, do: config(:program) != nil

  @doc """
  Open the store for the log with the token `token` (a word):
  `{:ok, id}` with the id of the last event in the store (0 for none), or
  `:error`. No other log has the store open after it.
  """
  def open(token) do
    with {:ok, text} <- run(["open", token], ""), do: {:ok, text |> String.trim() |> String.to_integer()}
  end

  @doc "The log with the token `token` has the store open: `:ok`, `:other` when it does not, or `:error`."
  def check(token), do: answer(run(["check", token], ""))

  @doc """
  Keep the lines of events (each a JSON text with its id) of the log with
  the token `token`: `:ok`, `:other` when that log does not have the store
  open (the store keeps no line), or `:error`.
  """
  def append(_token, []), do: :ok

  def append(token, lines) do
    input = Enum.map_join(lines, &(&1 <> "\n"))
    answer(run(["append", token, "#{byte_size(input)}"], input))
  end

  defp answer({:ok, "ok\n"}), do: :ok
  defp answer({:ok, "other\n"}), do: :other
  defp answer(_), do: :error

  @doc "The lines of the events after the id `after`, at most `limit`: `{:ok, lines}` or `:error`."
  def read(after_id, limit) do
    with {:ok, text} <- run(["read", "#{after_id}", "#{limit}"], ""), do: {:ok, String.split(text, "\n", trim: true)}
  end

  @doc "The id of the event before the last `count` events (0 for fewer events): `{:ok, id}` or `:error`."
  def tail(count) do
    with {:ok, text} <- run(["tail", "#{count}"], ""), do: {:ok, text |> String.trim() |> String.to_integer()}
  end

  defp run(args, input),
    do: World.Program.run(config(:program), args, input, [{"WORLD_LOG_FILE", config(:file)}], config(:timeout))

  defp config(key), do: Keyword.get(Application.get_env(:world, __MODULE__, []), key, default(key))

  defp default(:program), do: System.get_env("WORLD_LOG_STORE")
  defp default(:file), do: System.get_env("WORLD_LOG_FILE", "tmp/log.jsonl")
  defp default(:timeout), do: 30_000
end
