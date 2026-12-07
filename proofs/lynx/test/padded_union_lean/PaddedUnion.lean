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

/-- A constructed bitstring of whole bytes is a byte binary. -/
theorem alignedOfBits (bits : List Bool) (aligned : bits.length % 8 = 0) :
    ofBits bits = wireBytes (pack bits).data.toList := by
  have last : (⟨bits.length % 8, Nat.mod_lt _ (by decide)⟩ : Fin 8) = 0 := Fin.ext aligned
  have back := pack_toBits bits
  rw [last] at back
  rw [← ofBits_wireBytes]
  conv => lhs; rw [← back]

/-- Any integer segment of whole bytes builds a byte binary. -/
theorem integerSegmentBytes (value : Int) (width : Nat) (little : Bool) (whole : width % 8 = 0) :
    ∃ b : List UInt8,
      integerSegment (.integer value) (.integer (width : Int)) 1 little = .ok (wireBytes b) := by
  refine ⟨(pack (integerBits value width little)).data.toList, ?_⟩
  rw [← alignedOfBits _ (by simpa using whole)]
  simp [integerSegment]

private theorem mapM_two {α β : Type} (f : α → Option β) (x y : α) (a b : β)
    (h : ([x, y].mapM f).getD [] = [a, b]) : ([x].mapM f).getD [] = [a] := by
  cases hx : f x <;> cases hy : f y <;> simp_all [List.mapM_cons]

/-- Two keys found in a map include the first one found alone. -/
theorem keysHead (k1 k2 a b e : Term) (h : Term.getMapKeys [k1, k2] e = [a, b]) :
    Term.getMapKeys [k1] e = [a] := by
  cases e
  case map entries =>
    simp only [Term.getMapKeys] at h ⊢
    exact mapM_two _ _ _ _ _ h
  all_goals simp [Term.getMapKeys] at h

/-- iolist_to_binary of a list of byte binaries concatenates their bytes. -/
theorem iolistFrames : ∀ fs : List (List UInt8),
    Erlang.erlang.«iolist_to_binary/1» (Term.list (fs.map wireBytes)) = .ok (wireBytes fs.flatten)
  | [] => Erlang.erlang.iolist_to_binary_nil
  | f :: fs => by
    have rest := iolistFrames fs
    have head := Erlang.erlang.iolist_to_binary_binary ⟨f.toArray⟩
    have joined := Erlang.erlang.iolist_to_binary_join _ _ _ _ head rest
    simp only [List.map_cons, List.flatten_cons]
    change Erlang.erlang.«iolist_to_binary/1» (.cons (wireBytes f) (Term.list (fs.map wireBytes))) = _
    rw [show wireBytes f = .bitstring ⟨f.toArray⟩ 0 (valid_aligned _) from rfl, joined]
    congr 2


/-- The writer's closure over the law's largest block (3) and tag map. -/
def closure (M : Term) : Term :=
  .function false "Elixir.GridCodec.Batch.PaddedUnion" "-encode/2-fun-3-" 2 #[.integer 3, M]

theorem byteOne : integerSegment (.integer 1) (.integer 8) 1 false = .ok (wireBytes [1]) := rfl
theorem byteTwo : integerSegment (.integer 2) (.integer 8) 1 false = .ok (wireBytes [2]) := rfl
theorem byteZero : integerSegment (.integer 0) (.integer 8) 1 false = .ok (wireBytes [0]) := rfl
theorem padTwo : integerSegment (.integer 0) (.integer 2) 8 false = .ok (wireBytes [0, 0]) := rfl
theorem padNone : integerSegment (.integer 0) (.integer 0) 8 false = .ok (wireBytes []) := rfl

/-- The dispatcher the law runs at a given depth. -/
abbrev D (depth : Nat) := Lynx.Dispatcher.ofTable Erlang.program.fun_table depth

