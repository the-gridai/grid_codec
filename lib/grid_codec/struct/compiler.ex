defmodule GridCodec.Struct.Compiler do
  @moduledoc false

  import Bitwise

  alias GridCodec.Batch.TypedFrames.Wire

  @doc false
  def compute_struct_fields(fields, groups, batches, virtuals \\ [], field_defaults \\ []) do
    build_struct_fields(
      fields |> Enum.reverse() |> apply_field_defaults(field_defaults),
      Enum.reverse(groups),
      Enum.reverse(batches),
      Enum.reverse(virtuals)
    )
  end

  # credo:disable-for-next-line Credo.Check.Refactor.CyclomaticComplexity
  defmacro __before_compile__(env) do
    fields = Module.get_attribute(env.module, :gridcodec_fields) |> Enum.reverse()
    groups = Module.get_attribute(env.module, :gridcodec_groups) |> Enum.reverse()
    batches = (Module.get_attribute(env.module, :gridcodec_batches) || []) |> Enum.reverse()
    lookups = (Module.get_attribute(env.module, :gridcodec_lookups) || []) |> Enum.reverse()
    virtuals = (Module.get_attribute(env.module, :gridcodec_virtuals) || []) |> Enum.reverse()

    validations =
      (Module.get_attribute(env.module, :gridcodec_validations) || []) |> Enum.reverse()

    from_blocks =
      (Module.get_attribute(env.module, :gridcodec_from_blocks) || []) |> Enum.reverse()

    opts = Module.get_attribute(env.module, :gridcodec_opts) || []
    field_defaults = Keyword.get(opts, :field_defaults, [])
    fields = apply_field_defaults(fields, field_defaults)

    validate_virtual_names!(virtuals, fields, groups, batches)

    # Extract options with defaults
    version = Keyword.get(opts, :version, 1)
    schema_id = Keyword.get(opts, :schema_id, 0)

    # `mix grid_codec.export` only includes codecs whose schema namespace was set
    # explicitly (`schema_id:` or `schema:` on `use GridCodec.Struct`). Codecs that
    # rely on the default schema_id (0) are treated as local utilities — same wire
    # header id, but no `.grid` export bucket.
    grid_schema_export? = Keyword.has_key?(opts, :schema_id)
    endian = Keyword.get(opts, :endian, :little)
    align_fields = Keyword.get(opts, :align, false)
    generate_typespec = Keyword.get(opts, :generate_typespec, true)

    forward_compatible = Keyword.get(opts, :forward_compatible, false)

    unless forward_compatible in [false, :fixed_append] do
      raise ArgumentError,
            "invalid :forward_compatible option #{inspect(forward_compatible)}; " <>
              "expected false or :fixed_append"
    end

    forward_compatible_fixed_append? = forward_compatible == :fixed_append

    absent_var_fields =
      Keyword.get(
        opts,
        :absent_var_fields,
        Application.get_env(:grid_codec, :absent_var_fields, :allow)
      )

    unless absent_var_fields in [:by_version, :allow] do
      raise ArgumentError,
            "invalid :absent_var_fields option #{inspect(absent_var_fields)}; " <>
              "expected :by_version or :allow"
    end

    # Application.get_env is used here (not compile_env) because these values
    # drive code generation conditionals in this macro body. compile_env is a
    # macro that must expand in the *calling* module's scope, but we need the
    # values here to decide which AST to emit. get_env is correct since
    # __before_compile__ already runs at compile time of the calling module.
    telemetry_enabled =
      Keyword.get(opts, :telemetry, Application.get_env(:grid_codec, :telemetry, false))

    telemetry_min_duration =
      Keyword.get(
        opts,
        :telemetry_min_duration,
        Application.get_env(:grid_codec, :telemetry_min_duration, 0)
      )

    validate_enabled =
      Keyword.get(opts, :validate, Application.get_env(:grid_codec, :validate, false))

    # Template ID: explicit or hash of module name
    template_id =
      case Keyword.get(opts, :template_id) do
        nil -> :erlang.phash2(env.module) &&& 0xFFFF
        id -> id
      end

    # Type name: explicit via :name, or full module path (safe default, no collisions)
    type_name =
      case Keyword.get(opts, :name) do
        nil ->
          env.module |> Module.split() |> Enum.join(".")

        name when is_binary(name) ->
          name

        name when is_atom(name) ->
          Atom.to_string(name)
      end

    ensure_unique_type_name!(type_name, env.module, env.file, env.line)

    # Resolve field types
    resolved_fields = resolve_types(fields)
    {fixed_fields, var_fields} = partition_fields(resolved_fields)

    # Only codecs that opt in pass the header version to the payload decoder;
    # the others keep the version-free `decode_payload/1`.
    check_var_presence? = absent_var_fields == :by_version and var_fields != []

    # Calculate offsets
    {field_offsets, block_length} = calculate_offsets(fixed_fields, align_fields)
    block_bits = block_length * 8
    has_variable_tail = var_fields != [] or groups != []
    framed_bits = 64 + block_bits

    layout_doc =
      build_layout_typedoc(fixed_fields, var_fields, groups, field_offsets, block_length)

    framed_layout_doc =
      build_framed_layout_typedoc(
        fixed_fields,
        var_fields,
        groups,
        field_offsets,
        block_length,
        framed_bits
      )

    # Validate :since field ordering (must be non-decreasing in fixed block)
    validate_since_ordering(fixed_fields)

    # Build field_versions from :since opts
    field_versions = build_field_versions(fields)

    # Pre-compute null sentinel block for version-aware decoding
    null_fixed_block = compute_null_fixed_block(fixed_fields, field_offsets, block_length, endian)

    # Convert batch declarations into groups with specialized union encoder/decoder
    {batch_groups, batch_fns} = process_batches(batches)
    all_groups = groups ++ batch_groups

    # Process groups — auto-generate entry codecs from field declarations when
    # entry_encoder/entry_decoder are not explicitly provided
    {processed_groups, auto_group_fns} = process_groups(all_groups, endian)

    normalized_lookups = normalize_lookups(lookups, processed_groups, batches)
    normalized_from_blocks = normalize_from_blocks(from_blocks, resolved_fields)
    normalized_validations = normalize_validations(validations, resolved_fields, env.module)
    validation_active = validate_enabled or normalized_validations != []
    before_encode_hook? = Module.defines?(env.module, {:before_encode, 2}, :def)
    after_decode_hook? = Module.defines?(env.module, {:after_decode, 2}, :def)

    # Build struct field list with defaults (includes group names with default [])
    struct_type_ast = build_struct_type_ast(resolved_fields, groups)
    struct_typedoc = build_struct_typedoc(resolved_fields, processed_groups)

    # Build schema metadata
    field_names = Enum.map(fields, fn {name, _, _} -> name end)

    update_fields =
      field_names ++ Enum.map(processed_groups, &elem(&1, 0)) ++ Keyword.keys(virtuals)

    batch_meta =
      Enum.map(batches, fn {name, any_of_modules, batch_opts} ->
        {name, any_of_modules, Keyword.get(batch_opts, :strategy, :padded_union)}
      end)

    group_field_meta =
      processed_groups
      |> Enum.map(fn {gname, _block, gopts} ->
        resolved = Keyword.get(gopts, :__resolved_fields__, [])

        gfields =
          Enum.map(resolved, fn {fname, type_atom, _module, fopts} ->
            {fname, type_atom, fopts}
          end)

        {gname, gfields}
      end)
      |> Map.new()

    virtual_field_meta =
      Enum.map(virtuals, fn {name, vopts} ->
        %{
          name: name,
          default: Keyword.get(vopts, :default),
          validate: Keyword.get(vopts, :validate, true)
        }
      end)

    schema_groups =
      Enum.map(processed_groups, fn {name, block, opts} ->
        clean_opts =
          opts
          |> Keyword.drop([
            :entry_encoder,
            :entry_decoder,
            :batch_encoder,
            :batch_decoder,
            :__resolved_fields__,
            :__of_module__,
            :__scalar_type__
          ])

        {name, block, clean_opts}
      end)

    schema = %{
      fields: fields,
      groups: schema_groups,
      batches: batch_meta,
      group_fields: group_field_meta,
      lookups: normalized_lookups,
      validations: public_validation_metadata(normalized_validations),
      from_blocks: normalized_from_blocks,
      version: version,
      template_id: template_id,
      schema_id: schema_id,
      forward_compatible: forward_compatible,
      grid_schema_export: grid_schema_export?,
      endian: endian,
      block_length: block_length,
      fixed_fields: Enum.map(fixed_fields, fn {name, _, _, _} -> name end),
      var_fields: Enum.map(var_fields, fn {name, _, _, _} -> name end),
      field_versions: field_versions,
      type: type_name,
      virtual_fields: virtual_field_meta,
      lifecycle_hooks: %{
        before_encode: before_encode_hook?,
        after_decode: after_decode_hook?
      }
    }

    # Generate encoder/decoder AST (using processed_groups with auto-generated codecs)
    struct_encoder_kind =
      struct_encoder_kind(fixed_fields, var_fields, processed_groups)

    encoder_clauses =
      if struct_encoder_kind == :map_fallback do
        generate_encoder_clauses(fixed_fields, var_fields, processed_groups, endian)
      else
        []
      end

    struct_encoder_body =
      generate_struct_encoder(fixed_fields, var_fields, processed_groups, endian, env.module)

    decoder_body = generate_decoder(fixed_fields, var_fields, processed_groups, endian)

    struct_decoder_body =
      generate_struct_decoder(
        fixed_fields,
        var_fields,
        processed_groups,
        endian,
        env.module,
        check_var_presence?
      )

    getter_macro = generate_getter_macro(fixed_fields, var_fields, groups, field_offsets, endian)

    compare_macro =
      generate_compare_macro(fixed_fields, var_fields, groups, field_offsets, endian)

    match_macro = generate_match_macro(fixed_fields, field_offsets, block_length, endian)
    field_macro = generate_field_macro(fixed_fields, var_fields, groups, field_offsets, endian)

    # Header: precompute the 8-byte binary at compile time
    header_opts = [
      block_length: block_length,
      template_id: template_id,
      schema_id: schema_id,
      version: version
    ]

    header_binary =
      <<block_length::little-16, template_id::little-16, schema_id::little-16,
        version::little-16>>

    header_info = %{
      block_length: block_length,
      template_id: template_id,
      schema_id: schema_id,
      version: version
    }

    module = env.module

    doc_ctx = codec_doc_context(opts, resolved_fields, processed_groups, batches)

    new_doc_string = build_codec_new_doc_string(module, doc_ctx, validation_active)
    new_binary_doc_string = build_codec_new_binary_doc_string(module, doc_ctx)

    encode_doc_telemetry =
      compose_encode_doc_string(module, doc_ctx, true, telemetry_min_duration)

    encode_doc_plain = compose_encode_doc_string(module, doc_ctx, false, 0)

    decode_doc_telemetry =
      compose_decode_doc_string(module, doc_ctx, true, telemetry_min_duration)

    decode_doc_plain = compose_decode_doc_string(module, doc_ctx, false, 0)

    validate_struct_doc_str =
      validate_struct_doc_string(module, doc_ctx, validation_active)

    quote do
      # defstruct and @enforce_keys are emitted by compute_struct_fields/3
      # called from the defcodec quote block, so %__MODULE__{} is available
      # in function heads defined after defcodec.

      if unquote(generate_typespec) do
        @typedoc unquote(struct_typedoc)
        @type t() :: unquote(struct_type_ast)

        @typedoc unquote(layout_doc)
        @type layout() ::
                unquote(
                  if has_variable_tail do
                    quote(do: <<_::unquote(block_bits), _::_*8>>)
                  else
                    quote(do: <<_::unquote(block_bits)>>)
                  end
                )

        @typedoc unquote(framed_layout_doc)
        @type framed_layout() ::
                unquote(
                  if has_variable_tail do
                    quote(do: <<_::unquote(framed_bits), _::_*8>>)
                  else
                    quote(do: <<_::unquote(framed_bits)>>)
                  end
                )
      end

      @doc unquote(Macro.escape(new_doc_string))
      if unquote(generate_typespec) do
        @spec new(map() | keyword()) ::
                {:ok, t()} | {:error, GridCodec.ValidationError.t()}
      end

      def new(attrs \\ %{})
      def new(attrs) when is_list(attrs), do: new(Map.new(attrs))

      def new(attrs) when is_map(attrs) do
        case __cast__(attrs) do
          {:ok, coerced} ->
            struct = struct(__struct__(), coerced)

            unquote(
              if validation_active do
                quote do
                  case __validate__(struct) do
                    :ok -> {:ok, struct}
                    {:error, error} -> {:error, error}
                  end
                end
              else
                quote(do: {:ok, struct})
              end
            )

          {:error, _} = error ->
            error
        end
      end

      unquote(
        generate_update_and_helpers(module, generate_typespec, validation_active, update_fields)
      )

      # Internal: coerce attrs map, return {:ok, coerced_map} or {:error, %ValidationError{}}
      unquote(generate_cast_fn(resolved_fields, processed_groups, virtuals, env.module))

      unquote(
        generate_validation_helpers(
          normalized_validations,
          resolved_fields,
          field_offsets,
          null_fixed_block,
          endian,
          validation_active,
          env.module,
          generate_typespec,
          validate_struct_doc_str
        )
      )

      # Content hash: deterministic SHA256 from wire format
      unquote(generate_content_hash_fn(env.module, generate_typespec))

      # Projection: decode only selected fields
      unquote(
        generate_decode_only_fn(
          fixed_fields,
          field_offsets,
          endian,
          env.module,
          generate_typespec,
          block_length
        )
      )

      unquote(
        generate_lookup_helpers(
          normalized_lookups,
          processed_groups,
          endian,
          env.module,
          generate_typespec
        )
      )

      # Schema introspection (hidden from ExDoc — internal API)
      @doc false
      @spec __schema__() :: map()
      def __schema__, do: unquote(Macro.escape(schema))
      @doc false
      @spec __template_id__() :: unquote(template_id)
      def __template_id__, do: unquote(template_id)
      @doc false
      @spec __schema_id__() :: unquote(schema_id)
      def __schema_id__, do: unquote(schema_id)
      @doc false
      @spec __version__() :: unquote(version)
      def __version__, do: unquote(version)
      @doc false
      @spec __type__() :: String.t()
      def __type__, do: unquote(type_name)
      @doc false
      @spec __fields__() :: [atom()]
      def __fields__, do: unquote(field_names)
      @doc false
      @spec block_length() :: unquote(block_length)
      def block_length, do: unquote(block_length)

      @doc false
      def __gridcodec_struct__?, do: true

      # Store header for encode/decode
      @__gridcodec_header_opts__ unquote(header_opts)
      @__gridcodec_header_info__ unquote(Macro.escape(header_info))
      @__gridcodec_header__ unquote(header_binary)
      @__gridcodec_header_size__ 8

      # Version-aware decoding: null sentinel block for padding shorter binaries
      @__null_fixed_block__ unquote(null_fixed_block)
      @__current_block_length__ unquote(block_length)

      @doc false
      @spec __null_fixed_block__() :: binary()
      def __null_fixed_block__, do: @__null_fixed_block__

      # Auto-generated group entry codecs
      unquote_splicing(auto_group_fns)

      # Auto-generated batch union encoder/decoder
      unquote_splicing(batch_fns)

      # Required-field decode enforcement helpers (only generated when used)
      unquote(
        generate_required_field_decode_helpers(
          required_field_decode_helper_usage(fixed_fields, var_fields, processed_groups)
        )
      )

      # Field validation (when validate: true)
      unquote(
        generate_validate_fn(
          resolved_fields,
          processed_groups,
          validation_active,
          env.module,
          normalized_validations
        )
      )

      # Lifecycle hooks (only call user-defined callbacks when present)
      unquote(generate_lifecycle_helpers(module, before_encode_hook?, after_decode_hook?))

      # Encode/Decode API with optional telemetry
      unquote(
        generate_encode_api(
          module,
          type_name,
          schema_id,
          template_id,
          telemetry_enabled,
          telemetry_min_duration,
          generate_typespec,
          validation_active,
          before_encode_hook?,
          encode_doc_telemetry,
          encode_doc_plain
        )
      )

      # Internal: encode payload only (no header)
      unquote(struct_encoder_body)

      # Internal encoder that works with maps (for compatibility)
      unquote(encoder_clauses)

      @doc unquote(Macro.escape(new_binary_doc_string))
      if unquote(generate_typespec) do
        @spec new_binary(map() | keyword() | t()) ::
                {:ok, binary()}
                | {:error, GridCodec.ValidationError.t() | GridCodec.ValidationErrors.t()}
      end

      unquote(
        if validation_active do
          quote do
            def new_binary(%unquote(module){} = struct) do
              with {:ok, struct} <-
                     __gridcodec_before_encode__(struct, @__gridcodec_header_info__) do
                case __validate__(struct) do
                  :ok ->
                    payload = encode_payload(struct)
                    {:ok, <<@__gridcodec_header__::binary, payload::binary>>}

                  {:error, error} ->
                    {:error, error}
                end
              end
            rescue
              e in GridCodec.ValidationError -> {:error, e}
            end
          end
        else
          quote do
            def new_binary(%unquote(module){} = struct) do
              with {:ok, struct} <-
                     __gridcodec_before_encode__(struct, @__gridcodec_header_info__) do
                payload = encode_payload(struct)
                {:ok, <<@__gridcodec_header__::binary, payload::binary>>}
              end
            end
          end
        end
      )

      def new_binary(attrs) when is_list(attrs), do: new_binary(Map.new(attrs))

      def new_binary(attrs) when is_map(attrs) do
        case __cast__(attrs) do
          {:ok, coerced} ->
            unquote(
              if before_encode_hook? do
                quote do
                  struct = struct(unquote(module), coerced)

                  with {:ok, struct} <-
                         __gridcodec_before_encode__(struct, @__gridcodec_header_info__) do
                    unquote(
                      if validation_active do
                        quote do
                          case __validate__(struct) do
                            :ok ->
                              payload = encode_payload(struct)
                              {:ok, <<@__gridcodec_header__::binary, payload::binary>>}

                            {:error, error} ->
                              {:error, error}
                          end
                        end
                      else
                        quote do
                          payload = encode_payload(struct)
                          {:ok, <<@__gridcodec_header__::binary, payload::binary>>}
                        end
                      end
                    )
                  end
                end
              else
                new_binary_payload_from_coerced_ast(
                  module,
                  validation_active,
                  struct_encoder_kind
                )
              end
            )

          {:error, _} = error ->
            error
        end
      end

      # ========================================================================
      # Decode API
      # ========================================================================

      unquote(
        generate_decode_api(
          module,
          type_name,
          schema_id,
          template_id,
          telemetry_enabled,
          telemetry_min_duration,
          validation_active,
          decode_doc_telemetry,
          decode_doc_plain
        )
      )

      unquote(
        if forward_compatible_fixed_append? do
          quote do
            defp decode_versioned_payload(payload, %{
                   block_length: header_block_length,
                   version: header_version
                 })
                 when header_version > unquote(version) and
                        header_block_length > @__current_block_length__ do
              unknown_fixed_size = header_block_length - @__current_block_length__

              case payload do
                <<known_fixed::binary-size(@__current_block_length__),
                  _unknown_fixed::binary-size(^unknown_fixed_size), after_fixed::binary>> ->
                  unquote(
                    payload_call(quote(do: known_fixed <> after_fixed), check_var_presence?)
                  )

                _ ->
                  {:error, :invalid_binary}
              end
            end

            defp decode_versioned_payload(_payload, %{version: header_version})
                 when header_version > unquote(version) do
              {:error, {:version_too_new, header_version, unquote(version)}}
            end

            defp decode_versioned_payload(
                   payload,
                   unquote(versioned_header_pattern(check_var_presence?))
                 )
                 when header_block_length >= @__current_block_length__ do
              unquote(payload_call(quote(do: payload), check_var_presence?))
            end

            defp decode_versioned_payload(
                   payload,
                   unquote(versioned_header_pattern(check_var_presence?))
                 ) do
              decode_shorter_fixed_block(
                payload,
                header_block_length,
                unquote_splicing(header_version_args(check_var_presence?))
              )
            end
          end
        else
          quote do
            defp decode_versioned_payload(_payload, %{version: header_version})
                 when header_version > unquote(version) do
              {:error, {:version_too_new, header_version, unquote(version)}}
            end

            defp decode_versioned_payload(
                   payload,
                   unquote(versioned_header_pattern(check_var_presence?))
                 )
                 when header_block_length >= @__current_block_length__ do
              unquote(payload_call(quote(do: payload), check_var_presence?))
            end

            defp decode_versioned_payload(
                   payload,
                   unquote(versioned_header_pattern(check_var_presence?))
                 ) do
              decode_shorter_fixed_block(
                payload,
                header_block_length,
                unquote_splicing(header_version_args(check_var_presence?))
              )
            end
          end
        end
      )

      defp decode_shorter_fixed_block(
             payload,
             header_block_length,
             unquote_splicing(header_version_args(check_var_presence?))
           ) do
        case payload do
          <<fixed_data::binary-size(^header_block_length), after_fixed::binary>> ->
            padding_size = @__current_block_length__ - header_block_length
            padding = binary_part(@__null_fixed_block__, header_block_length, padding_size)

            unquote(
              payload_call(
                quote(do: <<fixed_data::binary, padding::binary, after_fixed::binary>>),
                check_var_presence?
              )
            )

          _ ->
            {:error, :invalid_binary}
        end
      end

      # Internal: decode a header-stripped payload, honoring the originating
      # header's block_length when one is supplied via :__gridcodec_header__.
      #
      # Registry/EventStore callers strip the header and re-enter via
      # `decode(payload, header: false, __gridcodec_header__: header)`. Older
      # events carry a shorter fixed block; routing them through
      # `decode_versioned_payload/2` pads the fixed block up to the current
      # schema width so group and var-data tails stay correctly aligned. When no
      # header is supplied, assume a current-width payload.
      defp decode_payload_with_optional_header(binary, opts) do
        header = Keyword.get(opts, :__gridcodec_header__)

        payload_result =
          case header do
            %{block_length: block_length, version: version} = header
            when is_integer(block_length) and is_integer(version) ->
              decode_versioned_payload(binary, header)

            _ ->
              decode_payload(binary)
          end

        __gridcodec_after_decode_result__(payload_result, header)
      end

      unquote(
        if check_var_presence? do
          quote do
            # Internal: decode a payload. The second argument is the writer's
            # header version, or 0 without a header: variable-length fields
            # that version includes must be present.
            defp decode_payload(binary), do: decode_payload(binary, 0)

            defp decode_payload(binary, unquote(wire_version_var())) when is_binary(binary) do
              unquote(struct_decoder_body)
            end
          end
        else
          quote do
            # Internal: decode payload only (no header)
            defp decode_payload(binary) when is_binary(binary) do
              unquote(struct_decoder_body)
            end
          end
        end
      )

      # Internal decoder that returns map (used for tests/introspection)
      @doc false
      def decode_map(binary) when is_binary(binary) do
        unquote(decoder_body)
      end

      unquote(
        if forward_compatible_fixed_append? do
          quote do
            @compile {:inline, decode_codec_header: 1}
            defp decode_codec_header(binary) do
              GridCodec.Header.decode_for_forward(
                binary,
                unquote(template_id),
                unquote(schema_id),
                unquote(version),
                @__current_block_length__
              )
            end
          end
        else
          quote do
            @compile {:inline, decode_codec_header: 1}
            defp decode_codec_header(binary) do
              GridCodec.Header.decode_for(
                binary,
                unquote(template_id),
                unquote(schema_id),
                unquote(version)
              )
            end
          end
        end
      )

      # Zero-copy field access macro
      unquote(getter_macro)

      # Type-aware field comparison macro
      unquote(compare_macro)

      # Pattern matching macro
      unquote(match_macro)

      # Field spec macro for GridCodec.get/2
      unquote(field_macro)
    end
  end

  # ============================================================================
  # From Block Helpers
  # ============================================================================

  # Parse and normalize from block declarations
  defp normalize_from_blocks(raw_from_blocks, target_fields) do
    Enum.map(raw_from_blocks, fn {sources, block} ->
      parse_from_block(sources, block, target_fields)
    end)
  end

  # Parse a single from block
  defp parse_from_block(sources, block, target_fields) do
    # Extract field mappings from the block
    mappings = parse_from_field_mappings(block)

    # Validate that all target fields are covered
    target_field_names = Enum.map(target_fields, fn {name, _, _, _} -> name end)
    mapped_field_names = Enum.map(mappings, &elem(&1, 0))

    # Check for unmapped fields
    unmapped = target_field_names -- mapped_field_names

    if unmapped != [] do
      raise "from block must define mappings for all target fields, missing: #{inspect(unmapped)}"
    end

    # Check for unknown fields
    unknown = mapped_field_names -- target_field_names

    if unknown != [] do
      raise "from block defines mappings for unknown fields: #{inspect(unknown)}"
    end

    %{
      sources: sources,
      mappings: mappings
    }
  end

  # Parse field mappings from the from block AST
  defp parse_from_field_mappings({:__block__, _, exprs}) do
    Enum.map(exprs, &parse_from_field_mapping/1)
  end

  defp parse_from_field_mappings(expr) do
    [parse_from_field_mapping(expr)]
  end

  # Parse individual field mapping
  defp parse_from_field_mapping({:field, _, [field_name, opts]}) when is_list(opts) do
    from_source = Keyword.get(opts, :from)
    transform = Keyword.get(opts, :transform)

    {field_name, from_source, transform}
  end

  defp parse_from_field_mapping({:field, _, [field_name]}) do
    {field_name, nil, nil}
  end

  # ============================================================================
  # Struct Field Generation
  # ============================================================================

  defp apply_field_defaults(fields, []), do: fields

  defp apply_field_defaults(fields, defaults) do
    Enum.map(fields, fn {name, type, opts} ->
      {name, type, Keyword.merge(defaults, opts)}
    end)
  end

  defp build_struct_fields(fields, groups, batches, virtuals) do
    struct_fields =
      Enum.map(fields, fn {name, _type, opts} ->
        presence = Keyword.get(opts, :presence, :optional)
        default = Keyword.get(opts, :default)
        const_value = Keyword.get(opts, :value)

        field_default =
          case presence do
            :constant -> const_value
            _ -> default
          end

        {name, field_default}
      end)

    group_fields = Enum.map(groups, fn {name, _, _} -> {name, []} end)
    batch_fields = Enum.map(batches, fn {name, _, _} -> {name, []} end)

    virtual_fields =
      Enum.map(virtuals, fn {name, opts} ->
        {name, Keyword.get(opts, :default)}
      end)

    enforce_keys =
      fields
      |> Enum.filter(fn {_name, _type, opts} ->
        Keyword.get(opts, :presence) == :required
      end)
      |> Enum.map(fn {name, _, _} -> name end)

    {struct_fields ++ group_fields ++ batch_fields ++ virtual_fields, enforce_keys}
  end

  defp validate_virtual_names!(virtuals, fields, groups, batches) do
    field_names = MapSet.new(fields, fn {name, _, _} -> name end)
    group_names = MapSet.new(groups, fn {name, _, _} -> name end)
    batch_names = MapSet.new(batches, fn {name, _, _} -> name end)
    wire_names = MapSet.union(field_names, MapSet.union(group_names, batch_names))

    Enum.each(virtuals, fn {name, _opts} ->
      if MapSet.member?(wire_names, name) do
        raise CompileError,
          description:
            "Virtual field :#{name} conflicts with an existing field, group, or batch of the same name."
      end
    end)

    virtual_names = Enum.map(virtuals, fn {name, _} -> name end)

    if length(virtual_names) != length(Enum.uniq(virtual_names)) do
      dupes = virtual_names -- Enum.uniq(virtual_names)

      raise CompileError,
        description: "Duplicate virtual field names: #{inspect(Enum.uniq(dupes))}"
    end
  end

  defp ensure_unique_type_name!(type_name, module, file, line) do
    collision =
      :code.all_loaded()
      |> Enum.map(fn {mod, _} -> mod end)
      |> Enum.find(fn mod ->
        mod != module and is_gridcodec_struct?(mod) and function_exported?(mod, :__type__, 0) and
          safe_type(mod) == type_name
      end)

    if collision do
      raise CompileError,
        file: file,
        line: line,
        description:
          "GridCodec type name collision: #{inspect(type_name)} is already used by " <>
            "#{inspect(collision)}. Use the :name option to assign a unique type name."
    end
  end

  defp is_gridcodec_struct?(module) do
    Code.ensure_loaded?(module) and
      function_exported?(module, :__gridcodec_struct__?, 0) and
      function_exported?(module, :__schema_id__, 0) and
      function_exported?(module, :__template_id__, 0)
  end

  defp safe_type(module) do
    module.__type__()
  rescue
    _ -> nil
  end

  defp build_struct_type_ast(resolved_fields, groups) do
    typed_fields =
      Enum.map(resolved_fields, fn {name, type_atom, module, opts} ->
        presence = Keyword.get(opts, :presence, :optional)
        const_value = Keyword.get(opts, :value)
        base = base_field_type_ast(type_atom, module)

        field_type_ast =
          case presence do
            :constant -> Macro.escape(const_value)
            :required -> base
            _ -> quote(do: unquote(base) | nil)
          end

        {name, field_type_ast}
      end)

    group_fields =
      Enum.map(groups, fn {name, _block, opts} ->
        cond do
          Keyword.get(opts, :is_batch, false) ->
            {name, quote(do: [struct()] | GridCodec.Batch.t())}

          scalar_type?(Keyword.get(opts, :of)) ->
            {name, quote(do: list())}

          Keyword.get(opts, :of) != nil ->
            module = Keyword.get(opts, :of)
            {name, quote(do: [%unquote(module){}] | GridCodec.Group.t())}

          true ->
            {name, quote(do: [map()] | GridCodec.Group.t())}
        end
      end)

    quote do
      %__MODULE__{unquote_splicing(typed_fields ++ group_fields)}
    end
  end

  defp build_struct_typedoc(resolved_fields, processed_groups) do
    field_lines =
      Enum.flat_map(resolved_fields, fn {name, type_atom, module, opts} ->
        case Keyword.get(opts, :doc) do
          doc when is_binary(doc) ->
            ["- `#{name}` (`#{typedoc_type_name(type_atom, module)}`) - #{doc}"]

          _ ->
            []
        end
      end)

    group_lines =
      processed_groups
      |> Enum.reject(fn {_name, _block, opts} -> Keyword.get(opts, :is_batch, false) end)
      |> Enum.flat_map(fn {name, _block, opts} ->
        direct_group_doc =
          case Keyword.get(opts, :doc) do
            doc when is_binary(doc) -> ["- `#{name}` - #{doc}"]
            _ -> []
          end

        nested_field_docs =
          case Keyword.get(opts, :__of_module__) do
            nil ->
              opts
              |> Keyword.get(:__resolved_fields__, [])
              |> Enum.flat_map(fn {fname, type_atom, module, fopts} ->
                case Keyword.get(fopts, :doc) do
                  doc when is_binary(doc) ->
                    [
                      "- `#{name}.#{fname}` (`#{typedoc_type_name(type_atom, module)}`) - #{doc}"
                    ]

                  _ ->
                    []
                end
              end)

            _module ->
              []
          end

        direct_group_doc ++ nested_field_docs
      end)

    sections =
      []
      |> maybe_append_typedoc_section("## Fields", field_lines)
      |> maybe_append_typedoc_section("## Groups", group_lines)

    case sections do
      [] ->
        "Struct representation for this codec module."

      _ ->
        Enum.join(["Struct representation for this codec module.", ""] ++ sections, "\n")
    end
  end

  defp base_field_type_ast(:u8, _module), do: quote(do: non_neg_integer())
  defp base_field_type_ast(:u16, _module), do: quote(do: non_neg_integer())
  defp base_field_type_ast(:u32, _module), do: quote(do: non_neg_integer())
  defp base_field_type_ast(:u64, _module), do: quote(do: non_neg_integer())
  defp base_field_type_ast(:i8, _module), do: quote(do: integer())
  defp base_field_type_ast(:i16, _module), do: quote(do: integer())
  defp base_field_type_ast(:i32, _module), do: quote(do: integer())
  defp base_field_type_ast(:i64, _module), do: quote(do: integer())
  defp base_field_type_ast(:f32, _module), do: quote(do: float())
  defp base_field_type_ast(:f64, _module), do: quote(do: float())
  defp base_field_type_ast(:uuid, _module), do: quote(do: <<_::128>>)
  defp base_field_type_ast(:uuid_string, _module), do: quote(do: String.t())
  defp base_field_type_ast(:bool, _module), do: quote(do: boolean())
  defp base_field_type_ast(:string, _module), do: quote(do: String.t())
  defp base_field_type_ast(:string8, _module), do: quote(do: String.t())
  defp base_field_type_ast(:string16, _module), do: quote(do: String.t())
  defp base_field_type_ast(:string32, _module), do: quote(do: String.t())

  defp base_field_type_ast(type_atom, _module) when type_atom in [:timestamp_us, :timestamp_ns] do
    quote(do: integer() | DateTime.t())
  end

  defp base_field_type_ast(type_atom, _module) when type_atom in [:datetime_us, :datetime_ns] do
    quote(do: DateTime.t())
  end

  defp base_field_type_ast(:decimal, _module) do
    quote(do: Decimal.t() | {integer(), integer()} | integer() | float())
  end

  defp base_field_type_ast(type_atom, module) when is_atom(type_atom) and is_atom(module) do
    if module_has_type?(module, :t, 0) do
      quote(do: unquote(module).t())
    else
      quote(do: term())
    end
  end

  defp module_has_type?(module, type_name, arity) do
    case Code.ensure_compiled(module) do
      {:module, _} ->
        case Code.Typespec.fetch_types(module) do
          {:ok, types} ->
            Enum.any?(types, fn
              {:type, {^type_name, _ast, args}} -> length(args) == arity
              {_, {^type_name, _ast, args}} -> length(args) == arity
              _ -> false
            end)

          :error ->
            false
        end

      _ ->
        false
    end
  end

  defp typedoc_type_name(type_atom, module)
       when is_atom(type_atom) and is_atom(module) and module != nil do
    inspect(module)
  end

  defp typedoc_type_name(type_atom, _module) when is_atom(type_atom),
    do: Atom.to_string(type_atom)

  defp maybe_append_typedoc_section(sections, _heading, []), do: sections

  defp maybe_append_typedoc_section([], heading, lines), do: [heading, ""] ++ lines

  defp maybe_append_typedoc_section(sections, heading, lines),
    do: sections ++ ["", heading, ""] ++ lines

  defp build_layout_typedoc(fixed_fields, var_fields, groups, _field_offsets, block_length) do
    pattern_snippet = build_payload_pattern_snippet(fixed_fields, var_fields, groups)
    variable_note = variable_note(var_fields, groups)

    """
    Binary payload layout (header: false).

    Fixed block: #{block_length} bytes.
    #{variable_note}

    Pattern sketch:

    ```elixir
    #{pattern_snippet}
    ```
    """
  end

  defp build_framed_layout_typedoc(
         fixed_fields,
         var_fields,
         groups,
         field_offsets,
         block_length,
         framed_bits
       ) do
    payload_doc =
      build_layout_typedoc(fixed_fields, var_fields, groups, field_offsets, block_length)

    framed_pattern = build_framed_pattern_snippet(fixed_fields, var_fields, groups)

    """
    Framed binary layout (includes 8-byte GridCodec header).

    Header (8 bytes): `block_length:u16, template_id:u16, schema_id:u16, version:u16`.
    Total minimum size: #{div(framed_bits, 8)} bytes.

    Pattern sketch:

    ```elixir
    #{framed_pattern}
    ```

    #{payload_doc}
    """
  end

  defp build_payload_pattern_snippet(fixed_fields, var_fields, groups) do
    fixed_segments =
      Enum.map(fixed_fields, fn {name, type, module, _opts} ->
        segment = pattern_segment_for_type(type, module)
        "#{name}::#{segment}"
      end)

    tail_segments =
      []
      |> maybe_add_group_tail(groups)
      |> maybe_add_var_tail(var_fields)

    segments = fixed_segments ++ tail_segments

    case segments do
      [] ->
        "<<>>"

      list ->
        lines = wrap_segments(list, 88)

        "<<" <>
          "\n" <>
          Enum.map_join(lines, "\n", fn line -> "  #{line}" end) <>
          "\n>>"
    end
  end

  defp build_framed_pattern_snippet(fixed_fields, var_fields, groups) do
    payload = build_payload_pattern_snippet(fixed_fields, var_fields, groups)

    header =
      "<<" <>
        "\n" <>
        "  block_length::little-unsigned-16,\n" <>
        "  template_id::little-unsigned-16,\n" <>
        "  schema_id::little-unsigned-16,\n" <>
        "  version::little-unsigned-16,"

    case payload do
      "<<>>" ->
        header <> "\n>>"

      _ ->
        payload_body =
          payload
          |> String.replace_prefix("<<\n", "")
          |> String.replace_suffix("\n>>", "")
          |> String.split("\n")
          |> Enum.map_join("\n", fn line -> "  #{line}" end)

        header <> "\n" <> payload_body <> "\n>>"
    end
  end

  defp maybe_add_var_tail(segments, []), do: segments
  defp maybe_add_var_tail(segments, _var_fields), do: segments ++ ["var_data::binary"]

  defp maybe_add_group_tail(segments, []), do: segments
  defp maybe_add_group_tail(segments, _groups), do: segments ++ ["groups::binary"]

  defp wrap_segments(segments, max_width) do
    Enum.reduce(segments, [], fn segment, acc ->
      case acc do
        [] ->
          [segment]

        [last | rest] ->
          candidate = last <> ", " <> segment

          if String.length(candidate) <= max_width do
            [candidate | rest]
          else
            [segment, last | rest]
          end
      end
    end)
    |> Enum.reverse()
  end

  defp pattern_segment_for_type(:u8, _module), do: "unsigned-8"
  defp pattern_segment_for_type(:i8, _module), do: "signed-8"
  defp pattern_segment_for_type(:u16, _module), do: "unsigned-little-16"
  defp pattern_segment_for_type(:i16, _module), do: "signed-little-16"
  defp pattern_segment_for_type(:u32, _module), do: "unsigned-little-32"
  defp pattern_segment_for_type(:i32, _module), do: "signed-little-32"
  defp pattern_segment_for_type(:u64, _module), do: "unsigned-little-64"
  defp pattern_segment_for_type(:i64, _module), do: "signed-little-64"
  defp pattern_segment_for_type(:f32, _module), do: "float-little-32"
  defp pattern_segment_for_type(:f64, _module), do: "float-little-64"
  defp pattern_segment_for_type(:bool, _module), do: "unsigned-8"
  defp pattern_segment_for_type(:uuid, _module), do: "binary-size(16)"
  defp pattern_segment_for_type(:uuid_string, _module), do: "binary-size(16)"
  defp pattern_segment_for_type(:decimal, _module), do: "binary-size(9)"
  defp pattern_segment_for_type(:timestamp_us, _module), do: "signed-little-64"
  defp pattern_segment_for_type(:timestamp_ns, _module), do: "signed-little-64"
  defp pattern_segment_for_type(:datetime_us, _module), do: "signed-little-64"
  defp pattern_segment_for_type(:datetime_ns, _module), do: "signed-little-64"
  defp pattern_segment_for_type(_type, module), do: "binary-size(#{module.size()})"

  defp variable_note([], []), do: "No variable section (fixed-size payload only)."

  defp variable_note(var_fields, groups) do
    parts = []
    parts = if groups != [], do: parts ++ ["contains group section"], else: parts
    parts = if var_fields != [], do: parts ++ ["contains var-data section"], else: parts
    "Variable section: " <> Enum.join(parts, " and ") <> "."
  end

  # ============================================================================
  # Type Resolution (from GridCodec.Compiler)
  # ============================================================================

  defp resolve_types(fields) do
    Enum.map(fields, fn {name, type_spec, opts} ->
      {type_atom, type_opts} = normalize_type_spec(type_spec)

      case GridCodec.Type.lookup(type_atom) do
        {:ok, module} ->
          merged_opts =
            if type_opts == [] do
              opts
            else
              Keyword.put(opts, :__type_opts__, type_opts)
            end

          merged_opts = maybe_resolve_wire_format(name, module, merged_opts)
          {name, type_atom, module, merged_opts}

        {:error, :unknown_type} ->
          raise CompileError,
            description: "Unknown type #{inspect(type_atom)} for field #{inspect(name)}"
      end
    end)
  end

  defp normalize_type_spec({type_atom, type_opts}) when is_atom(type_atom) and is_list(type_opts),
    do: {type_atom, type_opts}

  defp normalize_type_spec(type_atom) when is_atom(type_atom),
    do: {type_atom, []}

  defp maybe_resolve_wire_format(field_name, domain_module, opts) do
    wire_format = Keyword.get(opts, :wire_format)
    type_opts = Keyword.get(opts, :__type_opts__, [])

    wire_format = wire_format || infer_wire_format(domain_module, type_opts)

    if wire_format do
      case GridCodec.Type.lookup(wire_format) do
        {:ok, wire_module} ->
          validate_wire_format!(field_name, domain_module, wire_module, type_opts)

          opts
          |> Keyword.put(:__wire_module__, wire_module)
          |> Keyword.put(:__wire_type__, wire_format)

        {:error, :unknown_type} ->
          raise CompileError,
            description:
              "Unknown wire_format: #{inspect(wire_format)} for field #{inspect(field_name)}"
      end
    else
      opts
    end
  end

  @decimal_modules [GridCodec.Types.Decimal, GridCodec.Types.PositiveDecimal]

  defp infer_wire_format(domain_module, type_opts) do
    if domain_module in @decimal_modules and Keyword.has_key?(type_opts, :scale) do
      if domain_module == GridCodec.Types.PositiveDecimal, do: :u64, else: :i64
    else
      nil
    end
  end

  defp validate_wire_format!(field_name, domain_module, wire_module, _type_opts) do
    if wire_module.size() == :variable do
      raise CompileError,
        description:
          "wire_format: #{inspect(wire_module)} is variable-length, " <>
            "cannot be used as wire format for field #{inspect(field_name)}"
    end

    Code.ensure_loaded!(domain_module)

    unless function_exported?(domain_module, :encode_to_wire_ast, 2) do
      raise CompileError,
        description:
          "Type #{inspect(domain_module)} does not implement encode_to_wire_ast/2, " <>
            "required for wire_format: on field #{inspect(field_name)}"
    end

    unless function_exported?(domain_module, :decode_as_ast, 2) do
      raise CompileError,
        description:
          "Type #{inspect(domain_module)} does not implement decode_as_ast/2, " <>
            "required for wire_format: on field #{inspect(field_name)}"
    end
  end

  defp partition_fields(resolved_fields) do
    Enum.split_with(resolved_fields, fn field ->
      effective_size(field) != :variable
    end)
  end

  # ============================================================================
  # Wire-format-aware helpers
  # ============================================================================

  defp effective_module({_name, _type, module, opts}) do
    Keyword.get(opts, :__wire_module__, module)
  end

  defp effective_size({_name, _type, module, opts}) do
    Keyword.get(opts, :__wire_module__, module).size()
  end

  defp field_encode_ast({name, _type, module, opts}, endian, data_var) do
    wire_module = Keyword.get(opts, :__wire_module__)

    if wire_module do
      generate_wire_format_encode_ast(name, module, wire_module, opts, endian, data_var)
    else
      presence = Keyword.get(opts, :presence, :optional)
      const_value = Keyword.get(opts, :value)
      null_value = module.null_value()

      case presence do
        :constant ->
          module.encode_ast(
            name,
            const_value,
            endian,
            quote(do: %{unquote(name) => unquote(const_value)})
          )

        _ ->
          module.encode_ast(name, null_value, endian, data_var)
      end
    end
  end

  defp generate_wire_format_encode_ast(
         field_name,
         domain_module,
         wire_module,
         opts,
         endian,
         data_var
       ) do
    type_opts = Keyword.get(opts, :__type_opts__, [])
    wire_null = wire_module.null_value()
    domain_val_var = Macro.var(:__wf_val__, __MODULE__)
    conversion_ast = domain_module.encode_to_wire_ast(domain_val_var, type_opts)

    wire_spec = wire_binary_spec(wire_module, endian)

    if wire_null == :nan do
      # The BEAM cannot build a NaN float segment, so a float wire field writes
      # its null sentinel as raw bytes.
      size = wire_module.size()
      null_bytes = encode_null_to_binary(:nan, size, endian)

      quote do
        case :maps.get(unquote(field_name), unquote(data_var), nil) do
          nil -> unquote(null_bytes)
          unquote(domain_val_var) -> <<unquote(conversion_ast)::unquote(wire_spec)>>
        end :: binary - size(unquote(size))
      end
    else
      value_ast =
        quote do
          case :maps.get(unquote(field_name), unquote(data_var), nil) do
            nil -> unquote(wire_null)
            unquote(domain_val_var) -> unquote(conversion_ast)
          end
        end

      quote do
        unquote(value_ast) :: unquote(wire_spec)
      end
    end
  end

  @wire_specs %{
    GridCodec.Types.I8 => {8, :signed, nil},
    GridCodec.Types.I16 => {16, :signed, true},
    GridCodec.Types.I32 => {32, :signed, true},
    GridCodec.Types.I64 => {64, :signed, true},
    GridCodec.Types.U8 => {8, :unsigned, nil},
    GridCodec.Types.U16 => {16, :unsigned, true},
    GridCodec.Types.U32 => {32, :unsigned, true},
    GridCodec.Types.U64 => {64, :unsigned, true},
    GridCodec.Types.F32 => {32, :float, true},
    GridCodec.Types.F64 => {64, :float, true}
  }

  defp wire_binary_spec(wire_module, endian) do
    meta = [context: Elixir, imports: [{1, Kernel}, {2, Kernel}]]

    case Map.get(@wire_specs, wire_module) do
      {bits, sign, needs_endian} ->
        sign_ast = {sign, [], Elixir}

        if needs_endian do
          endian_ast = {endian, [], Elixir}
          {:-, meta, [{:-, meta, [sign_ast, endian_ast]}, bits]}
        else
          {:-, meta, [sign_ast, bits]}
        end

      nil ->
        raise CompileError,
          description:
            "wire_format: #{inspect(wire_module)} is not a supported wire type. " <>
              "Supported: :i8, :i16, :i32, :i64, :u8, :u16, :u32, :u64, :f32, :f64"
    end
  end

  # ============================================================================
  # Offset Calculation
  # ============================================================================

  defp calculate_offsets(fixed_fields, align_fields) do
    {offsets, total} =
      Enum.reduce(fixed_fields, {%{}, 0}, fn {_name, _type, _module, _opts} = field,
                                             {acc, offset} ->
        eff_mod = effective_module(field)

        aligned_offset =
          if align_fields do
            GridCodec.Type.align(offset, eff_mod.alignment())
          else
            offset
          end

        size = eff_mod.size()
        {Map.put(acc, elem(field, 0), aligned_offset), aligned_offset + size}
      end)

    {offsets, total}
  end

  # ============================================================================
  # Schema Evolution Support
  # ============================================================================

  defp validate_since_ordering(fixed_fields) do
    since_values =
      Enum.map(fixed_fields, fn {_name, _type, _module, opts} ->
        Keyword.get(opts, :since, 1)
      end)

    unless since_values == Enum.sort(since_values) do
      labels =
        Enum.map(fixed_fields, fn {name, _type, _module, opts} ->
          "#{name} (since: #{Keyword.get(opts, :since, 1)})"
        end)

      raise CompileError,
        description:
          "Fields with :since must be declared after all earlier-version fields " <>
            "in the fixed block. Fixed field order: #{Enum.join(labels, ", ")}"
    end
  end

  defp build_field_versions(fields) do
    fields
    |> Enum.filter(fn {_, _, opts} -> Keyword.has_key?(opts, :since) end)
    |> Enum.map(fn {name, _, opts} -> {name, Keyword.get(opts, :since)} end)
    |> Map.new()
  end

  # Enforce append-only `:since` ordering inside an inline group entry, mirroring
  # `validate_since_ordering/1` for the top-level fixed block. Entry version
  # padding is a trailing append, so newer fields must come after older ones.
  defp validate_group_since_ordering!(group_name, resolved_fields) do
    since_values =
      Enum.map(resolved_fields, fn {_name, _type, _module, opts} ->
        Keyword.get(opts, :since, 1)
      end)

    unless since_values == Enum.sort(since_values) do
      labels =
        Enum.map(resolved_fields, fn {name, _type, _module, opts} ->
          "#{name} (since: #{Keyword.get(opts, :since, 1)})"
        end)

      raise CompileError,
        description:
          "Fields with :since in group :#{group_name} must be declared after all " <>
            "earlier-version fields so historical entries pad correctly. " <>
            "Group field order: #{Enum.join(labels, ", ")}"
    end
  end

  # Build the null-sentinel block for an inline group entry. Group entries are
  # fixed-size only with no alignment, so offsets are a simple cumulative sum of
  # each field's effective (wire) size.
  defp compute_group_null_block(resolved_fields, block_length, endian) do
    {field_offsets, _} =
      Enum.reduce(resolved_fields, {%{}, 0}, fn {name, _t, _m, _o} = field, {acc, offset} ->
        {Map.put(acc, name, offset), offset + effective_size(field)}
      end)

    compute_null_fixed_block(resolved_fields, field_offsets, block_length, endian)
  end

  defp compute_null_fixed_block(fixed_fields, field_offsets, block_length, endian) do
    if block_length == 0 do
      <<>>
    else
      base = :binary.copy(<<0>>, block_length)

      Enum.reduce(fixed_fields, base, fn {name, _type, _module, _opts} = field, acc ->
        offset = Map.get(field_offsets, name)
        null_bytes = null_binary_for_type(effective_module(field), endian)
        size = byte_size(null_bytes)

        <<prefix::binary-size(^offset), _::binary-size(^size), suffix::binary>> = acc
        <<prefix::binary, null_bytes::binary, suffix::binary>>
      end)
    end
  end

  defp null_binary_for_type(module, endian) do
    if function_exported?(module, :encode_value, 1) do
      module.encode_value(nil)
    else
      null_val = module.null_value()
      size = module.size()
      encode_null_to_binary(null_val, size, endian)
    end
  end

  defp encode_null_to_binary(:nan, 4, :little), do: <<0x00, 0x00, 0xC0, 0x7F>>
  defp encode_null_to_binary(:nan, 4, :big), do: <<0x7F, 0xC0, 0x00, 0x00>>

  defp encode_null_to_binary(:nan, 8, :little),
    do: <<0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xF8, 0x7F>>

  defp encode_null_to_binary(:nan, 8, :big),
    do: <<0x7F, 0xF8, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00>>

  defp encode_null_to_binary(nil, size, _endian), do: <<0::size(size * 8)>>
  defp encode_null_to_binary(val, _size, _endian) when is_binary(val), do: val

  defp encode_null_to_binary(val, size, endian) when is_integer(val) do
    bits = size * 8

    case endian do
      :little -> <<val::integer-little-size(bits)>>
      :big -> <<val::integer-big-size(bits)>>
    end
  end

  # ============================================================================
  # ============================================================================
  # Auto-Generated Batch Codecs
  # ============================================================================

  defp process_batches(batches) do
    Enum.map_reduce(batches, [], fn {name, any_of_modules, opts}, acc_fns ->
      strategy = Keyword.get(opts, :strategy, :padded_union)

      type_specs =
        any_of_modules
        |> Enum.with_index()
        |> Enum.map(fn {mod, tag} ->
          bl = mod.block_length()
          {tag, mod, bl}
        end)

      case strategy do
        :padded_union -> process_batch_padded_union(name, type_specs, opts, acc_fns)
        :typed_frames -> process_batch_typed_frames(name, type_specs, opts, acc_fns)
      end
    end)
  end

  # -- Padded Union strategy (default) -----------------------------------------

  defp process_batch_padded_union(name, type_specs, opts, acc_fns) do
    max_bl =
      type_specs
      |> Enum.map(fn {_, _, bl} -> bl end)
      |> Enum.max(fn -> 0 end)

    seq_size = 4
    tag_size = 1
    envelope_size = seq_size + tag_size + max_bl

    entry_encoder_fn = generate_pu_entry_encoder(name, type_specs, max_bl)
    batch_encoder_fn = generate_pu_group_encoder(name, envelope_size)
    entry_decoder_fn = generate_pu_entry_decoder(name, type_specs, max_bl)
    batch_decoder_fn = generate_pu_group_decoder(name, type_specs, max_bl)

    encoder_fn_name = :"__encode_#{name}_entry__"
    decoder_fn_name = :"__decode_#{name}_entry__"
    batch_encoder_fn_name = :"__encode_#{name}_group__"
    batch_decoder_fn_name = :"__decode_all_#{name}__"

    encoder_capture = {:&, [], [{:/, [], [{encoder_fn_name, [], Elixir}, 2]}]}
    decoder_capture = {:&, [], [{:/, [], [{decoder_fn_name, [], Elixir}, 1]}]}
    batch_decoder_capture = {:&, [], [{:/, [], [{batch_decoder_fn_name, [], Elixir}, 2]}]}

    group_opts =
      opts
      |> Keyword.put(:entry_encoder, encoder_capture)
      |> Keyword.put(:entry_decoder, decoder_capture)
      |> Keyword.put(:batch_encoder, batch_encoder_fn_name)
      |> Keyword.put(:batch_decoder, batch_decoder_capture)
      |> Keyword.put(:block_length, envelope_size)
      |> Keyword.put(:is_batch, true)
      |> Keyword.put(:batch_strategy, :padded_union)
      |> Keyword.put(:batch_type_specs, type_specs)

    group_tuple = {name, nil, group_opts}
    fns = [entry_encoder_fn, batch_encoder_fn, entry_decoder_fn, batch_decoder_fn]
    {group_tuple, acc_fns ++ fns}
  end

  defp generate_pu_entry_encoder(batch_name, type_specs, max_bl) do
    fn_name = :"__encode_#{batch_name}_entry__"
    entry_var = Macro.var(:entry, __MODULE__)
    seq_var = Macro.var(:seq, __MODULE__)

    clauses =
      Enum.map(type_specs, fn {tag, mod, bl} ->
        padding_bits = (max_bl - bl) * 8

        body =
          quote do
            {:ok, payload} = unquote(mod).encode(unquote(entry_var), header: false)

            <<unquote(seq_var)::little-32, unquote(tag)::8, payload::binary,
              0::size(unquote(padding_bits))>>
          end

        {:->, [], [[mod], body]}
      end)

    case_ast = {:case, [], [quote(do: unquote(entry_var).__struct__), [do: clauses]]}

    quote do
      defp unquote(fn_name)({unquote(entry_var), unquote(seq_var)})
           when is_map(unquote(entry_var)) do
        unquote(case_ast)
      end
    end
  end

  defp generate_pu_group_encoder(batch_name, envelope_size) do
    group_fn = :"__encode_#{batch_name}_group__"
    loop_fn = :"__encode_#{batch_name}_list__"
    entry_fn = :"__encode_#{batch_name}_entry__"

    quote do
      defp unquote(group_fn)([]) do
        <<0::little-16, 0::little-16>>
      end

      defp unquote(group_fn)(entries) when is_list(entries) do
        count = length(entries)
        iodata = unquote(loop_fn)(entries, 0)

        :erlang.iolist_to_binary([
          <<unquote(envelope_size)::little-16, count::little-16>> | iodata
        ])
      end

      defp unquote(loop_fn)([], _seq), do: []

      defp unquote(loop_fn)([entry | rest], seq) do
        [unquote(entry_fn)({entry, seq}) | unquote(loop_fn)(rest, seq + 1)]
      end
    end
  end

  defp generate_pu_entry_decoder(batch_name, type_specs, max_bl) do
    fn_name = :"__decode_#{batch_name}_entry__"
    seq_var = Macro.var(:seq, __MODULE__)
    pp_var = Macro.var(:payload_and_padding, __MODULE__)

    clauses =
      Enum.map(type_specs, fn {tag, mod, bl} ->
        body =
          quote do
            payload = binary_part(unquote(pp_var), 0, unquote(bl))
            {:ok, decoded} = unquote(mod).decode(payload, header: false)
            {:ok, {unquote(seq_var), unquote(tag), decoded}}
          end

        {:->, [], [[tag], body]}
      end)

    case_ast = {:case, [], [Macro.var(:tag, __MODULE__), [do: clauses]]}

    quote do
      defp unquote(fn_name)(
             <<unquote(seq_var)::little-32, tag::8,
               unquote(pp_var)::binary-size(unquote(max_bl))>>
           ) do
        unquote(case_ast)
      end
    end
  end

  defp generate_pu_group_decoder(batch_name, type_specs, max_bl) do
    fn_name = :"__decode_all_#{batch_name}__"
    seq_var = Macro.var(:seq, __MODULE__)
    pp_var = Macro.var(:payload_and_padding, __MODULE__)

    clauses =
      Enum.map(type_specs, fn {tag, mod, bl} ->
        body =
          quote do
            payload = binary_part(unquote(pp_var), 0, unquote(bl))
            {:ok, decoded} = unquote(mod).decode(payload, header: false)
            {unquote(seq_var), unquote(tag), decoded}
          end

        {:->, [], [[tag], body]}
      end)

    case_ast = {:case, [], [Macro.var(:tag, __MODULE__), [do: clauses]]}

    quote do
      defp unquote(fn_name)(<<>>, acc), do: :lists.reverse(acc)

      defp unquote(fn_name)(
             <<unquote(seq_var)::little-32, tag::8, unquote(pp_var)::binary-size(unquote(max_bl)),
               rest::binary>>,
             acc
           ) do
        entry = unquote(case_ast)
        unquote(fn_name)(rest, [entry | acc])
      end
    end
  end

  # -- Typed Frames strategy ---------------------------------------------------

  defp process_batch_typed_frames(name, type_specs, opts, acc_fns) do
    entry_encoder_fn = generate_tf_entry_encoder(name, type_specs)
    batch_encoder_fn = generate_tf_group_encoder(name)

    batch_encoder_fn_name = :"__encode_#{name}_group__"

    group_opts =
      opts
      |> Keyword.put(:batch_encoder, batch_encoder_fn_name)
      |> Keyword.put(:is_batch, true)
      |> Keyword.put(:batch_strategy, :typed_frames)
      |> Keyword.put(:batch_type_specs, type_specs)

    group_tuple = {name, nil, group_opts}
    fns = [entry_encoder_fn, batch_encoder_fn]
    {group_tuple, acc_fns ++ fns}
  end

  defp generate_tf_entry_encoder(batch_name, type_specs) do
    fn_name = :"__encode_#{batch_name}_entry__"
    entry_var = Macro.var(:entry, __MODULE__)
    seq_var = Macro.var(:seq, __MODULE__)

    clauses =
      Enum.map(type_specs, fn {tag, mod, _bl} ->
        body =
          quote do
            require Wire
            {:ok, payload} = unquote(mod).encode(unquote(entry_var), header: false)
            Wire.frame(unquote(seq_var), unquote(tag), payload)
          end

        {:->, [], [[mod], body]}
      end)

    case_ast = {:case, [], [quote(do: unquote(entry_var).__struct__), [do: clauses]]}

    quote do
      defp unquote(fn_name)({unquote(entry_var), unquote(seq_var)})
           when is_map(unquote(entry_var)) do
        unquote(case_ast)
      end
    end
  end

  defp generate_tf_group_encoder(batch_name) do
    group_fn = :"__encode_#{batch_name}_group__"
    loop_fn = :"__encode_#{batch_name}_list__"
    entry_fn = :"__encode_#{batch_name}_entry__"

    quote do
      defp unquote(group_fn)([]) do
        <<4::little-32, 0::little-32>>
      end

      defp unquote(group_fn)(entries) when is_list(entries) do
        require Wire
        count = length(entries)
        frames_iodata = unquote(loop_fn)(entries, 0)
        Wire.batch(count, frames_iodata)
      end

      defp unquote(loop_fn)([], _seq), do: []

      defp unquote(loop_fn)([entry | rest], seq) do
        [unquote(entry_fn)({entry, seq}) | unquote(loop_fn)(rest, seq + 1)]
      end
    end
  end

  # ============================================================================
  # Auto-Generated Group Entry Codecs
  # ============================================================================

  defp process_groups(groups, endian) do
    Enum.map_reduce(groups, [], fn {name, block, opts}, acc_fns ->
      of_value = Keyword.get(opts, :of)

      has_explicit_codecs =
        Keyword.has_key?(opts, :entry_encoder) or Keyword.has_key?(opts, :entry_decoder)

      group_fields = parse_group_fields(block)

      framing = Keyword.get(opts, :framing)

      is_scalar = of_value != nil and scalar_type?(of_value)

      cond do
        is_scalar ->
          if has_explicit_codecs do
            raise CompileError,
              description:
                "Group :#{name} cannot use `of:` with a scalar type together with explicit entry codecs."
          end

          if group_fields != [] do
            raise CompileError,
              description:
                "Group :#{name} cannot use `of:` with a scalar type together with inline field declarations."
          end

          process_scalar_group(name, of_value, opts, acc_fns, endian)

        of_value != nil and framing == :length_prefixed ->
          if has_explicit_codecs do
            raise CompileError,
              description: "Group :#{name} cannot use `of:` together with explicit entry codecs."
          end

          if group_fields != [] do
            raise CompileError,
              description:
                "Group :#{name} cannot use `of:` together with inline field declarations."
          end

          resolved = resolve_typed_group_framed!(name, of_value)
          encoder_fn = generate_typed_group_entry_encoder(name, of_value)
          decoder_fn = generate_typed_group_entry_decoder(name, of_value)
          batch_encoder_fn = generate_framed_group_batch_encoder(name)

          encoder_fn_name = :"__encode_#{name}_entry__"
          decoder_fn_name = :"__decode_#{name}_entry__"
          batch_encoder_fn_name = :"__encode_#{name}_group__"

          encoder_capture = {:&, [], [{:/, [], [{encoder_fn_name, [], Elixir}, 1]}]}
          decoder_capture = {:&, [], [{:/, [], [{decoder_fn_name, [], Elixir}, 1]}]}

          updated_opts =
            opts
            |> Keyword.put(:entry_encoder, encoder_capture)
            |> Keyword.put(:entry_decoder, decoder_capture)
            |> Keyword.put(:batch_encoder, batch_encoder_fn_name)
            |> Keyword.put(:__resolved_fields__, resolved)
            |> Keyword.put(:__of_module__, of_value)

          {{name, block, updated_opts}, acc_fns ++ [encoder_fn, decoder_fn, batch_encoder_fn]}

        of_value != nil ->
          if has_explicit_codecs do
            raise CompileError,
              description: "Group :#{name} cannot use `of:` together with explicit entry codecs."
          end

          if group_fields != [] do
            raise CompileError,
              description:
                "Group :#{name} cannot use `of:` together with inline field declarations."
          end

          {resolved, block_length} = resolve_typed_group!(name, of_value)
          encoder_fn = generate_typed_group_entry_encoder(name, of_value)
          decoder_fn = generate_typed_group_entry_decoder(name, of_value)
          batch_encoder_fn = generate_direct_group_batch_encoder(name, block_length)
          batch_decoder_fn = generate_typed_group_batch_decoder(name, of_value)

          encoder_fn_name = :"__encode_#{name}_entry__"
          decoder_fn_name = :"__decode_#{name}_entry__"
          batch_encoder_fn_name = :"__encode_#{name}_group__"
          batch_decoder_fn_name = :"__decode_all_#{name}__"

          encoder_capture = {:&, [], [{:/, [], [{encoder_fn_name, [], Elixir}, 1]}]}
          decoder_capture = {:&, [], [{:/, [], [{decoder_fn_name, [], Elixir}, 1]}]}
          batch_decoder_capture = {:&, [], [{:/, [], [{batch_decoder_fn_name, [], Elixir}, 2]}]}

          updated_opts =
            opts
            |> Keyword.put(:entry_encoder, encoder_capture)
            |> Keyword.put(:entry_decoder, decoder_capture)
            |> Keyword.put(:batch_encoder, batch_encoder_fn_name)
            |> Keyword.put(:batch_decoder, batch_decoder_capture)
            |> Keyword.put(:block_length, block_length)
            |> Keyword.put(:__resolved_fields__, resolved)
            |> Keyword.put(:__of_module__, of_value)

          {{name, block, updated_opts},
           acc_fns ++ [encoder_fn, decoder_fn, batch_encoder_fn, batch_decoder_fn]}

        has_explicit_codecs or group_fields == [] ->
          {{name, block, opts}, acc_fns}

        true ->
          resolved = resolve_types(group_fields)

          var_fields =
            Enum.filter(resolved, fn {_n, _t, _mod, _o} = f -> effective_size(f) == :variable end)

          if var_fields != [] do
            names = Enum.map(var_fields, fn {n, _, _, _} -> n end)

            raise CompileError,
              description:
                "Group :#{name} contains variable-length fields #{inspect(names)}. " <>
                  "Group entries must have only fixed-size fields."
          end

          validate_group_since_ordering!(name, resolved)

          encoder_fn = generate_auto_entry_encoder(name, resolved, endian)
          decoder_fn = generate_auto_entry_decoder(name, resolved, endian)
          batch_decoder_fn = generate_auto_batch_decoder(name, resolved, endian)

          encoder_fn_name = :"__encode_#{name}_entry__"
          decoder_fn_name = :"__decode_#{name}_entry__"
          batch_encoder_fn_name = :"__encode_#{name}_group__"
          batch_decoder_fn_name = :"__decode_all_#{name}__"

          encoder_capture = {:&, [], [{:/, [], [{encoder_fn_name, [], Elixir}, 1]}]}
          decoder_capture = {:&, [], [{:/, [], [{decoder_fn_name, [], Elixir}, 1]}]}
          batch_decoder_capture = {:&, [], [{:/, [], [{batch_decoder_fn_name, [], Elixir}, 2]}]}

          block_length =
            Enum.reduce(resolved, 0, fn f, acc -> acc + effective_size(f) end)

          batch_encoder_fn = generate_direct_group_batch_encoder(name, block_length)
          null_block = compute_group_null_block(resolved, block_length, endian)

          updated_opts =
            opts
            |> Keyword.put(:entry_encoder, encoder_capture)
            |> Keyword.put(:entry_decoder, decoder_capture)
            |> Keyword.put(:batch_encoder, batch_encoder_fn_name)
            |> Keyword.put(:batch_decoder, batch_decoder_capture)
            |> Keyword.put(:block_length, block_length)
            |> Keyword.put(:__resolved_fields__, resolved)
            |> Keyword.put(:__null_block__, null_block)

          {{name, block, updated_opts},
           acc_fns ++ [encoder_fn, decoder_fn, batch_encoder_fn, batch_decoder_fn]}
      end
    end)
  end

  defp resolve_typed_group!(group_name, module) do
    Code.ensure_compiled!(module)

    unless function_exported?(module, :__schema__, 0) and
             function_exported?(module, :block_length, 0) do
      raise CompileError,
        description:
          "Group :#{group_name} uses #{inspect(module)} with `of:`, but the module does not expose GridCodec struct metadata."
    end

    schema = module.__schema__()

    cond do
      Map.get(schema, :groups, []) != [] ->
        raise CompileError,
          description:
            "Group :#{group_name} uses #{inspect(module)} with `of:`, but the module contains nested groups."

      Map.get(schema, :batches, []) != [] ->
        raise CompileError,
          description:
            "Group :#{group_name} uses #{inspect(module)} with `of:`, but the module contains nested batches."

      Map.get(schema, :var_fields, []) != [] ->
        raise CompileError,
          description:
            "Group :#{group_name} uses #{inspect(module)} with `of:`, but the module contains variable-length fields #{inspect(schema.var_fields)}."

      true ->
        resolved = resolve_types(Map.get(schema, :fields, []))
        {resolved, module.block_length()}
    end
  end

  defp resolve_typed_group_framed!(group_name, module) do
    Code.ensure_compiled!(module)

    unless function_exported?(module, :__schema__, 0) do
      raise CompileError,
        description:
          "Group :#{group_name} uses #{inspect(module)} with `of:`, but the module does not expose GridCodec struct metadata."
    end

    schema = module.__schema__()

    cond do
      Map.get(schema, :groups, []) != [] ->
        raise CompileError,
          description:
            "Group :#{group_name} uses #{inspect(module)} with `of:`, but the module contains nested groups."

      Map.get(schema, :batches, []) != [] ->
        raise CompileError,
          description:
            "Group :#{group_name} uses #{inspect(module)} with `of:`, but the module contains nested batches."

      true ->
        resolve_types(Map.get(schema, :fields, []))
    end
  end

  defp scalar_type?(value) do
    {type_atom, _} = normalize_type_spec(value)
    match?({:ok, _}, GridCodec.Type.lookup(type_atom))
  rescue
    _ -> false
  end

  defp process_scalar_group(name, scalar_type, opts, acc_fns, endian) do
    {type_atom, _type_opts} = normalize_type_spec(scalar_type)

    type_module =
      case GridCodec.Type.lookup(type_atom) do
        {:ok, mod} ->
          mod

        {:error, :unknown_type} ->
          raise CompileError,
            description: "Unknown scalar type #{inspect(type_atom)} for group :#{name}"
      end

    is_variable = type_module.size() == :variable

    encoder_fn = generate_scalar_entry_encoder(name, type_atom, type_module, endian, is_variable)
    decoder_fn = generate_scalar_entry_decoder(name, type_atom, type_module, endian, is_variable)

    encoder_fn_name = :"__encode_#{name}_entry__"
    decoder_fn_name = :"__decode_#{name}_entry__"
    encoder_capture = {:&, [], [{:/, [], [{encoder_fn_name, [], Elixir}, 1]}]}
    decoder_capture = {:&, [], [{:/, [], [{decoder_fn_name, [], Elixir}, 1]}]}

    if is_variable do
      batch_encoder_fn = generate_framed_group_batch_encoder(name)
      batch_encoder_fn_name = :"__encode_#{name}_group__"

      updated_opts =
        opts
        |> Keyword.put(:entry_encoder, encoder_capture)
        |> Keyword.put(:entry_decoder, decoder_capture)
        |> Keyword.put(:batch_encoder, batch_encoder_fn_name)
        |> Keyword.put(:framing, :length_prefixed)
        |> Keyword.put(:__scalar_type__, {type_atom, type_module})

      {{name, nil, updated_opts}, acc_fns ++ [encoder_fn, decoder_fn, batch_encoder_fn]}
    else
      block_length = type_module.size()
      batch_encoder_fn = generate_direct_group_batch_encoder(name, block_length)
      batch_decoder_fn = generate_scalar_batch_decoder(name, block_length)
      batch_encoder_fn_name = :"__encode_#{name}_group__"
      batch_decoder_fn_name = :"__decode_all_#{name}__"
      batch_decoder_capture = {:&, [], [{:/, [], [{batch_decoder_fn_name, [], Elixir}, 2]}]}

      updated_opts =
        opts
        |> Keyword.put(:entry_encoder, encoder_capture)
        |> Keyword.put(:entry_decoder, decoder_capture)
        |> Keyword.put(:batch_encoder, batch_encoder_fn_name)
        |> Keyword.put(:batch_decoder, batch_decoder_capture)
        |> Keyword.put(:block_length, block_length)
        |> Keyword.put(:__scalar_type__, {type_atom, type_module})

      {{name, nil, updated_opts},
       acc_fns ++ [encoder_fn, decoder_fn, batch_encoder_fn, batch_decoder_fn]}
    end
  end

  defp generate_scalar_entry_encoder(group_name, type_atom, _type_module, _endian, true) do
    fn_name = :"__encode_#{group_name}_entry__"
    value_var = Macro.var(:value, __MODULE__)
    encode_call = var_encode_ast(type_atom, value_var)

    quote do
      defp unquote(fn_name)(unquote(value_var)) do
        unquote(encode_call)
      end
    end
  end

  defp generate_scalar_entry_encoder(group_name, type_atom, type_module, endian, false) do
    fn_name = :"__encode_#{group_name}_entry__"
    value_var = Macro.var(:value, __MODULE__)
    wrapper_var = Macro.var(:__wrapper__, __MODULE__)
    synthetic_field = {:__value__, type_atom, type_module, []}
    encode_segment = field_encode_ast(synthetic_field, endian, wrapper_var)

    quote do
      defp unquote(fn_name)(unquote(value_var)) do
        unquote(wrapper_var) = %{__value__: unquote(value_var)}
        <<unquote(encode_segment)>>
      end
    end
  end

  defp generate_scalar_entry_decoder(group_name, type_atom, _type_module, _endian, true) do
    fn_name = :"__decode_#{group_name}_entry__"
    binary_var = Macro.var(:binary, __MODULE__)
    decode_call = var_decode_ast(type_atom, binary_var)

    quote do
      defp unquote(fn_name)(unquote(binary_var)) do
        case unquote(decode_call) do
          {value, <<>>} -> {:ok, value}
          {_value, extra} -> {:error, {:unexpected_frame_data, byte_size(extra)}}
        end
      end
    end
  end

  defp generate_scalar_entry_decoder(group_name, _type_atom, type_module, endian, false) do
    fn_name = :"__decode_#{group_name}_entry__"
    value_var = Macro.var(:value, __MODULE__)
    pattern = type_module.decode_pattern_ast(value_var, endian)

    decode_value =
      if function_exported?(type_module, :decode_value_ast, 1) do
        type_module.decode_value_ast(value_var)
      else
        value_var
      end

    quote do
      defp unquote(fn_name)(<<unquote(pattern)>>) do
        {:ok, unquote(decode_value)}
      end
    end
  end

  defp generate_scalar_batch_decoder(group_name, block_length) do
    fn_name = :"__decode_all_#{group_name}__"
    entry_decoder = :"__decode_#{group_name}_entry__"

    quote do
      defp unquote(fn_name)(<<>>, acc), do: :lists.reverse(acc)

      defp unquote(fn_name)(<<chunk::binary-size(unquote(block_length)), rest::binary>>, acc) do
        {:ok, value} = unquote(entry_decoder)(chunk)
        unquote(fn_name)(rest, [value | acc])
      end
    end
  end

  defp parse_group_fields(block_ast) do
    stmts =
      case block_ast do
        {:__block__, _, stmts} -> stmts
        nil -> []
        single -> [single]
      end

    Enum.flat_map(stmts, fn
      {:field, _, [name, type]} when is_atom(name) -> [{name, type, []}]
      {:field, _, [name, type, opts]} when is_atom(name) -> [{name, type, opts}]
      _ -> []
    end)
  end

  defp generate_typed_group_entry_encoder(group_name, module) do
    fn_name = :"__encode_#{group_name}_entry__"
    entry_var = Macro.var(:entry, __MODULE__)

    quote do
      defp unquote(fn_name)(unquote(entry_var)) when is_map(unquote(entry_var)) do
        {:ok, payload} = unquote(module).encode(unquote(entry_var), header: false)
        payload
      end
    end
  end

  defp generate_typed_group_entry_decoder(group_name, module) do
    fn_name = :"__decode_#{group_name}_entry__"
    binary_var = Macro.var(:entry_binary, __MODULE__)

    quote do
      defp unquote(fn_name)(unquote(binary_var)) when is_binary(unquote(binary_var)) do
        unquote(module).decode(unquote(binary_var), header: false)
      end
    end
  end

  # Direct local calls keep fixed-width group entry encoders JIT-inlineable.
  defp generate_direct_group_batch_encoder(group_name, block_length)
       when block_length in 1..0xFFFF do
    group_fn = :"__encode_#{group_name}_group__"
    loop_fn = :"__encode_#{group_name}_list__"
    entry_fn = :"__encode_#{group_name}_entry__"

    quote do
      defp unquote(group_fn)([]) do
        <<0::little-16, 0::little-16>>
      end

      defp unquote(group_fn)(entries) when is_list(entries) do
        count = length(entries)

        if count > unquote(GridCodec.Group.max_entries()) do
          GridCodec.Group.raise_entry_count!(count)
        end

        iodata = unquote(loop_fn)(entries)

        :erlang.iolist_to_binary([
          <<unquote(block_length)::little-16, count::little-16>> | iodata
        ])
      end

      defp unquote(loop_fn)([]), do: []

      defp unquote(loop_fn)([entry | rest]) do
        [unquote(entry_fn)(entry) | unquote(loop_fn)(rest)]
      end
    end
  end

  defp generate_direct_group_batch_encoder(group_name, block_length) do
    group_fn = :"__encode_#{group_name}_group__"
    entry_fn = :"__encode_#{group_name}_entry__"
    entry_capture = {:&, [], [{:/, [], [{entry_fn, [], Elixir}, 1]}]}

    quote do
      defp unquote(group_fn)(entries) when is_list(entries) do
        GridCodec.Group.encode_fast(entries, unquote(entry_capture), unquote(block_length))
      end
    end
  end

  defp generate_framed_group_batch_encoder(group_name) do
    group_fn = :"__encode_#{group_name}_group__"
    loop_fn = :"__encode_#{group_name}_list__"
    entry_fn = :"__encode_#{group_name}_entry__"

    quote do
      defp unquote(group_fn)([]) do
        <<0::little-32>>
      end

      defp unquote(group_fn)(entries) when is_list(entries) do
        count = length(entries)
        iodata = unquote(loop_fn)(entries)
        :erlang.iolist_to_binary([<<count::little-32>> | iodata])
      end

      defp unquote(loop_fn)([]), do: []

      defp unquote(loop_fn)([entry | rest]) do
        payload = unquote(entry_fn)(entry)
        payload_len = byte_size(payload)
        [<<payload_len::little-16, payload::binary>> | unquote(loop_fn)(rest)]
      end
    end
  end

  # The fast-path batch decoder strides by the entry module's *current* block
  # length read at decode time (not a value baked at parent-compile time), so a
  # recompiled entry module that gained a field is picked up. This path only
  # runs when the wire entry size matches the current size. `GridCodec.Group.to_list/1`
  # handles versioned entries with different sizes.
  defp generate_typed_group_batch_decoder(group_name, module) do
    fn_name = :"__decode_all_#{group_name}__"

    quote do
      defp unquote(fn_name)(data, acc) do
        unquote(fn_name)(data, acc, unquote(module).block_length())
      end

      defp unquote(fn_name)(<<>>, acc, _bl), do: :lists.reverse(acc)

      defp unquote(fn_name)(data, acc, bl) do
        <<entry_binary::binary-size(^bl), rest::binary>> = data
        {:ok, decoded} = unquote(module).decode(entry_binary, header: false)
        unquote(fn_name)(rest, [decoded | acc], bl)
      end
    end
  end

  defp generate_auto_entry_encoder(group_name, resolved_fields, endian) do
    fn_name = :"__encode_#{group_name}_entry__"
    data_var = Macro.var(:entry, __MODULE__)

    binary_parts =
      Enum.map(resolved_fields, fn field ->
        field_encode_ast(field, endian, data_var)
      end)

    quote do
      defp unquote(fn_name)(unquote(data_var)) when is_map(unquote(data_var)) do
        <<unquote_splicing(binary_parts)>>
      end
    end
  end

  defp generate_auto_entry_decoder(group_name, resolved_fields, endian) do
    fn_name = :"__decode_#{group_name}_entry__"

    patterns =
      Enum.map(resolved_fields, fn {name, _type, _module, _opts} = f ->
        var = Macro.var(name, __MODULE__)
        effective_module(f).decode_pattern_ast(var, endian)
      end)

    result_pairs = build_decode_result_pairs(resolved_fields)

    quote do
      defp unquote(fn_name)(<<unquote_splicing(patterns)>>) do
        {:ok, %{unquote_splicing(result_pairs)}}
      end
    end
  end

  defp generate_auto_batch_decoder(group_name, resolved_fields, endian) do
    fn_name = :"__decode_all_#{group_name}__"

    patterns =
      Enum.map(resolved_fields, fn {name, _type, _module, _opts} = f ->
        var = Macro.var(name, __MODULE__)
        effective_module(f).decode_pattern_ast(var, endian)
      end)

    result_pairs = build_decode_result_pairs(resolved_fields)

    quote do
      defp unquote(fn_name)(<<>>, acc), do: :lists.reverse(acc)

      defp unquote(fn_name)(<<unquote_splicing(patterns), rest::binary>>, acc) do
        entry = %{unquote_splicing(result_pairs)}
        unquote(fn_name)(rest, [entry | acc])
      end
    end
  end

  defp build_decode_result_pairs(resolved_fields) do
    Enum.map(resolved_fields, fn {name, _type, domain_module, opts} ->
      var = Macro.var(name, __MODULE__)
      wire_module = Keyword.get(opts, :__wire_module__)

      if wire_module do
        type_opts = Keyword.get(opts, :__type_opts__, [])

        wire_value_ast =
          if function_exported?(wire_module, :decode_value_ast, 1) do
            wire_module.decode_value_ast(var)
          else
            var
          end

        domain_module.decode_as_ast(
          wire_value_ast,
          [{:source_module, wire_module} | type_opts]
        )
      else
        value_ast =
          if function_exported?(domain_module, :decode_value_ast, 1) do
            domain_module.decode_value_ast(var)
          else
            var
          end

        value_ast
      end
      |> wrap_optional_decode_default(opts)
      |> wrap_required_decode(opts, name, domain_module, wire_module)
      |> then(fn final_ast -> {name, final_ast} end)
    end)
  end

  # Apply decode-time defaults for non-required fields too. A missing historical
  # field and an explicit null sentinel both decode to nil; when the schema
  # declares a concrete default, nil should materialize as that value.
  defp wrap_optional_decode_default(value_ast, opts) do
    case optional_decode_default(opts) do
      {:ok, default} ->
        quote do
          case unquote(value_ast) do
            nil -> unquote(Macro.escape(default))
            value -> value
          end
        end

      :error ->
        value_ast
    end
  end

  defp optional_decode_default(opts) do
    presence = Keyword.get(opts, :presence, :optional)

    case {presence, Keyword.fetch(opts, :default)} do
      {:required, _} -> :error
      {:constant, _} -> :error
      {_, {:ok, nil}} -> :error
      {_, {:ok, default}} -> {:ok, default}
      {_, :error} -> :error
    end
  end

  # Enforce :required presence at decode time. The runtime helper keeps the nil
  # branch out of generated codec modules so Dialyzer does not flag unreachable
  # inline cases for types whose decoded domain can never be nil.
  defp wrap_required_decode(value_ast, opts, field_name, _domain_module, _wire_module) do
    presence = Keyword.get(opts, :presence, :optional)

    if presence != :required do
      value_ast
    else
      case Keyword.get(opts, :default) do
        nil ->
          quote do
            __gridcodec_required_field__(unquote(value_ast), unquote(field_name))
          end

        default ->
          quote do
            __gridcodec_required_field__(
              unquote(value_ast),
              unquote(field_name),
              unquote(Macro.escape(default))
            )
          end
      end
    end
  end

  # True iff any field on this struct (including fields inside groups) uses
  # presence: :required. Used to decide whether to wrap the generated decoder
  # body in a try/catch for the throw emitted by `wrap_required_decode/3`.
  # Group entries live in separate `defp __decode_<name>_entry__` functions, but
  # their throws propagate up the call stack, so the catch must live at the
  # struct decoder body whenever any reachable field is required.
  defp any_required?(fixed_fields, var_fields, groups) do
    required_in? = fn fields ->
      Enum.any?(fields, fn {_, _, _, opts} ->
        Keyword.get(opts, :presence, :optional) == :required
      end)
    end

    required_in?.(fixed_fields) or required_in?.(var_fields) or
      Enum.any?(groups, fn {_name, _block, gopts} ->
        required_in?.(Keyword.get(gopts, :__resolved_fields__, []))
      end)
  end

  # Wrap a decoder body so throws from `wrap_required_decode/3` surface as a
  # structured `{:error, {:required_field_absent, field}}` at the decode/1
  # boundary. Only emitted when the struct has at least one :required field,
  # so simple schemas pay zero runtime/compile-time cost.
  # Variable-length fields and groups are parsed by helpers that raise on
  # malformed data. Decoding untrusted bytes must still return the documented
  # `{:error, :invalid_binary}`, as a malformed fixed block already does.
  defp maybe_wrap_tail_rescue(body_ast, false), do: body_ast

  defp maybe_wrap_tail_rescue(body_ast, true) do
    quote do
      try do
        unquote(body_ast)
      rescue
        _ in [ArgumentError, MatchError, FunctionClauseError] -> {:error, :invalid_binary}
      end
    end
  end

  defp maybe_wrap_required_catch(body_ast, false), do: body_ast

  defp maybe_wrap_required_catch(body_ast, true) do
    quote do
      try do
        unquote(body_ast)
      catch
        :throw, {:grid_codec_required_field_absent, __field__} ->
          {:error, {:required_field_absent, __field__}}
      end
    end
  end

  defp required_field_decode_helper_usage(fixed_fields, var_fields, groups) do
    fields =
      fixed_fields ++
        var_fields ++
        Enum.flat_map(groups, fn {_name, _block, opts} ->
          Keyword.get(opts, :__resolved_fields__, [])
        end)

    Enum.reduce(fields, %{without_default?: false, with_default?: false}, fn {_name, _type, _mod,
                                                                              opts},
                                                                             acc ->
      if Keyword.get(opts, :presence, :optional) == :required do
        if Keyword.get(opts, :default) == nil do
          %{acc | without_default?: true}
        else
          %{acc | with_default?: true}
        end
      else
        acc
      end
    end)
  end

  defp generate_required_field_decode_helpers(%{without_default?: false, with_default?: false}),
    do: quote(do: nil)

  defp generate_required_field_decode_helpers(usage) do
    quote do
      unquote(generate_required_field_without_default_helper(usage.without_default?))
      unquote(generate_required_field_with_default_helper(usage.with_default?))
    end
  end

  defp generate_required_field_without_default_helper(false), do: quote(do: nil)

  defp generate_required_field_without_default_helper(true) do
    quote do
      @doc false
      @spec __gridcodec_required_field__(term(), atom()) :: term() | no_return()
      defp __gridcodec_required_field__(value, field_name) do
        if :erlang.is_map_key(value, %{nil => true}) do
          :erlang.apply(:erlang, :throw, [{:grid_codec_required_field_absent, field_name}])
        else
          value
        end
      end
    end
  end

  defp generate_required_field_with_default_helper(false), do: quote(do: nil)

  defp generate_required_field_with_default_helper(true) do
    quote do
      @doc false
      @spec __gridcodec_required_field__(term(), atom(), term()) :: term()
      defp __gridcodec_required_field__(nil, _field_name, default), do: default
      defp __gridcodec_required_field__(value, _field_name, _default), do: value
    end
  end

  # ============================================================================
  # Encoder Generation
  # ============================================================================

  defp struct_encoder_kind(fixed_fields, var_fields, groups) do
    has_required =
      Enum.any?(fixed_fields ++ var_fields, fn {_, _, _, opts} ->
        Keyword.get(opts, :presence) == :required
      end)

    can_use_fast_path = not has_required

    non_constant_fixed_fields =
      Enum.reject(fixed_fields, fn {_, _, _, opts} ->
        Keyword.get(opts, :presence) == :constant
      end)

    has_defaults =
      Enum.any?(non_constant_fixed_fields, fn {_, _, _, opts} ->
        Keyword.get(opts, :default) != nil
      end)

    has_fields = not Enum.empty?(non_constant_fixed_fields) or not Enum.empty?(var_fields)

    cond do
      can_use_fast_path and groups != [] -> :optimized_struct
      can_use_fast_path and has_fields and has_defaults -> :optimized_struct
      can_use_fast_path and has_fields -> :optimized_struct
      true -> :map_fallback
    end
  end

  defp new_binary_payload_from_coerced_ast(module, validation_active, struct_encoder_kind) do
    encode_payload_ast =
      if struct_encoder_kind == :map_fallback do
        quote do
          payload = encode_map(coerced)
          {:ok, <<@__gridcodec_header__::binary, payload::binary>>}
        end
      else
        quote do
          struct = struct(unquote(module), coerced)
          payload = encode_payload(struct)
          {:ok, <<@__gridcodec_header__::binary, payload::binary>>}
        end
      end

    if validation_active do
      quote do
        case __validate__(coerced) do
          :ok -> unquote(encode_payload_ast)
          {:error, error} -> {:error, error}
        end
      end
    else
      encode_payload_ast
    end
  end

  defp validation_error_result_helpers_ast(true) do
    quote do
      defp __validation_error_result__([]), do: :ok
      defp __validation_error_result__([error]), do: {:error, error}

      defp __validation_error_result__(errors) do
        {:error, %GridCodec.ValidationErrors{errors: errors}}
      end
    end
  end

  defp validation_error_result_helpers_ast(false) do
    quote do
      defp __validation_error_result__([]), do: :ok
    end
  end

  defp generate_encoder_clauses(fixed_fields, var_fields, groups, endian) do
    has_required =
      Enum.any?(fixed_fields, fn {_, _, _, opts} ->
        Keyword.get(opts, :presence) == :required
      end)

    can_use_fast_path = not has_required and groups == [] and var_fields == []

    non_constant_fields =
      Enum.reject(fixed_fields, fn {_, _, _, opts} ->
        Keyword.get(opts, :presence) == :constant
      end)

    if can_use_fast_path and not Enum.empty?(non_constant_fields) do
      fast_path = generate_fast_encoder(fixed_fields, endian)
      fallback = generate_fallback_encoder(fixed_fields, var_fields, groups, endian)

      quote do
        unquote(fast_path)
        unquote(fallback)
      end
    else
      fallback_body = generate_encoder(fixed_fields, var_fields, groups, endian)

      quote do
        defp encode_map(var!(data)) when is_map(var!(data)) do
          unquote(fallback_body)
        end
      end
    end
  end

  # Generate a struct-specific encoder that pattern matches directly on struct fields
  # This avoids the overhead of Map.from_struct() and provides optimal performance
  defp generate_struct_encoder(fixed_fields, var_fields, groups, endian, struct_module) do
    has_required =
      Enum.any?(fixed_fields ++ var_fields, fn {_, _, _, opts} ->
        Keyword.get(opts, :presence) == :required
      end)

    can_use_fast_path = not has_required

    non_constant_fixed_fields =
      Enum.reject(fixed_fields, fn {_, _, _, opts} ->
        Keyword.get(opts, :presence) == :constant
      end)

    has_defaults =
      Enum.any?(non_constant_fixed_fields, fn {_, _, _, opts} ->
        Keyword.get(opts, :default) != nil
      end)

    has_fields = not Enum.empty?(non_constant_fixed_fields) or not Enum.empty?(var_fields)

    cond do
      can_use_fast_path and groups != [] ->
        generate_struct_encoder_with_groups(
          fixed_fields,
          var_fields,
          groups,
          endian,
          struct_module
        )

      can_use_fast_path and has_fields and has_defaults ->
        generate_struct_encoder_with_defaults(
          fixed_fields,
          var_fields,
          non_constant_fixed_fields,
          endian,
          struct_module
        )

      can_use_fast_path and has_fields ->
        generate_struct_encoder_direct(
          fixed_fields,
          var_fields,
          non_constant_fixed_fields,
          endian,
          struct_module
        )

      true ->
        quote do
          defp encode_payload(%unquote(struct_module){} = struct) do
            data = Map.from_struct(struct)
            encode_map(data)
          end
        end
    end
  end

  # Fast path: no :default fields. Pass the struct directly as data_var to encode_ast.
  # Eliminates intermediate map allocation and redundant :maps.get calls.
  defp generate_struct_encoder_direct(
         fixed_fields,
         var_fields,
         _non_constant_fixed_fields,
         endian,
         struct_module
       ) do
    struct_var = Macro.var(:__struct__, __MODULE__)

    # Only pattern match var fields (for inline encoding); pass struct to encode_ast
    var_pattern_pairs =
      for {name, _, _, _} <- var_fields do
        var = Macro.var(name, __MODULE__)
        {name, var}
      end

    struct_pattern =
      if var_fields == [] do
        quote do: %unquote(struct_module){} = unquote(struct_var)
      else
        quote do:
                %unquote(struct_module){unquote_splicing(var_pattern_pairs)} = unquote(struct_var)
      end

    fixed_binary_parts =
      Enum.map(fixed_fields, fn field ->
        field_encode_ast(field, endian, struct_var)
      end)

    fixed_binary_ast =
      if fixed_binary_parts == [] do
        quote do: <<>>
      else
        quote do: <<unquote_splicing(fixed_binary_parts)>>
      end

    if var_fields == [] do
      quote do
        defp encode_payload(unquote(struct_pattern)) do
          unquote(fixed_binary_ast)
        end
      end
    else
      var_encoding_ast = generate_inline_var_encoder(var_fields)

      quote do
        defp encode_payload(unquote(struct_pattern)) do
          fixed_block = unquote(fixed_binary_ast)
          var_data = unquote(var_encoding_ast)
          <<fixed_block::binary, var_data::binary>>
        end
      end
    end
  end

  # Slower path for codecs with :default fields. Builds extracted_data map
  # to apply defaults before encoding.
  defp generate_struct_encoder_with_defaults(
         fixed_fields,
         var_fields,
         non_constant_fixed_fields,
         endian,
         struct_module
       ) do
    all_fields = non_constant_fixed_fields ++ var_fields

    pattern_pairs =
      for {name, _, _, _} <- all_fields do
        var = Macro.var(name, __MODULE__)
        {name, var}
      end

    struct_pattern = quote do: %unquote(struct_module){unquote_splicing(pattern_pairs)}

    extracted_data_pairs =
      for {name, _, _, opts} <- non_constant_fixed_fields do
        var = Macro.var(name, __MODULE__)
        default = Keyword.get(opts, :default)

        value_expr =
          if default != nil do
            quote do
              case unquote(var) do
                nil -> unquote(default)
                v -> v
              end
            end
          else
            var
          end

        {name, value_expr}
      end

    extracted_data = {:%{}, [], extracted_data_pairs}

    fixed_binary_parts =
      Enum.map(fixed_fields, fn field ->
        field_encode_ast(field, endian, extracted_data)
      end)

    fixed_binary_ast =
      if fixed_binary_parts == [] do
        quote do: <<>>
      else
        quote do: <<unquote_splicing(fixed_binary_parts)>>
      end

    if var_fields == [] do
      quote do
        defp encode_payload(unquote(struct_pattern)) do
          unquote(fixed_binary_ast)
        end
      end
    else
      var_encoding_ast = generate_inline_var_encoder(var_fields)

      quote do
        defp encode_payload(unquote(struct_pattern)) do
          fixed_block = unquote(fixed_binary_ast)
          var_data = unquote(var_encoding_ast)
          <<fixed_block::binary, var_data::binary>>
        end
      end
    end
  end

  # Struct encoder that pattern-matches fields directly, avoiding Map.from_struct.
  # Handles fixed fields, groups, and optionally var fields in one function.
  defp generate_struct_encoder_with_groups(
         fixed_fields,
         var_fields,
         groups,
         endian,
         struct_module
       ) do
    struct_var = Macro.var(:__struct__, __MODULE__)

    var_pattern_pairs =
      for {name, _, _, _} <- var_fields do
        {name, Macro.var(name, __MODULE__)}
      end

    struct_pattern =
      if var_fields == [] do
        quote do: %unquote(struct_module){} = unquote(struct_var)
      else
        quote do:
                %unquote(struct_module){unquote_splicing(var_pattern_pairs)} = unquote(struct_var)
      end

    fixed_binary_parts =
      Enum.map(fixed_fields, fn field ->
        field_encode_ast(field, endian, struct_var)
      end)

    fixed_binary_ast =
      if fixed_binary_parts == [] do
        quote do: <<>>
      else
        quote do: <<unquote_splicing(fixed_binary_parts)>>
      end

    group_encodings =
      Enum.map(groups, fn {name, _block, opts} ->
        encode_single_group_ast(name, opts, struct_var)
      end)

    body =
      cond do
        var_fields == [] and length(groups) == 1 ->
          [group_enc] = group_encodings

          quote do
            fixed_block = unquote(fixed_binary_ast)
            groups_bin = unquote(group_enc)
            <<fixed_block::binary, groups_bin::binary>>
          end

        var_fields == [] ->
          quote do
            fixed_block = unquote(fixed_binary_ast)
            groups_bin = :erlang.iolist_to_binary([unquote_splicing(group_encodings)])
            <<fixed_block::binary, groups_bin::binary>>
          end

        true ->
          var_encoding_ast = generate_inline_var_encoder(var_fields)

          quote do
            fixed_block = unquote(fixed_binary_ast)
            groups_bin = :erlang.iolist_to_binary([unquote_splicing(group_encodings)])
            var_data = unquote(var_encoding_ast)
            <<fixed_block::binary, groups_bin::binary, var_data::binary>>
          end
      end

    quote do
      defp encode_payload(unquote(struct_pattern)) do
        unquote(body)
      end
    end
  end

  # Generate inline variable field encoding using direct variable references
  defp generate_inline_var_encoder(var_fields) do
    encodings =
      Enum.map(var_fields, fn {name, type, _module, _opts} ->
        var = Macro.var(name, __MODULE__)
        encode_call_ast = var_encode_ast(type, var)
        encode_call_ast
      end)

    quote do
      IO.iodata_to_binary([unquote_splicing(encodings)])
    end
  end

  defp generate_fast_encoder(fixed_fields, endian) do
    non_constant_fields =
      Enum.reject(fixed_fields, fn {_, _, _, opts} ->
        Keyword.get(opts, :presence) == :constant
      end)

    pattern_pairs =
      for {name, _, _, _} <- non_constant_fields do
        var = Macro.var(name, __MODULE__)
        {name, var}
      end

    pattern_map = {:%{}, [], pattern_pairs}

    extracted_data_pairs =
      for {name, _, _, _} <- non_constant_fields do
        var = Macro.var(name, __MODULE__)
        {name, var}
      end

    extracted_data = {:%{}, [], extracted_data_pairs}

    binary_parts =
      Enum.map(fixed_fields, fn field ->
        field_encode_ast(field, endian, extracted_data)
      end)

    quote do
      defp encode_map(unquote(pattern_map) = unquote(Macro.var(:_extracted_data, __MODULE__))) do
        <<unquote_splicing(binary_parts)>>
      end
    end
  end

  defp generate_fallback_encoder(fixed_fields, var_fields, groups, endian) do
    body = generate_encoder(fixed_fields, var_fields, groups, endian)

    quote do
      defp encode_map(var!(data)) when is_map(var!(data)) do
        unquote(body)
      end
    end
  end

  defp generate_encoder(fixed_fields, var_fields, groups, endian) do
    data_var = quote do: var!(data)

    required_validations = generate_required_validations(fixed_fields ++ var_fields, data_var)

    fixed_encoding =
      Enum.map(fixed_fields, fn field ->
        field_encode_ast(field, endian, data_var)
      end)

    fixed_binary =
      if fixed_encoding == [] do
        quote do: <<>>
      else
        quote do: <<unquote_splicing(fixed_encoding)>>
      end

    group_encoding = generate_group_encoder(groups, data_var)
    var_encoding = generate_var_encoder(var_fields, data_var)

    final_binary_ast =
      cond do
        groups == [] and var_fields == [] ->
          fixed_binary

        groups == [] ->
          quote do
            fixed_block = unquote(fixed_binary)
            var_data = unquote(var_encoding)
            <<fixed_block::binary, var_data::binary>>
          end

        var_fields == [] ->
          quote do
            fixed_block = unquote(fixed_binary)
            groups_binary = unquote(group_encoding)
            <<fixed_block::binary, groups_binary::binary>>
          end

        true ->
          quote do
            fixed_block = unquote(fixed_binary)
            groups_binary = unquote(group_encoding)
            var_data = unquote(var_encoding)
            <<fixed_block::binary, groups_binary::binary, var_data::binary>>
          end
      end

    if required_validations == [] do
      final_binary_ast
    else
      quote do
        unquote_splicing(required_validations)
        unquote(final_binary_ast)
      end
    end
  end

  defp generate_required_validations(fixed_fields, data_var) do
    fixed_fields
    |> Enum.filter(fn {_name, _type, _module, opts} ->
      Keyword.get(opts, :presence) == :required
    end)
    |> Enum.map(fn {name, _type, _module, _opts} ->
      quote do
        if :maps.get(unquote(name), unquote(data_var), nil) == nil do
          raise ArgumentError, "required field #{unquote(inspect(name))} cannot be nil"
        end
      end
    end)
  end

  defp generate_group_encoder([], _data_var), do: quote(do: <<>>)

  defp generate_group_encoder(groups, data_var) do
    encodings =
      Enum.map(groups, fn {name, _block, opts} ->
        encode_single_group_ast(name, opts, data_var)
      end)

    quote do
      :erlang.iolist_to_binary([unquote_splicing(encodings)])
    end
  end

  defp encode_single_group_ast(name, opts, data_var) do
    batch_encoder = Keyword.get(opts, :batch_encoder)
    entry_encoder = Keyword.get(opts, :entry_encoder)
    block_length = Keyword.get(opts, :block_length)

    cond do
      batch_encoder ->
        quote do
          unquote(batch_encoder)(:maps.get(unquote(name), unquote(data_var), []))
        end

      entry_encoder && block_length ->
        quote do
          GridCodec.Group.encode_fast(
            :maps.get(unquote(name), unquote(data_var), []),
            unquote(entry_encoder),
            unquote(block_length)
          )
        end

      entry_encoder ->
        quote do
          GridCodec.Group.encode(
            :maps.get(unquote(name), unquote(data_var), []),
            unquote(entry_encoder)
          )
        end

      true ->
        quote do
          :maps.get(unquote(name), unquote(data_var), <<0::little-16, 0::little-16>>)
        end
    end
  end

  defp generate_var_encoder([], _data_var), do: quote(do: <<>>)

  defp generate_var_encoder(var_fields, data_var) do
    encodings =
      Enum.map(var_fields, fn {name, type, _module, _opts} ->
        encode_call_ast = var_encode_ast(type, quote(do: value))

        quote do
          value = :maps.get(unquote(name), unquote(data_var), nil)
          unquote(encode_call_ast)
        end
      end)

    quote do
      IO.iodata_to_binary([unquote_splicing(encodings)])
    end
  end

  defp var_encode_ast(:string8, value_var),
    do: quote(do: GridCodec.Types.String.encode8(unquote(value_var)))

  defp var_encode_ast(:string16, value_var),
    do: quote(do: GridCodec.Types.String.encode16(unquote(value_var)))

  defp var_encode_ast(:string32, value_var),
    do: quote(do: GridCodec.Types.String.encode32(unquote(value_var)))

  defp var_encode_ast(:string, value_var),
    do: quote(do: GridCodec.Types.String.encode16(unquote(value_var)))

  defp var_encode_ast(_type, value_var),
    do: quote(do: GridCodec.Types.String.encode16(unquote(value_var)))

  # ============================================================================
  # Decoder Generation
  # ============================================================================

  defp generate_decoder(fixed_fields, var_fields, groups, endian) do
    fixed_patterns =
      Enum.map(fixed_fields, fn {name, _type, _module, _opts} = f ->
        var = Macro.var(name, __MODULE__)
        effective_module(f).decode_pattern_ast(var, endian)
      end)

    fixed_result_pairs =
      Enum.map(fixed_fields, fn {name, _type, module, opts} ->
        var = Macro.var(name, __MODULE__)
        presence = Keyword.get(opts, :presence, :optional)
        const_value = Keyword.get(opts, :value)
        wire_module = Keyword.get(opts, :__wire_module__)

        value_ast =
          case presence do
            :constant ->
              Macro.escape(const_value)

            _ when wire_module != nil ->
              type_opts = Keyword.get(opts, :__type_opts__, [])

              wire_val =
                if function_exported?(wire_module, :decode_value_ast, 1) do
                  wire_module.decode_value_ast(var)
                else
                  var
                end

              module.decode_as_ast(
                wire_val,
                [{:source_module, wire_module} | type_opts]
              )

            _ ->
              if function_exported?(module, :decode_value_ast, 1) do
                module.decode_value_ast(var)
              else
                var
              end
          end

        value_ast =
          value_ast
          |> wrap_optional_decode_default(opts)
          |> wrap_required_decode(opts, name, module, wire_module)

        {name, value_ast}
      end)

    wrap_required? = any_required?(fixed_fields, var_fields, groups)

    var_decoding = generate_var_decoder(var_fields)

    if fixed_patterns == [] and groups == [] and var_fields == [] do
      quote do
        if binary == <<>> do
          {:ok, %{}}
        else
          {:error, :expected_empty}
        end
      end
    else
      result_ast =
        cond do
          groups == [] and var_fields == [] ->
            quote do: %{unquote_splicing(fixed_result_pairs)}

          groups == [] ->
            quote do
              fixed_map = %{unquote_splicing(fixed_result_pairs)}
              var_rest = rest
              {var_map, _final_rest} = unquote(var_decoding)
              Map.merge(fixed_map, var_map)
            end

          var_fields == [] ->
            {group_steps, group_pairs, _final_rest} = generate_inline_group_steps(groups)

            quote do
              unquote_splicing(group_steps)
              %{unquote_splicing(fixed_result_pairs ++ group_pairs)}
            end

          true ->
            {group_steps, group_pairs, group_final_rest} = generate_inline_group_steps(groups)

            quote do
              unquote_splicing(group_steps)
              fixed_map = %{unquote_splicing(fixed_result_pairs ++ group_pairs)}
              var_rest = unquote(group_final_rest)
              {var_map, _final_rest} = unquote(var_decoding)
              Map.merge(fixed_map, var_map)
            end
        end

      body = decoder_match_body_ast(fixed_patterns, result_ast)

      body
      |> maybe_wrap_required_catch(wrap_required?)
      |> maybe_wrap_tail_rescue(groups != [] or var_fields != [])
    end
  end

  # When there is no fixed block, <<rest::binary>> matches every binary(), so a catch-all
  # error clause is unreachable (Elixir 1.20 gradual types flag this correctly).
  defp decoder_match_body_ast([], result_ast) do
    quote do
      <<rest::binary>> = binary
      result = unquote(result_ast)
      {:ok, result}
    end
  end

  defp decoder_match_body_ast(fixed_patterns, result_ast) do
    quote do
      case binary do
        <<unquote_splicing(fixed_patterns), rest::binary>> ->
          result = unquote(result_ast)
          {:ok, result}

        _ ->
          {:error, :invalid_binary}
      end
    end
  end

  # Generate a decoder that builds the struct directly (no map intermediate)
  defp generate_struct_decoder(fixed_fields, var_fields, groups, endian, struct_module, check?) do
    fixed_patterns =
      Enum.map(fixed_fields, fn {name, _type, _module, _opts} = f ->
        var = Macro.var(name, __MODULE__)
        effective_module(f).decode_pattern_ast(var, endian)
      end)

    fixed_result_pairs =
      Enum.map(fixed_fields, fn {name, _type, module, opts} ->
        var = Macro.var(name, __MODULE__)
        presence = Keyword.get(opts, :presence, :optional)
        const_value = Keyword.get(opts, :value)
        wire_module = Keyword.get(opts, :__wire_module__)

        value_ast =
          case presence do
            :constant ->
              Macro.escape(const_value)

            _ when wire_module != nil ->
              type_opts = Keyword.get(opts, :__type_opts__, [])

              wire_val =
                if function_exported?(wire_module, :decode_value_ast, 1) do
                  wire_module.decode_value_ast(var)
                else
                  var
                end

              module.decode_as_ast(
                wire_val,
                [{:source_module, wire_module} | type_opts]
              )

            _ ->
              if function_exported?(module, :decode_value_ast, 1) do
                module.decode_value_ast(var)
              else
                var
              end
          end

        value_ast =
          value_ast
          |> wrap_optional_decode_default(opts)
          |> wrap_required_decode(opts, name, module, wire_module)

        {name, value_ast}
      end)

    wrap_required? = any_required?(fixed_fields, var_fields, groups)

    if fixed_patterns == [] and groups == [] and var_fields == [] do
      quote do
        if binary == <<>> do
          {:ok, %unquote(struct_module){}}
        else
          {:error, :expected_empty}
        end
      end
    else
      result_ast =
        cond do
          groups == [] and var_fields == [] ->
            quote do: %unquote(struct_module){unquote_splicing(fixed_result_pairs)}

          groups == [] ->
            generate_inline_var_struct_decoder(
              fixed_result_pairs,
              var_fields,
              struct_module,
              check?
            )

          var_fields == [] ->
            {group_steps, group_pairs, _final_rest} = generate_inline_group_steps(groups)

            quote do
              unquote_splicing(group_steps)
              %unquote(struct_module){unquote_splicing(fixed_result_pairs ++ group_pairs)}
            end

          true ->
            {group_steps, group_pairs, group_final_rest} = generate_inline_group_steps(groups)

            {var_bindings, _var_final_rest} =
              Enum.reduce(var_fields, {[], group_final_rest}, fn field, {bindings, r_var} ->
                {name, _type, _module, _opts} = field
                value_var = Macro.var(name, __MODULE__)
                new_rest_var = Macro.var(:"__rest_var_#{name}__", __MODULE__)
                binding = build_var_decode_binding(field, r_var, value_var, new_rest_var, check?)

                {bindings ++ [binding], new_rest_var}
              end)

            var_pairs =
              for {name, _type, _module, _opts} <- var_fields do
                {name, Macro.var(name, __MODULE__)}
              end

            all_pairs = fixed_result_pairs ++ group_pairs ++ var_pairs

            quote do
              unquote_splicing(group_steps)
              unquote_splicing(var_bindings)
              %unquote(struct_module){unquote_splicing(all_pairs)}
            end
        end

      body = decoder_match_body_ast(fixed_patterns, result_ast)

      body
      |> maybe_wrap_required_catch(wrap_required?)
      |> maybe_wrap_tail_rescue(groups != [] or var_fields != [])
    end
  end

  # Generate inline var field decoding that builds struct directly
  # This avoids Enum.reduce and struct!/2 overhead
  defp generate_inline_var_struct_decoder(fixed_result_pairs, var_fields, struct_module, check?) do
    # Generate sequential decoding for each var field
    # Each step consumes part of 'rest' and produces a value
    {decode_bindings, final_rest_var} =
      Enum.reduce(var_fields, {[], quote(do: rest)}, fn field, {bindings, rest_var} ->
        {name, _type, _module, _opts} = field
        value_var = Macro.var(name, __MODULE__)
        new_rest_var = Macro.var(:"rest_after_#{name}", __MODULE__)
        binding = build_var_decode_binding(field, rest_var, value_var, new_rest_var, check?)

        {bindings ++ [binding], new_rest_var}
      end)

    # Build the var field pairs for struct creation
    var_result_pairs =
      for {name, _type, _module, _opts} <- var_fields do
        var = Macro.var(name, __MODULE__)
        {name, var}
      end

    # Combine fixed and var field pairs
    all_result_pairs = fixed_result_pairs ++ var_result_pairs

    # Suppress unused variable warning for final rest
    _ = final_rest_var

    quote do
      unquote_splicing(decode_bindings)
      %unquote(struct_module){unquote_splicing(all_result_pairs)}
    end
  end

  # Generate direct decode call (no apply!)
  defp var_decode_ast(:string8, rest_var),
    do: quote(do: GridCodec.Types.String.decode8(unquote(rest_var)))

  defp var_decode_ast(:string16, rest_var),
    do: quote(do: GridCodec.Types.String.decode16(unquote(rest_var)))

  defp var_decode_ast(:string32, rest_var),
    do: quote(do: GridCodec.Types.String.decode32(unquote(rest_var)))

  defp var_decode_ast(:string, rest_var),
    do: quote(do: GridCodec.Types.String.decode16(unquote(rest_var)))

  defp var_decode_ast(_type, rest_var),
    do: quote(do: GridCodec.Types.String.decode16(unquote(rest_var)))

  # Generates inline group parsing steps and returns components for
  # direct struct construction (no intermediate map).
  defp generate_inline_group_steps(groups) do
    {steps, final_rest_var, group_pairs} =
      Enum.reduce(groups, {[], quote(do: rest), []}, fn {name, _block, opts},
                                                        {steps, rest_var, pairs} ->
        decoder = Keyword.get(opts, :entry_decoder) || quote(do: fn b -> {:ok, b} end)
        batch_decoder = Keyword.get(opts, :batch_decoder)
        is_batch = Keyword.get(opts, :is_batch, false)
        batch_strategy = Keyword.get(opts, :batch_strategy, :padded_union)
        batch_type_specs = Keyword.get(opts, :batch_type_specs)
        group_var = Macro.var(:"__grp_#{name}__", __MODULE__)
        new_rest = Macro.var(:"__rest_#{name}__", __MODULE__)

        framing = Keyword.get(opts, :framing)

        scalar_type = Keyword.get(opts, :__scalar_type__)

        step =
          cond do
            scalar_type != nil and framing == :length_prefixed ->
              quote do
                {unquote(group_var), unquote(new_rest)} =
                  GridCodec.Group.parse_framed_with_rest!(
                    unquote(rest_var),
                    unquote(decoder)
                  )
              end

            scalar_type != nil ->
              quote do
                {unquote(group_var), unquote(new_rest)} =
                  GridCodec.Group.parse_scalar_fixed_with_rest!(
                    unquote(rest_var),
                    unquote(decoder),
                    unquote(batch_decoder)
                  )
              end

            framing == :length_prefixed ->
              quote do
                {unquote(group_var), unquote(new_rest)} =
                  GridCodec.Group.parse_framed_with_rest!(
                    unquote(rest_var),
                    unquote(decoder)
                  )
              end

            is_batch and batch_strategy == :typed_frames ->
              escaped_specs = Macro.escape(batch_type_specs)

              quote do
                {unquote(group_var), unquote(new_rest)} =
                  GridCodec.Batch.TypedFrames.parse_with_rest!(
                    unquote(rest_var),
                    unquote(escaped_specs)
                  )

                unquote(group_var) =
                  GridCodec.Batch.wrap_typed_frames(unquote(group_var), unquote(escaped_specs))
              end

            is_batch ->
              escaped_specs = Macro.escape(batch_type_specs)

              parse_step =
                quote do
                  {unquote(group_var), unquote(new_rest)} =
                    GridCodec.Group.parse_with_rest!(
                      unquote(rest_var),
                      unquote(decoder),
                      unquote(batch_decoder)
                    )
                end

              quote do
                unquote(parse_step)

                unquote(group_var) =
                  GridCodec.Batch.wrap(unquote(group_var), unquote(escaped_specs))
              end

            batch_decoder ->
              of_module = Keyword.get(opts, :__of_module__)
              inline_null_block = Keyword.get(opts, :__null_block__)
              current_bl = Keyword.get(opts, :block_length)

              cond do
                # Typed fixed group: read current entry size + null block from the
                # entry module at decode time so a recompiled entry module that
                # gained a field is picked up.
                of_module != nil ->
                  quote do
                    {unquote(group_var), unquote(new_rest)} =
                      GridCodec.Group.parse_with_rest!(
                        unquote(rest_var),
                        unquote(decoder),
                        unquote(batch_decoder),
                        unquote(of_module).block_length(),
                        unquote(of_module).__null_fixed_block__()
                      )
                  end

                # Inline fixed group: current entry size + null block are baked at
                # the parent's compile time.
                inline_null_block != nil and is_integer(current_bl) ->
                  quote do
                    {unquote(group_var), unquote(new_rest)} =
                      GridCodec.Group.parse_with_rest!(
                        unquote(rest_var),
                        unquote(decoder),
                        unquote(batch_decoder),
                        unquote(current_bl),
                        unquote(inline_null_block)
                      )
                  end

                true ->
                  quote do
                    {unquote(group_var), unquote(new_rest)} =
                      GridCodec.Group.parse_with_rest!(
                        unquote(rest_var),
                        unquote(decoder),
                        unquote(batch_decoder)
                      )
                  end
              end

            true ->
              quote do
                {unquote(group_var), unquote(new_rest)} =
                  GridCodec.Group.parse_with_rest!(unquote(rest_var), unquote(decoder))
              end
          end

        {steps ++ [step], new_rest, pairs ++ [{name, group_var}]}
      end)

    {steps, group_pairs, final_rest_var}
  end

  defp generate_var_decoder([]) do
    quote do
      {%{}, var_rest}
    end
  end

  defp generate_var_decoder(var_fields) do
    {decode_bindings, final_rest_var} =
      Enum.reduce(var_fields, {[], quote(do: var_rest)}, fn field, {bindings, rest_var} ->
        {name, _type, _module, _opts} = field
        value_var = Macro.var(:"var_#{name}", __MODULE__)
        new_rest_var = Macro.var(:"var_rest_after_#{name}", __MODULE__)
        binding = build_var_decode_binding(field, rest_var, value_var, new_rest_var, false)

        {bindings ++ [binding], new_rest_var}
      end)

    map_pairs =
      for {name, _type, _module, _opts} <- var_fields do
        {name, Macro.var(:"var_#{name}", __MODULE__)}
      end

    quote do
      unquote_splicing(decode_bindings)
      {%{unquote_splicing(map_pairs)}, unquote(final_rest_var)}
    end
  end

  # `decode_versioned_payload/2` passes the header version on only for codecs
  # with `absent_var_fields: :by_version`, so other codecs keep the shape of
  # `decode_payload/1` and `decode_shorter_fixed_block/2`.
  defp versioned_header_pattern(true) do
    quote do: %{block_length: header_block_length, version: header_version}
  end

  defp versioned_header_pattern(false), do: quote(do: %{block_length: header_block_length})

  defp header_version_args(true), do: [quote(do: header_version)]
  defp header_version_args(false), do: []

  defp payload_call(binary, true), do: quote(do: decode_payload(unquote(binary), header_version))
  defp payload_call(binary, false), do: quote(do: decode_payload(unquote(binary)))

  # The writer's header version inside `decode_payload/2`, for codecs with
  # `absent_var_fields: :by_version`; 0 when the payload has no header.
  defp wire_version_var, do: Macro.var(:gridcodec_wire_version, __MODULE__)

  defp build_var_decode_binding(
         {name, type, module, opts},
         rest_var,
         value_var,
         new_rest_var,
         check?
       ) do
    raw_var = Macro.var(:"raw_var_#{name}", __MODULE__)

    decoded_value =
      raw_var
      |> wrap_optional_decode_default(opts)
      |> wrap_required_decode(opts, name, module, nil)

    missing_value =
      case optional_decode_default(opts) do
        {:ok, default} ->
          Macro.escape(default)

        :error ->
          quote(do: nil)
          |> wrap_required_decode(opts, name, module, nil)
      end

    # A field the writer's version includes cannot be missing: the message was
    # cut short. The tail rescue turns the raise into {:error, :invalid_binary}.
    missing =
      if check? do
        quote do
          if unquote(wire_version_var()) >= unquote(Keyword.get(opts, :since, 1)) do
            raise ArgumentError, unquote("variable-length field #{inspect(name)} is missing")
          end

          {unquote(missing_value), <<>>}
        end
      else
        quote do: {unquote(missing_value), <<>>}
      end

    quote do
      {unquote(value_var), unquote(new_rest_var)} =
        if unquote(rest_var) == <<>> do
          unquote(missing)
        else
          {unquote(raw_var), __rest_after_var__} = unquote(var_decode_ast(type, rest_var))
          {unquote(decoded_value), __rest_after_var__}
        end
    end
  end

  # ============================================================================
  # Inline Getter Macro Generation
  # ============================================================================

  defp generate_getter_macro(fixed_fields, var_fields, groups, field_offsets, endian) do
    # Header size for framed binaries (encode includes header by default)
    header_size = 8

    # Build a map of field_name => {module, offset} for fixed fields
    # Offsets include header_size since encode/1 includes header by default
    fixed_field_specs =
      Enum.map(fixed_fields, fn {name, _type_atom, _module, _opts} = field ->
        payload_offset = Map.get(field_offsets, name)
        framed_offset = payload_offset + header_size
        {name, {effective_module(field), framed_offset}}
      end)
      |> Map.new()

    payload_field_specs =
      Enum.map(fixed_fields, fn {name, _type_atom, _module, _opts} = field ->
        offset = Map.get(field_offsets, name)
        {name, {effective_module(field), offset}}
      end)
      |> Map.new()

    var_field_names = Enum.map(var_fields, fn {name, _, _, _} -> name end)
    group_names = Enum.map(groups, fn {name, _, _} -> name end)

    quote do
      @doc """
      Zero-copy field access macro.

      Expands at compile time to direct binary pattern matching.
      Handles null sentinel values, returning `nil` for null fields.

      By default, expects a framed binary (with header from `encode/1`).

      ## Options

      - `:header` — `true` (default) expects framed binary; `false` for payload-only
      - `:copy` — `true` to detach sub-binary results via `:binary.copy/1` when
        the field type implements `GridCodec.Type.getter_returns_binary?/0`
        (for example `:uuid`, fixed `char_array`). Other fields expand to the
        same code as `copy: false` — no extra allocation. Use only when you need
        to release the original refc binary while keeping the field value.

      ## Older writers

      Direct access reads each field at its offset in this codec's current
      fixed-block layout. It does not check the header's `block_length`. For a
      binary from an older writer whose fixed block is shorter, a field added
      since then reads whatever follows that writer's block (variable data or a
      group header), not `nil`. Use `decode/1` when binaries may come from an
      older version; it fills fields the writer did not have.

      ## Examples

          require #{inspect(__MODULE__)}

          # Framed binary (default)
          value = #{inspect(__MODULE__)}.get(binary, :price)

          # Payload only (from encode(struct, header: false))
          value = #{inspect(__MODULE__)}.get(payload, :price, header: false)

          # Detach sub-binary to release the original from memory
          uuid = #{inspect(__MODULE__)}.get(binary, :trace_id, copy: true)
      """
      defmacro get(binary_expr, field_name, opts \\ []) do
        # Choose offsets based on header option
        fixed_specs =
          if Keyword.get(opts, :header, true) do
            unquote(Macro.escape(fixed_field_specs))
          else
            unquote(Macro.escape(payload_field_specs))
          end

        var_fields = unquote(var_field_names)
        groups = unquote(group_names)
        endian = unquote(endian)
        module = __MODULE__
        copy = Keyword.get(opts, :copy, false)

        GridCodec.Struct.Compiler.__build_inline_getter__(
          binary_expr,
          field_name,
          fixed_specs,
          var_fields,
          groups,
          endian,
          module,
          copy
        )
      end
    end
  end

  @doc false
  def __build_inline_getter__(
        binary_expr,
        field_name,
        fixed_specs,
        var_fields,
        groups,
        endian,
        module,
        copy \\ false
      ) do
    case field_name do
      # Literal atom - inline the binary pattern
      name when is_atom(name) ->
        cond do
          Map.has_key?(fixed_specs, name) ->
            {type_module, offset} = Map.get(fixed_specs, name)

            raw_body =
              case binary_expr do
                {var_name, _, context} when is_atom(var_name) and is_atom(context) ->
                  type_module.getter_ast(offset, endian, binary_expr)

                _ ->
                  temp_var = Macro.var(:__binary__, __MODULE__)
                  temp_body = type_module.getter_ast(offset, endian, temp_var)

                  quote do
                    unquote(temp_var) = unquote(binary_expr)
                    unquote(temp_body)
                  end
              end

            if copy and GridCodec.Type.getter_returns_binary?(type_module) do
              wrap_with_binary_copy(raw_body)
            else
              raw_body
            end

          name in var_fields ->
            quote do
              raise ArgumentError,
                    "variable-length field #{inspect(unquote(name))} requires full decode"
            end

          name in groups ->
            quote do
              raise ArgumentError,
                    "group #{inspect(unquote(name))} requires full decode"
            end

          true ->
            quote do
              raise ArgumentError,
                    "unknown field: #{inspect(unquote(name))}"
            end
        end

      # Variable or expression - fall back to function
      _ ->
        quote do
          unquote(module).get(unquote(binary_expr), unquote(field_name))
        end
    end
  end

  @doc false
  def wrap_with_binary_copy(getter_ast) do
    # A call rather than an inline `case`: getters that never return nil
    # (char arrays) would otherwise get an unreachable `nil` clause, which the
    # Elixir 1.20+ type checker reports at every call site.
    quote do
      GridCodec.Binary.copy_field(unquote(getter_ast))
    end
  end

  defp generate_compare_macro(fixed_fields, var_fields, groups, field_offsets, endian) do
    header_size = 8

    fixed_field_specs =
      Enum.map(fixed_fields, fn {name, _type_atom, _module, _opts} = field ->
        payload_offset = Map.get(field_offsets, name)
        framed_offset = payload_offset + header_size
        {name, {effective_module(field), framed_offset, endian}}
      end)
      |> Map.new()

    payload_field_specs =
      Enum.map(fixed_fields, fn {name, _type_atom, _module, _opts} = field ->
        offset = Map.get(field_offsets, name)
        {name, {effective_module(field), offset, endian}}
      end)
      |> Map.new()

    var_field_names = Enum.map(var_fields, fn {name, _, _, _} -> name end)
    group_names = Enum.map(groups, fn {name, _, _} -> name end)

    quote do
      @doc """
      Compares a field from a binary against a value or another binary.

      Supports only fixed-size fields. Variable fields and groups require full decode.
      For fields with a `:wire_format` override, supply the right-hand value in
      the wire type's units, as returned by `get/2`.

      ## Options

      - `:header` - Binary includes header (default: `true`)
      - `:rhs` - `:value` (default) or `:binary` to compare against same field in rhs binary

      ## Older writers

      Direct access reads each field at its offset in this codec's current
      fixed-block layout. It does not check the header's `block_length`. For a
      binary from an older writer whose fixed block is shorter, a field added
      since then reads whatever follows that writer's block (variable data or a
      group header), not `nil`. Use `decode/1` when binaries may come from an
      older version; it fills fields the writer did not have.

      ## Examples

          require #{inspect(__MODULE__)}

          #{inspect(__MODULE__)}.compare(binary, :price, :>, 100)
          #{inspect(__MODULE__)}.compare(binary_a, :price, :<=, binary_b, rhs: :binary)
      """
      defmacro compare(binary_expr, field_name, op, rhs_expr, opts \\ []) do
        fixed_specs =
          if Keyword.get(opts, :header, true) do
            unquote(Macro.escape(fixed_field_specs))
          else
            unquote(Macro.escape(payload_field_specs))
          end

        var_fields = unquote(var_field_names)
        groups = unquote(group_names)

        GridCodec.Struct.Compiler.__build_inline_compare__(
          binary_expr,
          field_name,
          op,
          rhs_expr,
          opts,
          fixed_specs,
          var_fields,
          groups
        )
      end
    end
  end

  @doc false
  def __build_inline_compare__(
        binary_expr,
        field_name,
        op,
        rhs_expr,
        opts,
        fixed_specs,
        var_fields,
        groups
      ) do
    case field_name do
      name when is_atom(name) ->
        cond do
          Map.has_key?(fixed_specs, name) ->
            {type_module, offset, endian} = Map.get(fixed_specs, name)
            rhs_mode = Keyword.get(opts, :rhs, :value)

            lhs_binary_var = Macro.var(:__lhs_binary__, __MODULE__)
            rhs_expr_var = Macro.var(:__rhs_expr__, __MODULE__)
            lhs_value_var = Macro.var(:__lhs_value__, __MODULE__)
            rhs_value_var = Macro.var(:__rhs_value__, __MODULE__)

            rhs_value_ast =
              if rhs_mode == :binary do
                quote do
                  unquote(type_module).get_value(
                    unquote(rhs_expr_var),
                    unquote(offset),
                    unquote(endian)
                  )
                end
              else
                rhs_expr_var
              end

            quote do
              unquote(lhs_binary_var) = unquote(binary_expr)
              unquote(rhs_expr_var) = unquote(rhs_expr)

              unquote(lhs_value_var) =
                unquote(type_module).get_value(
                  unquote(lhs_binary_var),
                  unquote(offset),
                  unquote(endian)
                )

              unquote(rhs_value_var) = unquote(rhs_value_ast)

              GridCodec.compare_values(
                unquote(type_module),
                unquote(lhs_value_var),
                unquote(op),
                unquote(rhs_value_var)
              )
            end

          name in var_fields ->
            quote do
              raise ArgumentError,
                    "variable-length field #{inspect(unquote(name))} requires full decode"
            end

          name in groups ->
            quote do
              raise ArgumentError,
                    "group #{inspect(unquote(name))} requires full decode"
            end

          true ->
            quote do
              raise ArgumentError, "unknown field: #{inspect(unquote(name))}"
            end
        end

      _ ->
        raise CompileError,
          description:
            "compare/5 requires a literal atom field name for compile-time specialization"
    end
  end

  # ============================================================================
  # Pattern Matching Macro Generation
  # ============================================================================
  #
  # IMPORTANT: The match macro returns RAW binary values, not decoded values.
  # For nullable fields, this means sentinel values are returned, NOT nil.
  #
  # Current behavior:
  # - Literal `nil` in patterns is rewritten to the field's null sentinel bytes
  #
  # Future improvements (requires Elixir 1.17+ gradual typing):
  # - Type annotations that would make `is_nil(value)` emit a warning
  # - The matched values are never nil, so `is_nil(value)` is always false
  #
  # For null-safe access, users should use get/2 instead.
  # ============================================================================

  defp generate_match_macro(fixed_fields, field_offsets, block_length, endian) do
    field_info =
      Enum.map(fixed_fields, fn {name, type_atom, module, _opts} ->
        offset = Map.get(field_offsets, name)
        size = module.size()
        {name, type_atom, module, offset, size}
      end)

    quote do
      @doc """
      Pattern matching macro for binary data.

      By default, expects a framed binary (with header from `encode/1`).
      Use `header: false` option for payload-only binaries.

      ## ⚠️  Important: Raw Values

      **The `match` macro extracts raw binary values, NOT decoded values.**

      For nullable fields, the raw sentinel value is returned instead of `nil`:
      - For unsigned integers: all 1s (e.g., `0xFFFFFFFF` for u32)
      - For signed integers: minimum value (e.g., `-9223372036854775808` for i64)
      - For UUIDs: all zeros (`<<0::128>>`)

      If you need null-aware access, use `get/2` instead:

          # get/2 returns nil for null fields
          price = #{inspect(__MODULE__)}.get(binary, :price)  # nil if null

          # match/1 returns sentinel value for null fields
          case binary do
            #{inspect(__MODULE__)}.match(price: p) -> p  # 0xFFFFFFFFFFFFFFFF if null!
          end

      Literal `nil` in patterns is rewritten at compile time to the field's
      null sentinel representation:

          # Matches when price is encoded as null sentinel
          #{inspect(__MODULE__)}.match(price: nil)

      ## Older writers

      Direct access reads each field at its offset in this codec's current
      fixed-block layout. It does not check the header's `block_length`. For a
      binary from an older writer whose fixed block is shorter, a field added
      since then reads whatever follows that writer's block (variable data or a
      group header), not `nil`. Use `decode/1` when binaries may come from an
      older version; it fills fields the writer did not have.

      ## Examples

          require #{inspect(__MODULE__)}

          # Framed binary (default) - works with encode/1
          case binary do
            #{inspect(__MODULE__)}.match(id: id) when id > 100 ->
              {:high, id}
            _ ->
              :other
          end

          # Payload only - works with encode(struct, header: false)
          case payload do
            #{inspect(__MODULE__)}.match([id: id], header: false) ->
              {:found, id}
          end
      """
      defmacro match(field_bindings \\ [], opts \\ []) do
        field_info = unquote(Macro.escape(field_info))
        block_length = unquote(block_length)
        endian = unquote(endian)
        has_header = Keyword.get(opts, :header, true)

        GridCodec.Struct.Compiler.__build_match_pattern__(
          field_bindings,
          field_info,
          block_length,
          endian,
          has_header
        )
      end

      @doc """
      Encodes an Elixir value to its binary field representation.

      Use this to pre-encode values for pinning in match patterns on
      custom types (decimal, etc.) where the Elixir value differs from
      the binary encoding.

          require #{inspect(__MODULE__)}

          encoded = #{inspect(__MODULE__)}.encode_field(:price, Decimal.new("123.45"))
          case binary do
            #{inspect(__MODULE__)}.match(price: ^encoded) -> :found
            _ -> :not_found
          end
      """
      defmacro encode_field(field_name, value) do
        field_info = unquote(Macro.escape(field_info))

        GridCodec.Struct.Compiler.__build_encode_field__(field_name, value, field_info)
      end
    end
  end

  @doc false
  def __build_encode_field__(field_name, value, field_info) do
    case Enum.find(field_info, fn {name, _, _, _, _} -> name == field_name end) do
      nil ->
        raise ArgumentError, "unknown field: #{inspect(field_name)}"

      {_name, _type_atom, type_module, _offset, size} ->
        if function_exported?(type_module, :encode_value, 1) do
          quote do: unquote(type_module).encode_value(unquote(value))
        else
          quote do
            value = unquote(value)

            case unquote(size) do
              1 -> <<value::8>>
              2 -> <<value::little-16>>
              4 -> <<value::little-32>>
              8 -> <<value::little-64>>
              n -> <<value::binary-size(n)>>
            end
          end
        end
    end
  end

  @doc false
  def __build_match_pattern__(
        field_bindings,
        field_info,
        _block_length,
        endian,
        has_header \\ true
      ) do
    requested_fields = Keyword.keys(field_bindings)
    available_fields = Enum.map(field_info, fn {name, _, _, _, _} -> name end)

    unknown = requested_fields -- available_fields

    if unknown != [] do
      raise ArgumentError,
            "unknown or non-matchable fields: #{inspect(unknown)}. " <>
              "Available fixed fields: #{inspect(available_fields)}"
    end

    # Header offset: 8 bytes for framed binaries, 0 for payload-only
    header_offset = if has_header, do: 8, else: 0

    # OPTIMIZATION: Only iterate requested fields, not all fields
    # This coalesces consecutive unrequested fields into single skip segments
    requested_fields =
      field_info
      |> Enum.filter(fn {name, _, _, _, _} -> Keyword.has_key?(field_bindings, name) end)
      |> Enum.sort_by(fn {_, _, _, offset, _} -> offset end)

    {segments, _} =
      Enum.reduce(requested_fields, {[], 0}, fn {name, type_atom, type_module, offset, size},
                                                {segs, current_pos} ->
        # Add header offset to all field offsets
        adjusted_offset = offset + header_offset

        # Add single coalesced skip segment if there's a gap
        segs =
          if adjusted_offset > current_pos do
            skip_size = adjusted_offset - current_pos
            skip_seg = quote do: _ :: binary - size(unquote(skip_size))
            segs ++ [skip_seg]
          else
            segs
          end

        # Add binding or literal pattern for the requested field
        value = Keyword.fetch!(field_bindings, name)
        seg = build_typed_pattern(value, type_atom, type_module, size, endian)

        {segs ++ [seg], adjusted_offset + size}
      end)

    final_segments = segments ++ [quote(do: _ :: binary)]

    quote do
      <<unquote_splicing(final_segments)>>
    end
  end

  defp build_typed_pattern(value, type_atom, type_module, size, endian) do
    # If value is a compile-time literal, encode it and embed directly in the pattern.
    # If value is a pin (^var), pass through for primitive types or auto-encode for
    # custom types (decimal, etc.) that need conversion from Elixir values to binary.
    # If value is a variable, generate a binding pattern.
    #
    # Examples:
    #   match([is_authenticated: true])  -> <<..., 1::8, ...>>
    #   match([status: :active])         -> <<..., 0::8, ...>>   (enum at compile time)
    #   match([amount: 5000])            -> <<..., 5000::little-64, ...>>
    #   match([id: var])                 -> <<..., var::binary-16, ...>>
    #   match([status: ^s])              -> <<..., ^s::8, ...>>  (pin, primitive)
    #   match([price: ^p])               -> <<..., ^(Decimal.encode_value(p))::binary-9, ...>>
    #
    case value do
      {:^, _, [_inner]} ->
        build_binding_pattern(value, size, endian)

      _ ->
        case encode_literal_for_pattern(value, type_atom, type_module, endian) do
          {:ok, encoded} ->
            build_literal_pattern(encoded, size, endian)

          :not_literal ->
            build_binding_pattern(value, size, endian)
        end
    end
  end

  # Try to encode a literal value at compile time for pattern embedding
  defp encode_literal_for_pattern(value, type_atom, type_module, endian) do
    # Order matters: nil is an atom in Elixir, so handle is_nil/1 before is_atom/1.
    # The gradual type checker may flag redundant nil checks; we keep them for readers.
    cond do
      # Nil literal -> encode field null sentinel bytes at compile time
      is_nil(value) ->
        {:ok, null_binary_for_type(type_module, endian)}

      # Already an integer literal
      is_integer(value) ->
        {:ok, value}

      # Boolean literals -> encode as 1/0
      value === true ->
        {:ok, 1}

      value === false ->
        {:ok, 0}

      # Atom literal (could be enum value); nil handled above
      is_atom(value) ->
        encode_atom_for_pattern(value, type_atom, type_module)

      # Binary literal (for UUID, etc.)
      is_binary(value) ->
        {:ok, value}

      # Not a literal (probably a variable AST node)
      true ->
        :not_literal
    end
  end

  # Encode atom value using type module if it's an enum
  defp encode_atom_for_pattern(value, _type_atom, type_module) do
    # Check if the type module is an enum with to_integer/1
    if function_exported?(type_module, :to_integer, 1) do
      try do
        {:ok, type_module.to_integer(value)}
      rescue
        ArgumentError -> :not_literal
      end
    else
      :not_literal
    end
  end

  # Generate pattern with literal value embedded (zero-copy match)
  defp build_literal_pattern(value, size, endian) when is_integer(value) do
    case {size, endian} do
      {1, _} -> quote do: unquote(value) :: 8
      {2, :little} -> quote do: unquote(value) :: little - 16
      {2, :big} -> quote do: unquote(value) :: big - 16
      {4, :little} -> quote do: unquote(value) :: little - 32
      {4, :big} -> quote do: unquote(value) :: big - 32
      {8, :little} -> quote do: unquote(value) :: little - 64
      {8, :big} -> quote do: unquote(value) :: big - 64
      {16, _} -> quote do: unquote(value) :: binary - size(16)
      {_, _} -> quote do: unquote(value) :: binary - size(unquote(size))
    end
  end

  # For binary literals (UUID, etc.)
  defp build_literal_pattern(value, size, _endian) when is_binary(value) do
    if byte_size(value) == size do
      quote do: unquote(value)
    else
      raise ArgumentError,
            "Binary literal size #{byte_size(value)} doesn't match field size #{size}"
    end
  end

  # Generate pattern with variable binding (for extraction)
  defp build_binding_pattern(var, size, endian) do
    case {size, endian} do
      {1, _} -> quote do: unquote(var) :: 8
      {2, :little} -> quote do: unquote(var) :: little - 16
      {2, :big} -> quote do: unquote(var) :: big - 16
      {4, :little} -> quote do: unquote(var) :: little - 32
      {4, :big} -> quote do: unquote(var) :: big - 32
      {8, :little} -> quote do: unquote(var) :: little - 64
      {8, :big} -> quote do: unquote(var) :: big - 64
      {16, _} -> quote do: unquote(var) :: binary - size(16)
      {_, _} -> quote do: unquote(var) :: binary - size(unquote(size))
    end
  end

  # ============================================================================
  # Field Spec Macro Generation
  # ============================================================================

  defp generate_field_macro(fixed_fields, var_fields, groups, field_offsets, endian) do
    # Header size for framed binaries
    header_size = 8

    # Build field specs map: %{field_name => {type_module, offset, endian} | {:variable, name}}
    # Uses effective_module to respect wire_format: overrides.
    # Offsets include header_size since encode/1 includes header by default
    fixed_specs =
      Enum.map(fixed_fields, fn {name, _type_atom, _module, _opts} = field ->
        payload_offset = Map.get(field_offsets, name)
        framed_offset = payload_offset + header_size
        {name, {effective_module(field), framed_offset, endian}}
      end)

    # Match metadata: includes wire module, domain module, size for GridCodec.Match
    match_meta =
      Enum.map(fixed_fields, fn {name, _type_atom, module, _opts} = field ->
        wire_mod = effective_module(field)
        payload_offset = Map.get(field_offsets, name)
        framed_offset = payload_offset + header_size

        {name,
         %{
           wire_module: wire_mod,
           domain_module: module,
           offset: framed_offset,
           payload_offset: payload_offset,
           size: wire_mod.size(),
           endian: endian
         }}
      end)
      |> Map.new()

    var_specs =
      Enum.map(var_fields, fn {name, _type, _module, _opts} ->
        {name, {:variable, name}}
      end)

    group_specs =
      Enum.map(groups, fn {name, _block, _opts} ->
        {name, {:group, name}}
      end)

    all_specs = Map.new(fixed_specs ++ var_specs ++ group_specs)

    payload_fixed_specs =
      Enum.map(fixed_fields, fn {name, _type_atom, _module, _opts} = field ->
        payload_offset = Map.get(field_offsets, name)
        {name, {effective_module(field), payload_offset, endian}}
      end)
      |> Map.new()

    quote do
      @doc false
      def __field_specs__(opts \\ []) do
        fixed =
          if Keyword.get(opts, :header, true) do
            unquote(Macro.escape(Map.new(fixed_specs)))
          else
            unquote(Macro.escape(payload_fixed_specs))
          end

        var = unquote(Macro.escape(Map.new(var_specs)))
        grp = unquote(Macro.escape(Map.new(group_specs)))
        Map.merge(fixed, Map.merge(var, grp))
      end

      @doc false
      def __match_meta__ do
        unquote(Macro.escape(match_meta))
      end

      @doc """
      Returns a field spec for use with `GridCodec.get/2`.

      The macro expands at compile time to a tuple containing the type module,
      offset, and endianness. This enables efficient field access:

          value = GridCodec.get(binary, #{inspect(__MODULE__)}.field(:field_name))

      For fixed-size fields, returns `{type_module, offset, endian}`.
      For variable-length fields, returns `{:variable, field_name}`.
      For groups, returns `{:group, group_name}`.
      """
      defmacro field(name) do
        specs = unquote(Macro.escape(all_specs))

        case Map.get(specs, name) do
          nil ->
            raise ArgumentError,
                  "Unknown field #{inspect(name)}. Available: #{inspect(Map.keys(specs))}"

          spec ->
            Macro.escape(spec)
        end
      end
    end
  end

  # ============================================================================
  # Lifecycle Hook Generation
  # ============================================================================

  defp generate_lifecycle_helpers(module, before_encode_hook?, after_decode_hook?) do
    before_encode_ast =
      if before_encode_hook? do
        quote do
          defp __gridcodec_before_encode__(%unquote(module){} = struct, header) do
            GridCodec.Struct.Lifecycle.normalize_before_encode(
              unquote(module),
              before_encode(struct, header)
            )
          end
        end
      else
        quote do
          defmacrop __gridcodec_before_encode__(struct, _header) do
            quote do: {:ok, unquote(struct)}
          end
        end
      end

    after_decode_ast =
      if after_decode_hook? do
        quote do
          defp __gridcodec_after_decode_result__({:ok, %unquote(module){} = struct}, header) do
            GridCodec.Struct.Lifecycle.normalize_after_decode(
              unquote(module),
              after_decode(struct, header)
            )
          end

          defp __gridcodec_after_decode_result__(other, _header), do: other
        end
      else
        quote do
          defmacrop __gridcodec_after_decode_result__(result, _header) do
            result
          end
        end
      end

    quote do
      unquote(before_encode_ast)
      unquote(after_decode_ast)
    end
  end

  # ============================================================================
  # Encode/Decode API Generation (extracted to reduce __before_compile__ complexity)
  # ============================================================================

  # credo:disable-for-next-line Credo.Check.Refactor.FunctionArity
  defp generate_encode_api(
         module,
         type_name,
         schema_id,
         template_id,
         telemetry?,
         min_duration,
         generate_typespec,
         validation_active,
         _before_encode_hook?,
         encode_doc_telemetry,
         encode_doc_plain
       ) do
    telemetry_meta = %{
      module: module,
      type_name: type_name,
      schema_id: schema_id,
      template_id: template_id
    }

    if telemetry? do
      quote do
        @doc unquote(Macro.escape(encode_doc_telemetry))
        if unquote(generate_typespec) do
          @spec encode(t(), keyword()) ::
                  {:ok, binary()}
                  | {:error, GridCodec.ValidationError.t() | GridCodec.ValidationErrors.t()}
        end

        def encode(struct, opts \\ [])

        def encode(%unquote(module){} = struct, []) do
          unquote(
            if validation_active do
              quote do
                with {:ok, struct} <-
                       __gridcodec_before_encode__(struct, @__gridcodec_header_info__) do
                  case __validate__(struct) do
                    :ok ->
                      try do
                        start = :erlang.monotonic_time()
                        payload = encode_payload(struct)
                        binary = <<@__gridcodec_header__::binary, payload::binary>>
                        duration = :erlang.monotonic_time() - start

                        if duration >= unquote(min_duration) do
                          :telemetry.execute(
                            [:grid_codec, :encode],
                            %{duration: duration, bytes: byte_size(binary)},
                            unquote(Macro.escape(telemetry_meta))
                          )
                        end

                        {:ok, binary}
                      rescue
                        e in GridCodec.ValidationError ->
                          {:error, e}

                        e in ArgumentError ->
                          msg = Exception.message(e)

                          {:error,
                           GridCodec.ValidationError.cast_error(
                             unquote(module),
                             GridCodec.ValidationError.field_from_argument_error(msg),
                             :encode,
                             nil,
                             msg
                           )}
                      end

                    {:error, error} ->
                      {:error, error}
                  end
                end
              end
            else
              quote do
                with {:ok, struct} <-
                       __gridcodec_before_encode__(struct, @__gridcodec_header_info__) do
                  try do
                    start = :erlang.monotonic_time()
                    payload = encode_payload(struct)
                    binary = <<@__gridcodec_header__::binary, payload::binary>>
                    duration = :erlang.monotonic_time() - start

                    if duration >= unquote(min_duration) do
                      :telemetry.execute(
                        [:grid_codec, :encode],
                        %{duration: duration, bytes: byte_size(binary)},
                        unquote(Macro.escape(telemetry_meta))
                      )
                    end

                    {:ok, binary}
                  rescue
                    e in GridCodec.ValidationError ->
                      {:error, e}

                    e in ArgumentError ->
                      msg = Exception.message(e)

                      {:error,
                       GridCodec.ValidationError.cast_error(
                         unquote(module),
                         GridCodec.ValidationError.field_from_argument_error(msg),
                         :encode,
                         nil,
                         msg
                       )}
                  end
                end
              end
            end
          )
        end

        def encode(%unquote(module){} = struct, opts) do
          unquote(
            if validation_active do
              quote do
                header? = Keyword.get(opts, :header, true)
                hook_header = if header?, do: @__gridcodec_header_info__, else: nil

                with {:ok, struct} <- __gridcodec_before_encode__(struct, hook_header) do
                  case __validate__(struct) do
                    :ok ->
                      try do
                        start = :erlang.monotonic_time()

                        binary =
                          if header? do
                            payload = encode_payload(struct)
                            <<@__gridcodec_header__::binary, payload::binary>>
                          else
                            encode_payload(struct)
                          end

                        duration = :erlang.monotonic_time() - start

                        if duration >= unquote(min_duration) do
                          :telemetry.execute(
                            [:grid_codec, :encode],
                            %{duration: duration, bytes: byte_size(binary)},
                            unquote(Macro.escape(telemetry_meta))
                          )
                        end

                        {:ok, binary}
                      rescue
                        e in GridCodec.ValidationError ->
                          {:error, e}

                        e in ArgumentError ->
                          msg = Exception.message(e)

                          {:error,
                           GridCodec.ValidationError.cast_error(
                             unquote(module),
                             GridCodec.ValidationError.field_from_argument_error(msg),
                             :encode,
                             nil,
                             msg
                           )}
                      end

                    {:error, error} ->
                      {:error, error}
                  end
                end
              end
            else
              quote do
                header? = Keyword.get(opts, :header, true)
                hook_header = if header?, do: @__gridcodec_header_info__, else: nil

                with {:ok, struct} <- __gridcodec_before_encode__(struct, hook_header) do
                  try do
                    start = :erlang.monotonic_time()

                    binary =
                      if header? do
                        payload = encode_payload(struct)
                        <<@__gridcodec_header__::binary, payload::binary>>
                      else
                        encode_payload(struct)
                      end

                    duration = :erlang.monotonic_time() - start

                    if duration >= unquote(min_duration) do
                      :telemetry.execute(
                        [:grid_codec, :encode],
                        %{duration: duration, bytes: byte_size(binary)},
                        unquote(Macro.escape(telemetry_meta))
                      )
                    end

                    {:ok, binary}
                  rescue
                    e in GridCodec.ValidationError ->
                      {:error, e}

                    e in ArgumentError ->
                      msg = Exception.message(e)

                      {:error,
                       GridCodec.ValidationError.cast_error(
                         unquote(module),
                         GridCodec.ValidationError.field_from_argument_error(msg),
                         :encode,
                         nil,
                         msg
                       )}
                  end
                end
              end
            end
          )
        end
      end
    else
      quote do
        @doc unquote(Macro.escape(encode_doc_plain))
        if unquote(generate_typespec) do
          @spec encode(t(), keyword()) ::
                  {:ok, binary()}
                  | {:error, GridCodec.ValidationError.t() | GridCodec.ValidationErrors.t()}
        end

        def encode(struct, opts \\ [])

        def encode(%unquote(module){} = struct, []) do
          unquote(
            if validation_active do
              quote do
                with {:ok, struct} <-
                       __gridcodec_before_encode__(struct, @__gridcodec_header_info__) do
                  case __validate__(struct) do
                    :ok ->
                      try do
                        payload = encode_payload(struct)
                        {:ok, <<@__gridcodec_header__::binary, payload::binary>>}
                      rescue
                        e in GridCodec.ValidationError ->
                          {:error, e}

                        e in ArgumentError ->
                          msg = Exception.message(e)

                          {:error,
                           GridCodec.ValidationError.cast_error(
                             unquote(module),
                             GridCodec.ValidationError.field_from_argument_error(msg),
                             :encode,
                             nil,
                             msg
                           )}
                      end

                    {:error, error} ->
                      {:error, error}
                  end
                end
              end
            else
              quote do
                with {:ok, struct} <-
                       __gridcodec_before_encode__(struct, @__gridcodec_header_info__) do
                  try do
                    payload = encode_payload(struct)
                    {:ok, <<@__gridcodec_header__::binary, payload::binary>>}
                  rescue
                    e in GridCodec.ValidationError ->
                      {:error, e}

                    e in ArgumentError ->
                      msg = Exception.message(e)

                      {:error,
                       GridCodec.ValidationError.cast_error(
                         unquote(module),
                         GridCodec.ValidationError.field_from_argument_error(msg),
                         :encode,
                         nil,
                         msg
                       )}
                  end
                end
              end
            end
          )
        end

        def encode(%unquote(module){} = struct, opts) do
          unquote(
            if validation_active do
              quote do
                header? = Keyword.get(opts, :header, true)
                hook_header = if header?, do: @__gridcodec_header_info__, else: nil

                with {:ok, struct} <- __gridcodec_before_encode__(struct, hook_header) do
                  case __validate__(struct) do
                    :ok ->
                      try do
                        binary =
                          if header? do
                            payload = encode_payload(struct)
                            <<@__gridcodec_header__::binary, payload::binary>>
                          else
                            encode_payload(struct)
                          end

                        {:ok, binary}
                      rescue
                        e in GridCodec.ValidationError ->
                          {:error, e}

                        e in ArgumentError ->
                          msg = Exception.message(e)

                          {:error,
                           GridCodec.ValidationError.cast_error(
                             unquote(module),
                             GridCodec.ValidationError.field_from_argument_error(msg),
                             :encode,
                             nil,
                             msg
                           )}
                      end

                    {:error, error} ->
                      {:error, error}
                  end
                end
              end
            else
              quote do
                header? = Keyword.get(opts, :header, true)
                hook_header = if header?, do: @__gridcodec_header_info__, else: nil

                with {:ok, struct} <- __gridcodec_before_encode__(struct, hook_header) do
                  try do
                    binary =
                      if header? do
                        payload = encode_payload(struct)
                        <<@__gridcodec_header__::binary, payload::binary>>
                      else
                        encode_payload(struct)
                      end

                    {:ok, binary}
                  rescue
                    e in GridCodec.ValidationError ->
                      {:error, e}

                    e in ArgumentError ->
                      msg = Exception.message(e)

                      {:error,
                       GridCodec.ValidationError.cast_error(
                         unquote(module),
                         GridCodec.ValidationError.field_from_argument_error(msg),
                         :encode,
                         nil,
                         msg
                       )}
                  end
                end
              end
            end
          )
        end
      end
    end
  end

  # credo:disable-for-next-line Credo.Check.Refactor.CyclomaticComplexity
  defp generate_decode_api(
         module,
         type_name,
         schema_id,
         template_id,
         telemetry?,
         min_duration,
         validation_active,
         decode_doc_telemetry,
         decode_doc_plain
       ) do
    maybe_validate_fn = generate_maybe_validate_decoded_result_fn(validation_active)

    telemetry_meta = %{
      module: module,
      type_name: type_name,
      schema_id: schema_id,
      template_id: template_id
    }

    if telemetry? do
      quote do
        @doc unquote(Macro.escape(decode_doc_telemetry))
        def decode(binary, opts \\ [])

        def decode(binary, []) when is_binary(binary) do
          start = :erlang.monotonic_time()

          result =
            case decode_codec_header(binary) do
              {:ok, header, payload} ->
                payload
                |> decode_versioned_payload(header)
                |> __gridcodec_after_decode_result__(header)

              {:error, _} = error ->
                error
            end

          duration = :erlang.monotonic_time() - start

          if duration >= unquote(min_duration) do
            :telemetry.execute(
              [:grid_codec, :decode],
              %{duration: duration, bytes: byte_size(binary)},
              unquote(Macro.escape(telemetry_meta))
            )
          end

          result
        end

        def decode(binary, opts) when is_binary(binary) do
          start = :erlang.monotonic_time()

          result =
            if Keyword.get(opts, :header, true) do
              case decode_codec_header(binary) do
                {:ok, header, payload} ->
                  payload
                  |> decode_versioned_payload(header)
                  |> __gridcodec_after_decode_result__(header)

                {:error, _} = error ->
                  error
              end
            else
              decode_payload_with_optional_header(binary, opts)
            end

          duration = :erlang.monotonic_time() - start

          if duration >= unquote(min_duration) do
            :telemetry.execute(
              [:grid_codec, :decode],
              %{duration: duration, bytes: byte_size(binary)},
              unquote(Macro.escape(telemetry_meta))
            )
          end

          __maybe_validate_decoded_result__(result, binary, opts)
        end

        unquote(maybe_validate_fn)
      end
    else
      quote do
        @doc unquote(Macro.escape(decode_doc_plain))
        def decode(binary, opts \\ [])

        def decode(binary, []) when is_binary(binary) do
          case decode_codec_header(binary) do
            {:ok, header, payload} ->
              payload
              |> decode_versioned_payload(header)
              |> __gridcodec_after_decode_result__(header)

            {:error, _} = error ->
              error
          end
        end

        def decode(binary, opts) when is_binary(binary) do
          result =
            if Keyword.get(opts, :header, true) do
              case decode_codec_header(binary) do
                {:ok, header, payload} ->
                  payload
                  |> decode_versioned_payload(header)
                  |> __gridcodec_after_decode_result__(header)

                {:error, _} = error ->
                  error
              end
            else
              decode_payload_with_optional_header(binary, opts)
            end

          __maybe_validate_decoded_result__(result, binary, opts)
        end

        unquote(maybe_validate_fn)
      end
    end
  end

  defp generate_maybe_validate_decoded_result_fn(validation_active) do
    validate_both_ast = decode_validate_both_on_ok_ast(validation_active)

    quote do
      defp __maybe_validate_decoded_result__(result, binary, opts) do
        case Keyword.get(opts, :validate, :none) do
          mode when mode in [false, :none] ->
            result

          mode when mode in [true, :decoded] ->
            case result do
              {:ok, struct} -> validate_struct(struct)
              other -> other
            end

          :binary ->
            case result do
              {:ok, struct} ->
                case validate_binary(binary,
                       header: Keyword.get(opts, :header, true),
                       __gridcodec_header__: Keyword.get(opts, :__gridcodec_header__)
                     ) do
                  :ok -> {:ok, struct}
                  {:error, _} = error -> error
                end

              other ->
                other
            end

          :both ->
            unquote(validate_both_ast)

          _ ->
            result
        end
      end
    end
  end

  # When validation_active is false, struct validators are a no-op and post-decode
  # validate_binary/2 on an already-decoded binary cannot fail; :both matches :binary.
  defp decode_validate_both_on_ok_ast(true) do
    quote do
      case result do
        {:ok, struct} ->
          errors =
            __errors_from_validation_result__(
              validate_binary(binary,
                header: Keyword.get(opts, :header, true),
                __gridcodec_header__: Keyword.get(opts, :__gridcodec_header__)
              )
            ) ++ __errors_from_validation_result__(validate_struct(struct))

          errors = __dedupe_validation_errors__(errors)

          case __validation_error_result__(errors) do
            :ok -> {:ok, struct}
            {:error, error} -> {:error, error}
          end

        other ->
          other
      end
    end
  end

  defp decode_validate_both_on_ok_ast(false) do
    quote do
      case result do
        {:ok, struct} ->
          case validate_binary(binary,
                 header: Keyword.get(opts, :header, true),
                 __gridcodec_header__: Keyword.get(opts, :__gridcodec_header__)
               ) do
            :ok -> {:ok, struct}
            {:error, _} = error -> error
          end

        other ->
          other
      end
    end
  end

  # ============================================================================
  # Validation Generation
  # ============================================================================

  defp normalize_validations(raw_validations, fields, module) do
    field_lookup = Map.new(fields, fn {name, _type, _mod, _opts} = field -> {name, field} end)

    Enum.with_index(raw_validations, 1)
    |> Enum.map(fn {{validator, opts}, idx} ->
      normalize_validation(validator, opts, idx, field_lookup, module)
    end)
  end

  defp normalize_validation(%{kind: :compare} = validator, opts, idx, field_lookup, _module) do
    lhs = Map.fetch!(validator, :lhs)
    lhs_field = Map.fetch!(field_lookup, lhs)
    rhs = Map.fetch!(validator, :rhs)
    rhs_field = if is_atom(rhs), do: Map.get(field_lookup, rhs), else: nil
    allow_nil? = inferred_allow_nil?(validator, [lhs_field, rhs_field])

    %{
      name: Keyword.get(opts, :name, :"validation_#{idx}"),
      category: Keyword.get(opts, :category, :validation),
      kind: :compare,
      lhs: lhs,
      rhs: rhs,
      rhs_field?: rhs_field != nil,
      op: Map.fetch!(validator, :op),
      allow_nil?: allow_nil?,
      compare_module: elem(lhs_field, 2),
      supports: validation_supports(lhs_field)
    }
    |> ensure_binary_support(lhs_field, rhs_field)
  end

  defp normalize_validation(%{kind: :present} = validator, opts, idx, field_lookup, _module) do
    field = Map.fetch!(field_lookup, Map.fetch!(validator, :field))

    %{
      name: Keyword.get(opts, :name, :"validation_#{idx}"),
      category: Keyword.get(opts, :category, :validation),
      kind: :present,
      field: elem(field, 0),
      supports: validation_supports(field)
    }
  end

  defp normalize_validation(%{kind: :one_of} = validator, opts, idx, field_lookup, _module) do
    field = Map.fetch!(field_lookup, Map.fetch!(validator, :field))
    allow_nil? = inferred_allow_nil?(validator, [field])

    %{
      name: Keyword.get(opts, :name, :"validation_#{idx}"),
      category: Keyword.get(opts, :category, :validation),
      kind: :one_of,
      field: elem(field, 0),
      allowed: Map.fetch!(validator, :allowed),
      allow_nil?: allow_nil?,
      supports: validation_supports(field)
    }
  end

  defp normalize_validation(%{kind: :expr} = validator, opts, idx, field_lookup, _module) do
    expr = Map.fetch!(validator, :expr)
    refs = GridCodec.Match.find_field_refs(expr, MapSet.new(Map.keys(field_lookup)))

    %{
      name: Keyword.get(opts, :name, :"validation_#{idx}"),
      category: Keyword.get(opts, :category, :invariant),
      kind: :expr,
      expr: expr,
      refs: refs,
      supports: [:decoded]
    }
  end

  defp normalize_validation(fun, opts, idx, _field_lookup, _module) do
    %{
      name: Keyword.get(opts, :name, :"validation_#{idx}"),
      category: Keyword.get(opts, :category, :validation),
      kind: :function,
      fun: fun,
      supports: [:decoded]
    }
  end

  defp validation_supports({_name, _type_atom, _module, opts} = field) do
    wire_module = effective_module(field)

    if wire_module.size() != :variable and function_exported?(wire_module, :getter_ast, 3) and
         not Keyword.get(opts, :__validation_binary_unsupported__, false) do
      [:decoded, :binary]
    else
      [:decoded]
    end
  end

  defp ensure_binary_support(validation, lhs_field, rhs_field) do
    lhs_binary? = :binary in validation_supports(lhs_field)
    rhs_binary? = rhs_field == nil or :binary in validation_supports(rhs_field)
    supports = if lhs_binary? and rhs_binary?, do: [:decoded, :binary], else: [:decoded]
    %{validation | supports: supports}
  end

  defp inferred_allow_nil?(validator, referenced_fields) do
    if Map.has_key?(validator, :allow_nil?) do
      Map.fetch!(validator, :allow_nil?)
    else
      not Enum.all?(Enum.reject(referenced_fields, &is_nil/1), &required_field?/1)
    end
  end

  defp required_field?({_name, _type_atom, _module, opts}) do
    Keyword.get(opts, :presence, :optional) == :required
  end

  defp public_validation_metadata(validations) do
    Enum.map(validations, fn validation ->
      validation
      |> Map.drop([:fun, :expr, :compare_module, :rhs_field?])
      |> then(fn meta ->
        case validation do
          %{kind: :expr, expr: expr} -> Map.put(meta, :source, Macro.to_string(expr))
          %{kind: :function, fun: fun} -> Map.put(meta, :source, inspect(fun))
          _ -> meta
        end
      end)
    end)
  end

  defp validation_field_var(field), do: Macro.var(field, GridCodec.Match)

  defp validation_field_refs(validations) do
    validations
    |> Enum.flat_map(fn
      %{kind: :compare, rhs_field?: true, lhs: lhs, rhs: rhs} -> [lhs, rhs]
      %{kind: :compare, lhs: lhs} -> [lhs]
      %{kind: :present, field: field} -> [field]
      %{kind: :one_of, field: field} -> [field]
      %{kind: :expr, refs: refs} -> refs
      _ -> []
    end)
    |> Enum.uniq()
  end

  defp decoded_validation_binding_ast(field) do
    var = validation_field_var(field)

    quote do
      unquote(var) = :maps.get(unquote(field), data)
    end
  end

  defp binary_validation_binding_ast(field, field_lookup, field_offsets, endian) do
    field_meta = Map.fetch!(field_lookup, field)
    getter_module = effective_module(field_meta)
    offset = Map.fetch!(field_offsets, field)
    getter = getter_module.getter_ast(offset, endian, quote(do: binary))
    var = validation_field_var(field)

    quote do
      unquote(var) = unquote(getter)
    end
  end

  defp decoded_validation_ast(%{kind: :compare} = validation, module, acc_ast) do
    rhs_ast =
      if validation.rhs_field? do
        validation_field_var(validation.rhs)
      else
        Macro.escape(validation.rhs)
      end

    comparison_ast =
      comparison_pass_ast(validation, validation_field_var(validation.lhs), quote(do: rhs_value))

    nil_check_ast = compare_nil_check_ast(validation)

    quote do
      rhs_value = unquote(rhs_ast)

      if unquote(nil_check_ast) do
        unquote(acc_ast)
      else
        if unquote(comparison_ast) do
          unquote(acc_ast)
        else
          [
            unquote(
              validation_error_ast(
                module,
                validation,
                "expected #{validation.lhs} #{validation.op} #{inspect(validation.rhs)}"
              )
            )
            | unquote(acc_ast)
          ]
        end
      end
    end
  end

  defp decoded_validation_ast(%{kind: :present} = validation, module, acc_ast) do
    quote do
      if is_nil(unquote(validation_field_var(validation.field))) do
        [
          unquote(validation_error_ast(module, validation, "#{validation.field} must be present"))
          | unquote(acc_ast)
        ]
      else
        unquote(acc_ast)
      end
    end
  end

  defp decoded_validation_ast(%{kind: :one_of} = validation, module, acc_ast) do
    allowed = validation.allowed

    quote do
      value = unquote(validation_field_var(validation.field))

      cond do
        unquote(validation.allow_nil?) and is_nil(value) ->
          unquote(acc_ast)

        value in unquote(Macro.escape(allowed)) ->
          unquote(acc_ast)

        true ->
          [
            unquote(
              validation_error_ast(
                module,
                validation,
                "#{validation.field} must be one of #{inspect(allowed)}"
              )
            )
            | unquote(acc_ast)
          ]
      end
    end
  end

  defp decoded_validation_ast(
         %{kind: :expr, expr: expr, refs: refs} = validation,
         module,
         acc_ast
       ) do
    rewritten = GridCodec.Match.rewrite_field_refs(expr, MapSet.new(refs))

    quote do
      if unquote(rewritten) do
        unquote(acc_ast)
      else
        [
          unquote(
            validation_error_ast(
              module,
              validation,
              "expression #{Macro.to_string(expr)} evaluated to false"
            )
          )
          | unquote(acc_ast)
        ]
      end
    end
  end

  defp decoded_validation_ast(%{kind: :function, fun: fun} = validation, module, acc_ast) do
    quote do
      case GridCodec.Validations.normalize_callback_result(
             unquote(module),
             unquote(validation.name),
             unquote(validation.category),
             unquote(Macro.escape(fun)).(data)
           ) do
        [] -> unquote(acc_ast)
        errors -> errors ++ unquote(acc_ast)
      end
    end
  end

  defp binary_validation_ast(%{kind: :compare} = validation, module, acc_ast) do
    rhs_ast =
      if validation.rhs_field? do
        validation_field_var(validation.rhs)
      else
        Macro.escape(validation.rhs)
      end

    comparison_ast =
      comparison_pass_ast(validation, validation_field_var(validation.lhs), quote(do: rhs_value))

    nil_check_ast = compare_nil_check_ast(validation)

    quote do
      rhs_value = unquote(rhs_ast)

      if unquote(nil_check_ast) do
        unquote(acc_ast)
      else
        if unquote(comparison_ast) do
          unquote(acc_ast)
        else
          [
            unquote(
              validation_error_ast(
                module,
                validation,
                "expected #{validation.lhs} #{validation.op} #{inspect(validation.rhs)}"
              )
            )
            | unquote(acc_ast)
          ]
        end
      end
    end
  end

  defp binary_validation_ast(%{kind: :present} = validation, module, acc_ast) do
    quote do
      if is_nil(unquote(validation_field_var(validation.field))) do
        [
          unquote(validation_error_ast(module, validation, "#{validation.field} must be present"))
          | unquote(acc_ast)
        ]
      else
        unquote(acc_ast)
      end
    end
  end

  defp binary_validation_ast(%{kind: :one_of} = validation, module, acc_ast) do
    allowed = validation.allowed

    quote do
      value = unquote(validation_field_var(validation.field))

      cond do
        unquote(validation.allow_nil?) and is_nil(value) ->
          unquote(acc_ast)

        value in unquote(Macro.escape(allowed)) ->
          unquote(acc_ast)

        true ->
          [
            unquote(
              validation_error_ast(
                module,
                validation,
                "#{validation.field} must be one of #{inspect(allowed)}"
              )
            )
            | unquote(acc_ast)
          ]
      end
    end
  end

  defp comparison_pass_ast(%{compare_module: compare_module, op: op}, left_ast, right_ast) do
    if function_exported?(compare_module, :compare_values, 2) do
      cmp_ast =
        quote(do: unquote(compare_module).compare_values(unquote(left_ast), unquote(right_ast)))

      case op do
        :== -> quote(do: unquote(cmp_ast) == :eq)
        :!= -> quote(do: unquote(cmp_ast) != :eq)
        :> -> quote(do: unquote(cmp_ast) == :gt)
        :>= -> quote(do: unquote(cmp_ast) in [:gt, :eq])
        :< -> quote(do: unquote(cmp_ast) == :lt)
        :<= -> quote(do: unquote(cmp_ast) in [:lt, :eq])
      end
    else
      case op do
        :== -> quote(do: unquote(left_ast) == unquote(right_ast))
        :!= -> quote(do: unquote(left_ast) != unquote(right_ast))
        :> -> quote(do: unquote(left_ast) > unquote(right_ast))
        :>= -> quote(do: unquote(left_ast) >= unquote(right_ast))
        :< -> quote(do: unquote(left_ast) < unquote(right_ast))
        :<= -> quote(do: unquote(left_ast) <= unquote(right_ast))
      end
    end
  end

  defp compare_nil_check_ast(%{allow_nil?: false}), do: quote(do: false)

  defp compare_nil_check_ast(%{allow_nil?: true, lhs: lhs, rhs_field?: true}) do
    quote(do: is_nil(unquote(validation_field_var(lhs))) or is_nil(rhs_value))
  end

  defp compare_nil_check_ast(%{allow_nil?: true, lhs: lhs, rhs: nil}) do
    quote(do: is_nil(unquote(validation_field_var(lhs))) or is_nil(rhs_value))
  end

  defp compare_nil_check_ast(%{allow_nil?: true, lhs: lhs}) do
    quote(do: is_nil(unquote(validation_field_var(lhs))))
  end

  defp validation_error_ast(module, validation, description) do
    metadata =
      %{
        category: validation.category,
        kind: validation.kind
      }
      |> maybe_put_validation_field(validation)

    quote do
      GridCodec.ValidationError.invariant_failed(
        unquote(module),
        unquote(validation.name),
        unquote(description),
        unquote(Macro.escape(metadata))
      )
    end
  end

  defp maybe_put_validation_field(metadata, %{field: field}), do: Map.put(metadata, :field, field)
  defp maybe_put_validation_field(metadata, %{lhs: lhs}), do: Map.put(metadata, :field, lhs)
  defp maybe_put_validation_field(metadata, _validation), do: metadata

  defp generate_validation_helpers(
         validations,
         fields,
         field_offsets,
         null_fixed_block,
         endian,
         validation_active,
         module,
         generate_typespec,
         validate_struct_doc_str
       ) do
    public_meta = public_validation_metadata(validations)
    binary_checks = Enum.filter(validations, &(:binary in &1.supports))
    field_lookup = Map.new(fields, fn {name, _type, _mod, _opts} = field -> {name, field} end)
    decoded_refs = validation_field_refs(validations)
    binary_refs = validation_field_refs(binary_checks)
    decoded_bindings = Enum.map(decoded_refs, &decoded_validation_binding_ast/1)

    binary_bindings =
      Enum.map(
        binary_refs,
        &binary_validation_binding_ast(&1, field_lookup, field_offsets, endian)
      )

    validation_width =
      Enum.reduce(binary_refs, 0, fn field, width ->
        offset = Map.fetch!(field_offsets, field)
        size = effective_size(Map.fetch!(field_lookup, field))
        max(width, offset + size)
      end)

    decoded_acc_ast =
      Enum.reduce(
        Enum.reverse(validations),
        quote(do: []),
        &decoded_validation_ast(&1, module, &2)
      )

    binary_acc_ast =
      Enum.reduce(
        Enum.reverse(binary_checks),
        quote(do: []),
        &binary_validation_ast(&1, module, &2)
      )

    quote do
      @doc false
      if unquote(generate_typespec) do
        @spec __validations__() :: [map()]
      end

      def __validations__, do: unquote(Macro.escape(public_meta))

      @doc unquote(Macro.escape(validate_struct_doc_str))
      if unquote(generate_typespec) do
        @spec validate_struct(t()) ::
                {:ok, t()}
                | {:error, GridCodec.ValidationError.t() | GridCodec.ValidationErrors.t()}
      end

      def validate_struct(%unquote(module){} = struct) do
        unquote(
          if validation_active do
            quote do
              case __validate__(struct) do
                :ok -> {:ok, struct}
                {:error, error} -> {:error, error}
              end
            end
          else
            quote(do: {:ok, struct})
          end
        )
      end

      @doc """
      Validates a binary using the binary-capable validator subset.
      """
      @spec validate_binary(binary(), keyword()) ::
              :ok
              | {:error, GridCodec.ValidationError.t() | GridCodec.ValidationErrors.t() | term()}
      def validate_binary(binary, opts \\ [])

      def validate_binary(binary, opts) when is_binary(binary) do
        framing =
          case Keyword.get(opts, :header, true) do
            false ->
              case Keyword.get(opts, :__gridcodec_header__) do
                %{block_length: width} = header when is_integer(width) -> header
                _ -> false
              end

            _ ->
              true
          end

        with {:ok, prepared_binary} <- __prepare_validation_binary__(binary, framing),
             :ok <-
               __validation_error_result__(__collect_binary_validation_errors__(prepared_binary)) do
          :ok
        end
      end

      def validate_binary(_, _), do: {:error, :invalid_binary}

      @doc """
      Returns true when the struct or binary passes the configured validations.
      """
      @spec valid?(GridCodec.codec_data(), keyword()) :: boolean()
      def valid?(data, opts \\ [])

      def valid?(%unquote(module){} = struct, _opts) do
        match?({:ok, _}, validate_struct(struct))
      end

      def valid?(binary, opts) when is_binary(binary) do
        validate_binary(binary, opts) == :ok
      end

      def valid?(_, _opts), do: false

      defp __collect_validator_errors__(data) when is_map(data) do
        unquote_splicing(decoded_bindings)
        unquote(decoded_acc_ast)
      end

      unquote(
        if binary_checks == [] do
          quote do
            defp __collect_binary_validation_errors__(_binary), do: []
          end
        else
          quote do
            defp __collect_binary_validation_errors__(binary) do
              unquote_splicing(binary_bindings)
              unquote(binary_acc_ast)
            end
          end
        end
      )

      defp __prepare_validation_binary__(binary, false)
           when byte_size(binary) >= unquote(validation_width),
           do: {:ok, binary}

      defp __prepare_validation_binary__(_binary, false), do: {:error, :invalid_binary}

      defp __prepare_validation_binary__(binary, true) do
        case decode_codec_header(binary) do
          {:ok, %{block_length: width}, payload} ->
            __prepare_validation_payload__(payload, width)

          {:error, _} = error ->
            error
        end
      end

      # Header-stripped payload whose originating header metadata was supplied
      # through `:__gridcodec_header__`: honor the writer's fixed block width.
      defp __prepare_validation_binary__(payload, %{block_length: width})
           when is_integer(width),
           do: __prepare_validation_payload__(payload, width)

      defp __prepare_validation_payload__(payload, width) when byte_size(payload) < width,
        do: {:error, :invalid_binary}

      unquote(
        # Codecs without binary validators read nothing, so they never pad.
        if validation_width > 0 do
          quote do
            defp __prepare_validation_payload__(payload, width)
                 when width < unquote(validation_width) do
              fixed = binary_part(payload, 0, width)

              padding =
                binary_part(unquote(null_fixed_block), width, unquote(validation_width) - width)

              {:ok, <<fixed::binary, padding::binary>>}
            end
          end
        end
      )

      defp __prepare_validation_payload__(payload, _width), do: {:ok, payload}

      unquote(validation_error_result_helpers_ast(validation_active))

      unquote(
        if validation_active do
          quote do
            defp __errors_from_validation_result__(:ok), do: []
            defp __errors_from_validation_result__({:ok, _value}), do: []

            defp __errors_from_validation_result__(
                   {:error, %GridCodec.ValidationErrors{errors: errors}}
                 ),
                 do: errors

            defp __errors_from_validation_result__({:error, error}), do: [error]

            defp __dedupe_validation_errors__(errors) do
              Enum.uniq_by(errors, fn
                %GridCodec.ValidationError{
                  code: code,
                  details: %{name: name, description: description}
                } ->
                  {code, name, description}

                %GridCodec.ValidationError{
                  code: code,
                  details: %{field: field, description: description}
                } ->
                  {code, field, description}

                %GridCodec.ValidationError{code: code, details: %{description: description}} ->
                  {code, description}
              end)
            end
          end
        end
      )
    end
  end

  defp generate_validate_fn(_fields, _groups, false, _module, validations)
       when validations == [] do
    quote do
      defp __validate__(_struct), do: :ok
      defp __collect_type_validation_errors__(_data), do: []
    end
  end

  defp generate_validate_fn(fields, _groups, validate_enabled, module, _validations) do
    checks =
      if validate_enabled do
        fields
        |> Enum.reject(fn {_, _, _, opts} -> Keyword.get(opts, :presence) == :constant end)
        |> Enum.flat_map(fn {name, _type_atom, type_module, _opts} ->
          if function_exported?(type_module, :validate_ast, 3) do
            var = quote do: :maps.get(unquote(name), data, nil)
            ast = type_module.validate_ast(var, name, module)
            if ast, do: [ast], else: []
          else
            []
          end
        end)
      else
        []
      end

    quote do
      defp __collect_type_validation_errors__(data) when is_map(data) do
        unquote_splicing(checks)
        []
      rescue
        e in GridCodec.ValidationError -> [e]
      end

      defp __validate__(data) when is_map(data) do
        case __collect_type_validation_errors__(data) do
          [] ->
            __validation_error_result__(__collect_validator_errors__(data))

          errors ->
            __validation_error_result__(errors)
        end
      end
    end
  end

  # ============================================================================
  # Cast / Coercion Generation
  # ============================================================================

  defp generate_cast_fn(fields, groups, virtuals, module) do
    non_constant =
      Enum.reject(fields, fn {_, _, _, opts} ->
        Keyword.get(opts, :presence) == :constant
      end)

    field_coercions =
      Enum.map(non_constant, fn {name, type_atom, type_module, _opts} ->
        name_str = Atom.to_string(name)

        coerce_ast =
          if function_exported?(type_module, :coerce_ast, 1) do
            var = Macro.var(:raw_value, __MODULE__)
            type_module.coerce_ast(var)
          else
            nil
          end

        {name, name_str, type_atom, coerce_ast}
      end)

    required_fields =
      non_constant
      |> Enum.filter(fn {_, _, _, opts} -> Keyword.get(opts, :presence) == :required end)
      |> Enum.map(fn {name, _, _, _} -> name end)

    group_coercions = build_group_coercions(groups, module)

    validated_virtuals =
      virtuals
      |> Enum.filter(fn {_name, vopts} -> Keyword.get(vopts, :validate, true) end)
      |> Enum.map(fn {name, vopts} ->
        {name, Atom.to_string(name), Keyword.get(vopts, :default)}
      end)

    quote do
      defp __cast__(attrs) when is_map(attrs) do
        unquote(
          build_cast_body(
            field_coercions,
            group_coercions,
            validated_virtuals,
            required_fields,
            module
          )
        )
      end
    end
  end

  defp build_group_coercions(groups, _module) do
    Enum.flat_map(groups, fn {name, _block, opts} ->
      typed_module = Keyword.get(opts, :__of_module__)
      group_fields = Keyword.get(opts, :__resolved_fields__)
      scalar_type = Keyword.get(opts, :__scalar_type__)

      cond do
        scalar_type != nil ->
          {_type_atom, type_module} = scalar_type

          coerce =
            if function_exported?(type_module, :coerce_ast, 1) do
              var = Macro.var(:__entry_val__, __MODULE__)
              type_module.coerce_ast(var)
            else
              nil
            end

          [{name, Atom.to_string(name), {:scalar, coerce}}]

        typed_module != nil ->
          [{name, Atom.to_string(name), {:typed, typed_module}}]

        group_fields && group_fields != [] ->
          entry_coercions =
            Enum.map(group_fields, fn {fname, ftype_atom, ftype_module, _fopts} ->
              fname_str = Atom.to_string(fname)

              coerce =
                if function_exported?(ftype_module, :coerce_ast, 1) do
                  var = Macro.var(:__entry_val__, __MODULE__)
                  ftype_module.coerce_ast(var)
                else
                  nil
                end

              {fname, fname_str, ftype_atom, coerce}
            end)

          [{name, Atom.to_string(name), entry_coercions}]

        true ->
          []
      end
    end)
  end

  defp build_cast_body(
         field_coercions,
         group_coercions,
         validated_virtuals,
         required_fields,
         module
       ) do
    field_extractions =
      Enum.map(field_coercions, fn {name, name_str, type_atom, coerce_ast} ->
        extract =
          quote do
            raw_value =
              case :maps.find(unquote(name), attrs) do
                {:ok, v} -> v
                :error -> Map.get(attrs, unquote(name_str))
              end
          end

        coerce =
          if coerce_ast do
            var = Macro.var(:raw_value, __MODULE__)

            quote do
              _ = unquote(var)

              case unquote(coerce_ast) do
                {:ok, coerced} ->
                  coerced

                {:error, reason} ->
                  throw(
                    GridCodec.ValidationError.cast_error(
                      unquote(module),
                      unquote(name),
                      unquote(type_atom),
                      raw_value,
                      reason
                    )
                  )
              end
            end
          else
            quote do: raw_value
          end

        {name, extract, coerce}
      end)

    extractions =
      Enum.map(field_extractions, fn {name, extract, coerce} ->
        field_var = Macro.var(:"__cast_#{name}__", __MODULE__)

        quote do
          unquote(extract)
          unquote(field_var) = unquote(coerce)
        end
      end)

    required_checks =
      Enum.map(required_fields, fn name ->
        field_var = Macro.var(:"__cast_#{name}__", __MODULE__)

        quote do
          if unquote(field_var) == nil do
            throw(GridCodec.ValidationError.required_field(unquote(module), unquote(name)))
          end
        end
      end)

    group_extractions =
      Enum.map(group_coercions, fn
        {name, name_str, {:scalar, coerce_ast}} ->
          field_var = Macro.var(:"__cast_#{name}__", __MODULE__)

          scalar_coerce =
            if coerce_ast do
              quote do
                fn __entry_val__ ->
                  case unquote(coerce_ast) do
                    {:ok, v} -> v
                    {:error, _} -> __entry_val__
                  end
                end
              end
            else
              quote(do: fn v -> v end)
            end

          quote do
            unquote(field_var) =
              case :maps.find(unquote(name), attrs) do
                {:ok, entries} when is_list(entries) ->
                  Enum.map(entries, unquote(scalar_coerce))

                {:ok, nil} ->
                  []

                :error ->
                  case Map.get(attrs, unquote(name_str)) do
                    entries when is_list(entries) ->
                      Enum.map(entries, unquote(scalar_coerce))

                    _ ->
                      []
                  end
              end
          end

        {name, name_str, {:typed, typed_module}} ->
          field_var = Macro.var(:"__cast_#{name}__", __MODULE__)
          entry_cast = build_typed_entry_cast_ast(typed_module, name, module)

          quote do
            unquote(field_var) =
              case :maps.find(unquote(name), attrs) do
                {:ok, entries} when is_list(entries) ->
                  Enum.map(entries, fn entry -> unquote(entry_cast) end)

                {:ok, nil} ->
                  []

                :error ->
                  case Map.get(attrs, unquote(name_str)) do
                    entries when is_list(entries) ->
                      Enum.map(entries, fn entry -> unquote(entry_cast) end)

                    _ ->
                      []
                  end
              end
          end

        {name, name_str, entry_coercions} ->
          field_var = Macro.var(:"__cast_#{name}__", __MODULE__)

          entry_cast = build_entry_cast_ast(entry_coercions, name, module)

          quote do
            unquote(field_var) =
              case :maps.find(unquote(name), attrs) do
                {:ok, entries} when is_list(entries) ->
                  Enum.map(entries, fn entry -> unquote(entry_cast) end)

                {:ok, nil} ->
                  []

                :error ->
                  case Map.get(attrs, unquote(name_str)) do
                    entries when is_list(entries) ->
                      Enum.map(entries, fn entry -> unquote(entry_cast) end)

                    _ ->
                      []
                  end
              end
          end
      end)

    virtual_extractions =
      Enum.map(validated_virtuals, fn {name, name_str, default} ->
        field_var = Macro.var(:"__cast_#{name}__", __MODULE__)

        quote do
          unquote(field_var) =
            case :maps.find(unquote(name), attrs) do
              {:ok, v} ->
                v

              :error ->
                case Map.get(attrs, unquote(name_str)) do
                  nil -> unquote(Macro.escape(default))
                  v -> v
                end
            end
        end
      end)

    field_pairs =
      Enum.map(field_extractions, fn {name, _, _} ->
        {name, Macro.var(:"__cast_#{name}__", __MODULE__)}
      end)

    group_pairs =
      Enum.map(group_coercions, fn {name, _, _} ->
        {name, Macro.var(:"__cast_#{name}__", __MODULE__)}
      end)

    virtual_pairs =
      Enum.map(validated_virtuals, fn {name, _, _} ->
        {name, Macro.var(:"__cast_#{name}__", __MODULE__)}
      end)

    struct_pairs = field_pairs ++ group_pairs ++ virtual_pairs

    quote do
      try do
        unquote_splicing(extractions)
        unquote_splicing(group_extractions)
        unquote_splicing(virtual_extractions)
        unquote_splicing(required_checks)
        {:ok, %{unquote_splicing(struct_pairs)}}
      catch
        %GridCodec.ValidationError{} = e -> {:error, e}
      end
    end
  end

  defp build_entry_cast_ast(entry_coercions, group_name, module) do
    field_steps =
      Enum.map(entry_coercions, fn {fname, fname_str, ftype_atom, coerce_ast} ->
        extract =
          quote do
            __entry_val__ =
              case :maps.find(unquote(fname), entry) do
                {:ok, v} -> v
                :error -> Map.get(entry, unquote(fname_str))
              end
          end

        coerced =
          if coerce_ast do
            quote do
              _ = __entry_val__

              case unquote(coerce_ast) do
                {:ok, v} ->
                  v

                {:error, reason} ->
                  throw(
                    GridCodec.ValidationError.cast_error(
                      unquote(module),
                      unquote(fname),
                      unquote(ftype_atom),
                      __entry_val__,
                      "in group #{unquote(group_name)}: " <> reason
                    )
                  )
              end
            end
          else
            quote do: __entry_val__
          end

        {fname, extract, coerced}
      end)

    step_asts =
      Enum.flat_map(field_steps, fn {fname, extract, coerced} ->
        var = Macro.var(:"__ef_#{fname}__", __MODULE__)
        [extract, {:=, [], [var, coerced]}]
      end)

    pairs =
      Enum.map(field_steps, fn {fname, _, _} ->
        {fname, Macro.var(:"__ef_#{fname}__", __MODULE__)}
      end)

    {:__block__, [], step_asts ++ [{:%{}, [], pairs}]}
  end

  defp build_typed_entry_cast_ast(typed_module, group_name, parent_module) do
    quote do
      case entry do
        %unquote(typed_module){} = typed ->
          typed

        other ->
          case unquote(typed_module).new(other) do
            {:ok, typed} ->
              typed

            {:error, %GridCodec.ValidationError{} = error} ->
              throw(
                GridCodec.ValidationError.cast_error(
                  unquote(parent_module),
                  unquote(group_name),
                  unquote(typed_module),
                  other,
                  "in group #{unquote(group_name)}: " <> Exception.message(error)
                )
              )
          end
      end
    end
  end

  # ============================================================================
  # Content Hash Generation
  # ============================================================================

  defp generate_decode_only_fn(
         fixed_fields,
         field_offsets,
         endian,
         module,
         generate_typespec,
         _block_length
       ) do
    payload_var = Macro.var(:__payload__, __MODULE__)

    field_clauses =
      fixed_fields
      |> Enum.map(fn {name, _type_atom, type_module, _opts} ->
        offset = Map.get(field_offsets, name)

        if offset && function_exported?(type_module, :getter_ast, 3) do
          getter = type_module.getter_ast(offset, endian, payload_var)
          {:->, [], [[name], getter]}
        else
          nil
        end
      end)
      |> Enum.reject(&is_nil/1)

    fallback = {:->, [], [[Macro.var(:_, nil)], nil]}
    all_clauses = field_clauses ++ [fallback]

    quote do
      @doc """
      Decodes only the requested fields from a binary, skipping all others.

      Uses compile-time field offsets for O(1) per-field extraction.
      The header must match the codec's identity and supported version.
      Fields not in the codec are silently ignored.

      ## Example

          {:ok, view} = #{inspect(unquote(module))}.decode_only(binary, [:price, :side])
          view.price  # decoded
      """
      if unquote(generate_typespec) do
        @spec decode_only(binary(), [atom()]) :: {:ok, map()} | {:error, term()}
      end

      def decode_only(binary, fields) when is_binary(binary) and is_list(fields) do
        case decode_codec_header(binary) do
          {:ok, _header, unquote(payload_var)} ->
            result =
              Map.new(fields, fn field ->
                value = unquote({:case, [], [quote(do: field), [do: all_clauses]]})
                {field, value}
              end)

            {:ok, result}

          {:error, _} = error ->
            error
        end
      end
    end
  end

  # ============================================================================
  # Lookups DSL
  # ============================================================================

  defp normalize_lookups(raw_lookups, processed_groups, batches) do
    raw_lookups
    |> Enum.map(&normalize_lookup(&1, processed_groups, batches))
    |> ensure_unique_lookup_names!()
  end

  defp normalize_lookup({name, block_ast}, processed_groups, batches) do
    parsed = parse_lookup_block(block_ast)
    source_name = Map.fetch!(parsed, :from)
    source = resolve_lookup_source!(source_name, processed_groups, batches)
    into = Map.get(parsed, :into, :list)
    key_specs = Map.get(parsed, :keys, [])
    filters = Map.get(parsed, :filters, [])
    validate_lookup_target!(name, into)

    normalized_keys =
      normalize_lookup_keys!(
        name,
        source,
        key_specs
      )

    normalized_filters = normalize_lookup_filters!(name, source, filters)

    if into == :map and normalized_keys == [] do
      raise CompileError, description: "Lookup :#{name} with `into :map` must declare a key."
    end

    %{
      name: name,
      source: {source.kind, source_name},
      into: into,
      keys: normalized_keys,
      filters: normalized_filters
    }
  end

  defp parse_lookup_block(block_ast) do
    stmts =
      case block_ast do
        {:__block__, _, values} -> values
        nil -> []
        single -> [single]
      end

    Enum.reduce(stmts, %{}, fn
      {:from, _, [source]}, acc when is_atom(source) ->
        Map.put(acc, :from, source)

      {:into, _, [target]}, acc when is_atom(target) ->
        Map.put(acc, :into, target)

      {:key, _, [field]}, acc when is_atom(field) ->
        Map.update(acc, :keys, [{:all, field}], &(&1 ++ [{:all, field}]))

      {:key, _, [module, field]}, acc when is_atom(module) and is_atom(field) ->
        Map.update(acc, :keys, [{module, field}], &(&1 ++ [{module, field}]))

      {:where, _, [filters]}, acc when is_list(filters) ->
        Map.update(acc, :filters, filters, &(&1 ++ filters))

      other, _acc ->
        raise CompileError,
          description:
            "Unsupported lookup DSL statement: #{Macro.to_string(other)}. " <>
              "Expected from/1, into/1, key/1, key/2, or where/1."
    end)
  end

  defp resolve_lookup_source!(source_name, processed_groups, batches) do
    case Enum.find(batches, fn {name, _mods, _opts} -> name == source_name end) do
      {^source_name, modules, batch_opts} ->
        %{
          kind: :batch,
          modules: modules,
          fields_by_module: Map.new(modules, &{&1, module_field_names(&1)}),
          strategy: Keyword.get(batch_opts, :strategy, :padded_union)
        }

      nil ->
        case Enum.find(processed_groups, fn {name, _block, opts} ->
               name == source_name and not Keyword.get(opts, :is_batch, false)
             end) do
          {^source_name, _block, opts} ->
            resolved = Keyword.get(opts, :__resolved_fields__, [])

            %{
              kind: :group,
              fields: Enum.map(resolved, fn {name, _type, _module, _opts} -> name end),
              of: Keyword.get(opts, :__of_module__)
            }

          nil ->
            raise CompileError,
              description:
                "Unknown lookup source #{inspect(source_name)}. Expected a group or batch field."
        end
    end
  end

  defp normalize_lookup_keys!(name, %{kind: :group, fields: fields}, key_specs) do
    Enum.map(key_specs, fn
      {:all, field} ->
        unless field in fields do
          raise CompileError,
            description: "Lookup :#{name} references unknown group key field #{inspect(field)}."
        end

        {:all, field}

      {module, _field} ->
        raise CompileError,
          description:
            "Lookup :#{name} cannot use per-type batch key declarations for a group source (got #{inspect(module)})."
    end)
  end

  defp normalize_lookup_keys!(
         name,
         %{kind: :batch, modules: modules, fields_by_module: fields_by_module},
         key_specs
       ) do
    normalized =
      Enum.map(key_specs, fn
        {:all, field} ->
          Enum.each(modules, fn module ->
            unless field in Map.fetch!(fields_by_module, module) do
              raise CompileError,
                description:
                  "Lookup :#{name} uses shared batch key #{inspect(field)}, but #{inspect(module)} does not define that field."
            end
          end)

          {:all, field}

        {module, field} ->
          unless module in modules do
            raise CompileError,
              description:
                "Lookup :#{name} references #{inspect(module)} in a batch key, but that module is not in any_of:."
          end

          unless field in Map.fetch!(fields_by_module, module) do
            raise CompileError,
              description:
                "Lookup :#{name} references unknown key field #{inspect(field)} for #{inspect(module)}."
          end

          {module, field}
      end)

    if normalized != [] and not Enum.any?(normalized, fn {mod, _field} -> mod == :all end) do
      covered = MapSet.new(Enum.map(normalized, fn {module, _field} -> module end))
      missing = Enum.reject(modules, &MapSet.member?(covered, &1))

      if missing != [] do
        raise CompileError,
          description:
            "Lookup :#{name} is missing key declarations for batch modules #{inspect(missing)}."
      end
    end

    normalized
  end

  defp normalize_lookup_filters!(name, %{kind: :group, fields: fields}, filters) do
    Enum.map(filters, fn
      {field, value} when is_atom(field) ->
        unless field in fields do
          raise CompileError,
            description:
              "Lookup :#{name} references unknown group filter field #{inspect(field)}."
        end

        {:eq, field, value}

      other ->
        raise CompileError,
          description:
            "Lookup :#{name} only supports equality filters like `where status: :open` (got #{inspect(other)})."
    end)
  end

  defp normalize_lookup_filters!(
         name,
         %{kind: :batch, modules: modules, fields_by_module: fields_by_module},
         filters
       ) do
    Enum.map(filters, fn
      {field, value} when is_atom(field) ->
        Enum.each(modules, fn module ->
          unless field in Map.fetch!(fields_by_module, module) do
            raise CompileError,
              description:
                "Lookup :#{name} filters on #{inspect(field)}, but #{inspect(module)} does not define that field."
          end
        end)

        {:eq, field, value}

      other ->
        raise CompileError,
          description:
            "Lookup :#{name} only supports equality filters like `where status: :open` (got #{inspect(other)})."
    end)
  end

  defp module_field_names(module) do
    Code.ensure_compiled!(module)

    unless function_exported?(module, :__schema__, 0) do
      raise CompileError,
        description:
          "Batch lookup references #{inspect(module)}, but the module does not expose GridCodec schema metadata."
    end

    module.__schema__()
    |> Map.get(:fields, [])
    |> Enum.map(fn {name, _type, _opts} -> name end)
  end

  defp validate_lookup_target!(name, into) when into in [:list, :map], do: name

  defp validate_lookup_target!(name, into) do
    raise CompileError,
      description:
        "Lookup :#{name} has unsupported `into #{inspect(into)}`. Expected :list or :map."
  end

  defp ensure_unique_lookup_names!(lookups) do
    names = Enum.map(lookups, & &1.name)

    case names -- Enum.uniq(names) do
      [] ->
        lookups

      [dupe | _] ->
        raise CompileError, description: "Duplicate lookup name #{inspect(dupe)}."
    end
  end

  defp generate_lookup_helpers([], _processed_groups, _endian, _module, _generate_typespec),
    do: quote(do: nil)

  defp generate_lookup_helpers(lookups, processed_groups, endian, module, generate_typespec) do
    group_lookup = Map.new(processed_groups, fn {name, _block, opts} -> {name, opts} end)

    named_defs =
      Enum.map(lookups, fn lookup ->
        source_name = elem(lookup.source, 1)
        builder_fn = lookup_builder_name(lookup.name)

        quote do
          @doc """
          Builds the `#{unquote(lookup.name)}` lookup for this codec.
          """
          if unquote(generate_typespec) do
            @spec unquote(lookup.name)(t() | GridCodec.Group.t() | GridCodec.Batch.t() | list()) ::
                    {:ok, list() | map()} | {:error, term()}
          end

          def unquote(lookup.name)(%unquote(module){} = data) do
            unquote(lookup.name)(Map.get(data, unquote(source_name)))
          end

          def unquote(lookup.name)(source) do
            unquote(builder_fn)(source)
          end
        end
      end)

    private_defs =
      Enum.map(lookups, fn lookup ->
        case elem(lookup.source, 0) do
          :group ->
            generate_group_lookup_builder(
              lookup,
              Map.fetch!(group_lookup, elem(lookup.source, 1)),
              endian
            )

          :batch ->
            generate_batch_lookup_builder(lookup)
        end
      end)

    lookup_clauses =
      Enum.map(lookups, fn lookup ->
        {:->, [], [[lookup.name], quote(do: unquote(lookup.name)(data))]}
      end)

    info_pairs =
      Enum.map(lookups, fn lookup ->
        {lookup.name, lookup}
      end)

    fallback_clause =
      {:->, [], [[Macro.var(:_, nil)], quote(do: {:error, {:unknown_lookup, name}})]}

    generic_case = {:case, [], [quote(do: name), [do: lookup_clauses ++ [fallback_clause]]]}

    quote do
      unquote_splicing(named_defs)
      unquote_splicing(private_defs)

      @doc false
      if unquote(generate_typespec) do
        @spec __lookups__() :: [map()]
      end

      def __lookups__, do: unquote(Macro.escape(lookups))

      @doc false
      if unquote(generate_typespec) do
        @spec __lookup__(atom()) :: map() | nil
      end

      def __lookup__(name), do: Map.get(unquote(Macro.escape(Map.new(info_pairs))), name)

      @doc """
      Builds a named lookup for this codec.
      """
      if unquote(generate_typespec) do
        @spec lookup(t() | GridCodec.Group.t() | GridCodec.Batch.t() | list(), atom()) ::
                {:ok, list() | map()} | {:error, term()}
      end

      def lookup(data, name) do
        unquote(generic_case)
      end

      @doc false
      if unquote(generate_typespec) do
        @spec __views__() :: [map()]
      end

      def __views__, do: __MODULE__.__lookups__()

      @doc false
      if unquote(generate_typespec) do
        @spec __view__(atom()) :: map() | nil
      end

      def __view__(name), do: __MODULE__.__lookup__(name)

      @doc false
      if unquote(generate_typespec) do
        @spec view(t() | GridCodec.Group.t() | GridCodec.Batch.t() | list(), atom()) ::
                {:ok, list() | map()} | {:error, term()}
      end

      def view(data, name), do: __MODULE__.lookup(data, name)
    end
  end

  defp lookup_builder_name(name), do: :"__build_lookup_#{name}__"
  defp lookup_reduce_name(name), do: :"__reduce_lookup_#{name}__"

  defp generate_group_lookup_builder(lookup, opts, endian) do
    builder_fn = lookup_builder_name(lookup.name)
    framing = Keyword.get(opts, :framing)
    scalar_type = Keyword.get(opts, :__scalar_type__)

    if framing == :length_prefixed or scalar_type != nil do
      generate_framed_group_lookup_builder(builder_fn, lookup)
    else
      generate_fixed_group_lookup_builder(builder_fn, lookup, opts, endian)
    end
  end

  defp generate_framed_group_lookup_builder(builder_fn, lookup) do
    quote do
      defp unquote(builder_fn)(source) do
        GridCodec.Lookup.build_group(source, unquote(Macro.escape(lookup)))
      end
    end
  end

  defp generate_fixed_group_lookup_builder(builder_fn, lookup, opts, endian) do
    reducer_fn = lookup_reduce_name(lookup.name)
    block_length = Keyword.fetch!(opts, :block_length)
    initial_acc = initial_lookup_acc_ast(lookup)
    finalize_acc = finalize_lookup_acc_ast(quote(do: acc), lookup)
    step_ast = generate_lookup_step_ast(quote(do: entry), quote(do: acc), lookup)

    direct_decoder =
      case Keyword.get(opts, :__of_module__) do
        nil ->
          resolved_fields = Keyword.get(opts, :__resolved_fields__, [])

          patterns =
            Enum.map(resolved_fields, fn {name, _type, _module, _opts} = field ->
              var = Macro.var(name, __MODULE__)
              effective_module(field).decode_pattern_ast(var, endian)
            end)

          result_pairs = build_decode_result_pairs(resolved_fields)

          quote do
            defp unquote(reducer_fn)(<<>>, acc), do: {:ok, unquote(finalize_acc)}

            defp unquote(reducer_fn)(<<unquote_splicing(patterns), rest::binary>>, acc) do
              entry = %{unquote_splicing(result_pairs)}

              unquote(
                generate_lookup_step_continuation_ast(
                  step_ast,
                  quote(do: rest),
                  reducer_fn,
                  lookup
                )
              )
            end
          end

        typed_module ->
          resolved_fields = Keyword.get(opts, :__resolved_fields__, [])

          patterns =
            Enum.map(resolved_fields, fn {name, _type, _module, _opts} = field ->
              var = Macro.var(name, __MODULE__)
              effective_module(field).decode_pattern_ast(var, endian)
            end)

          result_pairs = build_decode_result_pairs(resolved_fields)

          quote do
            defp unquote(reducer_fn)(<<>>, acc), do: {:ok, unquote(finalize_acc)}

            defp unquote(reducer_fn)(<<unquote_splicing(patterns), rest::binary>>, acc) do
              entry = %unquote(typed_module){unquote_splicing(result_pairs)}

              unquote(
                generate_lookup_step_continuation_ast(
                  step_ast,
                  quote(do: rest),
                  reducer_fn,
                  lookup
                )
              )
            end
          end
      end

    quote do
      defp unquote(builder_fn)(%GridCodec.Group{
             binary: binary,
             num_in_group: n,
             block_length: bl,
             entries_offset: offset
           })
           when bl == unquote(block_length) do
        data = binary_part(binary, offset, n * bl)
        unquote(reducer_fn)(data, unquote(initial_acc))
      end

      defp unquote(builder_fn)(source) do
        GridCodec.Lookup.build_group(source, unquote(Macro.escape(lookup)))
      end

      unquote(direct_decoder)
    end
  end

  defp generate_batch_lookup_builder(lookup) do
    builder_fn = lookup_builder_name(lookup.name)
    step_ast = generate_lookup_step_ast(quote(do: entry), quote(do: acc), lookup)

    quote do
      defp unquote(builder_fn)(%GridCodec.Batch{} = batch) do
        batch
        |> GridCodec.Batch.stream()
        |> Enum.reduce_while({:ok, unquote(initial_lookup_acc_ast(lookup))}, fn {_seq, _tag,
                                                                                 entry},
                                                                                {:ok, acc} ->
          unquote(generate_batch_lookup_reduce_result_ast(step_ast, lookup))
        end)
        |> case do
          {:ok, acc} -> {:ok, unquote(finalize_lookup_acc_ast(quote(do: acc), lookup))}
          {:error, _} = error -> error
        end
      end

      defp unquote(builder_fn)(source) do
        GridCodec.Lookup.build_batch(source, unquote(Macro.escape(lookup)))
      end
    end
  end

  defp initial_lookup_acc_ast(%{into: :list}), do: quote(do: [])
  defp initial_lookup_acc_ast(%{into: :map}), do: quote(do: [])

  defp finalize_lookup_acc_ast(acc_ast, %{into: :list}),
    do: quote(do: :lists.reverse(unquote(acc_ast)))

  defp finalize_lookup_acc_ast(acc_ast, %{into: :map}),
    do: quote(do: :maps.from_list(:lists.reverse(unquote(acc_ast))))

  defp generate_lookup_step_ast(entry_ast, acc_ast, %{filters: [], into: :list}) do
    quote do
      {:ok, [unquote(entry_ast) | unquote(acc_ast)]}
    end
  end

  defp generate_lookup_step_ast(entry_ast, acc_ast, %{filters: filters, into: :list}) do
    filter_ast = generate_lookup_filter_ast(entry_ast, filters)

    quote do
      if unquote(filter_ast) do
        {:ok, [unquote(entry_ast) | unquote(acc_ast)]}
      else
        {:ok, unquote(acc_ast)}
      end
    end
  end

  defp generate_lookup_step_ast(entry_ast, acc_ast, %{filters: [], into: :map} = lookup) do
    key_ast = generate_lookup_key_ast(entry_ast, lookup.keys)
    generate_lookup_map_put_ast(acc_ast, key_ast, entry_ast)
  end

  defp generate_lookup_step_ast(entry_ast, acc_ast, %{filters: filters, into: :map} = lookup) do
    filter_ast = generate_lookup_filter_ast(entry_ast, filters)
    key_ast = generate_lookup_key_ast(entry_ast, lookup.keys)
    map_put_ast = generate_lookup_map_put_ast(acc_ast, key_ast, entry_ast)

    quote do
      if unquote(filter_ast) do
        unquote(map_put_ast)
      else
        {:ok, unquote(acc_ast)}
      end
    end
  end

  defp generate_lookup_filter_ast(entry_ast, [first | rest]) do
    Enum.reduce(rest, generate_single_lookup_filter_ast(entry_ast, first), fn filter, acc ->
      next = generate_single_lookup_filter_ast(entry_ast, filter)

      quote do
        unquote(acc) and unquote(next)
      end
    end)
  end

  defp generate_single_lookup_filter_ast(entry_ast, {:eq, field, expected}) do
    quote do
      Map.get(unquote(entry_ast), unquote(field)) == unquote(Macro.escape(expected))
    end
  end

  defp generate_lookup_key_ast(entry_ast, [{:all, field}]) do
    quote do: Map.get(unquote(entry_ast), unquote(field))
  end

  defp generate_lookup_key_ast(entry_ast, key_specs) do
    clauses =
      Enum.map(key_specs, fn
        {:all, field} ->
          {:->, [], [[quote(do: _)], quote(do: Map.get(unquote(entry_ast), unquote(field)))]}

        {module, field} ->
          {:->, [], [[module], quote(do: Map.get(unquote(entry_ast), unquote(field)))]}
      end)

    {:case, [], [quote(do: unquote(entry_ast).__struct__), [do: clauses]]}
  end

  defp generate_lookup_map_put_ast(acc_ast, key_ast, entry_ast) do
    quote do
      key = unquote(key_ast)
      {:ok, [{key, unquote(entry_ast)} | unquote(acc_ast)]}
    end
  end

  defp generate_lookup_step_continuation_ast(step_ast, rest_ast, reducer_fn, %{into: :list}) do
    quote do
      {:ok, next_acc} = unquote(step_ast)
      unquote(reducer_fn)(unquote(rest_ast), next_acc)
    end
  end

  defp generate_lookup_step_continuation_ast(step_ast, rest_ast, reducer_fn, %{into: :map}) do
    quote do
      {:ok, next_acc} = unquote(step_ast)
      unquote(reducer_fn)(unquote(rest_ast), next_acc)
    end
  end

  defp generate_batch_lookup_reduce_result_ast(step_ast, %{into: :list}) do
    quote do
      {:ok, next_acc} = unquote(step_ast)
      {:cont, {:ok, next_acc}}
    end
  end

  defp generate_batch_lookup_reduce_result_ast(step_ast, %{into: :map}) do
    quote do
      {:ok, next_acc} = unquote(step_ast)
      {:cont, {:ok, next_acc}}
    end
  end

  defp generate_content_hash_fn(module, generate_typespec) do
    quote do
      @doc """
      Returns a deterministic SHA-256 hash of the struct's wire representation.

      Two structs with identical field values always produce the same hash,
      regardless of map key ordering or Decimal representation. Useful for
      deduplication, idempotency checks, and event fingerprinting.

      ## Example

          hash = #{inspect(unquote(module))}.content_hash(struct)
          # => <<32 bytes>>
      """
      if unquote(generate_typespec) do
        @spec content_hash(t()) :: <<_::256>>
      end

      def content_hash(%unquote(module){} = struct) do
        payload = encode_payload(struct)
        :crypto.hash(:sha256, payload)
      end
    end
  end

  # ============================================================================
  # Update + Helpers (extracted for complexity)
  # ============================================================================

  defp generate_update_and_helpers(module, generate_typespec, validation_active, fields) do
    string_keys = Map.new(fields, &{Atom.to_string(&1), &1})

    quote do
      @doc """
      Updates an existing struct with partial attrs, applying coercion and validation.

      Only the provided fields are changed. Accepts atom keys, string keys,
      or keyword lists. Coerces string values to the correct types.
      Returns `{:ok, updated_struct}` or `{:error, %GridCodec.ValidationError{}}`.

      ## Example

          {:ok, updated} = #{inspect(unquote(module))}.update(existing, %{"price" => "200"})
          {:ok, updated} = #{inspect(unquote(module))}.update(existing, price: 200)
      """
      if unquote(generate_typespec) do
        @spec update(t(), map() | keyword()) ::
                {:ok, t()}
                | {:error, GridCodec.ValidationError.t() | GridCodec.ValidationErrors.t()}
      end

      def update(%unquote(module){} = existing, attrs) when is_list(attrs),
        do: update(existing, Map.new(attrs))

      def update(%unquote(module){} = existing, attrs) when is_map(attrs) do
        base = Map.from_struct(existing)
        merged = Map.merge(base, __normalize_keys__(attrs))

        case __cast__(merged) do
          {:ok, coerced} ->
            updated = struct(existing, coerced)

            unquote(
              if validation_active do
                quote do
                  case __validate__(updated) do
                    :ok -> {:ok, updated}
                    {:error, error} -> {:error, error}
                  end
                end
              else
                quote(do: {:ok, updated})
              end
            )

          {:error, _} = error ->
            error
        end
      end

      defp __normalize_keys__(attrs) do
        Enum.reduce(attrs, %{}, fn
          {k, v}, acc when is_binary(k) ->
            key =
              case :maps.find(k, unquote(Macro.escape(string_keys))) do
                {:ok, field} -> field
                :error -> String.to_existing_atom(k)
              end

            Map.put(acc, key, v)

          {k, v}, acc when is_atom(k) ->
            Map.put(acc, k, v)
        end)
      end
    end
  end

  defp codec_doc_context(opts, resolved_fields, processed_groups, batches) do
    if Keyword.get(opts, :doc_examples, true) do
      case GridCodec.DocExampleValues.build(resolved_fields, processed_groups, batches) do
        :skip -> :skip
        {:ok, ctx} -> {:ok, ctx}
      end
    else
      :disabled
    end
  end

  defp build_codec_new_doc_string(module, doc_ctx, validation_active) do
    examples =
      case GridCodec.DocExampleValues.doc_section_new(module, doc_ctx, validation_active) do
        # `doc_examples: false`, or `DocExampleValues.build/3` skipped this shape (e.g. batch).
        :no_iex_examples -> codec_doc_new_without_iex_examples()
        {:iex_examples, body} -> body
      end

    """
      Creates a new #{inspect(module)} struct with coercion and validation.

      Accepts atom keys, string keys, or a mix. Coerces string values to the
      correct types (e.g., `"100"` → integer, `"true"` → boolean,
      `"2026-01-01T00:00:00Z"` → DateTime). Then validates if `validate: true`.

      Returns `{:ok, struct}` or `{:error, %GridCodec.ValidationError{}}`.

    #{examples}
    """
  end

  defp codec_doc_new_without_iex_examples do
    """
      ## Examples

          Add field values for your `defcodec` (see `__fields__/0`). Runnable `iex>` snippets
          are emitted automatically when the codec shape is supported and `doc_examples` is not `false`.
    """
  end

  defp build_codec_new_binary_doc_string(module, doc_ctx) do
    examples =
      case GridCodec.DocExampleValues.doc_section_new_binary(module, doc_ctx, nil) do
        # No `{:ok, attrs}` context: show static, non-`iex>` samples (doctest will not run them).
        :no_iex_examples ->
          """
              ## Examples

                  {:ok, binary} = #{inspect(module)}.new_binary(%{"price" => "100", "active" => "true"})
                  {:ok, binary} = #{inspect(module)}.new_binary(price: 100, active: true)
                  {:ok, binary} = #{inspect(module)}.new_binary(existing_struct)
          """

        {:iex_examples, body} ->
          body
      end

    """
      Coerce + validate + encode in one shot — no struct allocation.

      Accepts maps (atom or string keys), keyword lists, or structs.
      Coerces string values, validates (if enabled), and returns the
      binary directly. One allocation: the output binary.

    #{examples}
    """
  end

  defp compose_encode_doc_string(module, doc_ctx, telemetry?, min_duration) do
    tele_block =
      if telemetry? do
        line = "Emits `[:grid_codec, :encode]` telemetry event with duration and byte size."

        suffix =
          if min_duration > 0 do
            " Events with duration below #{min_duration} native time units are skipped."
          else
            ""
          end

        "\n\n      " <> line <> suffix
      else
        ""
      end

    # Roundtrip `iex>` block only when `doc_ctx` has synthesized attrs; otherwise doc stays options + prose.
    ex =
      case GridCodec.DocExampleValues.doc_section_encode(module, doc_ctx, nil) do
        :no_iex_examples -> ""
        {:iex_examples, body} -> "\n\n" <> body
      end

    opts_help =
      "\n\n      ## Options\n\n      - :header - include header (default true)\n\n" <>
        "      Runs `before_encode/2` first when the codec defines that optional hook.\n"

    "      Encodes a struct to binary." <> tele_block <> opts_help <> ex
  end

  defp compose_decode_doc_string(module, doc_ctx, telemetry?, min_duration) do
    tele_block =
      if telemetry? do
        line = "Emits `[:grid_codec, :decode]` telemetry event with duration and byte size."

        suffix =
          if min_duration > 0 do
            " Events with duration below #{min_duration} native time units are skipped."
          else
            ""
          end

        "\n\n      " <> line <> suffix
      else
        ""
      end

    # Same as encode: optional roundtrip `iex>` block only with synthesized attrs.
    ex =
      case GridCodec.DocExampleValues.doc_section_decode(module, doc_ctx, nil) do
        :no_iex_examples -> ""
        {:iex_examples, body} -> "\n\n" <> body
      end

    opts_help =
      "\n\n      ## Options\n\n" <>
        "      - :header - expect header (default true)\n" <>
        "      - :validate - post-decode validation (:none, true or :decoded, :binary, :both; default :none)\n\n" <>
        "      Runs `after_decode/2` after wire decoding when the codec defines that optional hook.\n"

    "      Decodes binary to a struct." <> tele_block <> opts_help <> ex
  end

  defp validate_struct_doc_string(module, doc_ctx, validation_active) do
    # `iex>` only when type validation is on and attrs were synthesized; otherwise prose-only @doc.
    ex =
      case GridCodec.DocExampleValues.doc_section_validate_struct(
             module,
             doc_ctx,
             validation_active
           ) do
        :no_iex_examples -> ""
        {:iex_examples, body} -> "\n\n" <> body
      end

    "      Validates a struct and returns accumulated validation errors." <> ex
  end
end
