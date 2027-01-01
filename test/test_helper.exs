# See test/qemu_test.exs
# The default of 100 ms is too short when the computer is busy
ExUnit.start(exclude: [:qemu], assert_receive_timeout: 5_000)
