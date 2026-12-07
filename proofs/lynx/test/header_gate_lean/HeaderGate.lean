module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.HeaderTest
public import Elixir.GridCodec.Header

@[expose] public section

namespace GridCodecProofs.HeaderGate

open Lynx Lynx.Term.Bitstring
open Elixir.GridCodec.Lynx.HeaderTest
open Elixir.GridCodec.Header

private theorem integerInput (input : Term) (valid : Erlang.erlang.«is_integer/1» input = .ok Term.true) :
    ∃ value : Int, input = .integer value := by
  cases input <;> simp [Erlang.erlang.«is_integer/1», Term.true] at valid ⊢

private theorem binaryInput (input : Term) (valid : Erlang.erlang.«is_binary/1» input = .ok Term.true) :
    ∃ bytes, input = wireBytes bytes := by
  cases input <;> simp [Erlang.erlang.«is_binary/1», Term.true] at valid
  rename_i bytes last shape
  have aligned : last = 0 := by
    by_cases aligned : last = 0
    · exact aligned
    · simp [aligned] at valid
  subst last
  rcases bytes with ⟨⟨contents⟩⟩
  exact ⟨contents, rfl⟩

private def insufficient (length : Nat) : Term :=
  .tuple #[.atom "error", .tuple #[.atom "insufficient_data", .integer length, .integer 8]]

private theorem shortHeader (bytes : List UInt8) (short : bytes.length < 8) :
    «decode/1» (wireBytes bytes) = .ok (insufficient bytes.length) := by
  let bits := toBits ⟨bytes.toArray⟩ 0
  have length : bits.length < 64 := by
    have eq : bits.length = bytes.length * 8 := by simp [bits, aligned_bit_length, ByteArray.size]
    omega
  have readField (input : List Bool) :
      matchInteger (ofBits input) (.integer 16) 1 false true =
        if 16 ≤ input.length then
          some (.integer (decodeInteger (input.take 16) true), ofBits (input.drop 16))
        else none := by
    simp [matchInteger, ofBits]
  have first := readField bits
  change matchInteger (ofBits (toBits ⟨bytes.toArray⟩ 0)) _ _ _ _ = _ at first
  rw [ofBits_wireBytes] at first
  have fourth : ¬16 ≤ (((bits.drop 16).drop 16).drop 16).length := by
    simp only [List.length_drop]
    omega
  have byteCount : (bytes.length : Int) < 8 := by omega
  unfold «decode/1»
  by_cases one : 16 ≤ bits.length <;>
    by_cases two : 16 ≤ (bits.drop 16).length <;>
    by_cases three : 16 ≤ ((bits.drop 16).drop 16).length <;>
    simp only [first, readField, one, two, three, fourth, ite_true, ite_false,
      extract_some, extract_none]
  all_goals simp [byteSize_wireBytes, byteCount, insufficient]

theorem rejectsShort (input : Term) (valid : «rejects_short_header:requires/1» input = .ok Term.true) :
    «rejects_short_header:ensures/1» input = .ok Term.true := by
  simp only [«rejects_short_header:requires/1», Term.true, Lynx.Except.andAlso_eq_true] at valid
  obtain ⟨bytes, rfl⟩ := binaryInput _ valid.1
  have compared := valid.2
  have short : bytes.length < 8 := by
    by_cases short : bytes.length < 8
    · exact short
    · have notShort : ¬(bytes.length : Int) < 8 := by omega
      simp [byteSize_wireBytes, notShort, Term.false] at compared
  simp [«rejects_short_header:ensures/1», shortHeader bytes short, byteSize_wireBytes, insufficient]

private theorem checkShort (bytes : List UInt8) (template schema version : Int) (short : bytes.length < 8) :
    «decoder_gate_agrees_with_wire_identity_and_version:ensures/4» (wireBytes bytes)
      (.integer template) (.integer schema) (.integer version) = .ok Term.true := by
  have byteCount : (bytes.length : Int) < 8 := by omega
  simp [«decoder_gate_agrees_with_wire_identity_and_version:ensures/4», «decode_for/4», shortHeader bytes short,
    insufficient, «describe_header/1», «expected_gate/4», byteSize_wireBytes, byteCount]

private def u16 (low high : UInt8) : Int := (low.toNat : Int) + 256 * (high.toNat : Int)

