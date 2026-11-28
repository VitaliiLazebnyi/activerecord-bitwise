# typed: true
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

require 'tapioca/dsl/compilers/activerecord_bitwise'

RSpec.describe(Tapioca::Dsl::Compilers::ActiveRecordBitwise) do
  # Compiles +model+ into a new recorder. The compiler is built without its constructor: Sorbet types it
  # against Tapioca's own Compiler (three arguments), while the specs run against the stand-in (one argument).
  # With +relations+, Tapioca's ActiveRecordRelations compiler counts as running next to this one.
  let(:compile) do
    lambda do |model, relations: false|
      recorder = RbiRecorder.new
      compiler = described_class.allocate
      compiler.instance_variable_set(:@constant, model)
      compiler.instance_variable_set(:@root, recorder)
      allow(compiler).to(receive(:compiler_enabled?).with('ActiveRecordRelations').and_return(true)) if relations
      compiler.decorate
      recorder
    end
  end
  let(:flags) { 'T::Array[T.any(Symbol, String)]' }

  describe '.gather_constants' do
    it 'includes models that declare a bitwise column' do
      model = build_model { bitwise(:roles, { admin: 0 }) }

      expect(described_class.gather_constants).to(include(model))
    end

    it 'excludes models without bitwise columns' do
      model = build_model

      expect(described_class.gather_constants).not_to(include(model))
    end

    it 'includes subclasses that inherit bitwise columns' do
      parent = build_model { bitwise(:roles, { admin: 0 }) }
      child = build_model(parent: parent, name: 'Child')

      expect(described_class.gather_constants).to(include(child))
    end
  end

  describe '#decorate' do
    let(:model) { build_model { bitwise :roles, { admin: 0, author: 1 } } }
    let(:generated_declarations) do
      [
        ['bitwise_schema', 'T.nilable(T::Hash[Symbol, Integer])', true],
        ['roles', flags, false],
        ['roles=', 'T.nilable(T.any(Integer, Symbol, String, T::Array[T.any(Symbol, String)]))', false],
        ['admin?', 'T::Boolean', false],
        ['admin=', 'T.nilable(T.any(T::Boolean, Integer, String, Symbol))', false],
        ['admin!', 'TrueClass', false],
        ['author?', 'T::Boolean', false],
        ['author=', 'T.nilable(T.any(T::Boolean, Integer, String, Symbol))', false],
        ['author!', 'TrueClass', false],
        ['add_role!', 'void', false],
        ['add_roles!', 'void', false],
        ['remove_role!', 'void', false],
        ['remove_roles!', 'void', false],
        ['add_roles!', 'T.nilable(Integer)', true],
        ['remove_roles!', 'T.nilable(Integer)', true],
        ['with_roles', 'ActiveRecord::Relation', true],
        ['with_any_roles', 'ActiveRecord::Relation', true],
        ['with_exact_roles', 'ActiveRecord::Relation', true],
        ['without_roles', 'ActiveRecord::Relation', true]
      ]
    end

    let(:affixes) do
      [
        [nil, nil, 'admin?'],
        [true, nil, 'role_admin?'],
        [nil, true, 'admin_role?'],
        [:can, nil, 'can_admin?'],
        [nil, :flag, 'admin_flag?'],
        ['is', 'now', 'is_admin_now?']
      ]
    end

    it 'declares exactly the methods the macro generates, with their return types' do
      expect(compile.call(model).triples).to(match_array(generated_declarations))
    end

    it 'declares the methods of every bitwise column' do
      two_columns = build_model { bitwise(:roles, { admin: 0 }) }
      two_columns.bitwise(:permissions, { read: 0 })

      expect(compile.call(two_columns).class_method_names).to(include('with_roles', 'with_permissions'))
    end

    it 'declares nothing for a model without bitwise columns' do
      expect(compile.call(build_model).class_method_names).to(eq(['bitwise_schema']))
    end

    # Decision table: prefix x suffix -> generated predicate names for the key :admin
    it 'declares the predicate that every combination of prefix and suffix names', :aggregate_failures do
      affixes.each do |prefix, suffix, predicate|
        affixed = build_model { bitwise(:roles, { admin: 0 }, prefix: prefix, suffix: suffix) }
        aggregate_failures(predicate) { expect(compile.call(affixed).instance_method_names).to(include(predicate)) }
      end
    end

    it 'does not declare the unprefixed predicate when a prefix is given' do
      prefixed = build_model { bitwise(:roles, { admin: 0 }, prefix: :can) }

      expect(compile.call(prefixed).instance_method_names).not_to(include('admin?'))
    end

    it "lets the scopes return the model's own relation class where Tapioca declares one" do
      scopes = compile.call(model, relations: true).triples.select { |name, _, _| name.include?('with') }

      expect(scopes.map { |_, return_type, _| return_type }).to(eq(['PrivateRelation'] * 4))
    end

    it 'lets the scopes of an abstract model return a plain relation: Tapioca declares no relation class for it' do
      abstract = build_model { self.abstract_class = true }
      abstract.bitwise(:roles, { admin: 0 })

      expect(compile.call(abstract, relations: true).triples)
        .to(include(['with_roles', 'ActiveRecord::Relation', true]))
    end
  end

  # What the compiler declares against what the macro defines: neither side may have a method the other lacks.
  describe 'the declared methods and the methods of the model' do
    let(:model) do
      build_model('singular_models') do
        bitwise(:status, { active: 0, banned: 1 })
        bitwise(:permissions, { read: 0 }, prefix: :can)
      end
    end
    let(:recorder) { compile.call(model) }

    before { model.define_attribute_methods }

    it 'declares no instance method that the records lack' do
      expect(recorder.instance_method_names.reject { |name| model.method_defined?(name) }).to(eq([]))
    end

    it 'declares no class method that the model lacks' do
      expect(recorder.class_method_names.reject { |name| model.respond_to?(name) }).to(eq([]))
    end

    it 'declares every instance method that the macro defines' do
      # ActiveRecord keeps the runners of its callbacks on the model itself (_run_save_callbacks).
      defined = model.instance_methods(false).filter_map { |method| method.name unless method.start_with?('_') }

      expect(defined - recorder.instance_method_names).to(eq([]))
    end

    it 'declares every public class method that the macro defines' do
      # The class methods of the columns; the model also has those ActiveRecord defines for its class attributes.
      defined = model.singleton_methods(false).filter_map { |method| method.name if method.match?(/status|permission/) }

      expect(defined - recorder.class_method_names).to(eq([]))
    end

    it 'finds class methods of the columns on the model to compare with' do
      expect(model.singleton_methods(false)).to(include(:add_status!, :with_any_permissions))
    end
  end

  describe 'the signatures of a column' do
    let(:signatures) do
      lambda do |column|
        model = build_model('singular_models') { bitwise(column, { active: 0 }) }
        declaration = ActiveRecord::Bitwise::Declaration.from(column, model.bitwise_definitions.fetch(column))
        Tapioca::Dsl::Compilers::ActiveRecordBitwise::Signatures.column(declaration, 'Relation')
      end
    end
    let(:names) { "T.any(Symbol, String, #{flags})" }

    it 'lets the setter take flag names, one flag name, a raw Integer bitmask or nil' do
      setter = signatures.call(:status).find { |signature| signature.name == 'status=' }

      expect(setter.parameters.map(&:type))
        .to(eq(['T.nilable(T.any(Integer, Symbol, String, T::Array[T.any(Symbol, String)]))']))
    end

    it 'lets an assignment evaluate to the assigned value, as Ruby does' do
      setter = signatures.call(:status).find { |signature| signature.name == 'status=' }

      expect(setter.return_type).to(eq('T.nilable(T.any(Integer, Symbol, String, T::Array[T.any(Symbol, String)]))'))
    end

    it 'lets a flag setter take what an ActiveModel boolean casts: booleans and the values a form submits' do
      setter = signatures.call(:status).find { |signature| signature.name == 'active=' }

      expect(setter.parameters.map(&:type)).to(eq(['T.nilable(T.any(T::Boolean, Integer, String, Symbol))']))
    end

    it 'lets the instance-level atomic methods take flag names and arrays of them, and return nothing' do
      atomic = signatures.call(:status).find { |signature| signature.name == 'add_status!' }

      expect([atomic.parameters.map(&:type), atomic.return_type]).to(eq([[names], 'void']))
    end

    it 'lets the class-level atomic methods take the flags and, as a keyword, the records' do
      atomic = signatures.call(:status).reverse.find { |signature| signature.name == 'remove_status!' }

      expect(atomic.parameters.map { |param| [param.kind, param.name] })
        .to(eq([[:rest, 'values'], [:keyword, 'records']]))
    end

    it 'lets the class-level atomic methods take the flags like the instance-level ones' do
      atomic = signatures.call(:status).reverse.find { |signature| signature.name == 'remove_status!' }

      expect(atomic.parameters.first&.type).to(eq(names))
    end

    it 'lets the class-level atomic methods return the number of updated rows, or nil without anything to update' do
      atomic = signatures.call(:status).reverse.find { |signature| signature.name == 'remove_status!' }

      expect(atomic.return_type).to(eq('T.nilable(Integer)'))
    end

    it 'lets the scopes take what the setter takes (nil, 0 and an empty array select the records without a flag)' do
      scopes = signatures.call(:status).select { |signature| signature.name.include?('with') }

      expect(scopes.flat_map { |scope| scope.parameters.map(&:type) })
        .to(eq(['T.nilable(T.any(Integer, Symbol, String, T::Array[T.any(Symbol, String)]))'] * 4))
    end

    it 'lets the scopes return the relation type it is given' do
      scopes = signatures.call(:status).select { |signature| signature.name.include?('with') }

      expect(scopes.map(&:return_type)).to(eq(['Relation'] * 4))
    end

    it 'declares each atomic method once when the column name is already singular' do
      atomic = signatures.call(:status).select { |signature| signature.receiver == :instance }

      expect(atomic.map(&:name).grep(/_status!\z/)).to(eq(%w[add_status! remove_status!]))
    end
  end

  # Tapioca is not part of the bundle the specs run in, so the compiler loads against its stand-in.
  describe 'the stand-in for the compiler base class' do
    it 'gathers nothing on its own' do
      expect(Tapioca::Dsl::Compiler.gather_constants).to(eq([]))
    end

    it 'knows no other compiler that runs' do
      expect(Tapioca::Dsl::CompilerStandIn.new(build_model).compiler_enabled?('ActiveRecordRelations')).to(be(false))
    end

    it 'remembers the constant it compiles, and starts without an RBI tree' do
      model = build_model
      compiler = Tapioca::Dsl::CompilerStandIn.new(model)

      expect([compiler.constant, compiler.root]).to(eq([model, nil]))
    end
  end
end
