# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# The model of the Tapioca fixture application: a plural column, a column whose name is already singular and a
# column with prefixed flag methods.
class Account < ApplicationRecord
  bitwise :roles, { admin: 0, editor: 1 }
  bitwise :status, { active: 0, banned: 1 }
  bitwise :permissions, { read: 0, manage: 1 }, prefix: :can
end
