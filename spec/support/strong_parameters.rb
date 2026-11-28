# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# Stands in for ActionController::Parameters, which ActiveRecord recognizes by its +permitted?+ method: query
# conditions that are not a Hash until ActiveRecord has checked and converted them.
class StrongParameters
  extend T::Sig

  # @param conditions [Hash] the conditions the parameters hold
  # @param permitted [Boolean] whether the parameters were permitted
  sig { params(conditions: T::Hash[Symbol, Object], permitted: T::Boolean).void }
  def initialize(conditions, permitted:)
    @conditions = conditions
    @permitted = permitted
  end

  # Whether the parameters may be used for mass assignment and queries.
  # @return [Boolean]
  sig { returns(T::Boolean) }
  def permitted?
    @permitted
  end

  # The conditions, as ActiveRecord reads them from permitted parameters.
  # @return [Hash]
  sig { returns(T::Hash[Symbol, Object]) }
  def to_h
    @conditions
  end
end
