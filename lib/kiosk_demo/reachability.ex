defmodule KioskDemo.Reachability do
  @moduledoc """
  Finds out whether a website can be opened yet.

  A device needs some seconds after power-on to join the network and to set its clock. If the
  browser opened an outside page before that, it would show an error and stay there.
  """

  require Record

  Record.defrecordp(
    :certificate,
    :OTPCertificate,
    Record.extract(:OTPCertificate, from_lib: "public_key/include/public_key.hrl")
  )

  Record.defrecordp(
    :contents,
    :OTPTBSCertificate,
    Record.extract(:OTPTBSCertificate, from_lib: "public_key/include/public_key.hrl")
  )

  Record.defrecordp(
    :validity,
    :Validity,
    Record.extract(:Validity, from_lib: "public_key/include/public_key.hrl")
  )

  @connect_timeout 2_000

  # The browser can show what's wrong if a website still isn't ready then
  @clock_timeout 60_000

  @doc """
  Check that the website's server accepts connections.

  For `https`, the clock has to be right too, because certificates are only valid for some
  time. A device without a battery for its clock starts with a time in the past. So this checks
  that the website's certificate has become valid. That's not required any more when the device
  has been running for a minute.
  """
  @spec ready?(String.t()) :: boolean()
  def ready?(url) do
    uri = URI.parse(url)

    if uri.scheme == "https" and uptime() < @clock_timeout,
      do: any_family?(&certificate_started?(uri, &1)),
      else: any_family?(&accepts_connections?(uri, &1))
  end

  defp uptime(), do: :wall_clock |> :erlang.statistics() |> elem(0)

  defp any_family?(check), do: Enum.any?([:inet, :inet6], check)

  defp accepts_connections?(uri, family) do
    case :gen_tcp.connect(String.to_charlist(uri.host), uri.port, [family], @connect_timeout) do
      {:ok, socket} -> :gen_tcp.close(socket) == :ok
      {:error, _reason} -> false
    end
  end

  # This only looks at the date and sends nothing. The browser verifies the certificate.
  defp certificate_started?(uri, family) do
    host = String.to_charlist(uri.host)

    case :ssl.connect(host, uri.port, [family, verify: :verify_none], @connect_timeout) do
      {:ok, socket} ->
        {:ok, der} = :ssl.peercert(socket)
        _ = :ssl.close(socket)
        started?(der, DateTime.utc_now())

      {:error, _reason} ->
        false
    end
  end

  @doc false
  @spec started?(binary(), DateTime.t()) :: boolean()
  def started?(der, now) do
    certificate(tbsCertificate: contents) = :public_key.pkix_decode_cert(der, :otp)
    validity(notBefore: start) = contents(contents, :validity)
    Calendar.strftime(now, "%Y%m%d%H%M%SZ") >= digits(start)
  end

  # Certificates have two formats. The short one is for years before 2050.
  defp digits({:utcTime, time}), do: "20" <> to_string(time)
  defp digits({:generalTime, time}), do: to_string(time)
end
