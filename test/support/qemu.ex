defmodule KioskDemo.QEMU do
  @moduledoc """
  Runs the kiosk's firmware in a virtual machine for tests.

  It starts the firmware that `mix firmware` built for the `qemu_aarch64` target, and
  controls it like a person at a device would: look at the screen, click, and run code over
  SSH.

  This needs Linux on a 64-bit ARM computer, such as a Raspberry Pi 5, with QEMU, `fwup`, and
  permission to use `/dev/kvm` and `/dev/dri/renderD128`. Other computers have to emulate the
  processor, which is much slower.

  The kernel is started directly and not by the firmware's own boot loader, because the boot
  loader fails when KVM is used on a Raspberry Pi 5.
  """

  alias KioskDemo.QEMU.Screen

  @firmware "_build/qemu_aarch64_prod/nerves/images/kiosk_demo.fw"
  @width 1280
  @height 720

  defstruct [:port, :os_pid, :dir, :ssh_port, :web_port, :login]

  @type t() :: %__MODULE__{
          port: port(),
          os_pid: non_neg_integer(),
          dir: Path.t(),
          ssh_port: :inet.port_number(),
          web_port: :inet.port_number(),
          login: keyword()
        }

  @doc """
  Start the firmware, and wait until its web server answers and the network is connected.

  Files are kept in `dir`, which has to exist. Paths of sockets are limited to about 100
  characters, so it can't be too long.

  `settings` are environment variables for writing the disk, like those for `mix burn`. The
  device reaches this computer at `10.0.2.2`.

  `login` are options for `:ssh.connect/3`. By default, it's the password from the settings.
  """
  @spec start!(Path.t(), [{String.t(), String.t()}], keyword() | nil) :: t()
  def start!(dir, settings \\ [], login \\ nil) do
    File.exists?(@firmware) ||
      raise "#{@firmware} is missing. Run: MIX_TARGET=qemu_aarch64 MIX_ENV=prod mix firmware"

    disk = Path.join(dir, "disk.img")
    kernel = Path.join(dir, "Image")
    run!("fwup", ["-a", "-q", "-i", @firmware, "-d", disk, "-t", "complete"], settings)
    File.write!(kernel, run!("unzip", ["-p", @firmware, "data/Image"]))

    vm = %__MODULE__{dir: dir, ssh_port: free_port(), web_port: free_port()}
    password = Map.get(Map.new(settings), "NERVES_KIOSK_PASSWORD", "kiosk")
    vm = %{vm | login: login || password_login(password)}

    port =
      Port.open(
        {:spawn_executable, find!("qemu-system-aarch64")},
        [:binary, :exit_status, :stderr_to_stdout, args: args(vm, disk, kernel)]
      )

    {:os_pid, os_pid} = Port.info(port, :os_pid)
    vm = %{vm | port: port, os_pid: os_pid}

    try do
      wait_until!(vm, "the web server and the network", fn -> ready?(vm) end)
    rescue
      error ->
        stop(vm)
        reraise error, __STACKTRACE__
    end

    vm
  end

  @doc """
  Turn the virtual machine off.
  """
  @spec stop(t()) :: :ok
  def stop(vm) do
    _ = System.cmd("kill", [to_string(vm.os_pid)], stderr_to_stdout: true)
    :ok
  end

  @doc """
  Return what's on the screen, and save it as `name`.png in the machine's directory.
  """
  @spec screenshot!(t(), String.t()) :: Screen.t()
  def screenshot!(vm, name) do
    screen = Screen.capture!(vnc_socket(vm))
    File.write!(Path.join(vm.dir, name <> ".png"), Screen.to_png(screen))
    screen
  end

  @doc """
  Click with the left mouse button.
  """
  @spec click!(t(), non_neg_integer(), non_neg_integer()) :: :ok
  def click!(vm, x, y), do: Screen.click!(vnc_socket(vm), x, y)

  @doc """
  Run Elixir code on the device over SSH, and return what it printed.
  """
  @spec run_code!(t(), String.t()) :: String.t()
  def run_code!(vm, code) do
    {:ok, connection} = connect(vm, vm.login)
    {:ok, channel} = :ssh_connection.session_channel(connection, 10_000)
    :success = :ssh_connection.exec(connection, channel, String.to_charlist(code), 10_000)
    output = collect(connection, channel, "")
    :ok = :ssh.close(connection)
    output
  end

  @doc """
  Check whether SSH accepts a password, or other options for `:ssh.connect/3`.
  """
  @spec login?(t(), String.t() | keyword()) :: boolean()
  def login?(vm, password) when is_binary(password), do: login?(vm, password_login(password))

  def login?(vm, login) do
    case connect(vm, login) do
      {:ok, connection} -> :ssh.close(connection) == :ok
      {:error, _reason} -> false
    end
  end

  defp password_login(password) do
    [password: String.to_charlist(password), auth_methods: ~c"password,keyboard-interactive"]
  end

  defp connect(vm, login) do
    {:ok, _started} = Application.ensure_all_started(:ssh)

    options = [
      user: ~c"kiosk",
      silently_accept_hosts: true,
      save_accepted_host: false,
      user_interaction: false
    ]

    :ssh.connect(~c"127.0.0.1", vm.ssh_port, options ++ login)
  end

  @doc """
  Wait until `fun` returns something other than `nil` or `false`, and return it.
  """
  @spec wait_until!(t(), String.t(), (-> result), non_neg_integer()) :: result
        when result: term()
  def wait_until!(vm, what, fun, seconds \\ 60) do
    deadline = System.monotonic_time(:millisecond) + seconds * 1000
    poll(vm, what, fun, deadline)
  end

  defp poll(vm, what, fun, deadline) do
    cond do
      result = fun.() ->
        result

      System.monotonic_time(:millisecond) > deadline ->
        raise "timed out waiting for #{what}. The console's output is in #{serial_log(vm)}"

      true ->
        check_running!(vm)
        Process.sleep(250)
        poll(vm, what, fun, deadline)
    end
  end

  defp check_running!(%{port: port} = vm) do
    receive do
      {^port, {:exit_status, status}} ->
        raise "QEMU stopped with status #{status}: #{output(vm, "")}"
    after
      0 -> :ok
    end
  end

  defp output(%{port: port} = vm, acc) do
    receive do
      {^port, {:data, data}} -> output(vm, acc <> data)
    after
      0 -> acc
    end
  end

  defp args(vm, disk, kernel) do
    [
      ["-machine", "virt", "-accel", "kvm", "-accel", "tcg", "-cpu", "max"],
      # With 2 GB, WebKit keeps fewer pages in memory than on most devices
      ["-smp", "4", "-m", "3G", "-monitor", "none", "-serial", "file:#{serial_log(vm)}"],
      ["-kernel", kernel],
      ["-append", "root=/dev/vda1 rootfstype=squashfs console=ttyAMA0"],
      ["-global", "virtio-mmio.force-legacy=false"],
      ["-drive", "if=none,file=#{disk},format=raw,id=disk"],
      ["-device", "virtio-blk-device,drive=disk,bus=virtio-mmio-bus.0"],
      ["-netdev", "user,id=net,#{forward(vm.ssh_port, 22)},#{forward(vm.web_port, 4000)}"],
      ["-device", "virtio-net-device,netdev=net"],
      ["-device", "virtio-gpu-gl-pci,edid=on,xres=#{@width},yres=#{@height}"],
      ["-device", "virtio-keyboard-pci", "-device", "virtio-tablet-pci"],
      ["-display", "egl-headless,rendernode=/dev/dri/renderD128"],
      ["-vnc", "unix:#{vnc_socket(vm)}"]
    ]
    |> List.flatten()
  end

  defp forward(host_port, port), do: "hostfwd=tcp:127.0.0.1:#{host_port}-:#{port}"

  defp vnc_socket(vm), do: Path.join(vm.dir, "vnc")
  defp serial_log(vm), do: Path.join(vm.dir, "serial.log")

  # The web server is checked from inside, because it may not be reachable from the network
  defp ready?(vm) do
    login?(vm, vm.login) and
      run_code!(vm, """
      {:ok, _started} = Application.ensure_all_started(:inets)
      page = :httpc.request(:get, {~c"http://127.0.0.1:4000/", []}, [timeout: 5000], [])
      network? = Enum.any?(VintageNet.get(["name_servers"], []), &(&1.from != [:global]))
      IO.inspect(match?({:ok, _}, page) and network?, label: "ready")
      """) =~ "ready: true"
  end

  defp collect(connection, channel, acc) do
    receive do
      {:ssh_cm, ^connection, {:data, ^channel, _type, data}} ->
        collect(connection, channel, acc <> data)

      {:ssh_cm, ^connection, {:closed, ^channel}} ->
        acc

      {:ssh_cm, ^connection, _other} ->
        collect(connection, channel, acc)
    after
      30_000 -> raise "no answer over SSH. Output so far: #{acc}"
    end
  end

  defp free_port() do
    {:ok, socket} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, port} = :inet.port(socket)
    :ok = :gen_tcp.close(socket)
    port
  end

  defp run!(command, args, env \\ []) do
    case System.cmd(find!(command), args, env: env) do
      {output, 0} -> output
      {output, status} -> raise "#{command} failed with status #{status}: #{output}"
    end
  end

  defp find!(command) do
    System.find_executable(command) || raise "#{command} isn't installed"
  end
end
