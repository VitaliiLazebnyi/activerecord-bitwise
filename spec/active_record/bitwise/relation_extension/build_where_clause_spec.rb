# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# Every way a hash condition reaches ActiveRecord other than a plain +where+ (see where_spec.rb).
RSpec.describe(ActiveRecord::Bitwise::RelationExtension, '#build_where_clause') do
  include_context 'with scope fixtures'

  let(:unknown) { 'Unknown bitwise value(s) ["typo"] for column roles' }
  let(:column)  { qualified_column(model)                              }

  describe '#exists?' do
    it 'is true when a record has exactly the given flags' do
      expect(model.exists?(roles: %i[admin author])).to(be(true))
    end

    it 'is false when no record has exactly the given flags' do
      expect(model.exists?(roles: %i[admin editor])).to(be(false))
    end

    it 'raises UnknownValueError for an unknown flag instead of matching the records without flags' do
      expect { model.exists?(roles: :typo) }
        .to(raise_error(ActiveRecord::Bitwise::UnknownValueError, unknown))
    end

    it 'raises UnknownValueError for an unknown flag in an Array' do
      expect { model.exists?(roles: [:typo]) }
        .to(raise_error(ActiveRecord::Bitwise::UnknownValueError, unknown))
    end
  end

  describe '#where!' do
    it 'matches the exact bitmask' do
      expect(names_in.call(model.all.where!(roles: %i[admin author]))).to(eq(%i[both]))
    end
  end

  describe '#having' do
    it 'compares with the exact bitmask' do
      sql = model.group(:roles).having(roles: %i[admin author]).to_sql

      expect(normalized_sql(sql)).to(include("HAVING #{column} = 5"))
    end

    it 'passes the bind values of SQL conditions on' do
      counts = model.group(:name).having('COUNT(*) > ?', 4).count

      expect(counts.values).to(eq([5]))
    end
  end

  describe '#rewhere' do
    it 'replaces the condition on the bitwise column with the exact bitmask' do
      relation = model.where(roles: [:admin]).rewhere(roles: %i[admin author])

      expect(names_in.call(relation)).to(eq(%i[both]))
    end

    it 'accepts SQL conditions, which come without bind values' do
      expect(names_in.call(model.rewhere('roles > 4 AND roles < 6'))).to(eq(%i[both]))
    end
  end

  describe '#find_by on a relation' do
    it 'finds the record by a raw bitmask' do
      expect(model.order(:name).find_by(roles: 5)).to(eq(fixtures[:both]))
    end
  end

  describe '#where with conditions and further arguments' do
    it 'passes the bind values of SQL conditions on' do
      expect(names_in.call(model.where('roles > ? AND roles < ?', 4, 6))).to(eq(%i[both]))
    end
  end

  context 'with an attribute alias of the bitwise column' do
    before { alias_with_reader(model, :duties, :roles) }

    it 'reads the flags through the reader of the alias' do
      expect(fixtures.fetch(:both).duties).to(eq(%i[admin author]))
    end

    it 'matches the exact bitmask' do
      expect(names_in.call(model.where(duties: %i[admin author]))).to(eq(%i[both]))
    end

    it 'raises UnknownValueError for an unknown flag' do
      expect { model.where(duties: [:typo]) }
        .to(raise_error(ActiveRecord::Bitwise::UnknownValueError, unknown))
    end
  end

  context 'with a value that holds no flag names' do
    it 'leaves a Range of bitmasks to ActiveRecord' do
      expect(names_in.call(model.where(roles: 1..5))).to(eq(%i[admin author both]))
    end

    it 'leaves a subquery to ActiveRecord' do
      subquery = model.where(id: fixtures[:both].id).select(:roles)

      expect(names_in.call(model.where(roles: subquery))).to(eq(%i[both]))
    end

    it 'runs no extra query for a subquery' do
      subquery = model.where(id: fixtures[:both].id).select(:roles)
      statements = capture_sql { model.where(roles: subquery).to_a }

      expect(statements.size).to(eq(1))
    end
  end

  context 'with strong parameters' do
    let(:conditions) { { roles: %w[admin author] } }

    it 'serializes the flags of permitted parameters' do
      expect(names_in.call(model.where(StrongParameters.new(conditions, permitted: true)))).to(eq(%i[both]))
    end

    it 'refuses parameters that are not permitted, like ActiveRecord' do
      expect { model.where(StrongParameters.new(conditions, permitted: false)) }
        .to(raise_error(ActiveModel::ForbiddenAttributesError))
    end
  end

  context 'with a key that is a list of columns' do
    it 'leaves the tuple condition to ActiveRecord' do
      both = fixtures[:both]

      expect(names_in.call(model.where(%i[id roles] => [[both.id, 5]]))).to(eq(%i[both]))
    end
  end

  context 'with conditions on a joined table' do
    let(:post_model) do
      user_model = model
      build_model('posts', name: 'Post') do
        belongs_to :user, anonymous_class: user_model, optional: true
      end
    end
    let(:titles_in) { ->(relation) { relation.pluck(:title).sort } }

    before do
      fixtures.each { |name, user| post_model.create!(title: name.to_s, user_id: user.id) }
    end

    it 'matches the exact bitmask in a nested hash keyed by the table name' do
      relation = post_model.joins(:user).where(users: { roles: %i[admin author] })

      expect(titles_in.call(relation)).to(eq(%w[both]))
    end

    it 'matches the exact bitmask in a nested hash keyed by the association name' do
      relation = post_model.joins(:user).where(user: { roles: %i[admin author] })

      expect(titles_in.call(relation)).to(eq(%w[both]))
    end

    it 'matches the exact bitmask in a nested hash with String keys' do
      nested = { users: { roles: %w[admin author] }.transform_keys(&:to_s) }.transform_keys(&:to_s)

      expect(titles_in.call(post_model.joins(:user).where(nested))).to(eq(%w[both]))
    end

    it 'matches the exact bitmask behind a dotted key' do
      dotted = { roles: %i[admin author] }.transform_keys { |key| "users.#{key}" }

      expect(titles_in.call(post_model.joins(:user).where(dotted))).to(eq(%w[both]))
    end

    it 'negates the exact bitmask in a nested hash' do
      relation = post_model.joins(:user).where.not(users: { roles: %i[admin author] })

      expect(titles_in.call(relation)).to(eq(%w[admin author none three]))
    end

    it 'raises UnknownValueError for an unknown flag in a nested hash' do
      expect { post_model.joins(:user).where(users: { roles: %i[typo] }) }
        .to(raise_error(ActiveRecord::Bitwise::UnknownValueError, unknown))
    end

    it 'raises UnknownValueError for an unknown flag behind a dotted key' do
      dotted = { roles: :typo }.transform_keys { |key| "users.#{key}" }

      expect { post_model.joins(:user).where(dotted) }
        .to(raise_error(ActiveRecord::Bitwise::UnknownValueError, unknown))
    end

    it 'leaves the other conditions of a nested hash alone' do
      relation = post_model.joins(:user).where(users: { id: fixtures[:three].id, roles: 13 })

      expect(titles_in.call(relation)).to(eq(%w[three]))
    end

    it 'leaves a dotted key of another column alone' do
      dotted = { id: fixtures[:three].id }.transform_keys { |key| "users.#{key}" }

      expect(titles_in.call(post_model.joins(:user).where(dotted))).to(eq(%w[three]))
    end
  end

  context 'with conditions on a table that is joined through an association of another name' do
    let(:post_model) do
      user_model = model
      build_model('posts', name: 'Post') do
        belongs_to :author, anonymous_class: user_model, foreign_key: :user_id, optional: true, inverse_of: false
      end
    end

    before { post_model.create!(title: 'both', user_id: fixtures[:both].id) }

    it 'matches the exact bitmask in a nested hash keyed by the table name' do
      relation = post_model.joins(:author).where(users: { roles: %i[admin author] })

      expect(relation.pluck(:title)).to(eq(%w[both]))
    end

    it 'raises UnknownValueError for an unknown flag' do
      expect { post_model.joins(:author).where(users: { roles: [:typo] }) }
        .to(raise_error(ActiveRecord::Bitwise::UnknownValueError, unknown))
    end

    it 'leaves the conditions on a table that is not joined to ActiveRecord' do
      adapter = post_model.connection
      strangers = "#{adapter.quote_table_name('strangers')}.#{adapter.quote_column_name('roles')}"

      expect(normalized_sql(post_model.where(strangers: { roles: 5 }).to_sql)).to(include("#{strangers} = 5"))
    end
  end

  context 'with a nested hash keyed by the table of the model itself' do
    it 'matches the exact bitmask' do
      expect(names_in.call(model.where(users: { roles: %i[admin author] }))).to(eq(%i[both]))
    end

    it 'matches the exact bitmask behind a dotted key' do
      dotted = { roles: %i[admin author] }.transform_keys { |key| "users.#{key}" }

      expect(names_in.call(model.where(dotted))).to(eq(%i[both]))
    end
  end
end
