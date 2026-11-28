# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

require 'active_record'
require 'active_record/bitwise/atomic_update'
require 'active_record/bitwise/instance_methods/attribute_writes'
require 'active_record/bitwise/instance_methods/raw_cache'
require 'active_record/bitwise/raw_mask'
require 'sorbet-runtime'

module ActiveRecord
  module Bitwise
    module InstanceMethods
      # Shared implementation of the instance-level atomic methods (`add_<singular>!` / `remove_<singular>!`).
      module AtomicOperations
        extend T::Sig
        extend T::Helpers

        requires_ancestor { ActiveRecord::Base }
        requires_ancestor { RawCache }

        private

        # Adds or removes flags of +column_name+ with one atomic UPDATE, then re-synchronizes the record.
        # @note The database update and read-back run inside a transaction with a
        #   row lock. If an *enclosing* transaction is later rolled back, the
        #   in-memory attribute keeps the applied value (like `update_column`);
        #   call `reload` after a rollback if you need the record re-synchronized.
        # @raise [ActiveRecord::ActiveRecordError] When called on a new (unsaved) record.
        # @param column_name [Symbol]
        # @param operation [Symbol] Either :add or :remove.
        # @param values [Array<Object>] The flags to add or remove.
        # @return [void]
        sig { params(column_name: Symbol, operation: Symbol, values: T::Array[Object]).void }
        def _bitwise_atomic_update!(column_name, operation, values)
          message = "cannot atomically #{operation} #{column_name} on a new record; save the record first"
          raise(ActiveRecordError, message) if new_record?

          transaction { _bitwise_apply(column_name, operation, values) }
        end

        # Runs the class-level atomic UPDATE (see {Model::GeneratedMethods}) for this record and reads the
        # result back. Both statements address the row by the primary key of the model and ignore its default
        # scope: the record is in hand, whatever scope would hide its row.
        # @param column_name [Symbol]
        # @param operation [Symbol] Either :add or :remove.
        # @param values [Array<Object>] The flags to add or remove.
        # @raise [ActiveRecord::RecordNotFound] When the row no longer exists.
        # @return [void]
        sig { params(column_name: Symbol, operation: Symbol, values: T::Array[Object]).void }
        def _bitwise_apply(column_name, operation, values)
          klass = self.class
          # In a list, because a composite primary key is an Array itself.
          ids = [id]
          klass.unscoped do
            klass.__send__(:"_bitwise_#{operation}_#{column_name}", values, ids)
            _bitwise_store(column_name, AtomicUpdate.rows(klass, ids).lock(true).pick(column_name))
          end
        end

        # Stores the raw bitmask of +plucked+, the value just read from the database, as the record's value for
        # +column_name+ (like assigning the Integer: flags and unmapped bits are those of the row).
        # @param column_name [Symbol]
        # @param plucked [Object, nil] The column value as read (the flag array, stamped with the raw bitmask),
        #   or nil when there is no such row (a NULL column reads as an empty flag array).
        # @raise [ActiveRecord::RecordNotFound] When +plucked+ is nil. The record is left as it was.
        # @return [void]
        sig { params(column_name: Symbol, plucked: T.nilable(Object)).void }
        def _bitwise_store(column_name, plucked)
          raise(RecordNotFound, _bitwise_missing_row(column_name)) unless plucked

          write_attribute(column_name, RawMask.mask_of(plucked))
          _bitwise_settle(column_name)
        end

        # Why an atomic update of +column_name+ could not be read back.
        # @param column_name [Symbol]
        # @return [String]
        sig { params(column_name: Symbol).returns(String) }
        def _bitwise_missing_row(column_name)
          "cannot atomically update #{column_name}: the row of #{self.class.name} #{id} no longer exists"
        end

        # Forgets the pending changes of +column_name+ (the value just written equals the database).
        # @param column_name [Symbol]
        # @return [void]
        sig { params(column_name: Symbol).void }
        def _bitwise_settle(column_name)
          clear_attribute_changes([column_name])
        end
      end
    end
  end
end
