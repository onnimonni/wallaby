defmodule Wallaby.Lightpanda.LoggerTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias Wallaby.Lightpanda.Logger
  alias Wallaby.SettingsTestHelpers

  describe "from_event/1" do
    test "builds javascript error logs from runtime exceptions" do
      assert %{
               "level" => "SEVERE",
               "message" => "http://localhost:4000/app.js 12:8 Uncaught Error: boom",
               "source" => "javascript"
             } =
               Logger.from_event(%{
                 "method" => "Runtime.exceptionThrown",
                 "params" => %{
                   "exceptionDetails" => %{
                     "columnNumber" => 8,
                     "exception" => %{"description" => "Uncaught Error: boom"},
                     "lineNumber" => 12,
                     "url" => "http://localhost:4000/app.js"
                   }
                 }
               })
    end

    test "builds network error logs for failed asset responses" do
      assert %{
               "level" => "SEVERE",
               "message" =>
                 "Asset request returned HTTP 404: http://localhost:4000/app.css (stylesheet)",
               "source" => "network"
             } =
               Logger.from_event(%{
                 "method" => "Network.responseReceived",
                 "params" => %{
                   "response" => %{
                     "status" => 404,
                     "url" => "http://localhost:4000/app.css"
                   },
                   "type" => "Stylesheet"
                 }
               })
    end

    test "builds network error logs for failed asset loads" do
      assert %{
               "level" => "SEVERE",
               "message" =>
                 "Failed to load script: http://localhost:4000/app.js (net::ERR_ABORTED)",
               "source" => "network"
             } =
               Logger.from_event(%{
                 "method" => "Network.loadingFailed",
                 "params" => %{
                   "canceled" => false,
                   "errorText" => "net::ERR_ABORTED",
                   "type" => "Script",
                   "url" => "http://localhost:4000/app.js"
                 }
               })
    end

    test "builds console logs from console api events" do
      assert %{
               "level" => "INFO",
               "message" => ~s(http://localhost:4000/app.js 7:3 "hello"),
               "source" => "console-api"
             } =
               Logger.from_event(%{
                 "method" => "Runtime.consoleAPICalled",
                 "params" => %{
                   "args" => [%{"type" => "string", "value" => "hello"}],
                   "stackTrace" => %{
                     "callFrames" => [
                       %{
                         "columnNumber" => 3,
                         "lineNumber" => 7,
                         "url" => "http://localhost:4000/app.js"
                       }
                     ]
                   },
                   "type" => "log"
                 }
               })
    end
  end

  describe "parse_log/1" do
    test "raises js errors for failed assets" do
      SettingsTestHelpers.ensure_setting_is_reset(:wallaby, :js_errors)
      Application.put_env(:wallaby, :js_errors, true)

      assert_raise Wallaby.JSError, ~r/asset failure/, fn ->
        Logger.parse_log(%{
          "level" => "SEVERE",
          "message" => "asset failure",
          "source" => "network"
        })
      end
    end

    test "respects js_errors: false for failed assets" do
      SettingsTestHelpers.ensure_setting_is_reset(:wallaby, :js_errors)
      Application.put_env(:wallaby, :js_errors, false)

      assert Logger.parse_log(%{
               "level" => "SEVERE",
               "message" => "asset failure",
               "source" => "network"
             }) == nil
    end

    test "prints console messages through the js logger" do
      fun = fn ->
        %{
          "level" => "INFO",
          "message" => ~s(http://localhost:4000/app.js 7:3 "hello"),
          "source" => "console-api"
        }
        |> Logger.parse_log()
      end

      assert capture_io(fun) == "hello\n"
    end
  end
end
