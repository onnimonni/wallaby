defmodule CredoChecks.Warning.DeprecatedPhoenixPattern do
  @moduledoc false

  use Credo.Check,
    category: :warning,
    base_priority: :normal,
    explanations: [check: "Compatibility shim for shared Credo config."]

  @impl Credo.Check
  def run(_source_file, _params) do
    []
  end
end
