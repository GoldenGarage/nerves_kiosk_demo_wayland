defmodule KioskDemo.WestonConfigTest do
  use ExUnit.Case, async: true

  alias KioskDemo.WestonConfig

  doctest WestonConfig

  test "has a section for each connector" do
    assert WestonConfig.render(%{"DSI-1" => nil, "HDMI-A-1" => "1920x1080"}) ==
             "[core]\nrepaint-window=15\n\n[output]\nname=DSI-1\nforce-on=true\n\n" <>
               "[output]\nname=HDMI-A-1\nforce-on=true\nmode=1920x1080\n"
  end
end
