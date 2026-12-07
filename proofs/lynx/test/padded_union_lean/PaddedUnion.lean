module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.PaddedUnionTest
public import Erlang.program

@[expose] public section
set_option maxRecDepth 8192

namespace GridCodecProofs.PaddedUnion

open Lynx
open Lynx.Term.Bitstring
open GridCodecProofs

/-- The law's two-type spec list. -/
def specs : Term :=
  .list [.tuple #[.integer 1, .atom "Elixir.GridCodec.Lynx.OctetRecord", .integer 2],
    .tuple #[.integer 2, .atom "Elixir.GridCodec.Lynx.OrderedOctets", .integer 2]]

/-- The decoder's tag map over the spec list is exactly the law's literal map. -/
theorem tags (k : Nat) :
    ∃ m, Elixir.Map.«new/2» (Lynx.Dispatcher.ofTable Erlang.program.fun_table (k + 40)) specs
        (.function false "Elixir.GridCodec.Batch.PaddedUnion" "-decode/2-fun-0-" 1 #[]) = .ok m ∧
      Erlang.erlang.«=:=/2» m
        (.map [(.integer 1, .tuple #[.integer 1, .atom "Elixir.GridCodec.Lynx.OctetRecord", .integer 2]),
          (.integer 2, .tuple #[.integer 2, .atom "Elixir.GridCodec.Lynx.OrderedOctets", .integer 2])]) =
        .ok Term.true :=
  ⟨_, rfl, rfl⟩

/-- One unsigned byte read from the front of a binary. -/
theorem byteOfWire (a : UInt8) (rest : List UInt8) :
    matchInteger (wireBytes (a :: rest)) (.integer 8) 1 false false =
      some (.integer a.toNat, wireBytes rest) :=
  matchInteger_byte a rest _

/-- An envelope of at least 8 bytes starts with seq, tag and three payload bytes. -/
theorem envelopeBytes (bytes : List UInt8) (o s : Nat) (wide : 8 ≤ s) (fits : o + s ≤ bytes.length) :
    ∃ (q0 q1 q2 q3 t p1 p2 p3 : UInt8) (more : List UInt8),
      bytes.drop o = q0 :: q1 :: q2 :: q3 :: t :: p1 :: p2 :: p3 :: more ∧ s - 8 ≤ more.length := by
  have long : 8 ≤ (bytes.drop o).length := by simp; omega
  have whole : (bytes.drop o).length = bytes.length - o := by simp
  generalize bytes.drop o = l at long whole
  match l, long with
  | q0 :: q1 :: q2 :: q3 :: t :: p1 :: p2 :: p3 :: more, _ =>
    exact ⟨q0, q1, q2, q3, t, p1, p2, p3, more, rfl, by simp at whole; omega⟩

/-- The law's tag reader returns the tag byte of the envelope. -/
theorem entryTag (bytes : List UInt8) (s i : Nat) (q0 q1 q2 q3 t : UInt8) (rest : List UInt8)
    (envelope : bytes.drop (4 + i * s) = q0 :: q1 :: q2 :: q3 :: t :: rest) :
    Elixir.GridCodec.Lynx.PaddedUnionTest.«entry_tag/3» (wireBytes bytes) (.integer s) (.integer i) =
      .ok (.integer t.toNat) := by
  have long : 4 + i * s + 4 ≤ bytes.length := by
    have size := congrArg List.length envelope
    simp at size
    omega
  have skipped := matchBinary_wireBytes bytes (4 + i * s + 4) long
  have after : bytes.drop (4 + i * s + 4) = t :: rest := by
    rw [← List.drop_drop, envelope]
    rfl
  rw [after] at skipped
  have cast : ((4 + i * s + 4 : Nat) : Int) = 4 + (i : Int) * s + 4 := by
    rw [Int.natCast_add, Int.natCast_add, Int.natCast_mul]
    rfl
  rw [cast] at skipped
  simp [Elixir.GridCodec.Lynx.PaddedUnionTest.«entry_tag/3», skipped, byteOfWire,
    matchTail_wireBytes]

/-- Calling a stub decoder through `apply/3` returns its result. -/
theorem callFirst (depth : Nat) (payload : Term) :
    Erlang.erlang.«apply/3» (Lynx.Dispatcher.ofTable Erlang.program.fun_table depth)
        (.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.First") (.atom "decode")
        (Term.list [payload, Term.list [.tuple #[.atom "header", .atom "false"]]]) =
      (.ok (.tuple #[.atom "ok", .map [(.atom "first", payload)]]) : Except Exception Term) := by
  have resolve : (Lynx.Dispatcher.ofTable Erlang.program.fun_table depth).resolve
      (.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.First") (.atom "decode") 2 =
      some (.function true "Elixir.GridCodec.Lynx.PaddedUnionTest.First" "decode" 2 #[]) := by
    cases depth <;> rfl
  unfold Erlang.erlang.«apply/3»
  simp only [Term.properList?, Option.map_some, List.length_cons, List.length_nil, Nat.reduceAdd]
  rw [resolve]
  change (Lynx.Dispatcher.ofTable Erlang.program.fun_table depth).pure
    (.function true "Elixir.GridCodec.Lynx.PaddedUnionTest.First" "decode" 2 #[])
    #[payload, Term.list [.tuple #[.atom "header", .atom "false"]]] = _
  rw [Erlang.program.«Elixir.GridCodec.Lynx.PaddedUnionTest.First:decode/2».pure]
  rfl

theorem callSecond (depth : Nat) (payload : Term) :
    Erlang.erlang.«apply/3» (Lynx.Dispatcher.ofTable Erlang.program.fun_table depth)
        (.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.Second") (.atom "decode")
        (Term.list [payload, Term.list [.tuple #[.atom "header", .atom "false"]]]) =
      (.ok (.tuple #[.atom "ok", .map [(.atom "second", payload)]]) : Except Exception Term) := by
  have resolve : (Lynx.Dispatcher.ofTable Erlang.program.fun_table depth).resolve
      (.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.Second") (.atom "decode") 2 =
      some (.function true "Elixir.GridCodec.Lynx.PaddedUnionTest.Second" "decode" 2 #[]) := by
    cases depth <;> rfl
  unfold Erlang.erlang.«apply/3»
  simp only [Term.properList?, Option.map_some, List.length_cons, List.length_nil, Nat.reduceAdd]
  rw [resolve]
  change (Lynx.Dispatcher.ofTable Erlang.program.fun_table depth).pure
    (.function true "Elixir.GridCodec.Lynx.PaddedUnionTest.Second" "decode" 2 #[])
    #[payload, Term.list [.tuple #[.atom "header", .atom "false"]]] = _
  rw [Erlang.program.«Elixir.GridCodec.Lynx.PaddedUnionTest.Second:decode/2».pure]
  rfl

end GridCodecProofs.PaddedUnion
