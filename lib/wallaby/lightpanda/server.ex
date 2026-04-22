defmodule Wallaby.Lightpanda.BrowserServer do
  @moduledoc false

  use GenServer

  alias Wallaby.DependencyError
  alias Wallaby.Driver.Utils

  @default_host "127.0.0.1"
  @default_startup_timeout :timer.seconds(10)

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @spec ws_url() :: String.t()
  def ws_url do
    GenServer.call(__MODULE__, :ws_url)
  end

  @spec validate() :: :ok | {:error, DependencyError.t()}
  def validate do
    with {:ok, config} <- lightpanda_config(),
         :ok <- validate_config(config) do
      :ok
    end
  end

  @impl GenServer
  def init(_opts) do
    with {:ok, config} <- lightpanda_config(),
         {:ok, state} <- start_server(config) do
      {:ok, state}
    else
      {:error, exception} ->
        raise exception
    end
  end

  @impl GenServer
  def handle_call(:ws_url, _from, state) do
    {:reply, state.ws_url, state}
  end

  @impl GenServer
  def handle_info({_port, {:data, _output}}, state) do
    {:noreply, state}
  end

  def handle_info({_port, {:exit_status, _status}}, state) do
    {:noreply, state}
  end

  @impl GenServer
  def terminate(_reason, %{wrapper_port: wrapper_port}) when is_port(wrapper_port) do
    Port.close(wrapper_port)
    :ok
  rescue
    _ -> :ok
  end

  def terminate(_reason, _state), do: :ok

  defp start_server(config) do
    case Keyword.get(config, :url) do
      nil ->
        start_local_server(config)

      url ->
        {:ok, %{ws_url: normalize_url(url), port: nil, wrapper_port: nil}}
    end
  end

  defp start_local_server(config) do
    with {:ok, path} <- find_lightpanda_executable(config),
         port <- Utils.find_available_port(),
         {:ok, wrapper_port} <- open_lightpanda(path, port),
         :ok <-
           wait_until_ready(port, Keyword.get(config, :startup_timeout, @default_startup_timeout)) do
      {:ok, %{ws_url: "ws://#{@default_host}:#{port}/", port: port, wrapper_port: wrapper_port}}
    end
  end

  defp lightpanda_config do
    {:ok, Application.get_env(:wallaby, :lightpanda, [])}
  end

  defp validate_config(config) do
    case Keyword.get(config, :url) do
      nil ->
        case find_lightpanda_executable(config) do
          {:ok, _path} -> :ok
          error -> error
        end

      _url ->
        :ok
    end
  end

  defp normalize_url("http://" <> _ = url) do
    url
    |> String.trim_trailing("/")
    |> String.replace_prefix("http://", "ws://")
    |> Kernel.<>("/")
  end

  defp normalize_url("https://" <> _ = url) do
    url
    |> String.trim_trailing("/")
    |> String.replace_prefix("https://", "wss://")
    |> Kernel.<>("/")
  end

  defp normalize_url(url), do: String.trim_trailing(url, "/") <> "/"

  defp find_lightpanda_executable(config) do
    configured_path = Keyword.get(config, :path, "lightpanda")

    [Path.expand(configured_path), configured_path]
    |> Enum.find_value(&System.find_executable/1)
    |> case do
      nil ->
        exception =
          DependencyError.exception("""
          Wallaby can't find lightpanda.
          Install the lightpanda binary or configure it with `config :wallaby, :lightpanda, path: <path>`.
          """)

        {:error, exception}

      path ->
        {:ok, path}
    end
  end

  defp open_lightpanda(path, port) do
    wrapper_port =
      Port.open(
        {:spawn_executable, to_charlist(path)},
        [
          :binary,
          :stream,
          :use_stdio,
          :stderr_to_stdout,
          :exit_status,
          args: ["serve", "--host", @default_host, "--port", Integer.to_string(port)],
          env: [{~c"LIGHTPANDA_DISABLE_TELEMETRY", ~c"true"}]
        ]
      )

    {:ok, wrapper_port}
  rescue
    _error ->
      exception =
        DependencyError.exception("""
        Wallaby failed to start lightpanda from #{path}.
        """)

      {:error, exception}
  end

  defp wait_until_ready(port, timeout) do
    started_at = System.monotonic_time(:millisecond)
    :inets.start()
    do_wait_until_ready(port, started_at, timeout)
  end

  defp do_wait_until_ready(port, started_at, timeout) do
    url = String.to_charlist("http://#{@default_host}:#{port}/json/version")

    case :httpc.request(:get, {url, []}, [], []) do
      {:ok, {{_, 200, _}, _headers, _body}} ->
        :ok

      _ ->
        if System.monotonic_time(:millisecond) - started_at >= timeout do
          exception =
            DependencyError.exception("""
            Wallaby timed out waiting for lightpanda to start on port #{port}.
            """)

          {:error, exception}
        else
          Process.sleep(100)
          do_wait_until_ready(port, started_at, timeout)
        end
    end
  end
end
