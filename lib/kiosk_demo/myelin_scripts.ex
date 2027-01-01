defmodule KioskDemo.MyelinScripts do
  @moduledoc """
  Keeps the messages of Myelin's scripts away from pages that don't expect them.

  Scripts such as the screensaver also send their events to the server of the page, if the page
  uses LiveView. A LiveView without a `handle_event/3` for them crashes, and that's every LiveView
  page that wasn't made for Myelin.

  So the browser gets copies of the scripts with one more line. On pages that aren't in Myelin's
  `trusted_origins`, it only lets them send events to each other. Myelin itself has no setting for
  this.
  """

  @doc """
  Copy the scripts from Myelin's folders to `folder`, and add the line.

  If several folders have a script with the same name, the last one counts, as in Myelin.
  """
  @spec copy!(Path.t(), [Path.t()], [String.t()]) :: :ok
  def copy!(
        folder,
        sources \\ Myelin.script_path(),
        origins \\ Application.get_env(:myelin, :trusted_origins, [])
      ) do
    _ = File.rm_rf!(folder)
    File.mkdir_p!(folder)

    for source <- sources, manifest <- Path.wildcard(Path.join(source, "*/manifest.json")) do
      script = Path.dirname(manifest)
      copy = Path.join(folder, Path.basename(script))
      _ = File.rm_rf!(copy)
      _ = File.cp_r!(script, copy)
    end

    line = line(origins)

    for path <- Path.wildcard(Path.join(folder, "*/**/*.js")) do
      File.write!(path, [line, File.read!(path)])
    end

    :ok
  end

  # Without a line break, so the line numbers in error messages stay right
  defp line(origins) do
    ~s|if (#{Jason.encode!(Enum.map(origins, &origin/1))}.indexOf(location.origin) < 0) | <>
      ~s|ctx.emit = function (name, detail) { | <>
      ~s|window.dispatchEvent(new CustomEvent("myelin:" + name, { detail: detail \|\| {} })); | <>
      ~s|return false; }; |
  end

  # The way browsers write it
  defp origin(address) do
    case URI.parse(address) do
      %URI{scheme: scheme, host: host, port: port} when is_binary(host) ->
        default? = port == URI.default_port(scheme)
        "#{scheme}://#{String.downcase(host)}#{if(default?, do: "", else: ":#{port}")}"

      _other ->
        address
    end
  end
end
