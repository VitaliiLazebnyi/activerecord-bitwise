# typed: strong
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

require 'active_record'
require 'active_record/bitwise/bitwise_validator'
require 'active_record/bitwise/compatibility'
require 'active_record/bitwise/conditions'
require 'active_record/bitwise/errors'
require 'active_record/bitwise/model'
require 'active_record/bitwise/relation_extension'
require 'active_record/bitwise/type'
require 'active_record/bitwise/types'
require 'active_record/bitwise/version'
require 'sorbet-runtime'

module ActiveRecord
  # The main namespace for the ActiveRecord::Bitwise gem, which provides capabilities
  # to store multiple boolean or enum values in a single integer column.
  module Bitwise
    extend T::Sig

    # Serializes bitwise values inside a `where`-style conditions hash into their
    # integer bitmask representation (exact-match semantics), also inside nested hashes
    # (`users: { roles: [...] }`) and behind dotted keys (`'users.roles' => [...]`). Non-bitwise keys and
    # already-integer values pass through untouched.
    # @param klass [Class] The model class owning the bitwise definitions.
    # @param hash [Hash] The conditions hash.
    # @param tables [Proc, nil] Called with the name of a table that no association of the model explains;
    #   returns its model class, or nil to leave the conditions on that table alone.
    # @raise [UnknownValueError] When a flag is missing from the mapping.
    # @return [Hash] The (possibly copied) conditions hash.
    sig do
      params(klass: Types::ModelClass, hash: Types::Params, tables: T.nilable(Conditions::Rewrite::Tables))
        .returns(Types::Params)
    end
    def self.serialize_conditions(klass, hash, &tables)
      Conditions.serialize(klass, hash, &tables)
    end
  end
end

ActiveSupport.on_load(:active_record) do
  # Before the override is prepended: afterwards the relation would answer with the methods of the gem.
  ActiveRecord::Bitwise::Compatibility.verify!(ActiveRecord::Relation)
  extend ActiveRecord::Bitwise::Model
  ActiveRecord::Relation.prepend(ActiveRecord::Bitwise::RelationExtension)
end
