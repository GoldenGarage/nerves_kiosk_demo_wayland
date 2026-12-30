defmodule KioskDemo.ReachabilityTest do
  use ExUnit.Case, async: true

  alias KioskDemo.Reachability

  test "notices when a server starts and stops" do
    {:ok, server} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, port} = :inet.port(server)

    assert Reachability.ready?("http://127.0.0.1:#{port}/")
    assert Reachability.ready?("https://localhost:#{port}/")

    :ok = :gen_tcp.close(server)
    refute Reachability.ready?("http://127.0.0.1:#{port}/")
  end

  # The dot at the end keeps the local network's domain from being added
  test "a name that doesn't exist isn't ready" do
    refute Reachability.ready?("http://kiosk-demo.invalid./")
  end
end
