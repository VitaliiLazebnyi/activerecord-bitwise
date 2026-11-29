# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# The atomic methods address rows by the primary key of the model, whatever it is called.
RSpec.describe(ActiveRecord::Bitwise::Model, '#add_flag!') do
  # The bitmask stored for a row of keyed_records, read behind the gem's back and past any default scope.
  let(:raw_flags) do
    lambda do |row|
      Integer(model.connection.select_value("SELECT flags FROM keyed_records WHERE code = #{Integer(row.code)}"))
    end
  end

  context 'with a primary key that is not called id' do
    let(:model)   { build_model('keyed_records', name: 'KeyedRecord') { bitwise :flags, { low: 0, high: 1 } } }
    let!(:record) { model.create!(flags: [:low])                                                              }
    let!(:other)  { model.create!(flags: [:low])                                                              }

    it 'adds a flag through the instance method' do
      record.add_flag!(:high)

      expect(raw_flags.call(record)).to(eq(0b11))
    end

    it 'removes a flag through the instance method' do
      record.remove_flag!(:low)

      expect(record.flags).to(eq([]))
    end

    it 'updates only the row of the record' do
      record.add_flag!(:high)

      expect(raw_flags.call(other)).to(eq(0b01))
    end

    it 'adds a flag to the given records through the class method' do
      model.add_flags!(:high, records: record)

      expect([raw_flags.call(record), raw_flags.call(other)]).to(eq([0b11, 0b01]))
    end

    it 'removes a flag from the given primary keys through the class method' do
      model.remove_flags!(:low, records: [other.code])

      expect([raw_flags.call(record), raw_flags.call(other)]).to(eq([0b01, 0b00]))
    end
  end

  context 'with a composite primary key' do
    let(:model) { build_model('memberships', name: 'Membership') { bitwise :flags, { low: 0, high: 1 } } }
    let!(:record) { model.create!(group_id: 1, member_id: 2, flags: [:low])                                }
    let!(:other)  { model.create!(group_id: 2, member_id: 1, flags: [:low])                                }
    let(:stored)  { ->(row) { model.where(group_id: row.group_id, member_id: row.member_id).pick(:flags) } }

    it 'adds a flag through the instance method' do
      record.add_flag!(:high)

      expect(record.flags).to(eq(%i[low high]))
    end

    it 'updates only the row of the record' do
      record.add_flag!(:high)

      expect([stored.call(record), stored.call(other)]).to(eq([%i[low high], %i[low]]))
    end

    it 'adds a flag to the given records through the class method' do
      model.add_flags!(:high, records: [other])

      expect([stored.call(record), stored.call(other)]).to(eq([%i[low], %i[low high]]))
    end
  end

  context 'with a model that has no primary key' do
    let(:model) { build_model('keyless_records', name: 'KeylessRecord') { bitwise :flags, { low: 0, high: 1 } } }
    let(:unknown_key) { /\AUnknown primary key for table keyless_records in model / }

    it 'raises ActiveRecord::UnknownPrimaryKey from the instance method' do
      expect { model.create!.add_flag!(:high) }
        .to(raise_error(ActiveRecord::UnknownPrimaryKey, unknown_key))
    end

    it 'raises ActiveRecord::UnknownPrimaryKey from the instance method when no flag is known' do
      expect { model.create!.add_flag!(:bogus) }
        .to(raise_error(ActiveRecord::UnknownPrimaryKey, unknown_key))
    end

    it 'raises ActiveRecord::UnknownPrimaryKey from the class method' do
      expect { model.add_flags!(:high, records: [1]) }
        .to(raise_error(ActiveRecord::UnknownPrimaryKey, unknown_key))
    end
  end

  context 'with a default scope that hides the row of the record' do
    let(:model) do
      build_model('keyed_records', name: 'KeyedRecord') do
        bitwise :flags, { low: 0, high: 1 }
        default_scope { where(hidden: false) }
      end
    end
    let!(:record) { model.create!(flags: [:low], hidden: true) }

    it 'adds the flag in the database through the instance method' do
      record.add_flag!(:high)

      expect(raw_flags.call(record)).to(eq(0b11))
    end

    it 'keeps the flags of the record in step with the database' do
      record.add_flag!(:high)

      expect(record.flags).to(eq(%i[low high]))
    end

    it 'removes a flag through the instance method' do
      record.remove_flag!(:low)

      expect([record.flags, raw_flags.call(record)]).to(eq([[], 0]))
    end

    it 'leaves the default scope in place afterwards' do
      record.add_flag!(:high)

      expect(model.count).to(eq(0))
    end

    it 'does not reach the hidden row through the class method, which respects the default scope' do
      updated = model.add_flags!(:high, records: record)

      expect([updated, raw_flags.call(record)]).to(eq([0, 0b01]))
    end
  end
end
