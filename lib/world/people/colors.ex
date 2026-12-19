defmodule World.People.Colors do
  @moduledoc """
  The colors of the clothes of a person against the colors of its order
  (plan 0022, D5). The color of a garment in an order is the main color
  of the garment at each level: the median of the colors of the garment
  has a brightness of 80 % to 125 % of the brightness of the color of the
  order, and the hue of the order (within 15 degrees, when the saturation
  of the order is 0.2 or more).

  - The median of a garment is the median of each channel of the colors
    (sRGB, 0 to 255) at the points of its primitives (the material
    `color_ITEM`), at a level with no maps; at a level with a texture of
    the item (`clothes_ITEM`, near), the texels of the texture at the UVs
    of its points, times the color of its material.
  - The brightness is the relative luminance (ITU-R BT.709) in linear
    light. With it, the median of the top of `aerobics_leader` of Vũng
    Tàu (78, 37, 44) has 21 % of the brightness of its order `#c4362c`,
    as W5 of the game measured.
  - The hue and the saturation are of HSV.

  `check/2` gives the result of each garment of an order at a level, and
  `measure/2` the numbers of a list of colors against a color.
  """

  alias World.Scene

  @low 0.8
  @high 1.25
  @hue 15.0
  @saturated 0.2

  @doc "The limits of D5: `{low, high, hue, saturation}`."
  def limits, do: {@low, @high, @hue, @saturated}

  @doc """
  The numbers of a list of colors (`{r, g, b}` or `{r, g, b, a}`, 0 to
  255) against the color of an order (`[r, g, b]`): `%{median, ratio,
  hue, ok}`. `ratio` is the brightness of the median over the brightness
  of the order; `hue` the angle between their hues in degrees, or nil when
  the saturation of the order is under 0.2 (a gray: its hue does not
  count); `ok` is true when both are in the limits of D5.

      iex> m = World.People.Colors.measure([{78, 37, 44}], [196, 54, 44])
      iex> {m.median, Float.round(m.ratio, 2), m.ok}
      {{78, 37, 44}, 0.21, false}
      iex> World.People.Colors.measure([{190, 50, 40}, {200, 60, 50}, {196, 54, 44}], [196, 54, 44]).ok
      true
      iex> World.People.Colors.measure([{120, 120, 125}], [128, 128, 128]).hue
      nil
  """
  def measure([_ | _] = colors, [_, _, _] = order) do
    median = median(colors)
    ratio = luminance(Tuple.to_list(median)) / max(luminance(order), 1.0e-6)
    {_, saturation, _} = hsv(order)

    hue =
      if saturation >= @saturated do
        {h, _, _} = hsv(Tuple.to_list(median))
        angle(h, elem(hsv(order), 0))
      end

    %{median: median, ratio: ratio, hue: hue, ok: ratio >= @low and ratio <= @high and (hue == nil or hue <= @hue)}
  end

  @doc """
  The result of each garment of an order (`World.Orders`, the blueprint
  `person`) that has a color, at a level: a list of `%{item, color,
  median, ratio, hue, ok}`, in the order of `clothes`. `scene` is the
  scene of the order at that level (`World.Orders.scene/2`).
  """
  def check(scene, %{"options" => options}) do
    colored = Enum.zip(Map.get(options, "clothes", []), Map.get(options, "clothes_colors", []))

    for {item, color} <- colored, colors = colors(scene, item), colors != [] do
      order = rgb(color)
      Map.merge(%{item: item, color: order}, measure(colors, order))
    end
  end

  @doc """
  The colors of an item in a scene: the colors at the points of each
  primitive of the item (`color_ITEM` at mid and far, `clothes_ITEM` at
  near), else the texels of the texture of its material at the UVs of its
  points (glTF: the texel times the color of the material, in linear
  light), else the color of its material at each point (a garment of
  World at mid and far, of one fabric). Empty when the scene has no such item, or the texture is not a
  PNG file (World cannot read a JPEG file).
  """
  def colors(%Scene{} = scene, item) do
    roles = [:"color_#{item}", :"clothes_#{item}"]
    prims = for n <- scene.nodes, p <- n.primitives, p.material in roles, do: Scene.unpack(p)

    case for(p <- prims, p.colors, c <- p.colors, do: c) do
      [] ->
        uvs = for p <- prims, p.uvs, uv <- p.uvs, do: uv
        plain = for p <- prims, p.material == :"color_#{item}", do: p

        texels(scene.materials[:"clothes_#{item}"], uvs) ++ plain(scene.materials[:"color_#{item}"], plain)

      colors ->
        colors
    end
  end

  # The color of a material with no colors at its points and no texture (a garment of World at mid and
  # far: one fabric), once for each point.
  defp plain(%{"color" => [_, _, _] = color} = material, prims) when not is_map_key(material, "image"),
    do: for(p <- prims, _ <- p.positions, do: List.to_tuple(color))

  defp plain(_material, _prims), do: []

  # The texels of the texture of a material at UVs (glTF: from the top left of the image), times the
  # color of the material in linear light; or none.
  defp texels(%{"image" => {"image/png", png}, "color" => color}, [_ | _] = uvs) do
    {w, h, c, rows} = World.PNG.decode(png)
    factor = Enum.map(color, &linear/1)

    for {u, v} <- uvs do
      {x, y} = {Integer.mod(floor(u * w), w), Integer.mod(floor(v * h), h)}
      <<r, g, b, _::binary>> = binary_part(elem(rows, y), x * c, c)
      [r, g, b] |> Enum.zip_with(factor, &srgb(linear(&1) * &2)) |> List.to_tuple()
    end
  end

  defp texels(_material, _uvs), do: []

  @doc """
  The median of each channel of a list of colors: `{r, g, b}`.

      iex> World.People.Colors.median([{1, 9, 5}, {3, 7, 5}, {2, 8, 6}])
      {2, 8, 5}
  """
  def median(colors) do
    sorted = for k <- 0..2, do: colors |> Enum.map(&elem(&1, k)) |> Enum.sort()
    n = length(colors)
    sorted |> Enum.map(&Enum.at(&1, div(n, 2))) |> Enum.map(&round/1) |> List.to_tuple()
  end

  @doc """
  The relative luminance of a color of sRGB (`[r, g, b]`, 0 to 255) in
  linear light (ITU-R BT.709).

      iex> World.People.Colors.luminance([255, 255, 255])
      1.0
  """
  def luminance([r, g, b]), do: 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)

  defp linear(c) do
    c = c / 255
    if c <= 0.04045, do: c / 12.92, else: :math.pow((c + 0.055) / 1.055, 2.4)
  end

  defp srgb(l) do
    c = if l <= 0.0031308, do: l * 12.92, else: 1.055 * :math.pow(l, 1 / 2.4) - 0.055
    min(255, round(c * 255))
  end

  @doc """
  The hue (degrees), the saturation and the value of a color (`[r, g, b]`,
  0 to 255) in HSV.

      iex> World.People.Colors.hsv([255, 0, 0])
      {0.0, 1.0, 1.0}
      iex> World.People.Colors.hsv([0, 0, 0])
      {0.0, 0.0, 0.0}
  """
  def hsv([r, g, b]) do
    {r, g, b} = {r / 255, g / 255, b / 255}
    {high, low} = {Enum.max([r, g, b]), Enum.min([r, g, b])}
    d = high - low

    h =
      cond do
        d == 0 -> 0.0
        high == r -> 60 * fmod((g - b) / d, 6)
        high == g -> 60 * ((b - r) / d + 2)
        true -> 60 * ((r - g) / d + 4)
      end

    {h / 1, if(high == 0, do: 0.0, else: d / high), high / 1}
  end

  defp fmod(x, m), do: x - m * Float.floor(x / m)

  # The angle between two hues, 0 to 180 degrees.
  defp angle(a, b), do: abs(fmod(a - b + 180, 360) - 180)

  @doc """
  A color of an order (`"#rrggbb"`, or `[r, g, b]`) as `[r, g, b]`.

      iex> World.People.Colors.rgb("#c4362c")
      [196, 54, 44]
  """
  def rgb("#" <> hex) do
    <<r::8, g::8, b::8>> = Base.decode16!(hex, case: :mixed)
    [r, g, b]
  end

  def rgb([_, _, _] = rgb), do: rgb
end
