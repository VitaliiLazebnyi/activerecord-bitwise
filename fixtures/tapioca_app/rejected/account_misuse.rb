# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# Calls that the generated RBI must refuse. script/tapioca_dsl.rb type-checks this file on its own and requires
# an error on the line after every "Rejected:" comment, and no error anywhere else: a signature that became too
# wide, or a method that the compiler should not declare, fails the check.
module AccountMisuse
  extend T::Sig

  # The refused calls on a record.
  # @param account [Account]
  # @return [void]
  sig { params(account: Account).void }
  def self.record(account)
    # Rejected: a Float is neither a flag name nor a bitmask.
    account.roles = 1.5
    # Rejected: a flag setter takes what an ActiveModel boolean casts, not an Array.
    account.admin = [true]
    # Rejected: the flags of a prefixed column have no unprefixed methods.
    account.read?
    # Rejected: a flag that is not declared.
    account.owner?
    # Rejected: an atomic method takes flag names, not a bitmask.
    account.add_role!(1)
    # Rejected: the column name is already singular, there is no other spelling.
    account.add_statuses!(:active)
    # Rejected: an instance-level atomic method returns nothing.
    account.add_role!(:admin).positive?
    # Rejected: the getter returns an Array of flag names.
    account.roles.positive?
    # Rejected: the bang method returns true, not the record.
    account.admin!.roles
  end

  # The refused calls on the model.
  # @param account [Account]
  # @return [void]
  sig { params(account: Account).void }
  def self.model(account)
    # Rejected: the records are a required keyword.
    Account.add_roles!(:admin)
    # Rejected: the number of updated rows may be nil.
    Account.add_roles!(:admin, records: account).positive?
    # Rejected: a Float is neither a flag name nor a bitmask.
    Account.with_roles(1.5)
    # Rejected: the scope returns a relation of the model, which has no such scope.
    Account.with_roles(:admin).with_any_statuses(:active)
    # Rejected: a column is named by a Symbol or a String.
    Account.bitwise_schema(1)
  end
end
