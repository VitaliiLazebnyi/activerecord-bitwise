# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

ActiveRecord::Migration.verbose = false

ActiveRecord::Schema.define do
  create_table :accounts, force: true, comment: 'The model of the Tapioca fixture application' do |t|
    t.string(:name, comment: 'A plain attribute')
    t.integer(:roles, default: 0, null: false, comment: 'Bitwise: admin, editor')
    t.integer(:status, default: 0, null: false, comment: 'Bitwise with a singular name: active, banned')
    t.integer(:permissions, default: 0, null: false, comment: 'Bitwise with prefixed flag methods: read, manage')
  end
end
