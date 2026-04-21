defmodule Wallaby.Lightpanda.Logger do
  @moduledoc false

  alias Wallaby.Chrome.Logger, as: ChromeLogger

  @asset_types ~w(Font Image Media Script Stylesheet)

  def from_event(%{"method" => "Runtime.exceptionThrown", "params" => params}) do
    details = params["exceptionDetails"] || %{}
    exception = details["exception"] || %{}

    message =
      exception["description"] ||
        details["text"] ||
        "javascript execution failed"

    build_log("SEVERE", "javascript", details, message)
  end

  def from_event(%{"method" => "Runtime.consoleAPICalled", "params" => params}) do
    message =
      params["args"]
      |> List.wrap()
      |> Enum.map_join(" ", &format_console_arg/1)

    build_log("INFO", "console-api", source_details(params), message)
  end

  def from_event(%{"method" => "Network.loadingFailed", "params" => params}) do
    cond do
      params["canceled"] ->
        nil

      params["type"] in @asset_types ->
        %{
          "level" => "SEVERE",
          "message" =>
            "Failed to load #{String.downcase(params["type"] || "resource")}: #{params["url"]} (#{params["errorText"]})",
          "source" => "network"
        }

      true ->
        nil
    end
  end

  def from_event(%{"method" => "Network.responseReceived", "params" => params}) do
    response = params["response"] || %{}
    status = response["status"] || 0

    if params["type"] in @asset_types and status >= 400 do
      %{
        "level" => "SEVERE",
        "message" =>
          "Asset request returned HTTP #{round(status)}: #{response["url"]} (#{String.downcase(params["type"])})",
        "source" => "network"
      }
    end
  end

  def from_event(_event), do: nil

  def parse_log(%{"level" => "SEVERE", "source" => "network", "message" => message}) do
    if Wallaby.js_errors?() do
      raise Wallaby.JSError, message
    end
  end

  def parse_log(log), do: ChromeLogger.parse_log(log)

  defp build_log(level, source, details, message) do
    line = details["lineNumber"] || 0
    column = details["columnNumber"] || 0
    url = details["url"] || "<anonymous>"

    %{
      "level" => level,
      "message" => "#{url} #{line}:#{column} #{message}",
      "source" => source
    }
  end

  defp source_details(%{"stackTrace" => %{"callFrames" => [frame | _]}}) do
    %{
      "columnNumber" => frame["columnNumber"] || 0,
      "lineNumber" => frame["lineNumber"] || 0,
      "url" => frame["url"] || "<anonymous>"
    }
  end

  defp source_details(_params), do: %{}

  defp format_console_arg(%{"value" => value}) when is_binary(value), do: Jason.encode!(value)
  defp format_console_arg(%{"value" => value}), do: to_string(value)
  defp format_console_arg(%{"unserializableValue" => value}), do: value
  defp format_console_arg(%{"description" => value}) when is_binary(value), do: value
  defp format_console_arg(value), do: inspect(value)
end
