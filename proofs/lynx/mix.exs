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
      # Lynx main 897f785 with josevalim/lynx#30 and #34-#38 merged. Move back
      # to josevalim/lynx once those land.
      nil ->
        {:lynx,
         github: "rparcus/lynx", ref: "c2c62ca78f98beb02e31f2ebeea1cf56aff768ef", only: :test}

      path ->
        {:lynx, path: Path.expand(path), only: :test}
    end
  end
end
