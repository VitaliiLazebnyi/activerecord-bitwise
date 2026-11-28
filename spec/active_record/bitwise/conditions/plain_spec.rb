# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

RSpec.describe(ActiveRecord::Bitwise::Conditions, '.plain?') do
  include_context 'with a user model'

  let(:plain_model) { build_model('posts', name: 'Post') }
  let(:decisions) do
    [
      [{ title: 'x' }, true],
      [{ title: 'x', user_id: [1, 2] }, true],
      [{ title: 'x' }.transform_keys(&:to_s), true],
      [{}, true],
      [{ %i[id title] => [[1, 'x']] }, true],
      [{ users: { roles: [:admin] } }, false],
      [{ title: 'x', users: {} }, false],
      [{ title: 'x', users: ActiveSupport::HashWithIndifferentAccess.new(roles: 1) }, false],
      [{ roles: [:admin] }.transform_keys { |key| "users.#{key}" }, false],
      [{ roles: [:admin] }.transform_keys { |key| :"users.#{key}" }, false],
      [{ title: 'x', roles: 1 }.transform_keys { |key| key == :roles ? 'users.roles' : key }, false]
    ]
  end

  # Decision table: conditions on a model without bitwise columns -> whether nothing in them can need rewriting.
  it 'is true exactly when no entry leads to another model', :aggregate_failures do
    decisions.each do |conditions, expected|
      aggregate_failures("is #{expected} for #{conditions.inspect}") do
        expect(described_class.plain?(plain_model, conditions)).to(be(expected))
      end
    end
  end

  it 'is false for a model with a bitwise column, whatever the conditions' do
    expect([{ name: 'x' }, {}].map { |conditions| described_class.plain?(model, conditions) }).to(eq([false, false]))
  end

  it 'is false for a subclass of a model with a bitwise column' do
    expect(described_class.plain?(build_model(parent: model), { name: 'x' })).to(be(false))
  end
end
