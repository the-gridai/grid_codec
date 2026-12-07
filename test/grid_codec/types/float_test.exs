defmodule GridCodec.Types.FloatTest do
  use ExUnit.Case, async: true

  alias GridCodec.Types.F32
  alias GridCodec.Types.F64

  @nan64_little <<0, 0, 0, 0, 0, 0, 0xF8, 0x7F>>
  @nan64_big <<0x7F, 0xF8, 0, 0, 0, 0, 0, 0>>
  @nan32_little <<0, 0, 0xC0, 0x7F>>
  @nan32_big <<0x7F, 0xC0, 0, 0>>

  defmodule Reading do
    use GridCodec.Struct, template_id: 950

    defcodec do
      field :id, :u32
      field :x, :f64
      field :y, :f32
    end
  end

  defmodule BigReading do
    use GridCodec.Struct, template_id: 951, endian: :big

    defcodec do
      field :id, :u32
      field :x, :f64
      field :y, :f32
    end
  end

  defmodule ScoreV1 do
    use GridCodec.Struct, template_id: 952, version: 1

    defcodec do
      field :id, :u32
    end
  end

  defmodule ScoreV2 do
    use GridCodec.Struct, template_id: 952, version: 2

    defcodec do
      field :id, :u32
      field :score, :f64, since: 2
      field :ratio, :f32, since: 2
    end
  end

  # A domain type stored through a float wire format.
  defmodule Ratio do
    @behaviour GridCodec.Type

    @impl true
    defdelegate size, to: F64
    @impl true
    defdelegate alignment, to: F64
    @impl true
    defdelegate null_value, to: F64
    @impl true
    defdelegate encode_ast(name, default, endian, data), to: F64
    @impl true
    defdelegate decode_pattern_ast(var, endian), to: F64
    @impl true
    defdelegate decode_value_ast(var), to: F64
    @impl true
    defdelegate getter_ast(offset, endian, payload), to: F64

    @impl true
    def encode_to_wire_ast(var, _opts), do: var

    @impl true
    def decode_as_ast(var, _opts), do: var
  end

  defmodule Narrowed do
    use GridCodec.Struct, template_id: 953

    defcodec do
      field :ratio, Ratio, wire_format: :f32
    end
  end

  defmodule CheckedReading do
    use GridCodec.Struct, template_id: 954, validate: true

    defcodec do
      field :y, :f32
    end
  end

  describe "f32 range" do
    # The largest finite f32, (2 - 2^-23) * 2^127, and the f64 boundary 2^128 - 2^103
    # at which single-precision rounding reaches infinity.
    @largest_finite (2 - :math.pow(2, -23)) * :math.pow(2, 127)
    @overflow :math.pow(2, 128) - :math.pow(2, 103)

    test "encodable?/1 accepts every value that rounds to a finite f32" do
      assert F32.encodable?(@largest_finite)
      assert F32.encodable?(-@largest_finite)
      assert F32.encodable?(@overflow - :math.pow(2, 75))
      assert F32.encodable?(0)
      refute F32.encodable?(@overflow)
      refute F32.encodable?(-1.0e39)
      refute F32.encodable?(2 ** 128)
    end

    test "validating new/1 rejects values that would be stored as infinity" do
      assert {:error, %GridCodec.ValidationError{code: :out_of_range}} =
               CheckedReading.new(%{y: 1.0e39})

      assert {:ok, %CheckedReading{y: @largest_finite}} =
               CheckedReading.new(%{y: @largest_finite})
    end

    test "validating codecs reject overflow, plain codecs keep encoding it" do
      assert {:error, %GridCodec.ValidationError{code: :out_of_range}} =
               CheckedReading.encode(%CheckedReading{y: -1.0e39})

      assert {:ok, binary} = Reading.encode(%Reading{id: 1, x: 1.0, y: 1.0e39})
      assert {:ok, %Reading{y: nil}} = Reading.decode(binary)
    end
  end

  describe "null sentinel" do
    test "nil and missing floats write quiet NaN and read back as nil" do
      {:ok, struct} = Reading.new(%{id: 1})
      assert {:ok, binary} = Reading.encode(struct, header: false)
      assert binary == <<1::little-32>> <> @nan64_little <> @nan32_little
      assert {:ok, %Reading{id: 1, x: nil, y: nil}} = Reading.decode(binary, header: false)
      assert F64.get_value(binary, 4, :little) == nil
      assert F32.get_value(binary, 12, :little) == nil
    end

    test "big-endian codecs write the sentinel in big-endian order" do
      assert {:ok, binary} = BigReading.encode(%BigReading{id: 1}, header: false)
      assert binary == <<1::big-32>> <> @nan64_big <> @nan32_big
      assert {:ok, %BigReading{x: nil, y: nil}} = BigReading.decode(binary, header: false)
    end

    test "messages from before a float field was added decode it as nil" do
      {:ok, old} = ScoreV1.encode(%ScoreV1{id: 7})
      assert {:ok, %ScoreV2{id: 7, score: nil, ratio: nil}} = ScoreV2.decode(old)
    end

    test "wire_format floats write the sentinel for nil" do
      assert {:ok, binary} = Narrowed.encode(%Narrowed{ratio: nil}, header: false)
      assert binary == @nan32_little
      assert {:ok, %Narrowed{ratio: nil}} = Narrowed.decode(binary, header: false)

      assert {:ok, binary} = Narrowed.encode(%Narrowed{ratio: 0.25}, header: false)
      assert binary == <<0.25::float-little-32>>
      assert {:ok, %Narrowed{ratio: 0.25}} = Narrowed.decode(binary, header: false)
    end
  end

  describe "finite values" do
    test "round-trip in both byte orders, including negative zero" do
      for x <- [1.5, -2.25, 0.0, -0.0, 1.0e300, -5.0e-324] do
        {:ok, little} = Reading.encode(%Reading{id: 1, x: x, y: 0.5}, header: false)
        {:ok, big} = BigReading.encode(%BigReading{id: 1, x: x, y: 0.5}, header: false)

        assert {:ok, %Reading{x: ^x, y: 0.5}} = Reading.decode(little, header: false)
        assert {:ok, %BigReading{x: ^x, y: 0.5}} = BigReading.decode(big, header: false)
        assert F64.get_value(little, 4, :little) === x
        assert F64.get_value(big, 4, :big) === x
      end
    end
  end

  describe "non-finite wire values" do
    test "every NaN and infinity reads as nil" do
      for bits <-
            [0x7FF8000000000000, 0x7FF0000000000001, 0xFFF8000000000000] ++
              [0x7FF0000000000000, 0xFFF0000000000000] do
        assert F64.from_bits(bits) == nil
        assert F64.get_value(<<bits::little-64>>, 0, :little) == nil
        assert F64.get_value(<<bits::big-64>>, 0, :big) == nil
      end

      for bits <- [0x7FC00000, 0x7F800001, 0x7F800000, 0xFF800000] do
        assert F32.from_bits(bits) == nil
        assert F32.get_value(<<bits::little-32>>, 0, :little) == nil
      end
    end

    test "decoding a record with an infinity keeps the other fields" do
      binary = <<3::little-32, 0x7FF0000000000000::little-64, 1.5::float-little-32>>
      assert {:ok, %Reading{id: 3, x: nil, y: 1.5}} = Reading.decode(binary, header: false)
    end
  end
end
