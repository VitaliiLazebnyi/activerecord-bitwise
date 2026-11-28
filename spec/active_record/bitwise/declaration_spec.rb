# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

RSpec.describe(ActiveRecord::Bitwise::Declaration) do
  let(:layout)      { ActiveRecord::Bitwise::Layout.new(:roles, { admin: 0, editor: 1 })                 }
  let(:options)     { ActiveRecord::Bitwise::Options.new(default: [:admin], prefix: :can, suffix: 'now') }
  let(:declaration) { described_class.new(layout, options)                                               }

  describe '.from' do
    subject(:rebuilt) { described_class.from(:roles, definition) }

    let(:definition) do
      {
        mapping: { admin: 0, editor: 1 },
        default: [:editor],
        prefix: :can,
        suffix: 'now',
        validated: true,
        generated_methods: []
      }
    end

    it('rebuilds the layout') { expect(rebuilt.layout.mapping).to(eq(admin: 0, editor: 1)) }
    it('rebuilds the column') { expect(rebuilt.column_name).to(eq(:roles)) }
    it('rebuilds the defaults') { expect(rebuilt.defaults).to(eq([:editor])) }
    it('rebuilds the prefix') { expect(rebuilt.method_name(:admin)).to(start_with('can_')) }
    it('rebuilds the suffix') { expect(rebuilt.method_name(:admin)).to(end_with('_now')) }
  end

  describe '#definition' do
    let(:definition) do
      { mapping: { admin: 0, editor: 1 }, default: [:admin], prefix: :can, suffix: 'now', validated: false }
    end

    it 'describes the declaration for the model' do
      expect(declaration.definition(['x?'])).to(eq(definition.merge(generated_methods: ['x?'])))
    end
  end

  describe '#atomic_methods' do
    it 'names the singular methods and their column aliases' do
      expect(declaration.atomic_methods).to(eq(%w[add_role! add_roles! remove_role! remove_roles!]))
    end

    it 'names each method once when the column name is already singular' do
      singular = described_class.new(ActiveRecord::Bitwise::Layout.new('status', { admin: 0 }), options)

      expect(singular.atomic_methods).to(eq(%w[add_status! remove_status!]))
    end
  end

  describe '#class_methods' do
    it 'names the class-level atomic methods and the scopes' do
      expect(declaration.class_methods).to(
        eq(%w[add_roles! remove_roles! with_roles with_any_roles with_exact_roles without_roles])
      )
    end
  end

  describe '#method_name' do
    it 'wraps the key in the prefix and suffix' do
      expect(declaration.method_name(:admin)).to(eq('can_admin_now'))
    end

    it 'derives the affix from the singular column name when it is true' do
      affixes = ActiveRecord::Bitwise::Options.new(default: nil, prefix: true, suffix: true)
      derived = described_class.new(layout, affixes)

      expect(derived.method_name(:admin)).to(eq('role_admin_role'))
    end

    it 'leaves the key alone without affixes' do
      bare = described_class.new(layout, ActiveRecord::Bitwise::Options.new(default: nil, prefix: nil, suffix: false))

      expect(bare.method_name(:admin)).to(eq('admin'))
    end
  end

  describe '#flags' do
    it 'maps each generated name to its flag' do
      expect(declaration.flags.map { |name, flag| [name, flag.key] })
        .to(eq([['can_admin_now', :admin], ['can_editor_now', :editor]]))
    end

    it 'gives every flag the column name' do
      expect(declaration.flags.values).to(all(have_attributes(column_name: :roles)))
    end
  end

  describe '#type and #column' do
    it('is the column as a Symbol') { expect(declaration.column).to(eq(:roles)) }
    it('builds the attribute type') { expect(declaration.type).to(be_a(ActiveRecord::Bitwise::Type)) }
  end

  describe 'defaults' do
    it 'rejects a default that is not in the mapping' do
      invalid = ActiveRecord::Bitwise::Options.new(default: [:ghost], prefix: nil, suffix: nil)

      expect { described_class.new(layout, invalid) }
        .to(raise_error(ActiveRecord::Bitwise::ConfigurationError, /default contains values not present.*"ghost"/))
    end
  end
end
