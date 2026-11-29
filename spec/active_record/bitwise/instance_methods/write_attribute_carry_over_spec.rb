# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# What an assignment may and may not carry over: the unmapped bits of another record, and a NULL into a NOT NULL
# column.
RSpec.describe(ActiveRecord::Bitwise::InstanceMethods, '#write_attribute') do
  include_context 'with a user model'

  context 'when assigning the flags read from another record' do
    # admin + the unmapped bit 7
    let(:source) { plant_raw_value(model.create!, 0b1000_0001) }
    # the unmapped bit 6
    let(:target) { plant_raw_value(model.create!, 0b0100_0000) }

    it 'stores the flags with the unmapped bits of the record itself' do
      target.roles = source.roles
      target.save!

      expect(raw_value(target)).to(eq(0b0100_0001))
    end

    it 'does the same through update_columns' do
      target.update_columns(roles: source.roles)

      expect(raw_value(target)).to(eq(0b0100_0001))
    end

    it 'does not mark the record changed when the flags are the same' do
      twin = plant_raw_value(model.create!, 0b0100_0001)
      twin.roles = source.roles

      expect(twin.changed?).to(be(false))
    end
  end

  context 'when assigning flags that were read before a reload' do
    it 'stores them with the unmapped bits the row has now' do
      record = plant_raw_value(model.create!, 0b1000_0001)
      stale = record.roles
      plant_raw_value(record, 0b0100_0000).update!(roles: stale)

      expect(raw_value(record)).to(eq(0b0100_0001))
    end
  end

  context 'when assigning nil to a NOT NULL column' do
    # admin + the unmapped bit 7, in the NOT NULL column legacy_roles
    let(:record) { plant_raw_value(model.create!, 0b1000_0001, :legacy_roles) }

    it 'saves 0, as assigning the Integer 0 does' do
      record.legacy_roles = nil
      record.save!

      expect(raw_value(record, :legacy_roles)).to(eq(0))
    end

    it 'reads back no flags' do
      record.legacy_roles = nil

      expect(record.legacy_roles).to(eq([]))
    end

    it 'clears unmapped bits even when no flag was set' do
      ghosted = plant_raw_value(model.create!, 0b1000_0000, :legacy_roles)
      ghosted.update!(legacy_roles: nil)

      expect(raw_value(ghosted, :legacy_roles)).to(eq(0))
    end

    it 'stores 0 through update_columns' do
      record.update_columns(legacy_roles: nil)

      expect(raw_value(record, :legacy_roles)).to(eq(0))
    end
  end

  context 'when assigning nil to a column that allows NULL' do
    it 'still saves NULL' do
      record = model.create!(roles: [:admin])
      record.update!(roles: nil)

      expect(raw_value(record)).to(be_nil)
    end
  end
end
