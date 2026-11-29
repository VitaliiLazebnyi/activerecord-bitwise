# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# A write that ActiveRecord refuses leaves no trace on the record.
RSpec.describe(ActiveRecord::Bitwise::InstanceMethods, '#update_columns') do
  include_context 'with a user model'

  context 'when update_columns is refused' do
    let(:record) { model.new }

    before { capture_error { record.update_columns(roles: 0b1000_0000) } }

    it 'still raises the error of ActiveRecord' do
      expect { model.new.update_columns(roles: 0b1000_0000) }
        .to(raise_error(ActiveRecord::ActiveRecordError, 'cannot update a new record'))
    end

    it 'leaves the pending changes as those of a new record' do
      expect(record.changes).to(eq(model.new.changes))
    end

    it 'leaves the raw bitmask of the record as it was' do
      expect(record._bitwise_raw_cache).to(eq(roles: 0))
    end

    it 'does not write the refused bits with the next save' do
      record.roles = [:admin]
      record.save!

      expect(raw_value(record)).to(eq(1))
    end
  end

  context 'when update_columns is refused for a persisted record with pending changes' do
    let(:record) { model.create!(roles: [:admin]) }

    before do
      record.roles = [:author]
      record.readonly!
      capture_error { record.update_columns(roles: 0b1000_0000) }
    end

    it 'keeps the pending change' do
      expect(record.changes.symbolize_keys).to(eq(roles: [[:admin], [:author]]))
    end

    it 'keeps the raw bitmask' do
      expect(record._bitwise_raw_cache).to(eq(roles: 1))
    end
  end
end
