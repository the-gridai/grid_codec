defmodule GridCodec.Lynx.MixProject do
  use Mix.Project

  def project do
    [
      app: :grid_codec_lynx,
      version: "0.1.0",
      elixir: "~> 1.20",
      elixirc_paths: ["test/support"],
      deps: [{:grid_codec, path: "../.."}, lynx()]
    ]
  end

  defp lynx do
    case System.get_env("LYNX_LOCAL") do
      # Lynx main 897f785 with josevalim/lynx#30 and #34-#38 merged, plus the
      # :binary.copy model on rparcus/lynx binary-copy. Move back to
      # josevalim/lynx once those land.
      nil ->
        {:lynx,
         github: "rparcus/lynx", ref: "5e07604526ee40fbf63437b405a4a0f6f7053a40", only: :test}

      path ->
        {:lynx, path: Path.expand(path), only: :test}
    end
  end
end
