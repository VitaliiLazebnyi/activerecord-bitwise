# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

RSpec.describe(ActiveRecord::Bitwise::Conditions, '.assignments') do
  include_context 'with a user model'

  it 'rewrites the flags of a bitwise column into SQL that keeps the unmapped bits' do
    column = qualified_column(model)

    expect(described_class.assignments(model, roles: [:admin])).to(eq(roles: "(COALESCE(#{column}, 0) & -16) | 1"))
  end

  context 'when the attribute type of a bitwise column is a subclass of the bitwise type' do
    it 'rewrites the flags' do
      subclass_type = Class.new(ActiveRecord::Bitwise::Type).new(:roles, model.bitwise_schema(:roles), nil)
      allow(model).to(receive(:attribute_types).and_return({ roles: subclass_type }.transform_keys(&:to_s)))

      expect(described_class.assignments(model, roles: [:admin]).fetch(:roles)).to(end_with('& -16) | 1'))
    end
  end

  context 'when the attribute types do not know a bitwise column' do
    it 'leaves the assignments as they are' do
      allow(model).to(receive(:attribute_types).and_return({}))

      expect(described_class.assignments(model, roles: [:admin])).to(eq(roles: [:admin]))
    end
  end
end
