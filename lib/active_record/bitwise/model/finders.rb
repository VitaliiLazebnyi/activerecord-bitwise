# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

require 'active_record'
require 'active_record/bitwise/conditions'
require 'sorbet-runtime'

module ActiveRecord
  module Bitwise
    module Model
      # The class-level finder of a model with a bitwise column. A model extends it with its first +bitwise+
      # declaration, so +find_by+ on every other model stays ActiveRecord's own method.
      module Finders
        extend T::Sig
        extend T::Helpers

        requires_ancestor { T.class_of(ActiveRecord::Base) }

        # Finds the first record matching the conditions, like ActiveRecord. Conditions on a bitwise column are
        # resolved through the relation, where flag names become their exact bitmask and an unknown flag raises;
        # ActiveRecord's cached statement for class-level +find_by+ would bind the value as it is.
        # @param args [Array<Object>] The conditions.
        # @raise [UnknownValueError] When a flag is missing from the mapping.
        # @return [ActiveRecord::Base, nil]
        sig { params(args: Object).returns(T.nilable(ActiveRecord::Base)) }
        def find_by(*args)
          Conditions.bitwise?(self, args.first) ? all.find_by(*args) : super
        end
      end
    end
  end
end
