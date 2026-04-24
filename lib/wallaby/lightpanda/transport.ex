defmodule Wallaby.Lightpanda.Transport do
  @moduledoc false

  use GenServer

  defmodule Websocket do
    @moduledoc false

    use WebSockex

    @spec start_link(String.t()) :: GenServer.on_start()
    def start_link(ws_url) do
      opts = if String.starts_with?(ws_url, "wss://"), do: [insecure: false], else: []
      WebSockex.start_link(ws_url, __MODULE__, %{parent_pid: self()}, opts)
    end

    @impl WebSockex
    def handle_frame({:text, msg}, %{parent_pid: parent_pid} = state) do
      send(parent_pid, {:frame, msg})
      {:ok, state}
    end

    @impl WebSockex
    def handle_disconnect(_disconnect_map, state) do
      send(state.parent_pid, :connection_lost)
      {:ok, state}
    end

    @spec send_frame(pid(), String.t()) :: :ok | {:error, term()}
    def send_frame(pid, msg) do
      WebSockex.send_frame(pid, {:text, msg})
    end
  end

  @type call_opt :: {:session_id, String.t()}

  @spec start_link(String.t(), pid()) :: GenServer.on_start()
  def start_link(ws_url, owner_pid) do
    GenServer.start_link(__MODULE__, {ws_url, owner_pid})
  end

  @spec call(pid(), String.t(), map(), [call_opt], timeout()) :: {:ok, map()} | {:error, map()}
  def call(pid, method, params \\ %{}, opts \\ [], timeout \\ :infinity) do
    GenServer.call(pid, {:call, method, params, opts}, timeout)
  end

  @impl GenServer
  def init({ws_url, owner_pid}) do
    {:ok, ws_pid} = Websocket.start_link(ws_url)

    {:ok, %{next_id: 1, owner_pid: owner_pid, pending: %{}, ws_pid: ws_pid}}
  end

  @impl GenServer
  def handle_call(
        {:call, method, params, opts},
        from,
        %{next_id: next_id, pending: pending} = state
      ) do
    payload =
      %{
        "id" => next_id,
        "method" => method,
        "params" => params
      }
      |> maybe_put_session_id(opts[:session_id])

    case Websocket.send_frame(state.ws_pid, Jason.encode!(payload)) do
      :ok ->
        pending =
          pending
          |> Map.put(next_id, from)

        {:noreply, %{state | next_id: next_id + 1, pending: pending}}

      {:error, reason} ->
        {:reply, {:error, %{"message" => inspect(reason)}}, state}
    end
  end

  @impl GenServer
  def handle_info({:frame, raw_msg}, %{pending: pending} = state) do
    case Jason.decode(raw_msg) do
      {:ok, %{"id" => id} = msg} ->
        {:noreply, handle_response_message(state, pending, id, msg)}

      {:ok, %{"method" => _method} = msg} ->
        send(state.owner_pid, {:cdp_event, msg})
        {:noreply, state}

      _ ->
        {:noreply, state}
    end
  end

  def handle_info(:connection_lost, %{pending: pending} = state) do
    for {_id, from} <- pending do
      GenServer.reply(from, {:error, %{"message" => "lightpanda connection lost"}})
    end

    {:stop, :connection_lost, %{state | pending: %{}}}
  end

  defp handle_response_message(state, pending, id, msg) do
    case Map.pop(pending, id) do
      {nil, pending} ->
        %{state | pending: pending}

      {from, pending} ->
        GenServer.reply(from, to_reply(msg))
        %{state | pending: pending}
    end
  end

  defp to_reply(%{"error" => error}), do: {:error, error}
  defp to_reply(%{"result" => result}), do: {:ok, result}
  defp to_reply(_msg), do: {:ok, %{}}

  defp maybe_put_session_id(payload, nil), do: payload
  defp maybe_put_session_id(payload, session_id), do: Map.put(payload, "sessionId", session_id)
end
