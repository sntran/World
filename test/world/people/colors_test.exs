defmodule World.People.ColorsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias World.People.Colors
  alias World.PNG
  alias World.Scene
  alias World.Scene.{Node, Primitive}

  doctest Colors

  defp prim(material, colors, uvs \\ nil) do
    n = length(colors || uvs || [{0, 0, 0}])

    %Primitive{
      material: material,
      positions: for(i <- 1..n, do: {i / 1, 0.0, 0.0}),
      normals: List.duplicate({0.0, 0.0, 1.0}, n),
      indices: [],
      colors: colors,
      uvs: uvs
    }
  end

  test "the limits of D5" do
    assert Colors.limits() == {0.8, 1.25, 15.0, 0.2}
  end

  test "the brightness and the hue of a median against the color of an order, at the limits" do
    red = [196, 54, 44]
    # (The median of the points of the top of aerobics_leader of Vũng Tàu, W5: 21 % of the brightness.)
    assert %{ok: false, ratio: r} = Colors.measure([{78, 37, 44}], red)
    assert_in_delta r, 0.214, 0.001
    # A lighter and a darker red, in the limits; a red with the hue of an orange is out of them.
    assert Colors.measure([{215, 60, 48}], red).ok
    assert Colors.measure([{180, 49, 40}], red).ok
    refute Colors.measure([{196, 110, 44}], red).ok
    # A gray order: its hue does not count, only its brightness.
    assert %{hue: nil, ok: true} = Colors.measure([{100, 110, 130}], [110, 110, 112])
    refute Colors.measure([{40, 40, 40}], [110, 110, 112]).ok
    # A black order: no division by 0.
    assert %{ok: false} = Colors.measure([{10, 10, 10}], [0, 0, 0])
    # The hue of a color with no saturation is 0; the hues wrap at 360.
    assert {+0.0, +0.0, _} = Colors.hsv([90, 90, 90])
    assert {h, _, _} = Colors.hsv([255, 0, 10])
    assert_in_delta h, 357.6, 0.1
    assert Colors.measure([{255, 10, 0}], [255, 0, 10]).ok
    assert {h, _, _} = Colors.hsv([0, 0, 255])
    assert_in_delta h, 240.0, 0.01
    assert Colors.rgb([1, 2, 3]) == [1, 2, 3] and Colors.rgb("#C4362C") == [196, 54, 44]
  end

  property "the light of a pattern on the color of the order, with the median at the order, is in the limits" do
    check all(
            order <- list_of(integer(30..220), length: 3),
            lights <- list_of(float(min: 0.85, max: 1.2), min_length: 1, max_length: 40)
          ) do
      # (Each color is the color of the order with more or less light; the median light is 1.)
      colors =
        for k <- [1.0 | lights ++ Enum.map(lights, &(2 - &1))],
            do: order |> Enum.map(&min(255, round(&1 * k))) |> List.to_tuple()

      assert %{ratio: ratio} = Colors.measure(colors, order)
      assert ratio >= 0.8 and ratio <= 1.25
    end
  end

  test "the colors of a garment in a scene: the colors at its points, or the texels of its texture at near" do
    png = PNG.encode([<<200, 100, 50, 255, 100, 50, 25, 255>>, <<200, 100, 50, 255, 200, 100, 50, 255>>], 4)

    scene = %Scene{
      materials: %{
        :color_suit => %{"color" => [255, 255, 255]},
        :clothes_hat => %{"image" => {"image/png", png}, "color" => [255, 128, 255]},
        :clothes_boots => %{"image" => {"image/jpeg", "jpeg"}, "color" => [255, 255, 255]},
        :color_shirt => %{"color" => [43, 45, 53]}
      },
      nodes: [
        %Node{
          name: "person",
          primitives: [
            prim(:color_suit, [{196, 54, 44}, {190, 50, 40}, {200, 60, 50}]),
            # (The UVs of glTF, from the top left; a UV out of 0 to 1 repeats the texture.)
            prim(:clothes_hat, nil, [{0.25, 0.25}, {0.75, 0.25}, {1.25, 0.75}, {0.75, -0.25}]),
            prim(:clothes_boots, nil, [{0.5, 0.5}]),
            prim(:color_shirt, nil)
          ]
        }
      ]
    }

    order = %{
      "options" => %{"clothes" => ~w(suit hat boots coat), "clothes_colors" => ["#c4362c", "#c86432", "#2b2d35"]}
    }

    assert [suit, hat] = Colors.check(scene, order)
    assert %{item: "suit", color: [196, 54, 44], median: {196, 54, 44}, ok: true} = suit

    # The texels of the hat at the UVs of its points, (200, 100, 50) three times and (100, 50, 25), times
    # its color in linear light (128 of sRGB is 0.216 of the light: 100 is 46, and 50 is 20).
    assert Colors.colors(scene, "hat") == [{200, 46, 50}, {100, 20, 25}, {200, 46, 50}, {200, 46, 50}]
    assert %{item: "hat", median: {200, 46, 50}} = hat

    # A garment of World at mid and far: no colors at its points, and the color of its fabric.
    assert Colors.colors(scene, "shirt") == [{43, 45, 53}]

    # A texture that is not a PNG, and an item that is not in the scene, give no colors.
    assert Colors.colors(scene, "boots") == [] and Colors.colors(scene, "coat") == []
  end
end