private theorem checkComplete (a b c d e f g h : UInt8) (rest : List UInt8) (template schema version : Int) :
    «decoder_gate_agrees_with_wire_identity_and_version:ensures/4»
        (wireBytes (a :: b :: c :: d :: e :: f :: g :: h :: rest))
        (.integer template) (.integer schema) (.integer version) = .ok Term.true := by
  let bytes := a :: b :: c :: d :: e :: f :: g :: h :: rest
  have readWord := matchInteger_wireLE16
  have readTail := matchTail_wireBytes
  have readByte (byte : UInt8) (tail : List UInt8) :
      matchInteger (wireBytes (byte :: tail)) (.integer 8) 1 false false =
        some (.integer byte.toNat, wireBytes tail) := matchInteger_byte byte tail _
  obtain ⟨decoded, decodeWord, fields⟩ : ∃ entries, «decode/1» (wireBytes bytes) =
      .ok (.tuple #[.atom "ok", .map entries, wireBytes rest]) ∧ ∀ q, Term.mapLookup entries q =
        Term.mapLookup (headerBindings (u16 a b) (u16 c d) (u16 e f) (u16 g h)) q :=
    ⟨_, by simp [bytes, «decode/1», readWord, readTail, extract_some, u16]; rfl,
      by simp only [headerBindings]; map_lookups⟩
  have keys := keysOf _ _ fields
  have reference : «reference_header/1» (wireBytes bytes) =
      .ok (.tuple #[.atom "ok", .integer (u16 a b), .integer (u16 c d),
        .integer (u16 e f), .integer (u16 g h), wireBytes rest]) := by
    simp [bytes, «reference_header/1», readByte, readTail, extract_some, u16]
  have size := byteSize_wireBytes bytes
  have complete : ¬(bytes.length : Int) < 8 := by simp [bytes]; omega
  have versionTest : version < u16 g h ↔ ¬u16 g h ≤ version := by omega
  change «decoder_gate_agrees_with_wire_identity_and_version:ensures/4» (wireBytes bytes) _ _ _ = _
  by_cases tid : u16 c d = template <;>
    by_cases sid : u16 e f = schema <;>
    by_cases ver : u16 g h ≤ version <;>
    simp [«decoder_gate_agrees_with_wire_identity_and_version:ensures/4», «decode_for/4»,
      decodeWord, ↓keys, headerBindings, «expected_gate/4», reference, «describe_header/1», Term.getMapKeys,
      Term.true, Term.false, size, complete, tid, sid, ver, versionTest, Erlang.erlang.«and/2»]

theorem checkAll (input template schema version : Term)
    (valid : «decoder_gate_agrees_with_wire_identity_and_version:requires/4» input template schema version =
      .ok Term.true) :
    «decoder_gate_agrees_with_wire_identity_and_version:ensures/4» input template schema version =
      .ok Term.true := by
  simp only [«decoder_gate_agrees_with_wire_identity_and_version:requires/4», Term.true,
    Lynx.Except.andAlso_eq_true] at valid
  obtain ⟨⟨⟨binary, templateInt⟩, schemaInt⟩, versionInt⟩ := valid
  obtain ⟨bytes, rfl⟩ := binaryInput _ binary
  obtain ⟨template, rfl⟩ := integerInput _ templateInt
  obtain ⟨schema, rfl⟩ := integerInput _ schemaInt
  obtain ⟨version, rfl⟩ := integerInput _ versionInt
  by_cases short : bytes.length < 8
  · exact checkShort bytes template schema version short
  · rcases bytes with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | ⟨d, _ | ⟨e, _ | ⟨f, _ | ⟨g, _ | ⟨h, rest⟩⟩⟩⟩⟩⟩⟩⟩
    all_goals try simp at short
    exact checkComplete a b c d e f g h rest template schema version

private theorem checkForwardShort (bytes : List UInt8) (template schema version reader : Int)
    (short : bytes.length < 8) :
    «forward_decoder_gate_admits_newer_versions_only_with_a_larger_fixed_block:ensures/5» (wireBytes bytes)
      (.integer template) (.integer schema) (.integer version) (.integer reader) = .ok Term.true := by
  have byteCount : (bytes.length : Int) < 8 := by omega
  simp [«forward_decoder_gate_admits_newer_versions_only_with_a_larger_fixed_block:ensures/5»,
    «decode_for_forward/5», shortHeader bytes short, insufficient, «describe_header/1»,
    «expected_forward_gate/5», byteSize_wireBytes, byteCount]

