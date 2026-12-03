defmodule GridCodec.Batch.TypedFrames.Wire do
  @moduledoc false

  alias GridCodec.Batch.TypedFrames.Wire

  defmacro frame(sequence, tag, payload) do
    quote bind_quoted: [sequence: sequence, tag: tag, payload: payload] do
      length = byte_size(payload)

      if length > 65_535 do
        size_text = Integer.to_string(length)
        message = <<"TypedFrames payload length ", size_text::binary, " exceeds u16 max (65535)">>
        :erlang.error(%ArgumentError{message: message})
      end

      <<sequence::little-32, tag::8, length::little-16, payload::binary>>
    end
  end

  defmacro batch(count, frames) do
    quote bind_quoted: [count: count, frames: frames] do
      require Wire
      body = :erlang.iolist_to_binary(frames)
      body_size = Wire.batch_size(byte_size(body))
      <<body_size::little-32, count::little-32, body::binary>>
    end
  end

  defmacro batch_size(frame_bytes) do
    quote bind_quoted: [frame_bytes: frame_bytes] do
      body_size = 4 + frame_bytes

      if body_size > 4_294_967_295 do
        :erlang.error(%ArgumentError{message: "typed frame batch body exceeds 4294967295 bytes"})
      end

      body_size
    end
  end
end
