coverage_path = Path.expand("../../docs/verification-coverage.md", __DIR__)
statuses = ["Proved", "Partial", "Open"]

expected_ids =
  for {area, count} <- [
        {"HDR", 4},
        {"DAT", 16},
        {"GEN", 12},
        {"GRP", 5},
        {"BCH", 4},
        {"API", 5},
        {"SCH", 3},
        {"INT", 3}
      ],
      number <- 1..count do
    area <> "-" <> String.pad_leading(Integer.to_string(number), 2, "0")
  end

law_counts =
  Path.wildcard(Path.join(__DIR__, "test/*_test.exs"))
  |> Enum.flat_map(fn file ->
    Regex.scan(~r/^\s*law\s+([a-z][a-z_0-9]*)\b/m, File.read!(file), capture: :all_but_first)
  end)
  |> List.flatten()
  |> Enum.frequencies()

contracts =
  coverage_path
  |> File.stream!()
  |> Enum.filter(&Regex.match?(~r/^\| [A-Z]+-\d+\s*\|/, &1))
  |> Enum.map(fn line ->
    [id, _contract, status, evidence] =
      line |> String.trim() |> String.trim("|") |> String.split("|") |> Enum.map(&String.trim/1)

    unless status in statuses, do: raise("Unknown status for #{id}: #{status}")

    references = Regex.scan(~r/`([a-z][a-z_0-9]*)`/, evidence, capture: :all_but_first)

    if status == "Open" != (references == []) do
      raise "Expected law references exactly for proved or partial contracts in #{id}"
    end

    for [reference] <- references, Map.get(law_counts, reference) != 1 do
      raise "Expected exactly one Lynx law named #{reference} for #{id}"
    end

    {id, status}
  end)

ids = Enum.map(contracts, &elem(&1, 0))

if ids == [] or length(ids) != length(Enum.uniq(ids)),
  do: raise("Missing or duplicate contract IDs")

missing = expected_ids -- ids
unexpected = ids -- expected_ids

if missing != [] or unexpected != [] do
  raise "Contract IDs differ from the 52-contract inventory. Missing #{inspect(missing)}. Unexpected #{inspect(unexpected)}."
end

counts = Enum.frequencies_by(contracts, &elem(&1, 1))
total = length(contracts)
proved = Map.get(counts, "Proved", 0)
percentage = :erlang.float_to_binary(100 * proved / total, decimals: 1)

IO.puts("#{proved}/#{total} contracts proved (#{percentage}%)")

for status <- statuses do
  IO.puts("#{status}: #{Map.get(counts, status, 0)}")
end

IO.puts("\nProved by area")

contracts
|> Enum.group_by(fn {id, _status} -> id |> String.split("-", parts: 2) |> hd() end)
|> Enum.sort()
|> Enum.each(fn {area, rows} ->
  count = Enum.count(rows, fn {_id, status} -> status == "Proved" end)
  IO.puts("#{area}: #{count}/#{length(rows)}")
end)
