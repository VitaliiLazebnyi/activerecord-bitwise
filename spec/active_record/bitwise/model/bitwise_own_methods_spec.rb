# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# The macro refuses to replace or shadow a method the model already has, unless the gem generated it for an
# earlier declaration of the same column.
RSpec.describe(ActiveRecord::Bitwise::Model, '#bitwise') do
  let(:hint) { 'Use prefix:/suffix: to disambiguate.' }
  let(:defined_flag) do
    lambda do |generated|
      "Bitwise column roles mapping key active generates method ##{generated} which the model already defines. #{hint}"
    end
  end
  let(:defined_column) do
    ->(generated) { "Bitwise column roles generates method #{generated} which the model already defines." }
  end

  context 'with a flag whose method the model already defines' do
    it 'rejects a flag whose predicate is a public method of the model' do
      model = build_model { define_method(:active?) { true } }

      expect { model.bitwise(:roles, { active: 0 }) }
        .to(raise_error(ActiveRecord::Bitwise::ConfigurationError, defined_flag.call('active?')))
    end

    it 'leaves the method of the model in place' do
      model = build_model { define_method(:active?) { :mine } }
      capture_error { model.bitwise(:roles, { active: 0 }) }

      expect(model.new.active?).to(be(:mine))
    end

    it 'rejects a flag whose bang method is a private method of the model' do
      model = build_model { private(define_method(:active!) { true }) }

      expect { model.bitwise(:roles, { active: 0 }) }
        .to(raise_error(ActiveRecord::Bitwise::ConfigurationError, defined_flag.call('active!')))
    end

    it 'rejects a flag whose setter a parent of the model defines' do
      parent = build_model { define_method(:active=) { |value| value } }

      expect { build_model(parent: parent) { bitwise(:roles, { active: 0 }) } }
        .to(raise_error(ActiveRecord::Bitwise::ConfigurationError, defined_flag.call('active=')))
    end

    it 'rejects a flag whose predicate an enum of the model generates' do
      model = build_model { enum(:name, { active: 'active', archived: 'archived' }) }

      expect { model.bitwise(:roles, { active: 0 }) }
        .to(raise_error(ActiveRecord::Bitwise::ConfigurationError, defined_flag.call('active?')))
    end

    it 'accepts the flag once a prefix disambiguates it' do
      model = build_model { define_method(:active?) { true } }
      model.bitwise(:roles, { active: 0 }, prefix: :role)

      expect(model.new).to(respond_to(:role_active?))
    end

    it 'lets a subclass override the generated method afterwards' do
      model = build_model { bitwise(:roles, { active: 0 }) }
      child = build_model(parent: model) { define_method(:active?) { :mine } }

      expect(child.new.active?).to(be(:mine))
    end
  end

  context 'with a column that was declared before' do
    it 'replaces the flag methods of the earlier declaration on the same class' do
      model = build_model { bitwise(:roles, { active: 0 }) }
      model.bitwise(:roles, { active: 1, other: 0 })

      expect(model.new(roles: 2).active?).to(be(true))
    end

    it 'lets a subclass declare the column of its parent again' do
      parent = build_model { bitwise(:roles, { active: 0 }) }
      child = build_model(parent: parent) { bitwise(:roles, { active: 1 }) }

      expect([parent.new(roles: 2).active?, child.new(roles: 2).active?]).to(eq([false, true]))
    end

    it 'still rejects a new flag whose method the model defines' do
      model = build_model { bitwise(:roles, { other: 0 }) }
      model.define_method(:active?) { true }

      expect { model.bitwise(:roles, { other: 0, active: 1 }) }
        .to(raise_error(ActiveRecord::Bitwise::ConfigurationError, defined_flag.call('active?')))
    end
  end

  context 'with an atomic method or scope the model already defines' do
    let(:decisions) do
      [
        [:add_role!, :instance, '#add_role!'],
        [:remove_roles!, :instance, '#remove_roles!'],
        [:add_roles!, :class, '.add_roles!'],
        [:remove_roles!, :class, '.remove_roles!'],
        [:with_roles, :class, '.with_roles'],
        [:with_any_roles, :class, '.with_any_roles'],
        [:with_exact_roles, :class, '.with_exact_roles'],
        [:without_roles, :class, '.without_roles']
      ]
    end
    let(:model_with) do
      lambda do |name, receiver|
        build_model.tap { |model| (receiver == :class ? model.singleton_class : model).define_method(name) { :mine } }
      end
    end

    # Decision table: method the model defines -> the method the error names.
    it 'rejects the column, naming the method', :aggregate_failures do
      decisions.each do |name, receiver, generated|
        rejected = -> { model_with.call(name, receiver).bitwise(:roles, { admin: 0 }) }
        error = raise_error(ActiveRecord::Bitwise::ConfigurationError, defined_column.call(generated))
        aggregate_failures("#{receiver} method #{name}") { expect(&rejected).to(error) }
      end
    end

    it 'leaves the class method of the model in place' do
      model = model_with.call(:with_roles, :class)
      capture_error { model.bitwise(:roles, { admin: 0 }) }

      expect(model.with_roles).to(be(:mine))
    end

    it 'rejects a private class method of the model' do
      model = build_model { private_class_method(define_singleton_method(:with_roles) { :mine }) }

      expect { model.bitwise(:roles, { admin: 0 }) }
        .to(raise_error(ActiveRecord::Bitwise::ConfigurationError, defined_column.call('.with_roles')))
    end

    it 'rejects a private instance method of the model' do
      model = build_model { private(define_method(:add_role!) { :mine }) }

      expect { model.bitwise(:roles, { admin: 0 }) }
        .to(raise_error(ActiveRecord::Bitwise::ConfigurationError, defined_column.call('#add_role!')))
    end

    it 'accepts a column that is declared again, whose methods are its own' do
      model = build_model { bitwise(:roles, { admin: 0 }) }

      expect { model.bitwise(:roles, { admin: 0, editor: 1 }) }
        .not_to(raise_error)
    end
  end
end
