defmodule GridCodec.Lynx.Types do
  defmodule Side do
    use GridCodec.Types.Enum, encoding: :u8

    defenum do
      value(:bid, 1)
      value(:ask, 2)
    end
  end

  defmodule Side16 do
    use GridCodec.Types.Enum, encoding: :u16

    defenum do
      value(:bid, 1)
      value(:ask, 2)
    end
  end

  defmodule Side32 do
    use GridCodec.Types.Enum, encoding: :u32

    defenum do
      value(:bid, 1)
      value(:ask, 2)
    end
  end

  defmodule Permissions do
    use GridCodec.Types.Bitset, size: :u16

    flag(:read, 0)
    flag(:write, 9)
  end

  defmodule Bits8 do
    use GridCodec.Types.Bitset, size: :u8

    flag(:low, 0)
    flag(:high, 7)
  end

  defmodule Bits16 do
    use GridCodec.Types.Bitset, size: :u16

    flag(:low, 0)
    flag(:high, 15)
  end

  defmodule Bits32 do
    use GridCodec.Types.Bitset, size: :u32

    flag(:low, 0)
    flag(:high, 31)
  end

  defmodule Bits64 do
    use GridCodec.Types.Bitset, size: :u64

    flag(:low, 0)
    flag(:high, 63)
  end

  defmodule Symbol do
    use GridCodec.Types.CharArray, length: 4
  end

  defmodule UserId do
    use GridCodec.Types.PrefixedId, prefix: "user", tag: 0xA5
  end

  defmodule UserRecord do
    use GridCodec.Struct, template_id: 20, doc_examples: false

    defcodec do
      field(:id, UserId)
    end
  end

  defmodule PriceRecord do
    use GridCodec.Struct, template_id: 21, doc_examples: false

    defcodec do
      field(:price, GridCodec.Types.PositiveDecimal)
    end
  end
end
