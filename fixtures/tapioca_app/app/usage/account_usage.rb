# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# Calls every kind of method the `bitwise` macro generates, in every documented form. `srb tc` checks the calls
# against the RBI that `tapioca dsl` generated with the compiler of the gem, and script/runtime_check.rb runs
# them: the signatures of the methods below are checked by sorbet-runtime then, so a generated signature that
# promises another result than the method returns fails there.
module AccountUsage
  extend T::Sig

  # Assigns everything the column setter takes: flag names, one name, a raw bitmask and nil.
  # @param account [Account]
  # @return [Array<Array<Symbol, String>>] the flags the getter returned after each assignment
  sig { params(account: Account).returns(T::Array[T::Array[T.any(Symbol, String)]]) }
  def self.column_setter(account)
    [%i[admin editor], ['admin'], :editor, 'admin', 3, nil].map do |value|
      account.roles = value
      account.roles
    end
  end

  # Assigns everything a flag setter takes: booleans and the values a form submits.
  # @param account [Account]
  # @return [Array<Boolean>] what the predicate returned after each assignment
  sig { params(account: Account).returns(T::Array[T::Boolean]) }
  def self.flag_setter(account)
    [true, '0', 1, nil, '1', :off].map do |value|
      account.admin = value
      account.admin?
    end
  end

  # Sets one flag of every column, with and without the prefix, and asks every predicate.
  # @param account [Account]
  # @return [Array<Boolean>]
  sig { params(account: Account).returns(T::Array[T::Boolean]) }
  def self.predicates(account)
    account.editor = true
    account.banned = true
    account.can_read = true
    [account.admin?, account.editor?, account.active?, account.banned?, account.can_read?, account.can_manage?]
  end

  # Sets a flag and saves the record, with and without the prefix.
  # @param account [Account]
  # @return [Array<Boolean>]
  sig { params(account: Account).returns(T::Array[T::Boolean]) }
  def self.bang_methods(account)
    [account.active!, account.can_manage!]
  end

  # Calls every instance-level atomic method of the plural columns (each has a singular and a plural name), with
  # flag names and with an array of them.
  # @param account [Account] a saved record
  # @return [Array<Array<Symbol, String>>] the flags of the two columns afterwards
  sig { params(account: Account).returns(T::Array[T::Array[T.any(Symbol, String)]]) }
  def self.atomic_methods(account)
    account.add_role!(:admin)
    account.remove_roles!(%i[admin editor])
    account.add_roles!(:admin, 'editor')
    account.remove_role!('editor')
    account.remove_permissions!(:read)
    account.add_permission!(:manage)
    account.add_permissions!(['read'])
    account.remove_permission!(:manage)
    [account.roles, account.permissions]
  end

  # Calls the instance-level atomic methods of the column whose name is already singular.
  # @param account [Account] a saved record
  # @return [Array<Symbol, String>] the flags of the column afterwards
  sig { params(account: Account).returns(T::Array[T.any(Symbol, String)]) }
  def self.singular_atomic_methods(account)
    account.remove_status!(:active, :banned)
    account.add_status!(:active)
    account.status
  end

  # Calls every class-level atomic method.
  # @param account [Account] a saved record
  # @return [Array<Integer, nil>] the number of rows each call updated (nil: there was nothing to update)
  sig { params(account: Account).returns(T::Array[T.nilable(Integer)]) }
  def self.class_atomic_methods(account)
    [
      Account.add_roles!(:editor, records: account),
      Account.remove_roles!(:editor, 'editor', records: [account.id]),
      Account.add_status!(%i[banned], records: account.id),
      Account.remove_status!(:banned, records: Account.all),
      Account.add_permissions!(:read, records: nil),
      Account.remove_permissions!(:manage, records: [])
    ]
  end

  # Chains the four scopes of the three columns; the result is a relation of the model.
  # @return [Array<Account>]
  sig { returns(T::Array[Account]) }
  def self.chained_scopes
    Account.with_roles(:admin).with_any_status(:active, 'banned').without_permissions(:manage)
      .with_exact_roles(%i[admin]).order(:name).to_a
  end

  # Calls the scopes with the blank arguments the README documents, on the model and on a relation.
  # @return [Array<Account, nil>]
  sig { returns(T::Array[T.nilable(Account)]) }
  def self.blank_scopes
    [
      Account.with_roles(nil).first,
      Account.with_roles([]).first,
      Account.with_roles(0).first,
      Account.with_exact_roles.first,
      Account.with_any_roles(nil).first,
      Account.without_roles(nil).first,
      Account.where(name: 'first').with_roles(:admin).first
    ]
  end

  # Reads the mapping of a column.
  # @return [Hash{Symbol => Integer}, nil]
  sig { returns(T.nilable(T::Hash[Symbol, Integer])) }
  def self.schema
    Account.bitwise_schema(:permissions)
  end
end
