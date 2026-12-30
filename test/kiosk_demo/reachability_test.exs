defmodule KioskDemo.ReachabilityTest do
  use ExUnit.Case, async: true

  alias KioskDemo.Reachability

  # :public_key creates certificates that are valid from about today
  defp server_options() do
    current = [digest: :sha256, key: {:namedCurve, :secp256r1}]
    chain = %{root: current, intermediates: [], peer: current}

    :public_key.pkix_test_data(%{server_chain: chain, client_chain: chain}).server_config
  end

  test "notices when a server starts and stops" do
    {:ok, server} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, port} = :inet.port(server)
    assert Reachability.ready?("http://127.0.0.1:#{port}/")

    :ok = :gen_tcp.close(server)
    refute Reachability.ready?("http://127.0.0.1:#{port}/")
  end

  test "accepts an https server" do
    {:ok, server} = :ssl.listen(0, [ip: {127, 0, 0, 1}] ++ server_options())
    {:ok, {_address, port}} = :ssl.sockname(server)

    spawn_link(fn ->
      {:ok, socket} = :ssl.transport_accept(server)
      :ssl.handshake(socket, 5_000)
      Process.sleep(:infinity)
    end)

    assert Reachability.ready?("https://localhost:#{port}/")
  end

  test "a certificate isn't valid yet if the clock is in the past" do
    der = server_options()[:cert]
    now = DateTime.utc_now()

    assert Reachability.started?(der, now)
    refute Reachability.started?(der, DateTime.add(now, -30, :day))
  end

  # The dot at the end keeps the local network's domain from being added
  test "a name that doesn't exist isn't ready" do
    refute Reachability.ready?("http://kiosk-demo.invalid./")
    refute Reachability.ready?("https://kiosk-demo.invalid./")
  end
end
