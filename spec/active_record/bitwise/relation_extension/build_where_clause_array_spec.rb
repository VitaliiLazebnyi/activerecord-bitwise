# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# A hash wrapped in an Array (`where([{ roles: [...] }])`). ActiveRecord 7.2 and newer unpack the Array and build
# a hash condition from it; ActiveRecord 7.1 takes an Array for SQL with bind values only and fails on a hash.
RSpec.describe(ActiveRecord::Bitwise::RelationExtension, '#build_where_clause') do
  include_context 'with scope fixtures'

  let(:unpacks_arrays) { ActiveRecord.version >= Gem::Version.new('7.2')      }
  let(:unknown)        { 'Unknown bitwise value(s) ["typo"] for column roles' }

  it 'matches the exact bitmask where ActiveRecord takes the form, and fails like ActiveRecord where it does not' do
    expected = unpacks_arrays ? %i[both] : NoMethodError

    expect(outcome_of { names_in.call(model.where([{ roles: %i[admin author] }])) }).to(eq(expected))
  end

  it 'keeps what follows the hash in the Array' do
    expected = unpacks_arrays ? %i[both] : NoMethodError

    expect(outcome_of { names_in.call(model.where([{ roles: %i[admin author] }, 1])) }).to(eq(expected))
  end

  it 'raises UnknownValueError for an unknown flag instead of matching the records without flags' do
    expect { model.where([{ roles: [:typo] }]) }
      .to(raise_error(ActiveRecord::Bitwise::UnknownValueError, unknown))
  end

  it 'leaves SQL with bind values in an Array to ActiveRecord' do
    expect(names_in.call(model.where(['roles > ? AND roles < ?', 4, 6]))).to(eq(%i[both]))
  end
end
