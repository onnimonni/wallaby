defmodule Wallaby.Lightpanda do
  @moduledoc """
  Experimental driver for running Wallaby against a Lightpanda CDP endpoint.

  This driver talks to Lightpanda over the Chrome DevTools Protocol instead of
  the WebDriver protocol used by `Wallaby.Chrome` and `Wallaby.Selenium`.

  ## Configuration

  ```elixir
  config :wallaby,
    driver: Wallaby.Lightpanda,
    lightpanda: [
      # Either point at an existing CDP endpoint...
      url: "ws://127.0.0.1:9222/"

      # ...or let Wallaby boot the binary for you:
      # path: "/path/to/lightpanda"
    ]
  ```

  The implementation is intentionally conservative. Common navigation, query,
  form, cookie, screenshot, frame, and script APIs are supported. Window,
  dialog, touch, and low-level pointer operations remain limited.
  """

  use Supervisor

  @behaviour Wallaby.Driver

  alias Wallaby.Lightpanda.BrowserServer
  alias Wallaby.Lightpanda.SessionServer
  alias Wallaby.{Element, Session}

  @doc false
  def start_link(opts \\ []) do
    Supervisor.start_link(__MODULE__, :ok, opts)
  end

  @doc false
  def init(_) do
    children = [
      Wallaby.Driver.LogStore,
      {BrowserServer, []}
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end

  @doc false
  def validate do
    BrowserServer.validate()
  end

  @doc false
  def start_session(opts \\ []) do
    ws_url = Keyword.get(opts, :url, BrowserServer.ws_url())

    case SessionServer.start_link(ws_url, opts) do
      {:ok, server} ->
        with {:ok, target_id} <- SessionServer.current_target_id(server) do
          session = %Session{
            capabilities: %{},
            driver: __MODULE__,
            id: target_id,
            server: server,
            session_url: "lightpanda://session/#{target_id}",
            url: "lightpanda://session/#{target_id}"
          }

          {:ok, session}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc false
  def end_session(%Session{server: server}) do
    SessionServer.stop(server)
    :ok
  end

  @doc false
  def blank_page?(session) do
    case current_url(session) do
      {:ok, "about:blank"} -> true
      {:ok, "data:,"} -> true
      _ -> false
    end
  end

  @doc false
  def accept_alert(_session, _fun), do: {:error, :not_supported}
  @doc false
  def dismiss_alert(_session, _fun), do: {:error, :not_supported}
  @doc false
  def accept_confirm(_session, _fun), do: {:error, :not_supported}
  @doc false
  def dismiss_confirm(_session, _fun), do: {:error, :not_supported}
  @doc false
  def accept_prompt(_session, _input, _fun), do: {:error, :not_supported}
  @doc false
  def dismiss_prompt(_session, _fun), do: {:error, :not_supported}

  @doc false
  def window_handle(%Session{server: server}) do
    SessionServer.current_target_id(server)
  end

  @doc false
  def window_handles(%Session{server: server}) do
    SessionServer.window_handles(server)
  end

  @doc false
  def focus_window(%Session{server: server} = session, window_handle) do
    with {:ok, nil} <- SessionServer.focus_window(server, window_handle) do
      {:ok, session}
    end
  end

  @doc false
  def close_window(%Session{server: server}) do
    SessionServer.close_window(server)
  end

  @doc false
  def get_window_size(%Session{server: server}) do
    SessionServer.get_window_size(server)
  end

  @doc false
  def set_window_size(%Session{server: server}, width, height) do
    SessionServer.set_window_size(server, width, height)
  end

  @doc false
  def get_window_position(_session), do: {:error, :not_supported}
  @doc false
  def set_window_position(_session, _x, _y), do: {:error, :not_supported}
  @doc false
  def maximize_window(_session), do: {:error, :not_supported}

  @doc false
  def focus_frame(%Session{server: server}, nil) do
    SessionServer.focus_frame(server, nil)
  end

  def focus_frame(%Session{server: server}, %Element{id: id}) do
    SessionServer.focus_frame(server, id)
  end

  @doc false
  def focus_parent_frame(%Session{server: server}) do
    SessionServer.focus_parent_frame(server)
  end

  @doc false
  def cookies(%Session{server: server}) do
    SessionServer.cookies(server)
  end

  @doc false
  def current_path(%Session{} = session) do
    with {:ok, url} <- current_url(session) do
      url
      |> URI.parse()
      |> Map.fetch(:path)
    end
  end

  @doc false
  def current_url(%Session{server: server}) do
    SessionServer.current_url(server)
  end

  @doc false
  def page_source(%Session{server: server}) do
    SessionServer.page_source(server)
  end

  @doc false
  def page_title(%Session{server: server}) do
    SessionServer.page_title(server)
  end

  @doc false
  def set_cookie(%Session{server: server}, key, value, attributes \\ []) do
    SessionServer.set_cookie(server, key, value, attributes)
  end

  @doc false
  def visit(%Session{server: server}, path) do
    SessionServer.visit(server, path)
  end

  @doc false
  def attribute(%Element{} = element, name) do
    element
    |> session_server()
    |> SessionServer.attribute(element.id, name)
  end

  @doc false
  def clear(%Element{} = element) do
    element
    |> session_server()
    |> SessionServer.clear(element.id)
  end

  @doc false
  def click(%Element{} = element) do
    element
    |> session_server()
    |> SessionServer.click(element.id)
  end

  @doc false
  def click(_parent, _button), do: {:error, :not_supported}
  @doc false
  def double_click(_parent), do: {:error, :not_supported}
  @doc false
  def button_down(_parent, _button), do: {:error, :not_supported}
  @doc false
  def button_up(_parent, _button), do: {:error, :not_supported}

  @doc false
  def hover(%Element{} = element) do
    element
    |> session_server()
    |> SessionServer.hover(element.id)
  end

  @doc false
  def move_mouse_by(_parent, _x_offset, _y_offset), do: {:error, :not_supported}
  @doc false
  def touch_down(_session, _element, _x, _y), do: {:error, :not_supported}
  @doc false
  def touch_up(_session), do: {:error, :not_supported}
  @doc false
  def tap(_element), do: {:error, :not_supported}
  @doc false
  def touch_move(_parent, _x, _y), do: {:error, :not_supported}
  @doc false
  def touch_scroll(_element, _x_offset, _y_offset), do: {:error, :not_supported}

  @doc false
  def displayed(%Element{} = element) do
    element
    |> session_server()
    |> SessionServer.displayed(element.id)
  end

  @doc false
  def selected(%Element{} = element) do
    element
    |> session_server()
    |> SessionServer.selected(element.id)
  end

  @doc false
  def set_value(%Element{} = element, value) do
    element
    |> session_server()
    |> SessionServer.set_value(element.id, value)
  end

  @doc false
  def text(%Element{} = element) do
    element
    |> session_server()
    |> SessionServer.text(element.id)
  end

  @doc false
  def execute_script(parent, script, args \\ []) do
    parent
    |> session_server()
    |> SessionServer.execute_script(script, args)
  end

  @doc false
  def execute_script_async(parent, script, args \\ []) do
    parent
    |> session_server()
    |> SessionServer.execute_script_async(script, args)
  end

  @doc false
  def find_elements(%Session{server: server} = session, compiled_query) do
    with {:ok, ids} <- SessionServer.find_elements(server, nil, compiled_query) do
      {:ok, Enum.map(ids, &build_element(session, &1))}
    end
  end

  def find_elements(%Element{} = parent, compiled_query) do
    with {:ok, ids} <-
           parent |> session_server() |> SessionServer.find_elements(parent.id, compiled_query) do
      {:ok, Enum.map(ids, &build_element(parent, &1))}
    end
  end

  @doc false
  def send_keys(%Session{server: server}, keys) do
    SessionServer.send_keys(server, nil, keys)
  end

  def send_keys(%Element{} = element, keys) do
    element
    |> session_server()
    |> SessionServer.send_keys(element.id, keys)
  end

  @doc false
  def take_screenshot(%Session{server: server}) do
    case SessionServer.take_screenshot(server) do
      {:ok, image_data} -> image_data
      error -> error
    end
  end

  def take_screenshot(%Element{} = element) do
    case element |> session_server() |> SessionServer.take_screenshot(element.id) do
      {:ok, image_data} -> image_data
      error -> error
    end
  end

  @doc false
  def element_size(%Element{} = element) do
    element
    |> session_server()
    |> SessionServer.element_size(element.id)
  end

  @doc false
  def element_location(%Element{} = element) do
    element
    |> session_server()
    |> SessionServer.element_location(element.id)
  end

  defp build_element(parent, id) do
    session_id =
      case parent do
        %Session{id: session_id} -> session_id
        %Element{session_url: session_url} -> session_url |> String.split("/") |> List.last()
      end

    %Element{
      driver: __MODULE__,
      id: id,
      parent: parent,
      session_url: "lightpanda://session/#{session_id}",
      url: "lightpanda://session/#{session_id}/element/#{id}"
    }
  end

  defp session_server(%Session{server: server}), do: server
  defp session_server(%Element{parent: parent}), do: session_server(parent)
end
