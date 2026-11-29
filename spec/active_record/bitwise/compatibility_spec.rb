# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

RSpec.describe(ActiveRecord::Bitwise::Compatibility) do
  # A stand-in for ActiveRecord::Relation with the internals of a supported ActiveRecord: two protected
  # methods taking the conditions and optional bind values, two private helpers taking one argument.
  let(:supported) do
    Class.new do
      define_singleton_method(:name) { 'Relation' }
      define_method(:build_where_clause) { |opts, rest = []| [opts, rest] }
      define_method(:build_having_clause) { |opts, rest = []| [opts, rest] }
      define_method(:sanitize_forbidden_attributes) { |attributes| attributes }
      define_method(:lookup_table_klass_from_join_dependencies) { |table| table }
      protected(:build_where_clause, :build_having_clause)
      private(:sanitize_forbidden_attributes, :lookup_table_klass_from_join_dependencies)
    end
  end
  # The same class after a release of ActiveRecord dropped the bind values of +build_having_clause+.
  let(:changed) do
    subclass = Class.new(supported)
    subclass.define_method(:build_having_clause) { |opts| opts }
    subclass
  end
  let(:message) do
    lambda do |methods|
      "activerecord-bitwise #{ActiveRecord::Bitwise::VERSION} does not support ActiveRecord " \
        "#{ActiveRecord.version}: it relies on #{methods}, which this ActiveRecord does not define, or defines " \
        'with other parameters. Use a release of activerecord-bitwise that supports this ActiveRecord.'
    end
  end

  describe '.verify!' do
    # ActiveRecord::Relation itself answers with the overrides of the gem once the gem is loaded; the module
    # ActiveRecord defines the methods in still shows what the gem found when it was loaded.
    it 'accepts the query methods of the loaded ActiveRecord' do
      expect { described_class.verify!(ActiveRecord::QueryMethods) }
        .not_to(raise_error)
    end

    it 'accepts a class with the four internal methods, whatever their visibility' do
      expect { described_class.verify!(supported) }
        .not_to(raise_error)
    end

    it 'raises NotSupportedError naming the ActiveRecord version and a method that is gone' do
      supported.remove_method(:build_where_clause)

      expect { described_class.verify!(supported) }
        .to(raise_error(ActiveRecord::Bitwise::NotSupportedError, message.call('Relation#build_where_clause')))
    end

    it 'raises NotSupportedError for a method whose parameters changed' do
      expect { described_class.verify!(changed) }
        .to(raise_error(ActiveRecord::Bitwise::NotSupportedError, message.call('Relation#build_having_clause')))
    end

    it 'names every missing method' do
      methods = ActiveRecord::Bitwise::Compatibility::RELATION_INTERNALS.keys.map { |name| "Object##{name}" }
        .join(', ')

      expect { described_class.verify!(Object) }
        .to(raise_error(ActiveRecord::Bitwise::NotSupportedError, message.call(methods)))
    end
  end

  describe 'RELATION_INTERNALS' do
    let(:internals) do
      {
        build_where_clause: -2,
        build_having_clause: -2,
        sanitize_forbidden_attributes: 1,
        lookup_table_klass_from_join_dependencies: 1
      }
    end

    it 'lists the methods of ActiveRecord::Relation the gem overrides or calls, with their arity' do
      expect(ActiveRecord::Bitwise::Compatibility::RELATION_INTERNALS).to(eq(internals))
    end

    it 'keeps the order in which an error names them' do
      expect(ActiveRecord::Bitwise::Compatibility::RELATION_INTERNALS.keys).to(eq(internals.keys))
    end

    it 'is frozen' do
      expect(ActiveRecord::Bitwise::Compatibility::RELATION_INTERNALS).to(be_frozen)
    end
  end
end
