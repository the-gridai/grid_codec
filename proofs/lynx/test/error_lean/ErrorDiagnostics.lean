module

public import GridCodecProofs
public import Elixir.ArgumentError
public import Elixir.String.Chars
public import Erlang.program

@[expose] public section

namespace GridCodecProofs

/-- The fields `ArgumentError` defaults to, taken from its translated
`__struct__/1` so no proof restates the order of its entries. -/
def argumentErrorDefaults : List (Lynx.Term × Lynx.Term) :=
  match Elixir.ArgumentError.«__struct__/1» (Lynx.Dispatcher.ofTable Erlang.program.fun_table 1) .nil with
  | .ok (.map entries) => entries
  | _ => []

/-- `ArgumentError.exception/1` puts the message into the defaults. -/
def argumentErrorMap (message : List UInt8) : Lynx.Term :=
  .map (Lynx.Term.mapPut (.atom "message") (wireBytes message) argumentErrorDefaults)

/-- The generated exception constructor follows the keyword-list reduction on a binary message. -/
theorem argumentError_message (remaining : Nat) (message : List UInt8) :
    Elixir.ArgumentError.«exception/1» (Lynx.Dispatcher.ofTable Erlang.program.fun_table (remaining + 1))
        (wireBytes message) = .ok (argumentErrorMap message) := by
  simp [argumentErrorMap, argumentErrorDefaults, wireBytes, Elixir.ArgumentError.«exception/1»,
    Elixir.ArgumentError.«__struct__/1», Elixir.Enum.«reduce/3»,
    Elixir.Enum.«-reduce/3-lists^foldl/2-/3».eq_def,
    Erlang.program.«Elixir.ArgumentError:-__struct__/1-fun-0-/2».pure,
    Elixir.ArgumentError.«-__struct__/1-fun-0-/2», Erlang.erlang.«is_list/1»,
    Erlang.erlang.«is_map/1», Erlang.erlang.«is_function/2», Erlang.maps.«update/3», Lynx.Term.mapPut, Lynx.Term.list]

/-- Reading fields of the exception sees its bindings, whatever their order. -/
theorem argumentError_keys (message : List UInt8) (keys : List Lynx.Term) :
    Lynx.Term.getMapKeys keys (argumentErrorMap message) =
      Lynx.Term.getMapKeys keys (.map (GridCodecProofs.argumentErrorBindings (wireBytes message))) :=
  GridCodecProofs.keysOf _ _ (by
    intro q
    simp only [argumentErrorMap, argumentErrorDefaults, GridCodecProofs.argumentErrorBindings]
    simp [Elixir.ArgumentError.«__struct__/1», Elixir.Enum.«reduce/3»,
    Elixir.Enum.«-reduce/3-lists^foldl/2-/3».eq_def,
    Erlang.program.«Elixir.ArgumentError:-__struct__/1-fun-0-/2».pure,
    Elixir.ArgumentError.«-__struct__/1-fun-0-/2», Erlang.erlang.«is_list/1»,
    Erlang.erlang.«is_map/1», Erlang.erlang.«is_function/2», Erlang.maps.«update/3», Lynx.Term.mapPut, Lynx.Term.list, Lynx.Term.mapLookup_mapPut, GridCodecProofs.lookup_cons,
      GridCodecProofs.lookup_nil]
    repeat' split
    all_goals first | (simp_all; done) | rfl | (simp_all; rfl)) keys

theorem interpolateInt (n : Int) :
    Elixir.String.Chars.«to_string/1» (.integer n) = Erlang.erlang.«integer_to_binary/1» (.integer n) := rfl

def decimalBytes (n : Int) : List UInt8 := Lynx.Conversions.signedRadix 10 n

theorem integer_to_binary_bytes (n : Int) :
    Erlang.erlang.«integer_to_binary/1» (.integer n) = .ok (wireBytes (decimalBytes n)) := rfl

theorem binarySegment_wireBytes (message : List UInt8) :
    Lynx.Term.Bitstring.binarySegment (wireBytes message) (.atom "all") 8 = .ok (wireBytes message) :=
  Lynx.Term.Bitstring.binarySegment_aligned _

theorem append_wireBytes (left right : List UInt8) :
    Lynx.Term.Bitstring.append (wireBytes left) (wireBytes right) = .ok (wireBytes (left ++ right)) :=
  Lynx.Term.Bitstring.append_bytes left right

end GridCodecProofs
