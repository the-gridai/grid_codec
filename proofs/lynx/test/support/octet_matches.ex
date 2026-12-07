defmodule GridCodec.Lynx.OctetMatches do
  use GridCodec.Match

  require GridCodec.Lynx.OctetRecord, as: OctetRecord

  defmatch(:seven?, OctetRecord, do: where(count == 7))
  defmatch(:above_three?, OctetRecord, do: where(count > 3))

  defmatch :enabled_count, OctetRecord, select: [:count, :enabled] do
    where(enabled == true)
    where(band(count, 1) == 1)
  end

  defmatch(:payload_seven?, OctetRecord, [header: false], do: where(count == 7))
end
