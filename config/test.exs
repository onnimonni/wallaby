import Config

# Prevents timeouts in ExUnit
config :wallaby,
  driver: Wallaby.Selenium,
  hackney_options: [timeout: 10_000, recv_timeout: 10_000],
  tmp_dir_prefix: "wallaby_test",
  enable_event_emitter: true
