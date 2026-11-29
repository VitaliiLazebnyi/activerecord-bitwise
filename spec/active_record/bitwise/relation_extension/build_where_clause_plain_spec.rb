# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# What a query costs a model that declares no bitwise column: the conditions go to ActiveRecord untouched unless
# an entry can lead to a model that does (a nested hash, a dotted key), or they are not a Hash yet.
RSpec.describe(ActiveRecord::Bitwise::RelationExtension, '#build_where_clause') do
  include_context 'with scope fixtures'

  let(:conditions) { ActiveRecord::Bitwise::Conditions }
  let(:plain_model) do
    user_model = model
    build_model('posts', name: 'Post') do
      belongs_to :user, anonymous_class: user_model, optional: true
    end
  end
  let!(:post) { plain_model.create!(title: 'both', user_id: fixtures.fetch(:both).id) }

  before { allow(conditions).to(receive(:rewrite).and_call_original) }

  it 'finds the rows by a flat hash' do
    expect(plain_model.where(title: 'both', user_id: post.user_id).to_a).to(eq([post]))
  end

  it 'hands a flat hash to ActiveRecord without rewriting it' do
    plain_model.where(title: 'both', user_id: [post.user_id]).to_a

    expect(conditions).not_to(have_received(:rewrite))
  end

  it 'hands a Hash subclass to ActiveRecord without rewriting it, as Rails params produce' do
    plain_model.where(ActiveSupport::HashWithIndifferentAccess.new(title: 'both')).to_a

    expect(conditions).not_to(have_received(:rewrite))
  end

  it 'hands the hash of having to ActiveRecord without rewriting it' do
    plain_model.group(:title).having(title: 'both').count

    expect(conditions).not_to(have_received(:rewrite))
  end

  it 'still rewrites a nested hash on a joined model with a bitwise column' do
    expect(plain_model.joins(:user).where(users: { roles: %i[admin author] }).to_a).to(eq([post]))
  end

  it 'still rewrites a dotted key on a joined model with a bitwise column' do
    dotted = { roles: %i[admin author] }.transform_keys { |key| "users.#{key}" }

    expect(plain_model.joins(:user).where(dotted).to_a).to(eq([post]))
  end

  it 'still raises for an unknown flag of a joined model' do
    expect { plain_model.joins(:user).where(users: { roles: [:typo] }) }
      .to(raise_error(ActiveRecord::Bitwise::UnknownValueError))
  end

  it 'still refuses strong parameters that are not permitted' do
    expect { plain_model.where(StrongParameters.new({ title: 'both' }, permitted: false)) }
      .to(raise_error(ActiveModel::ForbiddenAttributesError))
  end

  it 'takes permitted strong parameters' do
    expect(plain_model.where(StrongParameters.new({ title: 'both' }, permitted: true)).to_a).to(eq([post]))
  end

  it 'passes the bind values of SQL conditions on' do
    expect(plain_model.where('title = ? AND user_id = ?', 'both', post.user_id).to_a).to(eq([post]))
  end

  it 'rewrites the conditions of a model with a bitwise column' do
    model.where(name: 'Ada').to_a

    expect(conditions).to(have_received(:rewrite).once)
  end
end
