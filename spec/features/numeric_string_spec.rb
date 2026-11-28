# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# A numeric String from a request is a flag name like any other, never a raw bitmask.
RSpec.describe('Numeric Strings assigned to a bitwise column') do
  include_context 'with a user model'

  let(:record) { model.new(roles: '255') }

  it 'sets no flag' do
    expect(record.roles).to(eq(%w[255]))
  end

  it 'is reported by the validator' do
    record.validate

    expect(record.errors[:roles]).to(eq(['contains invalid values: 255']))
  end

  it 'stores no bit when the record is saved without validation' do
    record.save!(validate: false)

    expect(raw_value(record)).to(eq(0))
  end

  it 'keeps the unmapped bits of a persisted record, like any other unknown name' do
    ghosted = plant_raw_value(model.create!, 0b1_0000_0001)
    ghosted.roles = '255'
    ghosted.save!(validate: false)

    expect(raw_value(ghosted)).to(eq(0b1_0000_0000))
  end

  it 'is an unknown name inside an Array too' do
    expect(model.new(roles: %w[admin 8]).roles).to(eq([:admin, '8']))
  end

  context 'when a flag is called like a number' do
    let(:model) { build_model { bitwise :roles, { '5': 0, other: 1 } } }

    it 'sets that flag' do
      expect(model.new(roles: '5').roles).to(eq([:'5']))
    end

    it 'matches that flag in a hash condition' do
      flagged = model.create!(roles: [:'5'])

      expect(model.where(roles: '5').to_a).to(eq([flagged]))
    end
  end

  context 'with a hash condition' do
    it 'still reads a numeric String as the bitmask to compare with' do
      both = model.create!(roles: %i[admin author])

      expect(model.where(roles: '5').to_a).to(eq([both]))
    end
  end
end
