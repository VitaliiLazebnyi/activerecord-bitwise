# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

RSpec.describe(ActiveRecord::Bitwise::RelationExtension, '#update_all') do
  include_context 'with a user model'

  # admin + author + the unmapped bit 8
  let!(:ghosted) { plant_raw_value(model.create!, 0b1_0000_0101) }
  let!(:other)   { model.create!(roles: [:editor])               }

  context 'with a relation that joins another table' do
    before do
      model.has_many(
        :posts,
        anonymous_class: build_model('posts', name: 'Post'),
        foreign_key: :user_id,
        inverse_of: false
      )
      model.connection.insert("INSERT INTO posts (user_id, title) VALUES (#{Integer(ghosted.id)}, 'first')")
    end

    it 'updates the flags of the matched rows and keeps their unmapped bits' do
      model.joins(:posts).where(id: ghosted.id).update_all(roles: [:subscriber])

      expect(raw_value(ghosted)).to(eq(0b1_0000_1000))
    end

    it 'leaves the rows the join does not match alone' do
      model.joins(:posts).update_all(roles: [:subscriber])

      expect(raw_value(other)).to(eq(0b0010))
    end

    it 'updates through a join of the table with itself' do
      model.joins('INNER JOIN users AS twins ON twins.id = users.id').where(id: ghosted.id).update_all(roles: [:admin])

      expect(raw_value(ghosted)).to(eq(0b1_0000_0001))
    end
  end

  context 'with a numeric String' do
    it 'raises UnknownValueError: only an Integer is a raw bitmask' do
      expect { model.update_all(roles: '5') }
        .to(raise_error(
          ActiveRecord::Bitwise::UnknownValueError,
          'Unknown bitwise value(s) ["5"] for column roles; refusing to zero unrecognized flags via update_all'
        ))
    end

    it 'changes no row' do
      capture_error { model.update_all(roles: '5') }

      expect([raw_value(ghosted), raw_value(other)]).to(eq([0b1_0000_0101, 0b0010]))
    end
  end
end
