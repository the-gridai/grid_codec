defmodule GridCodec.Lynx.ScalarGroupTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.ScalarLabels

  laws "scalar framed group entries", options: [maxRecDepth: 8192] do
    prelude "lean"

    # String decoding errors build messages; these frames never reach them.
    cutoff &String.Chars.to_string/1
    cutoff &Enumerable.reduce/3

    law exact_frame_decodes,
      expects:
        ScalarLabels.decode(<<1, 0, 0, 0, 4, 0, 2, 0, "ab">>, header: false) ===
          {:ok, %ScalarLabels{labels: ["ab"]}},
      proof: ~LEAN"""
      apply GridCodecProofs.at_depth 4
      intro extra
      cbv
      """

    law padded_frame_is_rejected,
      expects:
        ScalarLabels.decode(<<1, 0, 0, 0, 5, 0, 2, 0, "ab", 0xEE>>, header: false) ===
          {:error, :invalid_binary},
      proof: ~LEAN"""
      apply GridCodecProofs.at_depth 4
      intro extra
      cbv
      """
  end
end
