# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

require_relative 'application'

Rails.application.initialize!

# There is no migration: the table is created anew on every load (Tapioca reads the columns from it).
load(File.expand_path('../db/schema.rb', __dir__))
