# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

require 'active_record'
require 'active_record/bitwise/errors'
require 'active_record/bitwise/scope_query'
require 'active_record/bitwise/type'
require 'active_record/bitwise/types'
require 'sorbet-runtime'

module ActiveRecord
  module Bitwise
    # Rewrites the bitwise values of a conditions or assignments hash (`where`, `update_all`) into integer
    # bitmasks. Non-bitwise keys and values that already are integers pass through untouched.
    module Conditions
      extend T::Sig

      # A hash entry that holds flag names for a bitwise column.
      class Target
        extend T::Sig

        # The hash key, as the caller spelled it (the column name as a Symbol or as a String).
        # @return [Symbol, String]
        sig { returns(Types::Name) }
        attr_reader :key

        # The column the entry belongs to.
        # @return [Symbol]
        sig { returns(Symbol) }
        attr_reader :column

        # The flag names the caller supplied.
        # @return [Object]
        sig { returns(Object) }
        attr_reader :value

        # The bitwise type of the column.
        # @return [ActiveRecord::Bitwise::Type]
        sig { returns(Type) }
        attr_reader :type

        # Creates the target of one bitwise key of a conditions or assignments hash.
        # @param key [Symbol, String] The hash key.
        # @param column [Symbol] The column the key names.
        # @param value [Object] The flag names.
        # @param type [ActiveRecord::Bitwise::Type] The bitwise type of the column.
        sig { params(key: Types::Name, column: Symbol, value: Object, type: Type).void }
        def initialize(key, column, value, type)
          @key = key
          @column = column
          @value = value
          @type = type
        end

        # The supplied flags, cast to the column's flag array.
        # @param refusal [String] Appended to the error message.
        # @raise [UnknownValueError] When a flag is missing from the mapping.
        # @return [Array<Symbol, String>]
        sig { params(refusal: String).returns(Types::Flags) }
        def flags(refusal)
          casted = type.flags(value)
          unknown = casted.reject { |flag| type.mapping_strings.include?(flag.to_s) }
          return casted if unknown.empty?

          raise(UnknownValueError, "Unknown bitwise value(s) #{unknown.map(&:to_s)} for column #{column}#{refusal}")
        end

        # The exact bitmask a `where` condition compares the column with: the number a bare numeric String
        # spells, otherwise the bitmask of the supplied flags.
        # @raise [UnknownValueError] When a flag is missing from the mapping.
        # @return [Integer, nil]
        sig { returns(T.nilable(Integer)) }
        def bitmask
          type.decimal(value) || type.serialize(flags(''))
        end
      end

      # Rewrites the conditions on one model. A bitwise column is recognized under its own name and under an
      # attribute alias, at the top level, inside a nested hash (`users: { roles: [...] }`) and behind a
      # dotted key (`'users.roles' => [...]`); nested and dotted keys are resolved to a model the way
      # ActiveRecord's predicate builder resolves them.
      class Rewrite
        extend T::Sig

        # Finds the model behind a table name that no association of the model explains (ActiveRecord asks the
        # joins of the relation).
        Tables = T.type_alias { T.proc.params(table: String).returns(T.nilable(Types::ModelClass)) }
        public_constant :Tables

        # Creates the rewrite of conditions on +klass+.
        # @param klass [Class] The model class the conditions apply to.
        # @param tables [Proc, nil] Finds the model of a joined table by its name.
        sig { params(klass: Types::ModelClass, tables: T.nilable(Tables)).void }
        def initialize(klass, tables)
          @klass = klass
          @tables = tables
        end

        # The entries of +hash+ whose value changes, with their new values.
        # @param hash [Hash] The conditions.
        # @raise [UnknownValueError] When a flag is missing from the mapping.
        # @return [Hash]
        sig { params(hash: Types::Params).returns(Types::Params) }
        def changes(hash)
          changed = hash.filter_map { |key, value| change(key, value) }
          changed.to_h
        end

        # The bitwise type of the column +name+ of the model (also under an attribute alias; compared as
        # Strings, so that no Symbol is made from a key).
        # @param name [String] A column name or an attribute alias.
        # @return [ActiveRecord::Bitwise::Type, nil] Nil when it is not a bitwise column.
        sig { params(name: String).returns(T.nilable(Type)) }
        def type_of(name)
          type = @klass.attribute_types[@klass.attribute_aliases.fetch(name, name)]
          type if type.is_a?(Type)
        end

        # The bitmask to compare the column +name+ with, when it is a bitwise column of the model and +value+
        # holds flags.
        # @param name [String] A column name or an attribute alias.
        # @param value [Object] The condition value.
        # @raise [UnknownValueError] When a flag is missing from the mapping.
        # @return [Integer, nil] Nil when the condition is left to ActiveRecord.
        sig { params(name: String, value: Object).returns(T.nilable(Integer)) }
        def bitmask(name, value)
          type = type_of(name) unless Conditions.mask_like?(value)
          Target.new(name, type.column_name, value, type).bitmask if type
        end

        private

        # The entry that replaces +key+, if its value changes.
        # @param key [Object] A key of the conditions (anything but a Symbol or a String names no column).
        # @param value [Object] Its value.
        # @return [Array, nil] The key and its new value.
        sig { params(key: Object, value: Object).returns(T.nilable([Object, Object])) }
        def change(key, value)
          replacement = replacement(key.to_s, value)
          [key, replacement] if replacement
        end

        # The new value of the condition on +name+: a bitmask, or the rewritten conditions of another table.
        # @param name [String] The key.
        # @param value [Object] Its value.
        # @return [Object, nil] Nil when the condition stays as it is.
        sig { params(name: String, value: Object).returns(T.nilable(Object)) }
        def replacement(name, value)
          bitmask(name, value) || (value.is_a?(Hash) ? nested(name, value) : dotted(name, value))
        end

        # The rewritten conditions on the table or association +table+.
        # @param table [String] A table or association name.
        # @param conditions [Hash] The conditions on it.
        # @return [Hash, nil] Nil when no model is known for +table+.
        sig { params(table: String, conditions: Types::Params).returns(T.nilable(Types::Params)) }
        def nested(table, conditions)
          model = model_of(table)
          model && Conditions.serialize(model, conditions, &@tables)
        end

        # The bitmask for a dotted key such as +users.roles+: everything before the last dot names the table or
        # association, the rest the column.
        # @param path [String] The key.
        # @param flags [Object] Its value.
        # @return [Integer, nil] Nil when the key has no dot or does not name a bitwise column.
        sig { params(path: String, flags: Object).returns(T.nilable(Integer)) }
        def dotted(path, flags)
          table, _dot, column = path.rpartition('.')
          model = model_of(table) unless table.empty?
          model && Rewrite.new(model, nil).bitmask(column, flags)
        end

        # The model behind the table or association +name+: an association of the model (also by its singular
        # name), the model's own table, or a joined table.
        # @param name [String] A table or association name.
        # @return [Class, nil] Nil when no model is known for +name+.
        sig { params(name: String).returns(T.nilable(Types::ModelClass)) }
        def model_of(name)
          reflection = @klass._reflect_on_association(name) || @klass._reflect_on_association(name.singularize)
          return (reflection.klass unless reflection.polymorphic?) if reflection

          name == @klass.table_name ? @klass : @tables&.call(name)
        end
      end

      # Finds the entries of an assignments hash that hold flag names for a bitwise column.
      class Scan
        extend T::Sig

        # Creates the scan of +hash+ for keys that name bitwise columns.
        # @param klass [Class] The model class owning the bitwise definitions.
        # @param hash [Hash] The conditions or assignments.
        # @param skip [Method] Tells which values are left alone (they already are masks, or SQL).
        sig { params(klass: Types::ModelClass, hash: Types::Params, skip: Method).void }
        def initialize(klass, hash, skip)
          @klass = klass
          @hash = hash
          @skip = skip
        end

        # The entries to rewrite, column by column (Symbol key first, then String key).
        # @return [Array<Target>]
        sig { returns(T::Array[Target]) }
        def targets
          @klass.bitwise_definitions.each_key.flat_map { |column| [[column, column], [column, column.to_s]] }
            .filter_map { |column, key| target(column, key) }
        end

        private

        # The entry for +key+, unless it is absent, left alone, or not a bitwise column.
        # @param column [Symbol] The bitwise column.
        # @param key [Symbol, String] A spelling of its name.
        # @return [Target, nil]
        sig { params(column: Symbol, key: Types::Name).returns(T.nilable(Target)) }
        def target(column, key)
          return unless @hash.key?(key)

          value = @hash.fetch(key)
          type = @klass.attribute_types[column.to_s]
          Target.new(key, column, value, type) if !@skip.call(value) && type.is_a?(Type)
        end
      end

      # Why an unknown value in an assignment is refused rather than ignored.
      REFUSAL = '; refusing to zero unrecognized flags via update_all'
      private_constant :REFUSAL

      # Serializes bitwise values inside a `where`-style conditions hash into their integer bitmask
      # representation (exact-match semantics), also inside nested hashes and behind dotted keys. Non-bitwise
      # keys and already-integer values pass through untouched.
      # @param klass [Class] The model class owning the bitwise definitions.
      # @param hash [Hash] The conditions hash.
      # @param tables [Proc, nil] Finds the model of a joined table by its name (see {Rewrite::Tables}).
      # @raise [UnknownValueError] When a flag is missing from the mapping.
      # @return [Hash] The (possibly copied) conditions hash.
      sig do
        params(klass: Types::ModelClass, hash: Types::Params, tables: T.nilable(Rewrite::Tables)).returns(Types::Params)
      end
      def self.serialize(klass, hash, &tables)
        changes = Rewrite.new(klass, tables).changes(hash)
        changes.empty? ? hash : hash.merge(changes)
      end

      # The conditions of a relation with their bitwise values serialized (see {serialize}): a hash, or a hash at
      # the head of an Array, which ActiveRecord 7.2 and newer unpack into a hash condition
      # (`where([{ roles: [...] }])`). Anything else (SQL, an Arel node) is returned as it is.
      # @param klass [Class] The model class of the relation.
      # @param conditions [Object] The first argument of `where`, after strong parameters became a Hash.
      # @param tables [Proc, nil] Finds the model of a joined table by its name (see {Rewrite::Tables}).
      # @raise [UnknownValueError] When a flag is missing from the mapping.
      # @return [Object]
      sig do
        params(klass: Types::ModelClass, conditions: Object, tables: T.nilable(Rewrite::Tables)).returns(Object)
      end
      def self.rewrite(klass, conditions, &tables)
        case conditions
        when Hash then serialize(klass, conditions, &tables)
        when Array then listed(klass, conditions, &tables)
        else conditions
        end
      end

      # The Array form of the conditions, with the hash at its head serialized.
      # @param klass [Class] The model class of the relation.
      # @param list [Array] The conditions and their bind values.
      # @param tables [Proc, nil] Finds the model of a joined table by its name.
      # @return [Array] +list+ itself unless it starts with a hash.
      sig do
        params(klass: Types::ModelClass, list: T::Array[Object], tables: T.nilable(Rewrite::Tables))
          .returns(T::Array[Object])
      end
      def self.listed(klass, list, &tables)
        head, *binds = list
        head.is_a?(Hash) ? [serialize(klass, head, &tables), *binds] : list
      end
      private_class_method :listed

      # Whether no entry of +hash+ can need rewriting, known without looking at any column type: the model
      # declares no bitwise column, and no entry leads to another model (a nested hash, a dotted key). This is
      # the case of every query on a model that does not use the gem, which then costs one pass over the keys.
      # @param klass [Class] The model class of the relation.
      # @param hash [Hash] The conditions.
      # @return [Boolean]
      sig { params(klass: Types::ModelClass, hash: Types::Params).returns(T::Boolean) }
      def self.plain?(klass, hash)
        klass.bitwise_definitions.empty? && hash.none? { |key, value| value.is_a?(Hash) || key.to_s.include?('.') }
      end

      # Whether +conditions+ is a hash with a key that names a bitwise column of +klass+ (or an alias of one).
      # @param klass [Class] The model class. (Declared +T.untyped+: {Model::Finders#find_by} passes +self+,
      #   which Sorbet types as the module, not as the model class that extends it.)
      # @param conditions [Object] The first argument of a finder.
      # @return [Boolean]
      sig { params(klass: T.untyped, conditions: Object).returns(T::Boolean) }
      def self.bitwise?(klass, conditions)
        return false unless conditions.is_a?(Hash)

        rewrite = Rewrite.new(klass, nil)
        conditions.each_key.any? { |key| rewrite.type_of(key.to_s) }
      end

      # Rewrites the bitwise values of an `update_all` assignments hash into SQL expressions that keep
      # the column's unmapped ("forgotten") bits: `(COALESCE(col, 0) & ~known_mask) | mask`. The mask
      # is recomputed from the flags alone (ignoring any smuggled raw-value marker), so `update_all`
      # cannot be used to inject arbitrary bits.
      # @param klass [Class] The model class owning the bitwise definitions.
      # @param updates [Hash] The assignments.
      # @raise [UnknownValueError] When a flag is missing from the mapping.
      # @return [Hash] A copy of +updates+ with the bitwise values rewritten.
      sig { params(klass: Types::ModelClass, updates: Types::Params).returns(Types::Params) }
      def self.assignments(klass, updates)
        updates.merge(
          Scan.new(klass, updates, method(:sql_or_mask?)).targets.to_h do |target|
            [target.key, assignment(klass, target)]
          end
        )
      end

      # The SQL expression that stores the flags of +target+ and keeps the unmapped bits.
      # @param klass [Class] The model class.
      # @param target [Target] The entry to rewrite.
      # @return [Arel::Nodes::SqlLiteral]
      sig { params(klass: Types::ModelClass, target: Target).returns(Arel::Nodes::SqlLiteral) }
      def self.assignment(klass, target)
        type = target.type
        # The column is qualified with the table, which keeps the expression unambiguous when the relation joins.
        sql = "(COALESCE(#{ScopeQuery::Clause::COLUMN}, 0) & #{~type.known_mask}) | #{type.mask(target.flags(REFUSAL))}"
        Arel.sql(ScopeQuery::Clause.new(sql, [], target.column).sql(klass.connection, klass.table_name))
      end
      private_class_method :assignment

      # Whether `where` leaves +value+ alone: it is nil, a mask, a non-empty list of masks, or something that
      # holds no flag names at all (a range, a subquery, the placeholder of a cached statement).
      # @param value [Object] A condition value.
      # @return [Boolean]
      sig { params(value: Object).returns(T::Boolean) }
      def self.mask_like?(value)
        case value
        in Integer | nil | Range | Relation | StatementCache::Substitute then true
        in Array[Integer, *] => list then list.all?(Integer)
        else false
        end
      end

      # Whether `update_all` leaves +value+ alone: it is nil, a mask or SQL.
      # @param value [Object] An assigned value.
      # @return [Boolean]
      sig { params(value: Object).returns(T::Boolean) }
      def self.sql_or_mask?(value)
        case value
        in Integer | nil | Arel::Nodes::SqlLiteral | Arel::Nodes::Node then true
        else false
        end
      end
      private_class_method :sql_or_mask?
    end
  end
end
