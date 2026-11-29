# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# Runs the calls of AccountUsage against the database and compares what they return with what the README
# documents. Usage (from the root of the application): bundle exec ruby script/runtime_check.rb

require_relative '../config/environment'

account = Account.new(name: 'first')
observed = {
  column_setter: AccountUsage.column_setter(account),
  flag_setter: AccountUsage.flag_setter(account),
  predicates: AccountUsage.predicates(account),
  bang_methods: AccountUsage.bang_methods(account),
  atomic_methods: AccountUsage.atomic_methods(account),
  singular_atomic_methods: AccountUsage.singular_atomic_methods(account),
  class_atomic_methods: AccountUsage.class_atomic_methods(account),
  chained_scopes: AccountUsage.chained_scopes.map(&:name),
  blank_scopes: AccountUsage.blank_scopes.map { |found| found&.name },
  schema: AccountUsage.schema
}
expected = {
  column_setter: [%i[admin editor], [:admin], [:editor], [:admin], %i[admin editor], []],
  flag_setter: [true, false, true, false, true, false],
  predicates: [false, true, false, true, true, false],
  bang_methods: [true, true],
  atomic_methods: [[:admin], [:read]],
  singular_atomic_methods: [:active],
  class_atomic_methods: [1, 1, 1, 1, nil, nil],
  chained_scopes: ['first'],
  blank_scopes: [nil, nil, nil, nil, 'first', 'first', 'first'],
  schema: { read: 0, manage: 1 }
}

differences = expected.reject { |name, result| observed.fetch(name) == result }
differences.each_key do |name|
  warn("#{name}: expected #{expected.fetch(name).inspect}, got #{observed.fetch(name).inspect}")
end
abort('The generated methods do not behave as documented.') unless differences.empty?
puts("The generated methods behave as documented (#{expected.size} groups of calls).")
