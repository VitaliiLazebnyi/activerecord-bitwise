# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

RSpec.describe(ActiveRecord::Bitwise::Conditions, '.rewrite') do
  include_context 'with a user model'

  it 'serializes the flags of a hash' do
    expect(described_class.rewrite(model, { roles: %i[admin author], name: 'Ada' })).to(eq(roles: 5, name: 'Ada'))
  end

  it 'serializes the flags of a hash at the head of an Array and keeps the rest of the Array' do
    expect(described_class.rewrite(model, [{ roles: %i[admin author] }, 1, 'two'])).to(eq([{ roles: 5 }, 1, 'two']))
  end

  it 'serializes the flags of a hash that is alone in an Array' do
    expect(described_class.rewrite(model, [{ roles: [:author] }])).to(eq([{ roles: 4 }]))
  end

  it 'serializes the flags of a Hash subclass at the head of an Array, as Rails params produce' do
    params = ActiveSupport::HashWithIndifferentAccess.new(roles: %w[admin author])

    expect(described_class.rewrite(model, [params])).to(eq([{ roles: 5 }.transform_keys(&:to_s)]))
  end

  it 'returns the same Array for SQL with bind values' do
    sql = ['roles = ?', { roles: [:admin] }]

    expect(described_class.rewrite(model, sql)).to(be(sql))
  end

  it 'returns the same empty Array' do
    empty = []

    expect(described_class.rewrite(model, empty)).to(be(empty))
  end

  it 'returns a SQL String as it is' do
    expect(described_class.rewrite(model, 'roles = 1')).to(eq('roles = 1'))
  end

  it 'returns nil as it is' do
    expect(described_class.rewrite(model, nil)).to(be_nil)
  end

  context 'with a table that no association of the model explains' do
    let(:posts) { build_model('posts', name: 'Post') }
    let(:tables) do
      user_model = model
      ->(table) { user_model if table == 'strangers' }
    end

    it 'asks the block for its model, for a hash in an Array' do
      rewritten = described_class.rewrite(posts, [{ strangers: { roles: [:admin] } }], &tables)

      expect(rewritten).to(eq([{ strangers: { roles: 1 } }]))
    end

    it 'asks the block for its model, for a hash' do
      rewritten = described_class.rewrite(posts, { strangers: { roles: [:editor] } }, &tables)

      expect(rewritten).to(eq(strangers: { roles: 2 }))
    end

    it 'leaves the conditions on a table the block does not know' do
      conditions = [{ others: { roles: [:editor] } }]

      expect(described_class.rewrite(posts, conditions, &tables)).to(eq(conditions))
    end
  end

  it 'raises UnknownValueError for an unknown flag in a hash inside an Array' do
    expect { described_class.rewrite(model, [{ roles: [:typo] }]) }
      .to(raise_error(ActiveRecord::Bitwise::UnknownValueError, 'Unknown bitwise value(s) ["typo"] for column roles'))
  end
end
