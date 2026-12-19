defmodule Mix.Tasks.World.Set do
  @shortdoc "Builds the files of a set with an atlas (docs/factory.md, POST /sets)"
  @moduledoc """
  Builds the files of a set of orders with an atlas (`World.Orders.Set`,
  plan 0022, D1), from a JSON file (the body of `POST /sets`, with
  `"atlas": true`), at each level given:

      mix world.set SET.json DIR mid far
      mix world.set SET.json DIR near --origin https://world.mkfifo.com

  The files are the files of the factory at `/s/` (`docs/factory.md`),
  with the same names and the same bytes: the GLB of each variant at each
  level (`DIR/HASH/I.mid.glb`), the images of the atlas of each level
  (`DIR/HASH.mid.color.png`, ...), and each image out of the atlas
  (`DIR/HASH.photo.SHA.jpg`, plan 0022, D3); each GLB refers to its
  images by their URLs, relative to it. `DIR/HASH.json` is the answer of
  `POST /sets`, with the URLs of the files at the origin (`--origin`, by
  default `https://world.mkfifo.com`, the origin of the factory). The
  task prints the hash of the set. A set that is not correct, a set with
  no atlas, or a level that is not `near`, `mid` or `far` stops the task
  with each error.
  """
  use Mix.Task

  @origin "https://world.mkfifo.com"
  @levels ~w(near mid far)

  @impl true
  def run(args) do
    {opts, rest} = OptionParser.parse!(args, strict: [origin: :string])

    {file, dir, levels} =
      case rest do
        [file, dir | [_ | _] = levels] -> {file, dir, levels}
        _ -> Mix.raise("Give a file, a folder and one level or more: mix world.set SET.json DIR mid far")
      end

    for level <- levels, level not in @levels, do: Mix.raise("#{level} is not a level: give near, mid or far")
    Mix.Task.run("app.start")
    set = file |> File.read!() |> JSON.decode!()

    answer =
      case World.Orders.Set.place(set, Keyword.get(opts, :origin, @origin)) do
        {:ok, %{"atlas" => true} = answer} -> answer
        {:ok, _} -> Mix.raise("The set has no atlas: give \"atlas\": true (the files of an order: mix world.order)")
        other -> Mix.raise(failure(other))
      end

    hash = answer["set"]

    files =
      for level <- Enum.uniq(levels), file <- files(hash, level), into: %{}, do: file

    for {name, bytes} <- Enum.sort(files) do
      path = Path.join(dir, name)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, bytes)
    end

    File.write!(Path.join(dir, hash <> ".json"), JSON.encode!(answer))
    Mix.shell().info("Wrote the files of the set #{hash} in #{dir}.")
  end

  defp files(hash, level) do
    case World.Orders.Set.files(hash, level) do
      {:ok, files} -> files
      other -> Mix.raise(failure(other))
    end
  end

  # The errors of a set (as `POST /sets` gives them), else a store that failed (or lost the set).
  defp failure({:error, [_ | _] = errors}),
    do: "The set is not correct:\n" <> Enum.map_join(errors, "\n", &"- #{&1["path"]}: #{&1["message"]}")

  defp failure(_store), do: "The store of the orders failed"
end
