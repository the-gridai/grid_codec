defmodule GridCodec.Types.BitsetTest do
  use ExUnit.Case, async: true

  defmodule SchemaBoundFlags do
    use GridCodec.Types.Bitset, size: :u16, schema: "events"

    flag(:read, 0)
    flag(:write, 1)
    flag(:execute, 2)
  end

  defmodule Flagsu8 do
    use GridCodec.Types.Bitset, size: :u8

    flag(:read, 0)
    flag(:admin, 7)
  end

  defmodule Grantu8V1 do
    use GridCodec.Struct, template_id: 40, version: 1, doc_examples: false

    defcodec do
      field :id, :u8
    end
  end

  defmodule Grantu8V2 do
    use GridCodec.Struct, template_id: 40, version: 2, doc_examples: false

    defcodec do
      field :id, :u8
      field :perms, GridCodec.Types.BitsetTest.Flagsu8, since: 2
    end
  end

  defmodule Flagsu16 do
    use GridCodec.Types.Bitset, size: :u16

    flag(:read, 0)
    flag(:admin, 15)
  end

  defmodule Grantu16V1 do
    use GridCodec.Struct, template_id: 41, version: 1, doc_examples: false

    defcodec do
      field :id, :u8
    end
  end

  defmodule Grantu16V2 do
    use GridCodec.Struct, template_id: 41, version: 2, doc_examples: false

    defcodec do
      field :id, :u8
      field :perms, GridCodec.Types.BitsetTest.Flagsu16, since: 2
    end
  end

  defmodule Flagsu32 do
    use GridCodec.Types.Bitset, size: :u32

    flag(:read, 0)
    flag(:admin, 31)
  end

  defmodule Grantu32V1 do
    use GridCodec.Struct, template_id: 42, version: 1, doc_examples: false

    defcodec do
      field :id, :u8
    end
  end

  defmodule Grantu32V2 do
    use GridCodec.Struct, template_id: 42, version: 2, doc_examples: false

    defcodec do
      field :id, :u8
      field :perms, GridCodec.Types.BitsetTest.Flagsu32, since: 2
    end
  end

  defmodule Flagsu64 do
    use GridCodec.Types.Bitset, size: :u64

    flag(:read, 0)
    flag(:admin, 63)
  end

  defmodule Grantu64V1 do
    use GridCodec.Struct, template_id: 43, version: 1, doc_examples: false

    defcodec do
      field :id, :u8
    end
  end

  defmodule Grantu64V2 do
    use GridCodec.Struct, template_id: 43, version: 2, doc_examples: false

    defcodec do
      field :id, :u8
      field :perms, GridCodec.Types.BitsetTest.Flagsu64, since: 2
    end
  end

  defmodule InlineGrantsV1 do
    use GridCodec.Struct, template_id: 44, version: 1, doc_examples: false

    defcodec do
      group :items do
        field :id, :u8
      end
    end
  end

  defmodule InlineGrantsV2 do
    use GridCodec.Struct, template_id: 44, version: 2, doc_examples: false

    defcodec do
      group :items do
        field :id, :u8
        field :perms, GridCodec.Types.BitsetTest.Flagsu16, since: 2
      end
    end
  end

  describe "__bitset_meta__/0" do
    test "returns size, ordered flags, and schema affinity" do
      assert SchemaBoundFlags.__bitset_meta__() == %{
               size: :u16,
               flags: [read: 0, write: 1, execute: 2],
               schema: "events"
             }
    end
  end

  describe "public helpers" do
    test "flags/0 and flag_map/0 expose compile-time definitions" do
      assert SchemaBoundFlags.flags() == [:read, :write, :execute]
      assert SchemaBoundFlags.flag_map() == %{read: 0, write: 1, execute: 2}
    end
  end

  describe "null semantics" do
    test "null_value/0 is the empty set's wire value at every width" do
      for size <- [:u8, :u16, :u32, :u64] do
        flags = Module.concat(__MODULE__, "Flags#{size}")
        assert flags.null_value() == 0
        assert flags.from_integer(flags.null_value()) == MapSet.new()
      end
    end

    test "an appended bitset field reads as the empty set from an older writer" do
      for size <- [:u8, :u16, :u32, :u64] do
        v1 = Module.concat(__MODULE__, "Grant#{size}V1")
        v2 = Module.concat(__MODULE__, "Grant#{size}V2")

        {:ok, binary} = v1.encode(struct(v1, id: 5))
        assert {:ok, decoded} = v2.decode(binary)
        assert decoded.id == 5
        assert decoded.perms == MapSet.new(), "#{size} padding granted #{inspect(decoded.perms)}"

        {:ok, nil_binary} = v2.encode(struct(v2, id: 5, perms: nil))
        assert {:ok, %{perms: perms}} = v2.decode(nil_binary)
        assert perms == decoded.perms
      end
    end

    test "an appended bitset group-entry field reads as the empty set from an older writer" do
      {:ok, binary} = InlineGrantsV1.encode(%InlineGrantsV1{items: [%{id: 1}, %{id: 2}]})
      assert {:ok, out} = InlineGrantsV2.decode(binary)

      empty = MapSet.new()

      assert [%{id: 1, perms: ^empty}, %{id: 2, perms: ^empty}] =
               GridCodec.Group.to_list(out.items)

      assert {:ok, %{id: 2, perms: ^empty}} = GridCodec.Group.get_entry(out.items, 1)
    end
  end
end
