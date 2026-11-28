# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

RSpec.describe(ActiveRecord::Bitwise::Model, '.find_by') do
  include_context 'with scope fixtures'

  let(:unknown) { 'Unknown bitwise value(s) ["typo"] for column roles' }
  let(:decisions) do
    [
      [5, :both],
      [1, :admin],
      %i[admin admin],
      ['author', :author],
      [%i[admin author], :both],
      [[], :none],
      [0, :none],
      [2, nil]
    ]
  end

  # Decision table: value given for the bitwise column -> the fixture found (exact bitmask).
  it 'finds the record with exactly the given flags for every form of value', :aggregate_failures do
    decisions.each do |value, expected|
      aggregate_failures("finds #{expected.inspect} for roles: #{value.inspect}") do
        expect(model.find_by(roles: value)).to(eq(expected && fixtures.fetch(expected)))
      end
    end
  end

  it 'finds the same record when the same call is repeated' do
    found = Array.new(2) { model.find_by(roles: 5) }

    expect(found).to(eq([fixtures[:both], fixtures[:both]]))
  end

  it 'combines the bitwise column with other columns' do
    named = model.create!(name: 'Ada', roles: %i[admin author])

    expect(model.find_by(name: 'Ada', roles: 5)).to(eq(named))
  end

  it 'accepts a String key' do
    string_keyed = { roles: :admin }.transform_keys(&:to_s)

    expect(model.find_by(string_keyed)).to(eq(fixtures[:admin]))
  end

  it 'raises UnknownValueError for an unknown flag instead of matching the records without flags' do
    expect { model.find_by(roles: :typo) }
      .to(raise_error(ActiveRecord::Bitwise::UnknownValueError, unknown))
  end

  it 'raises UnknownValueError for an unknown flag in a Hash subclass, as Rails params produce' do
    conditions = ActiveSupport::HashWithIndifferentAccess.new(roles: :typo)

    expect { model.find_by(conditions) }
      .to(raise_error(ActiveRecord::Bitwise::UnknownValueError, unknown))
  end

  it 'raises UnknownValueError for an unknown flag next to a condition on another column' do
    expect { model.find_by(name: 'Ada', roles: :typo) }
      .to(raise_error(ActiveRecord::Bitwise::UnknownValueError, unknown))
  end

  it 'leaves conditions on other columns to ActiveRecord' do
    named = model.create!(name: 'Ada')

    expect(model.find_by(name: 'Ada')).to(eq(named))
  end

  it 'keeps the cached statement of ActiveRecord for conditions on other columns' do
    model.find_by(name: 'Ada')
    allow(model).to(receive(:all).and_call_original)
    model.find_by(name: 'Ada')

    expect(model).not_to(have_received(:all))
  end

  it 'leaves SQL conditions to ActiveRecord' do
    named = model.create!(name: 'Ada')

    expect(model.find_by('name = ?', 'Ada')).to(eq(named))
  end

  it 'works on a model without bitwise columns' do
    plain = build_model
    row = plain.create!(name: 'Ada')

    expect(plain.find_by(name: 'Ada')).to(eq(row))
  end

  context 'with an attribute alias of the bitwise column' do
    before { model.alias_attribute(:duties, :roles) }

    it 'finds the record by a scalar value' do
      expect(model.find_by(duties: :admin)).to(eq(fixtures[:admin]))
    end

    it 'raises UnknownValueError for an unknown flag' do
      expect { model.find_by(duties: :typo) }
        .to(raise_error(ActiveRecord::Bitwise::UnknownValueError, unknown))
    end
  end

  describe '.find_by!' do
    it 'finds the record by a raw bitmask' do
      expect(model.find_by!(roles: 5)).to(eq(fixtures[:both]))
    end

    it 'finds the record by a flag name' do
      expect(model.find_by!(roles: :admin)).to(eq(fixtures[:admin]))
    end

    it 'raises ActiveRecord::RecordNotFound when no record has exactly these flags' do
      expect { model.find_by!(roles: 2) }
        .to(raise_error(ActiveRecord::RecordNotFound))
    end
  end
end
