defmodule Mix.Tasks.World.Ground do
  @shortdoc "Writes the ground of each place with a terrain in priv/ground"
  @moduledoc """
  Writes the ground of each place of the yard that has a terrain
  (`World.Places.ground_glb/1`) in `priv/ground/NAME.glb`.

      mix world.ground
      mix world.ground --dir DIR

  Run it after a change of a terrain (`priv/terrain`), of the box, the step
  or the lots of a place (`priv/places.json`), or of the code of the mesh.
  A test compares each file with a new build.
  """
  use Mix.Task

  @impl true
  def run(args) do
    {opts, []} = OptionParser.parse!(args, strict: [dir: :string])
    Mix.Task.run("compile")
    dir = Keyword.get(opts, :dir, "priv/ground")
    File.mkdir_p!(dir)

    for %{"terrain" => _, "name" => name} = place <- World.Places.all() do
      path = Path.join(dir, name <> ".glb")
      glb = World.Places.ground_glb(place)
      File.write!(path, glb)
      Mix.shell().info("#{path}: #{byte_size(glb)} bytes")
    end
  end
end
