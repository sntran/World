defmodule World.Animals.Space do
  @moduledoc """
  The shape space of a template (`priv/animals/spaces/MESH.json`, from
  `scripts/shape_space.exs`): the shape changes of other templates that
  the numbers of a shape do not give, as a mean and principal
  components (as SMAL for animals).

  A move of each point of the template is in the axes of the bone that
  moves the point most, in the units of the template; `World.Animals.Shape`
  scales it as that bone. The coefficients of a shape give the moves:
  the mean, and for each component its coefficient × its standard
  deviation (`sigma`) × the component. The file has the numbers and the
  coefficients of each template that the space comes from.

  Each space is one compressed binary in the module, and `get/1` makes its
  terms: as terms, the space of the wolf took 2.1 MB of the memory of the VM
  at the edge in each order of any blueprint (plan 0024). `components/1` needs
  no terms.
  """

  @files Path.wildcard(Path.join([:code.priv_dir(:world), "animals", "spaces", "*.json"]))
  for f <- @files, do: @external_resource(f)

  @spaces Map.new(@files, fn f ->
            space = f |> File.read!() |> JSON.decode!()
            packed = :erlang.term_to_binary(space, [:deterministic, compressed: 9])
            {Path.basename(f, ".json"), {length(space["components"]), packed}}
          end)

  @doc false
  def __mix_recompile__? do
    files = Path.wildcard(Path.join([:code.priv_dir(:world), "animals", "spaces", "*.json"]))
    Enum.sort(Map.keys(@spaces)) != Enum.sort(Enum.map(files, &Path.basename(&1, ".json")))
  end

  @doc "The shape space of a mesh, or nil."
  def get(mesh), do: with({_, packed} <- @spaces[mesh], do: :erlang.binary_to_term(packed))

  @doc """
  The number of the components of the shape space of a mesh: 0 for a mesh
  with no space.

      iex> {World.Animals.Space.components("wolf"), World.Animals.Space.components("cat")}
      {10, 0}
  """
  def components(mesh), do: with({n, _} <- @spaces[mesh], do: n) || 0

  @doc """
  The move of each point (`{x, y, z}`) of the space for the coefficients
  `cs` (fewer than the components: the others are 0).
  """
  def moves(%{"mean" => mean, "components" => components}, cs) do
    for {c, %{"sigma" => sigma, "vectors" => vectors}} <- Enum.zip(cs, components), reduce: mean do
      acc ->
        Enum.zip_with(acc, vectors, fn [a, b, d], [x, y, z] ->
          [a + c * sigma * x, b + c * sigma * y, d + c * sigma * z]
        end)
    end
    |> Enum.map(&List.to_tuple/1)
  end
end
