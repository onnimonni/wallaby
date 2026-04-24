defmodule Wallaby.Lightpanda.SessionServer do
  @moduledoc false

  use GenServer

  alias Wallaby.Lightpanda.{Logger, Transport}

  @default_wait_timeout :timer.seconds(5)

  # Read at call time so runtime config changes (e.g. Application.put_env in tests) take effect.
  # Configurable via: config :wallaby, :lightpanda_call_timeout, timeout_in_ms
  defp call_timeout do
    Application.get_env(:wallaby, :lightpanda_call_timeout, :timer.seconds(30))
  end

  @helper_install_script """
  (() => {
    if (window.__wallaby) {
      return;
    }

    window.__wallaby = {
      nextId: 1,
      refs: new Map(),

      ref(node) {
        for (const [id, current] of this.refs.entries()) {
          if (current === node) return id;
        }

        const id = String(this.nextId++);
        this.refs.set(id, node);
        return id;
      },

      get(id) {
        const key = String(id);
        const node = this.refs.get(key);

        if (!node) return null;
        if (node.nodeType === 1 && !node.isConnected && node !== document.documentElement) {
          this.refs.delete(key);
          return null;
        }

        return node;
      },

      currentRoot(frameStack) {
        let root = document;

        for (const frameId of frameStack || []) {
          const frame = this.get(frameId);
          if (!frame || !frame.contentDocument) return null;
          root = frame.contentDocument;
        }

        return root;
      },

      xpathAll(root, selector) {
        const doc = root.ownerDocument || root;
        const result = doc.evaluate(
          selector,
          root,
          null,
          XPathResult.ORDERED_NODE_ITERATOR_TYPE,
          null
        );

        const nodes = [];
        let node = result.iterateNext();

        while (node) {
          nodes.push(node);
          node = result.iterateNext();
        }

        return nodes;
      },

      deserialize(value) {
        if (Array.isArray(value)) {
          return value.map((item) => this.deserialize(item));
        }

        if (value && typeof value === "object") {
          const refId =
            value["element-6066-11e4-a52e-4f735466cecf"] ||
            value["ELEMENT"];

          if (refId) {
            return this.get(refId);
          }

          return Object.fromEntries(
            Object.entries(value).map(([key, item]) => [key, this.deserialize(item)])
          );
        }

        return value;
      },

      stale() {
        return { __wallaby_error: "stale_reference" };
      },

      visible(node) {
        if (!node || !node.getBoundingClientRect) return false;

        const style = window.getComputedStyle(node);
        const rect = node.getBoundingClientRect();

        return (
          style.display !== "none" &&
          style.visibility !== "hidden" &&
          parseFloat(style.opacity || "1") > 0 &&
          rect.width > 0 &&
          rect.height > 0
        );
      },

      dispatchInput(node) {
        node.dispatchEvent(new Event("input", { bubbles: true }));
        node.dispatchEvent(new Event("change", { bubbles: true }));
      },

      setValue(node, value) {
        if (!node) return this.stale();

        const tag = (node.tagName || "").toLowerCase();
        const type = (node.type || "").toLowerCase();

        if (value === "__wallaby_selected__") {
          if (tag === "option") {
            node.selected = true;
            if (node.parentElement) this.dispatchInput(node.parentElement);
          } else {
            node.checked = true;
            this.dispatchInput(node);
          }

          return null;
        }

        if (value === "__wallaby_unselected__") {
          if (tag === "option") {
            node.selected = false;
            if (node.parentElement) this.dispatchInput(node.parentElement);
          } else {
            node.checked = false;
            this.dispatchInput(node);
          }

          return null;
        }

        if (tag === "input" && type === "file") {
          return { __wallaby_error: "file_input" };
        }

        if (node.isContentEditable) {
          node.textContent = String(value ?? "");
          this.dispatchInput(node);
          return null;
        }

        if ("value" in node) {
          node.value = String(value ?? "");
          this.dispatchInput(node);
          return null;
        }

        node.setAttribute("value", String(value ?? ""));
        return null;
      }
    };
  })();
  """

  @spec start_link(String.t(), keyword()) :: GenServer.on_start()
  def start_link(ws_url, opts \\ []) do
    GenServer.start_link(__MODULE__, {ws_url, opts})
  end

  @spec stop(pid()) :: :ok
  def stop(pid) do
    GenServer.stop(pid, :normal)
  end

  @spec current_target_id(pid()) :: {:ok, String.t()} | {:error, term()}
  def current_target_id(pid) do
    GenServer.call(pid, :current_target_id, call_timeout())
  end

  @spec log(pid()) :: {:ok, [map()]} | {:error, term()}
  def log(pid), do: GenServer.call(pid, :drain_logs, call_timeout())

  @spec find_elements(pid(), String.t() | nil, Wallaby.Query.compiled()) ::
          {:ok, [String.t()]} | {:error, term()}
  def find_elements(pid, parent_id, query) do
    GenServer.call(pid, {:find_elements, parent_id, query}, call_timeout())
  end

  @spec execute_script(pid(), String.t(), list()) :: {:ok, any()} | {:error, term()}
  def execute_script(pid, script, args) do
    GenServer.call(pid, {:execute_script, script, args}, call_timeout())
  end

  @spec execute_script_async(pid(), String.t(), list()) :: {:ok, any()} | {:error, term()}
  def execute_script_async(pid, script, args) do
    GenServer.call(pid, {:execute_script_async, script, args}, call_timeout())
  end

  @spec visit(pid(), String.t()) :: :ok | {:error, term()}
  def visit(pid, url) do
    GenServer.call(pid, {:visit, url}, call_timeout())
  end

  @spec current_url(pid()) :: {:ok, String.t()} | {:error, term()}
  def current_url(pid), do: GenServer.call(pid, :current_url, call_timeout())

  @spec page_title(pid()) :: {:ok, String.t()} | {:error, term()}
  def page_title(pid), do: GenServer.call(pid, :page_title, call_timeout())

  @spec page_source(pid()) :: {:ok, String.t()} | {:error, term()}
  def page_source(pid), do: GenServer.call(pid, :page_source, call_timeout())

  @spec attribute(pid(), String.t(), String.t()) :: {:ok, String.t() | nil} | {:error, term()}
  def attribute(pid, element_id, name) do
    GenServer.call(pid, {:attribute, element_id, name}, call_timeout())
  end

  @spec text(pid(), String.t()) :: {:ok, String.t()} | {:error, term()}
  def text(pid, element_id), do: GenServer.call(pid, {:text, element_id}, call_timeout())

  @spec displayed(pid(), String.t()) :: {:ok, boolean()} | {:error, term()}
  def displayed(pid, element_id),
    do: GenServer.call(pid, {:displayed, element_id}, call_timeout())

  @spec selected(pid(), String.t()) :: {:ok, boolean()} | {:error, term()}
  def selected(pid, element_id), do: GenServer.call(pid, {:selected, element_id}, call_timeout())

  @spec clear(pid(), String.t()) :: {:ok, nil} | {:error, term()}
  def clear(pid, element_id), do: GenServer.call(pid, {:clear, element_id}, call_timeout())

  @spec set_value(pid(), String.t(), any()) :: {:ok, nil} | {:error, term()}
  def set_value(pid, element_id, value) do
    GenServer.call(pid, {:set_value, element_id, value}, call_timeout())
  end

  @spec click(pid(), String.t()) :: {:ok, nil} | {:error, term()}
  def click(pid, element_id), do: GenServer.call(pid, {:click, element_id}, call_timeout())

  @spec hover(pid(), String.t()) :: {:ok, nil} | {:error, term()}
  def hover(pid, element_id), do: GenServer.call(pid, {:hover, element_id}, call_timeout())

  @spec send_keys(pid(), String.t() | nil, list()) :: {:ok, nil} | {:error, term()}
  def send_keys(pid, element_id, keys) do
    GenServer.call(pid, {:send_keys, element_id, keys}, call_timeout())
  end

  @spec take_screenshot(pid(), String.t() | nil) :: {:ok, binary()} | {:error, term()}
  def take_screenshot(pid, element_id \\ nil) do
    GenServer.call(pid, {:take_screenshot, element_id}, call_timeout())
  end

  @spec cookies(pid()) :: {:ok, [map()]} | {:error, term()}
  def cookies(pid), do: GenServer.call(pid, :cookies, call_timeout())

  @spec set_cookie(pid(), String.t(), String.t(), keyword()) :: {:ok, nil} | {:error, term()}
  def set_cookie(pid, key, value, attributes) do
    GenServer.call(pid, {:set_cookie, key, value, attributes}, call_timeout())
  end

  @spec window_handles(pid()) :: {:ok, [String.t()]} | {:error, term()}
  def window_handles(pid), do: GenServer.call(pid, :window_handles, call_timeout())

  @spec focus_window(pid(), String.t()) :: {:ok, nil} | {:error, term()}
  def focus_window(pid, handle), do: GenServer.call(pid, {:focus_window, handle}, call_timeout())

  @spec close_window(pid()) :: {:ok, nil} | {:error, term()}
  def close_window(pid), do: GenServer.call(pid, :close_window, call_timeout())

  @spec focus_frame(pid(), String.t() | nil) :: {:ok, nil} | {:error, term()}
  def focus_frame(pid, frame_element_id) do
    GenServer.call(pid, {:focus_frame, frame_element_id}, call_timeout())
  end

  @spec focus_parent_frame(pid()) :: {:ok, nil} | {:error, term()}
  def focus_parent_frame(pid), do: GenServer.call(pid, :focus_parent_frame, call_timeout())

  @spec get_window_size(pid()) :: {:ok, map()} | {:error, term()}
  def get_window_size(pid), do: GenServer.call(pid, :get_window_size, call_timeout())

  @spec set_window_size(pid(), pos_integer(), pos_integer()) :: {:ok, nil} | {:error, term()}
  def set_window_size(pid, width, height) do
    GenServer.call(pid, {:set_window_size, width, height}, call_timeout())
  end

  @spec element_size(pid(), String.t()) :: {:ok, tuple()} | {:error, term()}
  def element_size(pid, element_id),
    do: GenServer.call(pid, {:element_size, element_id}, call_timeout())

  @spec element_location(pid(), String.t()) :: {:ok, tuple()} | {:error, term()}
  def element_location(pid, element_id),
    do: GenServer.call(pid, {:element_location, element_id}, call_timeout())

  @impl GenServer
  def init({ws_url, opts}) do
    {:ok, transport_pid} = Transport.start_link(ws_url, self())

    with {:ok, target_id} <- create_target(transport_pid, nil),
         {:ok, session_id} <- attach_target(transport_pid, target_id),
         {:ok, state} <-
           enable_target(%{
             browser_context_id: nil,
             current_session_id: session_id,
             current_target_id: target_id,
             frame_stack: [],
             logs: [],
             targets: %{target_id => session_id},
             transport_pid: transport_pid
           }) do
      state =
        case opts[:window_size] do
          [width: width, height: height] ->
            case apply_window_size(state, width, height) do
              {:ok, new_state} -> new_state
              _ -> state
            end

          _ ->
            state
        end

      {:ok, state}
    else
      {:error, reason} ->
        {:stop, reason}
    end
  end

  @impl GenServer
  def terminate(_reason, _state) do
    :ok
  end

  @impl GenServer
  def handle_info({:cdp_event, event}, state) do
    case Logger.from_event(event) do
      nil ->
        {:noreply, state}

      log ->
        {:noreply, %{state | logs: [log | state.logs]}}
    end
  end

  @impl GenServer
  def handle_call(:current_target_id, _from, state) do
    {:reply, {:ok, state.current_target_id}, state}
  end

  def handle_call(:drain_logs, _from, state) do
    {:reply, {:ok, Enum.reverse(state.logs)}, %{state | logs: []}}
  end

  def handle_call({:find_elements, parent_id, query}, _from, state) do
    using =
      case query do
        {:css, _selector} -> "css"
        {:xpath, _selector} -> "xpath"
      end

    {_method, selector} = query

    payload =
      Jason.encode!(%{
        frameStack: state.frame_stack,
        parentId: parent_id,
        selector: selector,
        using: using
      })

    expression = """
    (() => {
      const payload = #{payload};
      const root = payload.parentId
        ? window.__wallaby.get(payload.parentId)
        : window.__wallaby.currentRoot(payload.frameStack);

      if (!root) return [];

      const elements =
        payload.using === "css"
          ? Array.from(root.querySelectorAll(payload.selector))
          : window.__wallaby.xpathAll(root, payload.selector);

      return elements.map((element) => window.__wallaby.ref(element));
    })()
    """

    {:reply, runtime_evaluate(state, expression), state}
  end

  def handle_call({:execute_script, script, args}, _from, state) do
    {:reply, execute_user_script(state, script, args, false), state}
  end

  def handle_call({:execute_script_async, script, args}, _from, state) do
    {:reply, execute_user_script(state, script, args, true), state}
  end

  def handle_call({:visit, url}, _from, state) do
    reply =
      with {:ok, _result} <- target_call(state, "Page.navigate", %{"url" => url}),
           :ok <- wait_until_loaded(state) do
        :ok
      end

    {:reply, reply, %{state | frame_stack: []}}
  end

  def handle_call(:current_url, _from, state) do
    {:reply, runtime_evaluate(state, "window.location.href"), state}
  end

  def handle_call(:page_title, _from, state) do
    {:reply, runtime_evaluate(state, "document.title"), state}
  end

  def handle_call(:page_source, _from, state) do
    {:reply, runtime_evaluate(state, "document.documentElement.outerHTML"), state}
  end

  def handle_call({:attribute, element_id, name}, _from, state) do
    payload = Jason.encode!(%{elementId: element_id, name: name})

    expression = """
    (() => {
      const payload = #{payload};
      const element = window.__wallaby.get(payload.elementId);
      if (!element) return window.__wallaby.stale();

      if (payload.name === "value" && "value" in element) {
        return element.value;
      }

      return element.getAttribute(payload.name);
    })()
    """

    {:reply, runtime_evaluate(state, expression), state}
  end

  def handle_call({:text, element_id}, _from, state) do
    {:reply,
     eval_element(state, element_id, "return element.innerText || element.textContent || \"\";"),
     state}
  end

  def handle_call({:displayed, element_id}, _from, state) do
    {:reply, eval_element(state, element_id, "return window.__wallaby.visible(element);"), state}
  end

  def handle_call({:selected, element_id}, _from, state) do
    {:reply,
     eval_element(
       state,
       element_id,
       "return Boolean(element.selected !== undefined ? element.selected : element.checked);"
     ), state}
  end

  def handle_call({:clear, element_id}, _from, state) do
    {:reply, eval_element(state, element_id, "return window.__wallaby.setValue(element, \"\");"),
     state}
  end

  def handle_call({:set_value, element_id, value}, _from, state) do
    reply =
      case file_input?(state, element_id) do
        {:ok, true} when is_binary(value) ->
          set_file_input(state, element_id, value)

        _ ->
          payload = Jason.encode!(normalize_special_value(value))

          eval_element(
            state,
            element_id,
            "return window.__wallaby.setValue(element, #{payload});"
          )
      end

    {:reply, reply, state}
  end

  def handle_call({:click, element_id}, _from, state) do
    {:reply, eval_element(state, element_id, "element.click(); return null;", user_gesture: true),
     state}
  end

  def handle_call({:hover, element_id}, _from, state) do
    {:reply,
     eval_element(
       state,
       element_id,
       """
       element.dispatchEvent(new MouseEvent("mouseover", { bubbles: true }));
       element.dispatchEvent(new MouseEvent("mouseenter", { bubbles: true }));
       return null;
       """
     ), state}
  end

  def handle_call({:send_keys, element_id, keys}, _from, state) do
    reply =
      with {:ok, _result} <- focus_target(state, element_id),
           {:ok, nil} <- dispatch_keys(state, keys) do
        {:ok, nil}
      end

    {:reply, reply, state}
  end

  def handle_call({:take_screenshot, element_id}, _from, state) do
    reply =
      case element_id do
        nil ->
          with {:ok, result} <- target_call(state, "Page.captureScreenshot", %{}),
               {:ok, data} <- Map.fetch(result, "data") do
            {:ok, Base.decode64!(data)}
          end

        _ ->
          with {:ok, rect} <- element_rect(state, element_id),
               {:ok, result} <-
                 target_call(state, "Page.captureScreenshot", %{
                   "clip" => Map.put(rect, "scale", 1)
                 }),
               {:ok, data} <- Map.fetch(result, "data") do
            {:ok, Base.decode64!(data)}
          end
      end

    {:reply, reply, state}
  end

  def handle_call(:cookies, _from, state) do
    reply =
      with {:ok, result} <- target_call(state, "Network.getCookies", %{}),
           {:ok, cookies} <- Map.fetch(result, "cookies") do
        {:ok, cookies}
      end

    {:reply, reply, state}
  end

  def handle_call({:set_cookie, key, value, attributes}, _from, state) do
    reply =
      with {:ok, current_url} <- runtime_evaluate(state, "window.location.href"),
           params <- build_cookie_params(key, value, attributes, current_url),
           {:ok, _result} <- target_call(state, "Network.setCookie", params) do
        {:ok, nil}
      end

    {:reply, reply, state}
  end

  def handle_call(:window_handles, _from, state) do
    reply =
      with {:ok, target_infos} <- get_target_infos(state) do
        {:ok, Enum.map(target_infos, & &1["targetId"])}
      end

    {:reply, reply, state}
  end

  def handle_call({:focus_window, handle}, _from, state) do
    case ensure_target_attached(state, handle) do
      {:ok, state} ->
        {:reply, {:ok, nil}, %{state | current_target_id: handle, frame_stack: []}}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call(:close_window, _from, state) do
    reply =
      with {:ok, _result} <-
             browser_call(state, "Target.closeTarget", %{"targetId" => state.current_target_id}),
           {:ok, target_infos} <- get_target_infos(state) do
        remaining =
          target_infos
          |> Enum.reject(&(&1["targetId"] == state.current_target_id))

        {:ok, remaining}
      end

    case reply do
      {:ok, [next | _]} ->
        next_id = next["targetId"]

        case ensure_target_attached(state, next_id) do
          {:ok, state} ->
            targets = Map.delete(state.targets, state.current_target_id)

            {:reply, {:ok, nil},
             %{state | current_target_id: next_id, targets: targets, frame_stack: []}}

          {:error, reason} ->
            {:reply, {:error, reason}, state}
        end

      {:ok, []} ->
        targets = Map.delete(state.targets, state.current_target_id)
        {:reply, {:ok, nil}, %{state | targets: targets, frame_stack: []}}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:focus_frame, nil}, _from, state) do
    {:reply, {:ok, nil}, %{state | frame_stack: []}}
  end

  def handle_call({:focus_frame, frame_element_id}, _from, state) do
    reply =
      eval_element(
        state,
        frame_element_id,
        """
        if (!element.contentDocument) {
          return { __wallaby_error: "not_supported" };
        }

        return true;
        """
      )

    case reply do
      {:ok, true} ->
        frame_stack = Enum.reverse([frame_element_id | Enum.reverse(state.frame_stack)])
        {:reply, {:ok, nil}, %{state | frame_stack: frame_stack}}

      other ->
        {:reply, other, state}
    end
  end

  def handle_call(:focus_parent_frame, _from, state) do
    {:reply, {:ok, nil}, %{state | frame_stack: Enum.drop(state.frame_stack, -1)}}
  end

  def handle_call(:get_window_size, _from, state) do
    reply =
      with {:ok, width} <- runtime_evaluate(state, "window.innerWidth"),
           {:ok, height} <- runtime_evaluate(state, "window.innerHeight") do
        {:ok, %{"width" => width, "height" => height}}
      end

    {:reply, reply, state}
  end

  def handle_call({:set_window_size, width, height}, _from, state) do
    case apply_window_size(state, width, height) do
      {:ok, state} -> {:reply, {:ok, nil}, state}
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:element_size, element_id}, _from, state) do
    reply =
      with {:ok, rect} <- element_rect(state, element_id) do
        {:ok, {rect["width"], rect["height"]}}
      end

    {:reply, reply, state}
  end

  def handle_call({:element_location, element_id}, _from, state) do
    reply =
      with {:ok, rect} <- element_rect(state, element_id) do
        {:ok, {rect["x"], rect["y"]}}
      end

    {:reply, reply, state}
  end

  defp create_target(transport_pid, browser_context_id) do
    params =
      case browser_context_id do
        nil -> %{"url" => "about:blank"}
        value -> %{"browserContextId" => value, "url" => "about:blank"}
      end

    with {:ok, result} <-
           Transport.call(
             transport_pid,
             "Target.createTarget",
             params
           ),
         {:ok, target_id} <- Map.fetch(result, "targetId") do
      {:ok, target_id}
    end
  end

  defp attach_target(transport_pid, target_id) do
    with {:ok, result} <-
           Transport.call(
             transport_pid,
             "Target.attachToTarget",
             %{"flatten" => true, "targetId" => target_id}
           ),
         {:ok, session_id} <- Map.fetch(result, "sessionId") do
      {:ok, session_id}
    end
  end

  defp enable_target(state) do
    with {:ok, _} <- target_call(state, "Runtime.enable", %{}),
         {:ok, _} <- target_call(state, "Page.enable", %{}),
         {:ok, _} <- target_call(state, "Network.enable", %{}),
         {:ok, _} <-
           target_call(state, "Page.addScriptToEvaluateOnNewDocument", %{
             "source" => @helper_install_script
           }),
         {:ok, _} <- runtime_evaluate(state, @helper_install_script) do
      {:ok, state}
    end
  end

  defp browser_call(state, method, params) do
    Transport.call(state.transport_pid, method, params, [], call_timeout())
  end

  defp target_call(state, method, params) do
    Transport.call(
      state.transport_pid,
      method,
      params,
      [session_id: state.current_session_id],
      call_timeout()
    )
  end

  defp runtime_evaluate(state, expression, opts \\ []) do
    params = %{
      "awaitPromise" => Keyword.get(opts, :await_promise, true),
      "expression" => expression,
      "returnByValue" => Keyword.get(opts, :return_by_value, true),
      "userGesture" => Keyword.get(opts, :user_gesture, false)
    }

    with {:ok, result} <- target_call(state, "Runtime.evaluate", params) do
      case Map.get(result, "exceptionDetails") do
        nil ->
          result
          |> Map.fetch!("result")
          |> unwrap_runtime_value()
          |> decode_wallaby_result()

        exception ->
          {:error, normalize_runtime_error(format_exception_details(exception))}
      end
    end
  end

  defp eval_element(state, element_id, body, opts \\ []) do
    payload = Jason.encode!(%{elementId: element_id})

    expression = """
    (() => {
      const payload = #{payload};
      const element = window.__wallaby.get(payload.elementId);
      if (!element) return window.__wallaby.stale();
      #{body}
    })()
    """

    runtime_evaluate(state, expression, opts)
  end

  defp execute_user_script(state, script, args, async?) do
    args_json = Jason.encode!(args)

    expression =
      if async? do
        """
        (() => {
          const args = window.__wallaby.deserialize(#{args_json});
          const fnRef = function() {
            #{script}
          };

          return new Promise((resolve, reject) => {
            try {
              fnRef.apply(null, args.concat([resolve]));
            } catch (error) {
              reject(error && error.message ? error.message : String(error));
            }
          });
        })()
        """
      else
        """
        (() => {
          const args = window.__wallaby.deserialize(#{args_json});
          const fnRef = function() {
            #{script}
          };
          return fnRef.apply(null, args);
        })()
        """
      end

    runtime_evaluate(state, expression)
  end

  defp wait_until_loaded(state) do
    started_at = System.monotonic_time(:millisecond)
    do_wait_until_loaded(state, started_at)
  end

  defp do_wait_until_loaded(state, started_at) do
    case runtime_evaluate(state, "document.readyState", await_promise: false) do
      {:ok, ready_state} when ready_state in ["complete", "interactive"] ->
        :ok

      _ ->
        if System.monotonic_time(:millisecond) - started_at >= @default_wait_timeout do
          {:error, "timed out waiting for page load"}
        else
          Process.sleep(50)
          do_wait_until_loaded(state, started_at)
        end
    end
  end

  defp normalize_special_value(:selected), do: "__wallaby_selected__"
  defp normalize_special_value(:unselected), do: "__wallaby_unselected__"
  defp normalize_special_value(value), do: value

  defp unwrap_runtime_value(%{"type" => "undefined"}), do: {:ok, nil}
  defp unwrap_runtime_value(%{"subtype" => "null"}), do: {:ok, nil}
  defp unwrap_runtime_value(%{"value" => value}), do: {:ok, value}
  defp unwrap_runtime_value(%{"objectId" => object_id}), do: {:ok, %{"objectId" => object_id}}
  defp unwrap_runtime_value(value), do: {:ok, value}

  defp decode_wallaby_result({:ok, %{"__wallaby_error" => "stale_reference"}}),
    do: {:error, :stale_reference}

  defp decode_wallaby_result({:ok, %{"__wallaby_error" => "not_supported"}}),
    do: {:error, :not_supported}

  defp decode_wallaby_result({:ok, %{"__wallaby_error" => "file_input"}}),
    do: {:error, :file_input}

  defp decode_wallaby_result(result), do: result

  defp format_exception_details(details) do
    get_in(details, ["exception", "description"]) ||
      get_in(details, ["text"]) ||
      "javascript execution failed"
  end

  defp normalize_runtime_error(message) when is_binary(message) do
    cond do
      String.contains?(message, "valid selector") ->
        :invalid_selector

      String.contains?(message, "XPath") and String.contains?(message, "invalid") ->
        :invalid_selector

      true ->
        message
    end
  end

  defp file_input?(state, element_id) do
    eval_element(
      state,
      element_id,
      "return (element.tagName || '').toLowerCase() === 'input' && (element.type || '').toLowerCase() === 'file';"
    )
  end

  defp set_file_input(_state, _element_id, path) when not is_binary(path) do
    {:ok, nil}
  end

  defp set_file_input(state, element_id, path) do
    if File.exists?(path) do
      with {:ok, %{"objectId" => object_id}} <- object_id_for_element(state, element_id),
           {:ok, _result} <-
             target_call(state, "DOM.setFileInputFiles", %{
               "files" => [path],
               "objectId" => object_id
             }) do
        {:ok, nil}
      end
    else
      {:ok, nil}
    end
  end

  defp object_id_for_element(state, element_id) do
    payload = Jason.encode!(%{elementId: element_id})

    expression = """
    (() => {
      const payload = #{payload};
      return window.__wallaby.get(payload.elementId);
    })()
    """

    runtime_evaluate(state, expression, return_by_value: false)
  end

  defp focus_target(state, nil) do
    runtime_evaluate(
      state,
      """
      (() => {
        if (!document.activeElement) return null;
        document.activeElement.focus();
        return null;
      })()
      """
    )
  end

  defp focus_target(state, element_id) do
    eval_element(state, element_id, "element.focus(); return null;")
  end

  defp dispatch_keys(state, keys) do
    Enum.reduce_while(keys, {:ok, nil}, fn
      key, {:ok, nil} when is_binary(key) ->
        case target_call(state, "Input.insertText", %{"text" => key}) do
          {:ok, _result} -> {:cont, {:ok, nil}}
          {:error, reason} -> {:halt, {:error, reason}}
        end

      key, {:ok, nil} when is_atom(key) ->
        case dispatch_special_key(state, key) do
          {:ok, nil} -> {:cont, {:ok, nil}}
          {:error, reason} -> {:halt, {:error, reason}}
        end
    end)
  end

  defp dispatch_special_key(state, :tab) do
    dispatch_key_events(state, "Tab", "Tab", 9)
  end

  defp dispatch_special_key(state, :enter) do
    dispatch_key_events(state, "Enter", "Enter", 13, "\r")
  end

  defp dispatch_special_key(_state, key) do
    {:error, "unsupported lightpanda key #{inspect(key)}"}
  end

  defp dispatch_key_events(state, key, code, virtual_key_code, text \\ nil) do
    key_down = %{
      "code" => code,
      "key" => key,
      "nativeVirtualKeyCode" => virtual_key_code,
      "type" => "keyDown",
      "windowsVirtualKeyCode" => virtual_key_code
    }

    key_down =
      case text do
        nil -> key_down
        value -> Map.merge(key_down, %{"text" => value, "unmodifiedText" => value})
      end

    with {:ok, _result} <- target_call(state, "Input.dispatchKeyEvent", key_down),
         {:ok, _result} <-
           target_call(state, "Input.dispatchKeyEvent", %{
             "code" => code,
             "key" => key,
             "nativeVirtualKeyCode" => virtual_key_code,
             "type" => "keyUp",
             "windowsVirtualKeyCode" => virtual_key_code
           }) do
      {:ok, nil}
    end
  end

  defp element_rect(state, element_id) do
    eval_element(
      state,
      element_id,
      """
      const rect = element.getBoundingClientRect();
      return {
        x: rect.x + window.scrollX,
        y: rect.y + window.scrollY,
        width: rect.width,
        height: rect.height
      };
      """
    )
  end

  defp build_cookie_params(key, value, attributes, current_url) do
    params =
      attributes
      |> Enum.into(%{})
      |> Map.take([:domain, :httpOnly, :path, :secure])
      |> Map.new(fn {k, v} -> {Atom.to_string(k), v} end)

    params =
      case Keyword.get(attributes, :expiry) do
        nil -> params
        expiry -> Map.put(params, "expires", expiry)
      end

    Map.merge(params, %{"name" => key, "url" => current_url, "value" => value})
  end

  defp get_target_infos(state) do
    with {:ok, result} <- browser_call(state, "Target.getTargets", %{}),
         {:ok, target_infos} <- Map.fetch(result, "targetInfos") do
      {:ok,
       Enum.filter(target_infos, fn target_info ->
         target_info["type"] == "page" and
           (is_nil(state.browser_context_id) or
              target_info["browserContextId"] == state.browser_context_id)
       end)}
    end
  end

  defp ensure_target_attached(%{targets: targets} = state, target_id) do
    case Map.get(targets, target_id) do
      nil ->
        with {:ok, session_id} <- attach_target(state.transport_pid, target_id),
             {:ok, state} <- enable_target(%{state | current_session_id: session_id}) do
          {:ok,
           %{
             state
             | current_session_id: session_id,
               targets: Map.put(state.targets, target_id, session_id)
           }}
        end

      session_id ->
        {:ok, %{state | current_session_id: session_id}}
    end
  end

  defp apply_window_size(state, width, height) do
    with {:ok, _result} <-
           target_call(state, "Emulation.setDeviceMetricsOverride", %{
             "deviceScaleFactor" => 1,
             "height" => height,
             "mobile" => false,
             "width" => width
           }) do
      {:ok, state}
    end
  end
end
