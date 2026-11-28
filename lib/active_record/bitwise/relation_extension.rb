# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

require 'active_record'
require 'active_record/bitwise/conditions'
require 'active_record/bitwise/types'
require 'sorbet-runtime'

module ActiveRecord
  module Bitwise
    # Prepended to ActiveRecord::Relation to make batch updates and hash queries
    # understand bitwise flag arrays.
    module RelationExtension
      extend T::Sig
      extend T::Helpers

      requires_ancestor { ActiveRecord::Relation }

      # Intercepts update_all to convert bitwise attribute arrays into a
      # ghost-bit-preserving SQL expression: `(COALESCE(col, 0) & ~known_mask) | mask`.
      # Unmapped ("forgotten") bits of every matched row are preserved, matching the
      # behavior of instance-level saves.
      # @raise [UnknownValueError] If the assigned array contains values missing from the mapping.
      # @param updates [Object] The assignments.
      # @return [Integer] The number of updated rows.
      sig { params(updates: Object).returns(Integer) }
      def update_all(updates)
        return super unless updates.is_a?(Hash)

        super(Conditions.assignments(klass, updates))
      end

      protected

      # Intercepts the one method every hash condition passes through (`where`, `where!`, `where.not`,
      # `find_by`, `exists?`, `having`, ...) to serialize bitwise flag arrays into their integer bitmask
      # (exact-match semantics, like Rails' native enum), also inside nested hashes
      # (`users: { roles: [...] }`), behind dotted keys (`'users.roles' => [...]`) and in a hash wrapped in an
      # Array (`where([{ roles: [...] }])`, a hash condition from ActiveRecord 7.2). A hash that cannot hold a
      # bitwise value (see {Conditions.plain?}) goes to ActiveRecord untouched.
      # @note Use the generated `with_*`/`without_*` scopes for subset/superset matching;
      #   a hash condition matches the exact bitmask only.
      # @raise [UnknownValueError] When a flag is missing from the mapping.
      # @param opts [Object] The conditions: a Hash, strong parameters, SQL or an Arel node.
      # @param rest [Array<Object>] The bind values of SQL conditions (ActiveRecord ignores them after a Hash).
      # @return [ActiveRecord::Relation::WhereClause]
      sig { params(opts: Object, rest: T::Array[Object]).returns(ActiveRecord::Relation::WhereClause) }
      def build_where_clause(opts, rest = [])
        return super if opts.is_a?(Hash) && Conditions.plain?(klass, opts)

        conditions =
          Conditions.rewrite(klass, sanitize_forbidden_attributes(opts)) do |table|
            lookup_table_klass_from_join_dependencies(table)
          end
        super(conditions, rest)
      end

      # Builds the conditions of `having` like those of `where`. (ActiveRecord aliases the two methods, and an
      # alias keeps pointing at ActiveRecord's own implementation, past the override above.)
      # @param opts [Object] The conditions.
      # @param rest [Array<Object>] The bind values of SQL conditions.
      # @return [ActiveRecord::Relation::WhereClause]
      sig { params(opts: Object, rest: T::Array[Object]).returns(ActiveRecord::Relation::WhereClause) }
      def build_having_clause(opts, rest)
        build_where_clause(opts, rest)
      end
    end
  end
end
