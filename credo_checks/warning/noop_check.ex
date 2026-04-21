defmodule CredoChecks.Warning.NoopCheck do
  @moduledoc false

  defmacro __using__(opts) do
    quote bind_quoted: [opts: opts] do
      use Credo.Check,
        category: :warning,
        base_priority: :normal,
        explanations: [
          check: Keyword.get(opts, :check, "Compatibility shim for shared Credo config.")
        ]

      @impl Credo.Check
      def run(_source_file, _params) do
        []
      end
    end
  end
end
