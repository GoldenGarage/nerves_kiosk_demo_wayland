defmodule KioskDemo.ResolutionTest do
  use ExUnit.Case, async: true

  alias KioskDemo.Resolution

  doctest Resolution

  @limit {1920, 1200}

  # From a Samsung television
  @television ~w(3840x2160 4096x2160 4096x2160 3840x2160 1920x1080 1920x1080i 1920x1080
                 1680x1050 1600x900 1280x1024 1440x900 1280x720 1024x768 720x576i 640x480)

  test "a 4K television uses 1920x1080" do
    assert Resolution.choose(@television, @limit) == "1920x1080"
  end

  test "a display at the limit keeps its own resolution" do
    assert Resolution.choose(["1920x1200", "1920x1080"], @limit) == nil
  end

  test "a display on its side is treated the same" do
    assert Resolution.choose(["1200x1920", "1080x1920"], @limit) == nil
    assert Resolution.choose(["2160x3840", "1080x1920"], @limit) == "1080x1920"
  end

  test "uses the largest other mode if none has the same shape" do
    assert Resolution.choose(["3440x1440", "1024x768", "1920x1080"], @limit) == "1920x1080"
  end

  test "keeps the display's own resolution if nothing else is possible" do
    assert Resolution.choose(["3840x2160"], @limit) == nil
    assert Resolution.choose(["3840x2160", "1920x1080i"], @limit) == nil
    assert Resolution.choose(["unknown", "1920x1080"], @limit) == nil
    assert Resolution.choose([], @limit) == nil
  end
end
