# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# The checks that need the table run when the first record is instantiated, once per model.
RSpec.describe(ActiveRecord::Bitwise::Model, '#bitwise') do
  let(:validation) { ActiveRecord::Bitwise::InstanceMethods::ColumnValidation }

  context 'when every column of the model is validated' do
    let(:model) { build_model { bitwise :roles, { admin: 0 } } }

    before { model.new }

    it 'does not validate again for further records' do
      allow(validation).to(receive(:new).and_call_original)
      model.new

      expect(validation).not_to(have_received(:new))
    end

    it 'does not look at the table again' do
      allow(model).to(receive(:columns_hash).and_call_original)
      model.new

      expect(model).not_to(have_received(:columns_hash))
    end
  end

  context 'when one column is validated and another is not' do
    let(:model) do
      build_model('capacity_records') { bitwise(:tiny, { flag: 0 }) }
        .tap { |two| two.bitwise(:small, { other: 0 }) }
    end

    it 'checks only the column that is not validated' do
      model.bitwise_definitions.fetch(:tiny).merge!(validated: true, mapping: { flag: 40 })

      expect { model.new }
        .not_to(raise_error)
    end
  end

  context 'when a column of the model is not validated yet' do
    it 'validates for the next record' do
      model = build_model { bitwise(:roles, { admin: 0 }) }
      model.bitwise(:permissions, { read: 0 })
      model.bitwise_definitions.fetch(:roles)[:validated] = true
      model.new

      expect(model.bitwise_definitions.fetch(:permissions)).to(include(validated: true))
    end
  end

  describe ActiveRecord::Bitwise::InstanceMethods::ColumnValidation, '.done?' do
    let(:model) do
      build_model { bitwise(:roles, { admin: 0 }) }
        .tap { |two| two.bitwise(:permissions, { read: 0 }) }
    end

    it 'is false while a column is not validated' do
      model.bitwise_definitions.fetch(:roles)[:validated] = true

      expect(described_class.done?(model)).to(be(false))
    end

    it 'is true once every column is validated' do
      model.new

      expect(described_class.done?(model)).to(be(true))
    end
  end

  context 'when the table could not be read while the model was declared' do
    let(:model) do
      # As when the class is loaded without a database: the declaration sees no column names.
      build_model do
        define_singleton_method(:column_names) { raise(ActiveRecord::ConnectionNotEstablished, 'no connection') }
        bitwise :roles, { name: 0 }
        singleton_class.remove_method(:column_names)
      end
    end
    let(:shadowing) do
      "Bitwise column roles mapping key name would shadow the database column or attribute 'name'. " \
        'Use prefix:/suffix: to disambiguate.'
    end

    it 'rejects a flag that shadows a database column when the first record is instantiated' do
      expect { model.new }
        .to(raise_error(ActiveRecord::Bitwise::ConfigurationError, shadowing))
    end

    it 'keeps rejecting it for every further record' do
      capture_error { model.new }

      expect { model.new }
        .to(raise_error(ActiveRecord::Bitwise::ConfigurationError, shadowing))
    end
  end
end
