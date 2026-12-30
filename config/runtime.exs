import Config

Application.ensure_all_started(:logger_backends)
LoggerBackends.add(RingLogger)

# The SSH password and public key that were chosen in `mix burn`. They're set here because SSH
# starts before KioskDemo, and the public password must not work until then. Nerves.Runtime.KV
# isn't running yet either. The password is on the MicroSD card, so a slow hash wouldn't protect it.
if config_target() != :host do
  case UBootEnv.read() do
    {:ok, kv} ->
      password = kv["kiosk_password"] || ""
      key = String.trim(kv["kiosk_ssh_key"] || "")

      if key != "", do: config(:nerves_ssh, authorized_keys: [key])

      cond do
        password != "" ->
          config :nerves_ssh, unlisted_user_password: NervesSSH.PBKDF2.hash(password, 1000)

        # Even if the key has a mistake, because the public password would be a surprise
        key != "" ->
          config :nerves_ssh, unlisted_user_password: nil

        true ->
          :ok
      end

    {:error, _reason} ->
      # Nobody knows what was chosen, so only keys that are on the device already work
      config :nerves_ssh, unlisted_user_password: nil
  end
end
