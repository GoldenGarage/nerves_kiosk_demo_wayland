defmodule KioskDemo.LogFilterTest do
  # Changes the global logger configuration
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias KioskDemo.LogFilter

  require Logger

  doctest LogFilter

  @swiotlb "vc4-drm gpu: swiotlb buffer is full (sz: 3145728 bytes)"

  setup do
    LogFilter.install()
    on_exit(&LogFilter.uninstall/0)
  end

  test "drops the kernel's swiotlb messages" do
    assert capture_log(fn -> Logger.warning(@swiotlb, application: :"$kmsg") end) == ""
  end

  test "drops the kernel's count of swiotlb messages that it left out" do
    message = "swiotlb_tbl_map_single: 591 callbacks suppressed"
    assert capture_log(fn -> Logger.warning(message, application: :"$kmsg") end) == ""
  end

  test "keeps other swiotlb messages and other suppressed messages from the kernel" do
    for message <- [
          "software IO TLB: Cannot allocate buffer",
          "swiotlb_tbl_map_single: unexpected failure",
          "usb_submit_urb: 12 callbacks suppressed"
        ] do
      log = capture_log(fn -> Logger.warning(message, application: :"$kmsg") end)
      assert log =~ message
    end
  end

  test "keeps other kernel messages" do
    log = capture_log(fn -> Logger.warning("usb 1-1: new device", application: :"$kmsg") end)
    assert log =~ "new device"
  end

  test "keeps application messages that mention swiotlb" do
    assert capture_log(fn -> Logger.warning(@swiotlb) end) =~ "swiotlb"
  end

  # Erlang removes filters that raise. An earlier version did for this message.
  test "survives every kind of log message" do
    capture_log(fn ->
      Logger.warning([0x2713, " unicode chardata"], application: :"$kmsg")
      Logger.warning(%{a: "report"}, application: :"$kmsg")
      :logger.warning(~c"format ~p", [1], %{application: :"$kmsg"})
    end)

    assert List.keymember?(:logger.get_primary_config().filters, :kiosk_demo_drop_swiotlb, 0)
  end

  test "can be installed twice" do
    assert LogFilter.install() == :ok
  end
end
