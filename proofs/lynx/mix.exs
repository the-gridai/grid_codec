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
      nil ->
        {:lynx,
         github: "josevalim/lynx", ref: "36666b6997fb33e249d68366fc61a505cfa06031", only: :test}

      path ->
        {:lynx, path: Path.expand(path), only: :test}
    end
  end
end
