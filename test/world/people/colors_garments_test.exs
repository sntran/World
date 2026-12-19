defmodule World.People.ColorsGarmentsTest do
  # The check of D5 of plan 0022 for each garment of World.People: a person in the garment, with a
  # color of the order, at each level. The median of the colors of the garment has a brightness of 80 % to
  # 125 % of the color of the order, and its hue (`World.People.Colors`).
  use ExUnit.Case, async: true

  alias World.People.Colors

  @moduletag timeout: 900_000

  # The colors of the orders: the two of W5 of Vũng Tàu (`aerobics_leader` and `aerobics_5`), the blue
  # top of `aerobics_4`, the dark trousers of `aerobics_1` and the light gray polo of `aerobics_3`
  # (data/world/orders.json of sntran/Vung_Tau): a red, a yellow, a blue, a near black and a near white.
  @colors ~w(#c4362c #f2c33c #2f72c4 #2b2d35 #e8e6e0)

  @garments "../../../priv/makehuman/clothes"
            |> Path.expand(__DIR__)
            |> File.ls!()
            |> Enum.filter(&String.ends_with?(&1, ".mhclo.gz"))
            |> Enum.map(&String.replace_suffix(&1, ".mhclo.gz", ""))
            |> Enum.sort()

  # (A garment for men on a man: its fit is to the body of a man.)
  defp gender(item),
    do: if(String.contains?(item, "male_") and not String.contains?(item, "female"), do: 1.0, else: 0.0)

  for level <- ~w(near mid far) do
    test "each garment with a color is in the limits of D5 at #{level}" do
      level = unquote(level)

      # Each garment with each color, in turn: with 5 colors and 3 levels, each garment has 3 of them.
      results =
        @garments
        |> Enum.with_index()
        |> Task.async_stream(
          fn {item, i} ->
            color = Enum.at(@colors, rem(i + Enum.find_index(~w(near mid far), &(&1 == level)), length(@colors)))
            options = %{"gender" => gender(item), "age" => 44, "clothes" => [item], "clothes_colors" => [color]}
            {:ok, order} = World.Orders.check(%{"blueprint" => "person", "options" => options})
            {:ok, scene} = World.Orders.scene(order, level)
            {item, color, Colors.check(scene, order)}
          end,
          timeout: :infinity,
          ordered: false
        )
        |> Enum.map(fn {:ok, result} -> result end)

      assert length(results) == length(@garments) and length(@garments) > 60

      # Each garment shows (a texture of JPEG at near is the one that World cannot read: an item of
      # MakeHuman with a color has its light map, a PNG file).
      out =
        for {item, color, checked} <- results,
            r <- (checked == [] && [%{ok: :none}]) || checked,
            r.ok != true,
            do: {item, color, r}

      assert out == [], "out of the limits of D5 at #{level}: #{inspect(out, pretty: true)}"
    end
  end
end
