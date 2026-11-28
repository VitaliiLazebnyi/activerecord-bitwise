# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

RSpec.describe(ActiveRecord::Bitwise::Conditions, '.bitwise?') do
  include_context 'with a user model'

  let(:decisions) do
    [
      [{ roles: :admin }, true],
      [{ name: 'Ada', roles: 5 }.transform_keys(&:to_s), true],
      [{ name: 'Ada' }, false],
      [{}, false],
      ['roles = 1', false],
      [['roles = ?', 1], false],
      [nil, false]
    ]
  end

  # Decision table: first argument of a finder -> whether it is a hash with a key that names a bitwise column.
  it 'is true exactly for a hash with a key that names a bitwise column', :aggregate_failures do
    decisions.each do |conditions, expected|
      aggregate_failures("is #{expected} for #{conditions.inspect}") do
        expect(described_class.bitwise?(model, conditions)).to(be(expected))
      end
    end
  end
end
