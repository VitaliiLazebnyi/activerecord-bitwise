# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

require 'active_record/railtie'
require 'rails'

Bundler.require(*Rails.groups)

# A minimal Rails application that uses the gem. `rake tapioca_dsl` runs `tapioca gem`, `tapioca dsl` and
# `srb tc` in it, the way an application that type-checks its models does.
module TapiocaApp
  # The application: ActiveRecord only, on a SQLite file.
  class Application < Rails::Application
    config.load_defaults([Rails::VERSION::MAJOR, Rails::VERSION::MINOR].join('.'))
    config.eager_load = false
    config.root = File.expand_path('..', __dir__)
  end
end
