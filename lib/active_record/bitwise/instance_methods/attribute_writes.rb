# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

require 'active_record'
require 'active_record/bitwise/instance_methods/raw_cache'
require 'active_record/bitwise/raw_mask'
require 'active_record/bitwise/type'
require 'active_record/bitwise/types'
require 'sorbet-runtime'

module ActiveRecord
  module Bitwise
    module InstanceMethods
      # Intercepts every attribute write so that flag arrays are stamped with the raw bitmask of their
      # column, keeping the unmapped ("forgotten") bits through every write path.
      module AttributeWrites
        extend T::Sig
        extend T::Helpers

        requires_ancestor { ActiveRecord::Base }
        requires_ancestor { RawCache }

        # Intercepts every attribute write (generated setters, `write_attribute`,
        # `self[:col] = ...`) so bitwise arrays are always stamped with the current
        # raw bitmask. This preserves "forgotten bits" even for write paths that
        # bypass the generated setter.
        # @note Both `_write_attribute` (used by generated writers) and
        #   `write_attribute` (used by `[]=` and direct calls) must be overridden:
        #   modern ActiveRecord writes to the attribute set directly from both.
        # @param attr_name [Symbol, String] The attribute.
        # @param value [Object, nil] The assigned value.
        # @return [Object, nil]
        sig { params(attr_name: Types::Name, value: T.nilable(Object)).returns(T.nilable(Object)) }
        def _write_attribute(attr_name, value)
          super(attr_name, _bitwise_intercept_write(attr_name, value))
        end

        # Writes +value+ to the attribute, like {#_write_attribute}.
        # @param attr_name [Symbol, String] The attribute.
        # @param value [Object, nil] The assigned value.
        # @return [Object, nil]
        sig { params(attr_name: Types::Name, value: T.nilable(Object)).returns(T.nilable(Object)) }
        def write_attribute(attr_name, value)
          super(attr_name, _bitwise_intercept_write(attr_name, value))
        end

        # Prepares +input+ for storage when +name+ is a bitwise column;
        # returns it untouched otherwise.
        # @param name [Symbol, String] The attribute.
        # @param input [Object, nil] The assigned value.
        # @return [Object, nil]
        sig { params(name: Types::Name, input: T.nilable(Object)).returns(T.nilable(Object)) }
        def _bitwise_intercept_write(name, input)
          column = name.to_sym
          type = _bitwise_type(column)
          type ? _bitwise_prepare_value(column, type, input) : input
        end

        # Casts +value+ and synchronizes the raw bitmask cache:
        # * an Integer is the new raw bitmask, verbatim (it updates the cache);
        # * flag names are stamped with the currently cached raw bitmask, so the unmapped bits of this record
        #   stay, whatever marker the assigned array carries (it may come from another record);
        # * nil clears the cached raw bitmask (assigning nil intentionally drops ghost bits).
        # @param column_name [Symbol]
        # @param typecaster [ActiveRecord::Bitwise::Type]
        # @param value [Object, nil]
        # @return [Array<Symbol, String>, nil] The value to store in the attribute set.
        sig { params(column_name: Symbol, typecaster: Type, value: T.nilable(Object)).returns(T.nilable(Types::Flags)) }
        def _bitwise_prepare_value(column_name, typecaster, value)
          stamped = _bitwise_stamp(column_name, typecaster, value)
          stamped ? _bitwise_adopt(column_name, stamped) : _bitwise_forget(column_name)
        end

        # Intercepts update_columns (and therefore update_column) so the write is
        # ghost-bit preserving and the raw cache reflects the persisted value,
        # preventing later saves from merging stale "forgotten bits".
        # @param attrs [Hash] The attributes to write.
        # @return [Object, nil] What ActiveRecord returns.
        sig { params(attrs: T::Hash[Types::Name, T.nilable(Object)]).returns(T.nilable(Object)) }
        def update_columns(attrs)
          types = _bitwise_types(attrs.keys)
          # Nothing of the record changes before ActiveRecord has written: when it refuses (a new or destroyed
          # record, a readonly attribute, a database error), the raw cache and the pending changes are intact.
          result = super(attrs.merge(_bitwise_stamped(attrs, types)))
          types.each { |key, type| _bitwise_refresh(key.to_sym, type) }
          result
        end

        # Duplicated records intentionally drop the source record's unmapped
        # ("forgotten") bits: a dup is a new record and should only carry the flags
        # visible in Ruby, never invisible legacy bits.
        # @param other [ActiveRecord::Base] The record being duplicated.
        # @return [Object] What ActiveRecord returns.
        sig { params(other: ActiveRecord::Base).returns(Object) }
        def initialize_dup(other)
          result = super
          clear_bitwise_raw_values_cache!
          bitwise_definitions.each_key { |column| _bitwise_detach(column) }
          result
        end

        private

        # The bitwise type of +column+, or nil when it is not a bitwise column.
        # @param column [Symbol]
        # @return [ActiveRecord::Bitwise::Type, nil]
        sig { params(column: Symbol).returns(T.nilable(Type)) }
        def _bitwise_type(column)
          type = self.class.attribute_types[column.to_s]
          type if type.is_a?(Type)
        end

        # The bitwise types of those +keys+ that name a bitwise column, in order.
        # @param keys [Array<Symbol, String>] Attribute names.
        # @return [Hash{Symbol, String => ActiveRecord::Bitwise::Type}]
        sig { params(keys: T::Array[Types::Name]).returns(T::Hash[Types::Name, Type]) }
        def _bitwise_types(keys)
          pairs = keys.filter_map { |key| (type = _bitwise_type(key.to_sym)) && [key, type] }
          pairs.to_h
        end

        # The values to write for the bitwise columns among +attrs+.
        # @param attrs [Hash] The attributes to write.
        # @param types [Hash] The bitwise types of the bitwise keys of +attrs+.
        # @return [Hash]
        sig do
          params(attrs: T::Hash[Types::Name, T.nilable(Object)], types: T::Hash[Types::Name, Type])
            .returns(T::Hash[Types::Name, T.nilable(Object)])
        end
        def _bitwise_stamped(attrs, types)
          types.to_h { |key, type| [key, _bitwise_stamp(key.to_sym, type, attrs.fetch(key))] }
        end

        # The value to store for +input+, stamped with the raw bitmask it stands for. Nothing of the record
        # changes (apart from reading the raw bitmask into the cache).
        # @param column [Symbol]
        # @param type [ActiveRecord::Bitwise::Type]
        # @param input [Object, nil] The assigned value.
        # @return [Array<Symbol, String>, nil] Nil when nil is assigned to a column that allows NULL.
        sig { params(column: Symbol, type: Type, input: Object).returns(T.nilable(Types::Flags)) }
        def _bitwise_stamp(column, type, input)
          current = _bitwise_hydrate_raw_cache(column)
          storable = _bitwise_storable(column, input)
          casted = type.cast(storable)
          return casted if storable.instance_of?(Integer) || !casted

          RawMask.stamp(casted.dup, current)
        end

        # What is assigned in place of +input+: 0 (no flags, no unmapped bits) for nil when the column is
        # NOT NULL, because NULL cannot be stored there; otherwise +input+.
        # @param column [Symbol]
        # @param input [Object, nil] The assigned value.
        # @return [Object, nil]
        sig { params(column: Symbol, input: Object).returns(Object) }
        def _bitwise_storable(column, input)
          nullable = !(input in nil) || self.class.columns_hash.fetch(column.to_s).null
          nullable ? input : 0
        end

        # Re-reads the raw bitmask of +column+ after a direct write.
        # @param column [Symbol]
        # @param type [ActiveRecord::Bitwise::Type] The bitwise type of the column.
        # @return [Integer]
        sig { params(column: Symbol, type: Type).returns(Integer) }
        def _bitwise_refresh(column, type)
          _bitwise_raw_cache[column] = type.bitmask_of(read_attribute(column))
        end

        # Clears the cached raw bitmask of +column_name+ (assigning nil drops the unmapped bits).
        # @param column_name [Symbol]
        # @return [nil]
        sig { params(column_name: Symbol).returns(NilClass) }
        def _bitwise_forget(column_name)
          _bitwise_raw_cache.store(column_name, 0)
          nil
        end

        # Takes over the raw bitmask that +casted+ carries: the Integer that was assigned, or the bitmask the
        # cache already holds (then nothing changes).
        # @param column_name [Symbol]
        # @param casted [Array<Symbol, String>] A flag array carrying a raw marker.
        # @return [Array<Symbol, String>] +casted+.
        sig { params(column_name: Symbol, casted: Types::Flags).returns(Types::Flags) }
        def _bitwise_adopt(column_name, casted)
          cache = _bitwise_raw_cache
          new_raw = RawMask.mask_of(casted)
          # An integer assignment can change only unmapped bits, leaving the flag
          # array equal to the old one; force dirty tracking so the raw value is
          # actually persisted on save.
          attribute_will_change!(column_name) unless new_raw == cache.fetch(column_name)
          cache[column_name] = new_raw
          casted
        end

        # Forgets the unmapped bits of +column+ and re-stamps its flags (used for duplicates).
        # @param column [Symbol]
        # @return [void]
        sig { params(column: Symbol).void }
        def _bitwise_detach(column)
          _bitwise_raw_cache[column] = 0
          write_attribute(column, read_attribute(column))
        end
      end
    end
  end
end
