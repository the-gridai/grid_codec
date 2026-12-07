defmodule GridCodec.Lynx.OctetDispatch do
  @moduledoc false
  use GridCodec.Dispatch

  codecs([GridCodec.Lynx.OctetRecord, GridCodec.Lynx.OrderedOctets])
end
