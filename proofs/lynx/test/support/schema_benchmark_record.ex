defmodule GridCodec.Lynx.SchemaBenchmarkRecord do
  use GridCodec.Struct,
    grid_file: "../../example_app/priv/schemas/bench_sizes/example_app/bench/small_struct.grid",
    message: :SmallStruct,
    doc_examples: false
end
