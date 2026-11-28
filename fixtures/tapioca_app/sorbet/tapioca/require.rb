# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# As in sorbet/tapioca/require.rb of the repository: `tapioca gem` loads every constant it finds, and loading
# ActiveSupport::Configurable prints a deprecation notice (Rails 8.1 deprecates it without replacement). Nothing
# in this application uses that module, so its autoload is removed (without loading it) before the RBIs are
# compiled.
ActiveSupport.__send__(:remove_const, :Configurable) if ActiveSupport.autoload?(:Configurable)