/-- The writer's spec list. -/
def writerSpecs : Term :=
  .list [.tuple #[.integer 1, .atom "Elixir.GridCodec.Lynx.PaddedUnionTest.First", .integer 1],
    .tuple #[.integer 2, .atom "Elixir.GridCodec.Lynx.PaddedUnionTest.Second", .integer 3]]

/-- The writer's module map finds each stand-in's spec, whatever its entry order. -/
theorem writerTags (k : Nat) :
    ∃ m, Elixir.Map.«new/2» (D (k + 40 + 1)) writerSpecs
        (.function false "Elixir.GridCodec.Batch.PaddedUnion" "-encode/2-fun-0-" 1 #[]) = .ok m ∧
      Erlang.maps.«find/2» (.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.First") m =
        .ok (.tuple #[.atom "ok",
          .tuple #[.integer 1, .atom "Elixir.GridCodec.Lynx.PaddedUnionTest.First", .integer 1]]) ∧
      Erlang.maps.«find/2» (.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.Second") m =
        .ok (.tuple #[.atom "ok",
          .tuple #[.integer 2, .atom "Elixir.GridCodec.Lynx.PaddedUnionTest.Second", .integer 3]]) :=
  ⟨_, rfl, rfl, rfl⟩

theorem writerBlocks (k : Nat) :
    Elixir.Enum.«map/2» (D (k + 40 + 1)) writerSpecs
        (.function false "Elixir.GridCodec.Batch.PaddedUnion" "-encode/2-fun-2-" 1 #[]) =
      .ok (Term.list [.integer 1, .integer 3]) := rfl

theorem writerLargest (k : Nat) :
    Elixir.Enum.«max/2» (D (k + 40 + 1)) (Term.list [.integer 1, .integer 3])
        (.function false "Elixir.GridCodec.Batch.PaddedUnion" "-encode/2-fun-1-" 0 #[]) =
      (.ok (.integer 3) : Lynx.Result Term) := rfl

/-- Calling a stub encoder through `apply/3` returns the entry's payload. -/
theorem encodeFirst (depth : Nat) (e payload : Term)
    (keys : Term.getMapKeys [.atom "__struct__", .atom "payload"] e =
      [.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.First", payload]) :
    Erlang.erlang.«apply/3» (D depth) (.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.First")
        (.atom "encode") (Term.list [e, Term.list [.tuple #[.atom "header", .atom "false"]]]) =
      (.ok (.tuple #[.atom "ok", payload]) : Except Exception Term) := by
  have resolve : (D depth).resolve
      (.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.First") (.atom "encode") 2 =
      some (.function true "Elixir.GridCodec.Lynx.PaddedUnionTest.First" "encode" 2 #[]) := by
    cases depth <;> rfl
  unfold Erlang.erlang.«apply/3»
  simp only [Term.properList?, Option.map_some, List.length_cons, List.length_nil, Nat.reduceAdd]
  rw [resolve]
  change (D depth).pure
    (.function true "Elixir.GridCodec.Lynx.PaddedUnionTest.First" "encode" 2 #[])
    #[e, Term.list [.tuple #[.atom "header", .atom "false"]]] = _
  rw [Erlang.program.«Elixir.GridCodec.Lynx.PaddedUnionTest.First:encode/2».pure]
  simp [Elixir.Enum.«Elixir.GridCodec.Lynx.PaddedUnionTest.First:encode/2»,
    Elixir.GridCodec.Lynx.PaddedUnionTest.First.«encode/2», keys]

theorem encodeSecond (depth : Nat) (e payload : Term)
    (keys : Term.getMapKeys [.atom "__struct__", .atom "payload"] e =
      [.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.Second", payload]) :
    Erlang.erlang.«apply/3» (D depth) (.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.Second")
        (.atom "encode") (Term.list [e, Term.list [.tuple #[.atom "header", .atom "false"]]]) =
      (.ok (.tuple #[.atom "ok", payload]) : Except Exception Term) := by
  have resolve : (D depth).resolve
      (.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.Second") (.atom "encode") 2 =
      some (.function true "Elixir.GridCodec.Lynx.PaddedUnionTest.Second" "encode" 2 #[]) := by
    cases depth <;> rfl
  unfold Erlang.erlang.«apply/3»
  simp only [Term.properList?, Option.map_some, List.length_cons, List.length_nil, Nat.reduceAdd]
  rw [resolve]
  change (D depth).pure
    (.function true "Elixir.GridCodec.Lynx.PaddedUnionTest.Second" "encode" 2 #[])
    #[e, Term.list [.tuple #[.atom "header", .atom "false"]]] = _
  rw [Erlang.program.«Elixir.GridCodec.Lynx.PaddedUnionTest.Second:encode/2».pure]
  simp [Elixir.Enum.«Elixir.GridCodec.Lynx.PaddedUnionTest.Second:encode/2»,
    Elixir.GridCodec.Lynx.PaddedUnionTest.Second.«encode/2», keys]

/-- One closure step writes a First entry: seq, tag 1, payload, two zero bytes. -/
theorem stepFirst (depth : Nat) (M e : Term) (seq : Int) (payload b : List UInt8)
    (found : Erlang.maps.«find/2» (.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.First") M =
      .ok (.tuple #[.atom "ok",
        .tuple #[.integer 1, .atom "Elixir.GridCodec.Lynx.PaddedUnionTest.First", .integer 1]]))
    (keys : Term.getMapKeys [.atom "__struct__", .atom "payload"] e =
      [.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.First", wireBytes payload])
    (seg : integerSegment (.integer seq) (.integer 32) 1 true = .ok (wireBytes b)) :
    Elixir.GridCodec.Batch.PaddedUnion.«-encode/2-fun-3-/4» (D depth) (.integer 3) M e
        (.integer seq) =
      .ok (.tuple #[wireBytes (b ++ 1 :: (payload ++ [0, 0])), .integer (seq + 1)]) := by
  have one := keysHead _ _ _ _ _ keys
  simp [Elixir.GridCodec.Batch.PaddedUnion.«-encode/2-fun-3-/4», one, found,
    encodeFirst depth e _ keys, seg, byteOne, padTwo, Erlang.erlang.«=:=/2_self»]
  simp [wireBytes, binarySegment_aligned, append_bytes, Except.bind]

/-- The frames reference writes a First entry the same way. -/
theorem framesFirst (e rest : Term) (seq : Int) (payload b more : List UInt8)
    (keys : Term.getMapKeys [.atom "__struct__", .atom "payload"] e =
      [.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.First", wireBytes payload])
    (seg : integerSegment (.integer seq) (.integer 32) 1 true = .ok (wireBytes b))
    (tail : Elixir.GridCodec.Lynx.PaddedUnionTest.«frames/2» rest (.integer (seq + 1)) =
      .ok (wireBytes more)) :
    Elixir.GridCodec.Lynx.PaddedUnionTest.«frames/2» (.cons e rest) (.integer seq) =
      .ok (wireBytes (b ++ 1 :: (payload ++ [0, 0]) ++ more)) := by
  rw [Elixir.GridCodec.Lynx.PaddedUnionTest.«frames/2»]
  simp [keys, tail, seg, byteOne, byteZero]
  all_goals simp [wireBytes, binarySegment_aligned, append_bytes, Except.bind]


/-- One closure step writes a Second entry: seq, tag 2, payload, no padding. -/
theorem stepSecond (depth : Nat) (M e : Term) (seq : Int) (payload b : List UInt8)
    (found : Erlang.maps.«find/2» (.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.Second") M =
      .ok (.tuple #[.atom "ok",
        .tuple #[.integer 2, .atom "Elixir.GridCodec.Lynx.PaddedUnionTest.Second", .integer 3]]))
    (keys : Term.getMapKeys [.atom "__struct__", .atom "payload"] e =
      [.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.Second", wireBytes payload])
    (seg : integerSegment (.integer seq) (.integer 32) 1 true = .ok (wireBytes b)) :
    Elixir.GridCodec.Batch.PaddedUnion.«-encode/2-fun-3-/4» (D depth) (.integer 3) M e
        (.integer seq) =
      .ok (.tuple #[wireBytes (b ++ 2 :: payload), .integer (seq + 1)]) := by
  have one := keysHead _ _ _ _ _ keys
  simp [Elixir.GridCodec.Batch.PaddedUnion.«-encode/2-fun-3-/4», one, found,
    encodeSecond depth e _ keys, seg, byteTwo, padNone, Erlang.erlang.«=:=/2_self»]
  simp [wireBytes, binarySegment_aligned, append_bytes, Except.bind]

theorem framesSecond (e rest : Term) (seq : Int) (payload b more : List UInt8)
    (keys : Term.getMapKeys [.atom "__struct__", .atom "payload"] e =
      [.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.Second", wireBytes payload])
    (seg : integerSegment (.integer seq) (.integer 32) 1 true = .ok (wireBytes b))
    (tail : Elixir.GridCodec.Lynx.PaddedUnionTest.«frames/2» rest (.integer (seq + 1)) =
      .ok (wireBytes more)) :
    Elixir.GridCodec.Lynx.PaddedUnionTest.«frames/2» (.cons e rest) (.integer seq) =
      .ok (wireBytes (b ++ 2 :: payload ++ more)) := by
  rw [Elixir.GridCodec.Lynx.PaddedUnionTest.«frames/2»]
  simp [keys, tail, seg, byteTwo]
  all_goals simp [wireBytes, binarySegment_aligned, append_bytes, Except.bind]

/-- An accepted list starts with a First or Second entry holding a binary payload. -/
theorem entryCases (e rest : Term)
    (ok : Elixir.GridCodec.Lynx.PaddedUnionTest.«entries?/1» (.cons e rest) = .ok Term.true) :
    ∃ payload : List UInt8,
      (Term.getMapKeys [.atom "__struct__", .atom "payload"] e =
          [.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.First", wireBytes payload] ∨
        Term.getMapKeys [.atom "__struct__", .atom "payload"] e =
          [.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.Second", wireBytes payload]) ∧
      Elixir.GridCodec.Lynx.PaddedUnionTest.«entries?/1» rest = .ok Term.true := by
  unfold Elixir.GridCodec.Lynx.PaddedUnionTest.«entries?/1» at ok
  rcases hk : Term.getMapKeys [.atom "__struct__", .atom "payload"] e with
    _ | ⟨s, _ | ⟨p, _ | ⟨x, xs⟩⟩⟩ <;> simp [hk] at ok
  split at ok
  · rename_i bytes valid heq
    rcases bytes with ⟨⟨l⟩⟩
    exact ⟨l, Or.inl (by rw [heq]; rfl), ok⟩
  · split at ok
    · rename_i bytes valid heq
      rcases bytes with ⟨⟨l⟩⟩
      exact ⟨l, Or.inr (by rw [heq]; rfl), ok⟩
    · simp at ok


/-- The writer's closure walks an accepted list in order. It frames each entry as
the reference does, counts the entries, and sees a proper list. -/
theorem walk (d : Nat) (M : Term)
    (first : Erlang.maps.«find/2» (.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.First") M =
      .ok (.tuple #[.atom "ok",
        .tuple #[.integer 1, .atom "Elixir.GridCodec.Lynx.PaddedUnionTest.First", .integer 1]]))
    (second : Erlang.maps.«find/2» (.atom "Elixir.GridCodec.Lynx.PaddedUnionTest.Second") M =
      .ok (.tuple #[.atom "ok",
        .tuple #[.integer 2, .atom "Elixir.GridCodec.Lynx.PaddedUnionTest.Second", .integer 3]])) :
    ∀ (entries : Term) (seq : Int),
      Elixir.GridCodec.Lynx.PaddedUnionTest.«entries?/1» entries = .ok Term.true →
      ∃ (fs : List (List UInt8)) (last : Term) (n : Nat),
        Elixir.Enum.«-map_reduce/3-lists^mapfoldl/2-/3» (D (d + 1)) entries (.integer seq)
            (closure M) = .ok (.tuple #[Term.list (fs.map wireBytes), last]) ∧
        Elixir.GridCodec.Lynx.PaddedUnionTest.«frames/2» entries (.integer seq) =
          .ok (wireBytes fs.flatten) ∧
        Erlang.erlang.«length/1» entries = .ok (.integer n) ∧
        Erlang.erlang.«is_list/1» entries = .ok Term.true
  | .nil, seq, _ => by
    refine ⟨[], .integer seq, 0, ?_, ?_, rfl, rfl⟩
    · simp [Elixir.Enum.«-map_reduce/3-lists^mapfoldl/2-/3», closure, Erlang.erlang.«is_function/2»]
    · simp [Elixir.GridCodec.Lynx.PaddedUnionTest.«frames/2»]
      rfl
  | .cons e rest, seq, ok => by
    obtain ⟨payload, kind, restOk⟩ := entryCases e rest ok
    obtain ⟨fs, last, n, mapped, framed, len, _⟩ := walk d M first second rest (seq + 1) restOk
    obtain ⟨b, seg⟩ := integerSegmentBytes seq 32 true (by decide)
    rcases kind with keys | keys
    · refine ⟨(b ++ 1 :: (payload ++ [0, 0])) :: fs, last, n + 1, ?_, ?_, ?_, rfl⟩
      · rw [Elixir.Enum.«-map_reduce/3-lists^mapfoldl/2-/3»]
        simp only [closure, Erlang.program.«Elixir.GridCodec.Batch.PaddedUnion:-encode/2-fun-3-/2».pure]
        rw [stepFirst d M e seq payload b first keys seg]
        simp [closure] at mapped
        simp [mapped]
      · rw [framesFirst e rest seq payload b fs.flatten keys seg framed]
        simp
      · simp [Erlang.erlang.«length/1», len]
    · refine ⟨(b ++ 2 :: payload) :: fs, last, n + 1, ?_, ?_, ?_, rfl⟩
      · rw [Elixir.Enum.«-map_reduce/3-lists^mapfoldl/2-/3»]
        simp only [closure, Erlang.program.«Elixir.GridCodec.Batch.PaddedUnion:-encode/2-fun-3-/2».pure]
        rw [stepSecond d M e seq payload b second keys seg]
        simp [closure] at mapped
        simp [mapped]
      · rw [framesSecond e rest seq payload b fs.flatten keys seg framed]
        simp
      · simp [Erlang.erlang.«length/1», len]
  | .integer _, _, ok | .float _, _, ok | .atom _, _, ok | .reference _, _, ok
  | .function .., _, ok | .pid _, _, ok | .tuple _, _, ok | .map _, _, ok
  | .bitstring .., _, ok => by
    unfold Elixir.GridCodec.Lynx.PaddedUnionTest.«entries?/1» at ok
    simp at ok

/-- Appending byte binaries concatenates their bytes. -/
theorem appendWire (a b : List UInt8) : append (wireBytes a) (wireBytes b) = .ok (wireBytes (a ++ b)) :=
  append_bytes a b

/-- A whole binary segment of a byte binary is that binary. -/
theorem binaryWire (a : List UInt8) :
    binarySegment (wireBytes a) (.atom "all") 8 = .ok (wireBytes a) :=
  binarySegment_aligned _

/-- A header binary followed by the frame binaries flattens to their bytes. -/
theorem iolistHeader (h : List UInt8) (fs : List (List UInt8)) :
    Erlang.erlang.«iolist_to_binary/1» (.cons (wireBytes h) (Term.list (fs.map wireBytes))) =
      .ok (wireBytes (h ++ fs.flatten)) :=
  iolistFrames (h :: fs)

/-- The envelope size of the law's specs, 5 + 3, as a little-endian u16. -/
theorem headerSize : integerSegment (.integer 8) (.integer 16) 1 true = .ok (wireBytes [8, 0]) := rfl

end GridCodecProofs.PaddedUnion
