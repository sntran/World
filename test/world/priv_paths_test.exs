defmodule World.PrivPathsTest do
  use ExUnit.Case, async: true

  # A module attribute with `:code.priv_dir/1` keeps the folder of the build
  # machine, which is not there at the edge: the live factory gave 500 for
  # each photo texture and for `/places`, and each test here passed.
  test "no module keeps the path of the priv folder from its compile" do
    ebin = Application.app_dir(:world, "ebin")
    priv = Application.app_dir(:world, "priv")
    beams = Path.wildcard(Path.join(ebin, "Elixir.World*.beam"))
    assert length(beams) > 100

    assert for(beam <- beams, literals(beam) =~ priv, do: Path.basename(beam, ".beam")) == []
  end

  # The literals of a module: with a size of 0, they are not compressed.
  defp literals(beam) do
    case :beam_lib.chunks(String.to_charlist(beam), [~c"LitT"], [:allow_missing_chunks]) do
      {:ok, {_, [{_, :missing_chunk}]}} -> ""
      {:ok, {_, [{_, <<0::32, data::binary>>}]}} -> data
      {:ok, {_, [{_, <<_::32, data::binary>>}]}} -> :zlib.uncompress(data)
    end
  end
end
