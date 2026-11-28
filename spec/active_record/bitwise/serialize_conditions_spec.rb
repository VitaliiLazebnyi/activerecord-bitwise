# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

RSpec.describe(ActiveRecord::Bitwise, '.serialize_conditions') do
  include_context 'with a user model'

  let(:serialize) { ->(conditions) { described_class.serialize_conditions(model, conditions) } }

  context 'when the attribute types do not know a bitwise column' do
    it 'leaves the conditions as they are' do
      allow(model).to(receive(:attribute_types).and_return({}))

      expect(serialize.call(roles: [:admin])).to(eq(roles: [:admin]))
    end
  end

  context 'with flag values for a bitwise column' do
    # Mixed Symbol and String keys are the point of the examples that use this helper.
    let(:both_keys) do
      lambda do |symbol_value, string_value|
        { roles: symbol_value }.tap { |conditions| conditions.store('roles', string_value) }
      end
    end

    it 'turns a Symbol array into its exact bitmask' do
      expect(serialize.call(roles: %i[admin author])).to(eq(roles: 0b101))
    end

    it 'turns a String array into its exact bitmask' do
      expect(serialize.call(roles: %w[editor subscriber])).to(eq(roles: 0b1010))
    end

    it 'turns a single Symbol into its bitmask' do
      expect(serialize.call(roles: :author)).to(eq(roles: 0b100))
    end

    it 'turns an empty array into zero' do
      expect(serialize.call(roles: [])).to(eq(roles: 0))
    end

    it 'treats a numeric string as a bitmask' do
      expect(serialize.call(roles: '5')).to(eq(roles: 5))
    end

    it 'reads a numeric string with a leading zero as a decimal bitmask, not an octal one' do
      expect(serialize.call(roles: '010')).to(eq(roles: 10))
    end

    it 'treats a numeric String subclass as a bitmask' do
      expect(serialize.call(roles: Class.new(String).new('12'))).to(eq(roles: 12))
    end

    it 'rewrites String keys and keeps them as String keys' do
      string_keyed = { roles: [:admin] }.transform_keys(&:to_s)

      expect(serialize.call(string_keyed)).to(eq({ roles: 1 }.transform_keys(&:to_s)))
    end

    it 'rewrites the String key of a column whose Symbol key needs no rewriting' do
      expect(serialize.call(both_keys.call(5, [:admin]))).to(eq(both_keys.call(5, 1)))
    end

    it 'rewrites the String key of a column whose Symbol key is a non-empty Integer array' do
      expect(serialize.call(both_keys.call([1, 5], [:admin]))).to(eq(both_keys.call([1, 5], 1)))
    end

    it 'does not modify the hash it was given' do
      conditions = { roles: [:admin] }
      serialize.call(conditions)

      expect(conditions).to(eq(roles: [:admin]))
    end

    it 'rewrites several bitwise columns at once' do
      expect(serialize.call(roles: [:admin], permissions: [:manage])).to(eq(roles: 1, permissions: 2))
    end
  end

  context 'with values that hold no flag names' do
    it 'passes a Range through' do
      expect(serialize.call(roles: 1..5)).to(eq(roles: 1..5))
    end

    it 'passes a relation through' do
      subquery = model.select(:roles)

      expect(serialize.call(roles: subquery).fetch(:roles)).to(be(subquery))
    end

    it 'passes the placeholder of a cached statement through' do
      placeholder = ActiveRecord::StatementCache::Substitute.new

      expect(serialize.call(roles: placeholder).fetch(:roles)).to(be(placeholder))
    end
  end

  context 'with conditions on another table' do
    let(:post_model) do
      user_model = model
      build_model('posts', name: 'Post') do
        belongs_to :user, anonymous_class: user_model, optional: true
        belongs_to :subject, polymorphic: true, optional: true
      end
    end
    let(:for_posts) { ->(conditions) { described_class.serialize_conditions(post_model, conditions) } }
    # Conditions on the users table for a relation that joins it under the name "strangers".
    let(:for_joined_posts) do
      user_model = model
      lambda do |conditions|
        described_class.serialize_conditions(post_model, conditions) { |table| user_model if table == 'strangers' }
      end
    end
    let(:dotted) { ->(table) { { roles: [:admin] }.transform_keys { |key| "#{table}.#{key}" } } }

    it 'rewrites a nested hash keyed by an association' do
      nested = { user: { roles: %i[admin author], name: 'x' } }

      expect(for_posts.call(nested)).to(eq(user: { roles: 5, name: 'x' }))
    end

    it 'rewrites a nested hash keyed by the plural of an association' do
      expect(for_posts.call(users: { roles: [:admin] })).to(eq(users: { roles: 1 }))
    end

    it 'rewrites a dotted key' do
      expect(for_posts.call(dotted.call('users')).values).to(eq([1]))
    end

    it 'leaves a nested hash of a table it knows no model for alone' do
      expect(for_posts.call(strangers: { roles: [:admin] })).to(eq(strangers: { roles: [:admin] }))
    end

    it 'leaves a dotted key of a table it knows no model for alone' do
      expect(for_posts.call(dotted.call('strangers'))).to(eq(dotted.call('strangers')))
    end

    it 'leaves a nested hash of a polymorphic association alone' do
      expect(for_posts.call(subject: { roles: [:admin] })).to(eq(subject: { roles: [:admin] }))
    end

    it 'asks the given block for the model of a table no association explains' do
      expect(for_joined_posts.call(strangers: { roles: [:admin] })).to(eq(strangers: { roles: 1 }))
    end

    it 'asks the block for the tables of nested conditions too' do
      nested = { user: { strangers: { roles: [:admin] } } }

      expect(for_joined_posts.call(nested)).to(eq(user: { strangers: { roles: 1 } }))
    end

    it 'asks the block for the table of a dotted key' do
      expect(for_joined_posts.call(dotted.call('strangers')).values).to(eq([1]))
    end

    it 'does not ask the block about a key without a dot' do
      user_model = model
      rewritten = described_class.serialize_conditions(post_model, { roles: [:admin] }) { |_table| user_model }

      expect(rewritten).to(eq(roles: [:admin]))
    end

    it 'rewrites a nested hash keyed by an association that has no singular form' do
      model.has_many(:twins, anonymous_class: model, foreign_key: :id, inverse_of: false)

      expect(serialize.call(twins: { roles: [:admin] })).to(eq(twins: { roles: 1 }))
    end

    it 'rewrites a nested Hash subclass, as Rails params produce' do
      nested = ActiveSupport::HashWithIndifferentAccess.new(roles: [:admin])

      expect(for_posts.call(user: nested)).to(eq(user: { roles: 1 }.transform_keys(&:to_s)))
    end

    it 'rewrites a nested hash keyed by the table of the model itself' do
      expect(serialize.call(users: { roles: [:admin] })).to(eq(users: { roles: 1 }))
    end

    it 'reads everything before the last dot as the table' do
      expect(for_joined_posts.call(dotted.call('users.strangers')).values).to(eq([[:admin]]))
    end

    it 'returns the very hash it was given when nothing in it changes' do
      conditions = { title: 'x', id: 1 }

      expect(for_posts.call(conditions)).to(be(conditions))
    end

    it 'does not take a dotted key whose value is a Hash for a column' do
      nested = { roles: { roles: [:admin] } }.transform_keys { |key| "users.#{key}" }

      expect(for_posts.call(nested)).to(eq(nested))
    end
  end

  context 'with a key that names no column' do
    it 'leaves a key that is neither a Symbol nor a String alone' do
      expect(serialize.call(%i[id roles] => [[1, [:admin]]])).to(eq(%i[id roles] => [[1, [:admin]]]))
    end

    it 'makes no Symbol from an unknown key' do
      key = unique_unmapped_name
      serialize.call(key => [:admin])

      expect(symbol_exists?(key)).to(be(false))
    end
  end

  context 'with values that need no rewriting' do
    it 'passes an Integer through' do
      expect(serialize.call(roles: 5)).to(eq(roles: 5))
    end

    it 'passes nil through' do
      expect(serialize.call(roles: nil)).to(eq(roles: nil))
    end

    it 'passes a non-empty Integer array through' do
      expect(serialize.call(roles: [1, 5])).to(eq(roles: [1, 5]))
    end

    it 'passes non-bitwise columns through' do
      expect(serialize.call(id: 3, name: 'x')).to(eq(id: 3, name: 'x'))
    end
  end

  context 'with a column whose type is no longer the bitwise type' do
    it 'leaves the value untouched' do
      model.attribute(:roles, :integer)

      expect(serialize.call(roles: 'garbage')).to(eq(roles: 'garbage'))
    end
  end

  context 'with unknown flag values' do
    it 'raises UnknownValueError naming the values and the column' do
      expect { serialize.call(roles: %i[admin bogus]) }
        .to(raise_error(
          ActiveRecord::Bitwise::UnknownValueError,
          'Unknown bitwise value(s) ["bogus"] for column roles'
        ))
    end

    it 'raises for an Integer mixed into a flag array' do
      expect { serialize.call(roles: [1, :admin]) }
        .to(raise_error(ActiveRecord::Bitwise::UnknownValueError, 'Unknown bitwise value(s) ["1"] for column roles'))
    end
  end

  context 'with the given hash' do
    it 'does not modify it when it is rewritten' do
      conditions = { roles: [:admin] }
      serialize.call(conditions)

      expect(conditions).to(eq(roles: [:admin]))
    end

    it 'returns a different object when it is rewritten' do
      conditions = { roles: [:admin] }

      expect(serialize.call(conditions)).not_to(equal(conditions))
    end

    it 'returns the very same object when nothing needs rewriting' do
      conditions = { roles: 1, id: 2 }

      expect(serialize.call(conditions)).to(equal(conditions))
    end
  end

  context 'with an Integer for one column and flags for the next' do
    it 'still rewrites the flags' do
      expect(serialize.call(roles: 1, permissions: [:manage])).to(eq(roles: 1, permissions: 2))
    end
  end

  context 'with an unknown value that is not a String' do
    it 'names it as a String in the error' do
      stamped = with_raw_marker([:bogus], 0).freeze

      message = 'Unknown bitwise value(s) ["bogus"] for column roles'

      expect { serialize.call(roles: stamped) }
        .to(raise_error(ActiveRecord::Bitwise::UnknownValueError, message))
    end
  end
end
