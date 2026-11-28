# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# Negated hash conditions (+where.not+) are built by the same method as the positive ones.
RSpec.describe(ActiveRecord::Bitwise::RelationExtension, '#build_where_clause') do
  include_context 'with scope fixtures'

  let(:decisions) do
    [
      [[:admin], %i[none author both three]],
      [%i[admin author], %i[none admin author three]],
      [%w[admin author], %i[none admin author three]],
      [:admin, %i[none author both three]],
      [[], %i[admin author both three]],
      [1, %i[none author both three]],
      [[1, 5], %i[none author three]],
      ['5', %i[none admin author three]]
    ]
  end

  # Decision table: value given for the bitwise column -> fixtures NOT matching that exact bitmask.
  it 'matches the right records for every form of value', :aggregate_failures do
    decisions.each do |value, expected|
      aggregate_failures("matches #{expected.inspect} for roles: #{value.inspect}") do
        expect(names_in.call(model.where.not(roles: value))).to(eq(expected))
      end
    end
  end

  context 'with nil' do
    it 'matches every row that is not NULL' do
      expect(names_in.call(model.where.not(roles: nil))).to(eq(%i[none admin author both three]))
    end
  end

  context 'with a String key' do
    it 'serializes the value the same way' do
      string_keyed = { roles: [:admin] }.transform_keys(&:to_s)

      expect(names_in.call(model.where.not(string_keyed))).to(eq(%i[none author both three]))
    end
  end

  context 'with a Hash subclass (HashWithIndifferentAccess, as Rails params produce)' do
    it 'serializes the value the same way' do
      conditions = ActiveSupport::HashWithIndifferentAccess.new(roles: %i[admin author])

      expect(names_in.call(model.where.not(conditions))).to(eq(%i[none admin author three]))
    end
  end

  context 'with an unknown flag' do
    it 'raises UnknownValueError' do
      expect { model.where.not(roles: [:bogus]) }
        .to(raise_error(
          ActiveRecord::Bitwise::UnknownValueError, 'Unknown bitwise value(s) ["bogus"] for column roles'
        ))
    end
  end

  context 'with conditions that are not bitwise' do
    it 'leaves ordinary column conditions alone' do
      expect(names_in.call(model.where.not(id: fixtures[:admin].id))).to(eq(%i[none author both three]))
    end

    it 'leaves a SQL string alone' do
      expect(names_in.call(model.where.not('roles = 0'))).to(eq(%i[admin author both three]))
    end
  end

  context 'with a model without bitwise columns' do
    it 'behaves like plain ActiveRecord' do
      expect(build_model.where.not(id: fixtures[:admin].id).count).to(eq(4))
    end
  end

  context 'with a column whose type was replaced after declaring it bitwise' do
    it 'leaves the condition to the new type' do
      model.attribute(:roles, :integer)

      expect(names_in.call(model.where.not(roles: 1))).to(eq(%i[none author both three]))
    end
  end

  describe 'generated SQL' do
    it 'compares the column with the exact bitmask' do
      expect(model.where.not(roles: [:admin]).to_sql).to(include("#{qualified_column(model)} != 1"))
    end
  end

  context 'without a relation to negate' do
    it 'passes the conditions on untouched, which ActiveRecord then rejects' do
      expect { ActiveRecord::QueryMethods::WhereChain.new(nil).not(roles: [:admin]) }
        .to(raise_error(NoMethodError))
    end
  end
end
