# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

require 'active_record'
require 'active_record/bitwise/collisions'
require 'active_record/bitwise/declaration'
require 'active_record/bitwise/mapping'
require 'active_record/bitwise/types'
require 'sorbet-runtime'

module ActiveRecord
  module Bitwise
    module InstanceMethods
      # Validates (lazily, on first initialization) that every bitwise column is an integer column whose
      # byte limit can hold the highest mapped bit position.
      class ColumnValidation
        extend T::Sig

        # Name of the class-level instance variable that is set to true once every column is validated.
        MEMO = :@_bitwise_columns_validated
        private_constant :MEMO

        # The number of usable flags (signed bits) per byte limit of the column; anything else holds 31.
        CAPACITY = T.let({ 1 => 7, 2 => 15, 3 => 23, 4 => 31, 8 => 63 }.freeze, T::Hash[Integer, Integer])
        private_constant :CAPACITY

        # The capacity of a column that reports no byte limit or an unusual one.
        DEFAULT_CAPACITY = 31
        private_constant :DEFAULT_CAPACITY

        # Whether nothing is left to validate: every bitwise column of +model+ is flagged as validated.
        # @param model [Class] The model class.
        # @return [Boolean]
        sig { params(model: Types::ModelClass).returns(T::Boolean) }
        def self.done?(model)
          model.bitwise_definitions.each_value.all? { |config| config.fetch(:validated) }
        end

        # Creates the column check of +model+.
        # @param model [Class] The model class that declared the bitwise columns.
        sig { params(model: Types::ModelClass).void }
        def initialize(model)
          @model = model
        end

        # Validates the columns that are not validated yet, and records on the model when all of them are.
        # Columns of a missing table or a connection that is not usable stay unvalidated and are checked
        # again on the next call.
        # @raise [ArgumentError] When a column is not an integer column or too small for its mapping.
        # @raise [ConfigurationError] When a flag would shadow a database column.
        # @return [void]
        sig { void }
        def call
          @model.bitwise_definitions.each { |column, config| check(column, config) unless config.fetch(:validated) }
          @model.instance_variable_set(MEMO, true) if complete?
        end

        private

        # Whether the model declares bitwise columns and all of them are validated (the set of their
        # validation states is exactly {true}).
        # @return [Boolean]
        sig { returns(T::Boolean) }
        def complete?
          @model.bitwise_definitions.each_value.to_set { |config| config.fetch(:validated) } == Set[true]
        end

        # Validates one column; a database that cannot be inspected yet leaves it unvalidated.
        # @param column [Symbol]
        # @param config [Hash] The definition of the column.
        # @raise [ArgumentError] When the column does not fit its mapping.
        # @return [void]
        sig { params(column: Symbol, config: Declaration::Definition).void }
        def check(column, config)
          verify(column, config)
        rescue ArgumentError
          raise
        rescue StandardError
          nil
        end

        # Verifies the database column behind +column+ and flags it as validated.
        # @param column [Symbol]
        # @param config [Hash] The definition of the column.
        # @return [void]
        sig { params(column: Symbol, config: Declaration::Definition).void }
        def verify(column, config)
          return unless @model.connection.active? && @model.table_exists?

          verify_fit(column, Mapping.highest_position(config.fetch(:mapping)), byte_limit(column))
          verify_names(Declaration.from(column, config))
          config[:validated] = true
        end

        # The byte limit of the integer database column behind +column+ (4 when it reports none).
        # @param column [Symbol]
        # @raise [ArgumentError] When there is no such integer column.
        # @return [Integer]
        sig { params(column: Symbol).returns(Integer) }
        def byte_limit(column)
          database_column = @model.columns_hash[column.to_s]
          unless database_column&.type == :integer
            raise(ArgumentError, "Bitwise column #{column} must be an integer database column")
          end

          database_column.limit || 4
        end

        # Repeats the method-name checks of the declaration against the columns the table really has. At
        # declaration the table may not have been readable (no database while the class is loaded), and
        # then a flag named like a column was accepted.
        # @param declaration [ActiveRecord::Bitwise::Declaration] The declaration of the column.
        # @raise [ConfigurationError] When a flag would shadow a database column.
        # @return [void]
        sig { params(declaration: Declaration).void }
        def verify_names(declaration)
          Collisions.for(@model, declaration, @model.column_names).generated_methods
        end

        # Checks that the highest bit position of a mapping fits the column.
        # @param column [Symbol]
        # @param position [Integer] The highest bit position of the mapping (-1 for an empty mapping).
        # @param bytes [Integer] The byte limit of the database column (4 when it reports none).
        # @raise [ArgumentError] When +position+ does not fit.
        # @return [void]
        sig { params(column: Symbol, position: Integer, bytes: Integer).void }
        def verify_fit(column, position, bytes)
          capacity = CAPACITY.fetch(bytes, DEFAULT_CAPACITY)
          return if position < capacity

          raise(
            ArgumentError,
            "Bitwise column #{column} has limit of #{bytes} bytes (max #{capacity} flags), " \
              "but mapping requires bit shift position #{position}."
          )
        end
      end
    end
  end
end
