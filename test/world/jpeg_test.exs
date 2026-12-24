defmodule World.JPEGTest do
  # A JPEG file at 1/8 of its size (plan 0023, R1).
  use ExUnit.Case, async: true
  alias World.JPEG

  # 40 by 24 texels, blocks of one color, 4:4:4, a restart after each 4 units (made with Pillow).
  @restarts Base.decode64!(
              "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAA0JCgsKCA0LCgsODg0PEyAVExISEyccHhcgLikxMC4pLSwzOko+MzZGNywtQFdBRkxOUlNSMj5aYVpQYEpRUk//2wBDAQ4ODhMREyYVFSZPNS01T09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0//wAARCAAYACgDAREAAhEBAxEB/8QAGQAAAgMBAAAAAAAAAAAAAAAABAYBAwcF/8QAHRAAAwACAgMAAAAAAAAAAAAAAAECAxIRIQQiUv/EABsBAAMAAgMAAAAAAAAAAAAAAAQFBgIDAAEH/8QAHBEAAgIDAQEAAAAAAAAAAAAAAAERIQIDQTFh/90ABAAE/9oADAMBAAIRAxEAPwCcGXBNPJ4kxShRpy9al0vXXZPnppNr5XC6R1t17MM8cNrffO/YSldj2btIw3LXglNRL5x2m6pu023EzfF8pjg2nmY6FIsiZP/QgXhZaPiTEkIHJpZOCw//0aA8wAwsbmiE+IDOR2bj/9LtBZqByIEwQXomP//Z"
            )

  # The colors are the means of the blocks from another decoder, with a small error of the rounding.
  defp close?(<<r, g, b>>, {x, y, z}, most), do: Enum.max([abs(r - x), abs(g - y), abs(b - z)]) <= most

  defp at({_, _, 3, rows}, x, y), do: binary_part(elem(rows, y), 3 * x, 3)

  test "each block is one texel, also with restarts in the scan" do
    assert {5, 3, 3, rows} = small = JPEG.small(@restarts)
    assert tuple_size(rows) == 3

    for {{x, y}, color} <- %{
          {0, 0} => {122, 134, 125},
          {4, 0} => {153, 122, 76},
          {0, 1} => {54, 168, 179},
          {4, 1} => {146, 56, 179},
          {3, 2} => {84, 221, 21},
          {4, 2} => {35, 228, 223}
        },
        do: assert(close?(at(small, x, y), color, 6), "#{x}, #{y}: #{inspect(at(small, x, y))}")
  end

  test "a photo with less color than light (4:2:0), and a gray photo" do
    shoes = JPEG.small(File.read!("priv/makehuman/clothes/shoes03.jpg"))
    assert {32, 32, 3, _} = shoes
    assert close?(at(shoes, 16, 20), {4, 4, 6}, 3) and close?(at(shoes, 3, 4), {0, 0, 0}, 2)
    relief = JPEG.small(File.read!("priv/textures/relief_magi.jpg"))
    assert {192, 30, 3, _} = relief

    for {x, y, v} <- [{0, 0, 228}, {100, 12, 205}, {191, 29, 162}],
        do: assert(close?(at(relief, x, y), {v, v, v}, 2))
  end
end
