import Config

Application.ensure_all_started(:logger_backends)
LoggerBackends.add(RingLogger)

# The SSH password that was chosen in `mix burn`. It's set here because SSH starts before
# KioskDemo, and the public password must not work until then. Nerves.Runtime.KV isn't running
# yet either. The password is on the MicroSD card, so a slow hash wouldn't protect it.
if config_target() != :host do
  case UBootEnv.read() do
    {:ok, %{"kiosk_password" => password}} when password != "" ->
      config :nerves_ssh, unlisted_user_password: NervesSSH.PBKDF2.hash(password, 1000)

    {:ok, _not_chosen} ->
      :ok

    {:error, _reason} ->
      # Nobody knows whether a password was chosen, so only SSH keys work
      config :nerves_ssh, unlisted_user_password: nil
  end
end