private theorem checkForwardComplete (a b c d e f g h : UInt8) (rest : List UInt8)
    (template schema version reader : Int) :
    «forward_decoder_gate_admits_newer_versions_only_with_a_larger_fixed_block:ensures/5»
        (wireBytes (a :: b :: c :: d :: e :: f :: g :: h :: rest))
        (.integer template) (.integer schema) (.integer version) (.integer reader) = .ok Term.true := by
  let bytes := a :: b :: c :: d :: e :: f :: g :: h :: rest
  have readWord := matchInteger_wireLE16
  have readTail := matchTail_wireBytes
  have readByte (byte : UInt8) (tail : List UInt8) :
      matchInteger (wireBytes (byte :: tail)) (.integer 8) 1 false false =
        some (.integer byte.toNat, wireBytes tail) := matchInteger_byte byte tail _
  obtain ⟨decoded, decodeWord, fields⟩ : ∃ entries, «decode/1» (wireBytes bytes) =
      .ok (.tuple #[.atom "ok", .map entries, wireBytes rest]) ∧ ∀ q, Term.mapLookup entries q =
        Term.mapLookup (headerBindings (u16 a b) (u16 c d) (u16 e f) (u16 g h)) q :=
    ⟨_, by simp [bytes, «decode/1», readWord, readTail, extract_some, u16]; rfl,
      by simp only [headerBindings]; map_lookups⟩
  have keys := keysOf _ _ fields
  have reference : «reference_header/1» (wireBytes bytes) =
      .ok (.tuple #[.atom "ok", .integer (u16 a b), .integer (u16 c d),
        .integer (u16 e f), .integer (u16 g h), wireBytes rest]) := by
    simp [bytes, «reference_header/1», readByte, readTail, extract_some, u16]
  have size := byteSize_wireBytes bytes
  have complete : ¬(bytes.length : Int) < 8 := by simp [bytes]; omega
  have versionTest : version < u16 g h ↔ ¬u16 g h ≤ version := by omega
  have blockTest : reader < u16 a b ↔ ¬u16 a b ≤ reader := by omega
  change «forward_decoder_gate_admits_newer_versions_only_with_a_larger_fixed_block:ensures/5»
    (wireBytes bytes) _ _ _ _ = _
  by_cases tid : u16 c d = template <;>
    by_cases sid : u16 e f = schema <;>
    by_cases ver : u16 g h ≤ version <;>
    by_cases blk : u16 a b ≤ reader <;>
    simp [«forward_decoder_gate_admits_newer_versions_only_with_a_larger_fixed_block:ensures/5»,
      «decode_for_forward/5», decodeWord, ↓keys, headerBindings, «expected_forward_gate/5», reference, «describe_header/1»,
      Term.getMapKeys, Term.true, Term.false, size, complete, tid, sid, ver, blk, versionTest,
      blockTest, Erlang.erlang.«and/2»]

theorem checkForward (input template schema version reader : Term)
    (valid : «forward_decoder_gate_admits_newer_versions_only_with_a_larger_fixed_block:requires/5»
      input template schema version reader = .ok Term.true) :
    «forward_decoder_gate_admits_newer_versions_only_with_a_larger_fixed_block:ensures/5»
      input template schema version reader = .ok Term.true := by
  simp only [«forward_decoder_gate_admits_newer_versions_only_with_a_larger_fixed_block:requires/5»,
    Term.true, Lynx.Except.andAlso_eq_true] at valid
  obtain ⟨⟨⟨⟨binary, templateInt⟩, schemaInt⟩, versionInt⟩, readerInt⟩ := valid
  obtain ⟨bytes, rfl⟩ := binaryInput _ binary
  obtain ⟨template, rfl⟩ := integerInput _ templateInt
  obtain ⟨schema, rfl⟩ := integerInput _ schemaInt
  obtain ⟨version, rfl⟩ := integerInput _ versionInt
  obtain ⟨reader, rfl⟩ := integerInput _ readerInt
  by_cases short : bytes.length < 8
  · exact checkForwardShort bytes template schema version reader short
  · rcases bytes with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | ⟨d, _ | ⟨e, _ | ⟨f, _ | ⟨g, _ | ⟨h, rest⟩⟩⟩⟩⟩⟩⟩⟩
    all_goals try simp at short
    exact checkForwardComplete a b c d e f g h rest template schema version reader

end GridCodecProofs.HeaderGate
