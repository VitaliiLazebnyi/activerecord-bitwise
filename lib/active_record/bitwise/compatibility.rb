# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

require 'active_record'
require 'active_record/bitwise/errors'
require 'active_record/bitwise/version'
require 'active_support/core_ext/enumerable'
require 'sorbet-runtime'

module ActiveRecord
  module Bitwise
    # Checks, when the gem is loaded, that ActiveRecord still has the internal methods the gem builds on. None of
    # them is public API: a release that renames one, or changes its parameters, would leave the override of the
    # gem uncalled, and a hash condition on a bitwise column would silently compare with the wrong value.
    module Compatibility
      extend T::Sig

      # The methods of ActiveRecord::Relation the gem overrides: each takes the conditions and, optionally, the bind
      # values of SQL conditions (arity -2).
      OVERRIDDEN = %i[build_where_clause build_having_clause].freeze
      private_constant :OVERRIDDEN

      # The private methods of ActiveRecord::Relation the overrides call, each with one argument.
      CALLED = %i[sanitize_forbidden_attributes lookup_table_klass_from_join_dependencies].freeze
      private_constant :CALLED

      # Every method of ActiveRecord::Relation the gem relies on, with the arity it has in every supported
      # ActiveRecord.
      RELATION_INTERNALS = T.let(
        OVERRIDDEN.index_with(-2).merge(CALLED.index_with(1)).freeze,
        T::Hash[Symbol, Integer]
      )
      public_constant :RELATION_INTERNALS

      # Raises unless +relation+ defines every method of {RELATION_INTERNALS} (public, protected or private) with
      # the expected arity.
      # @param relation [Module] The relation class to inspect.
      # @raise [NotSupportedError] Naming the ActiveRecord version and the methods that are missing or changed.
      # @return [void]
      sig { params(relation: T::Module[T.anything]).void }
      def self.verify!(relation)
        changed = RELATION_INTERNALS.reject { |name, arity| arity_of(relation, name) == arity }
        return if changed.empty?

        raise(
          NotSupportedError,
          "activerecord-bitwise #{VERSION} does not support ActiveRecord #{ActiveRecord.version}: " \
            "it relies on #{changed.keys.map { |name| "#{relation.name}##{name}" }
.join(', ')}, " \
            'which this ActiveRecord does not define, or defines with other parameters. ' \
            'Use a release of activerecord-bitwise that supports this ActiveRecord.'
        )
      end

      # The arity of the instance method +name+ of +owner+, whatever its visibility.
      # @param owner [Module] The class or module to inspect.
      # @param name [Symbol] The method name.
      # @return [Integer, nil] Nil when +owner+ has no such method.
      sig { params(owner: T::Module[T.anything], name: Symbol).returns(T.nilable(Integer)) }
      def self.arity_of(owner, name)
        owner.instance_method(name).arity
      rescue NameError
        nil
      end
      private_class_method :arity_of
    end
  end
end
