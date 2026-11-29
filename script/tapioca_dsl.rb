#!/usr/bin/env ruby
# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# Runs the Tapioca DSL compiler that the gem ships (lib/tapioca/dsl/compilers/activerecord_bitwise.rb) the way an
# application runs it, and checks what it generates. The specs exercise the compiler against a stand-in for
# Tapioca; this check is the one that runs it inside Tapioca itself.
#
# The Rails application of fixtures/tapioca_app is copied to a temporary directory, where:
#   1. its bundle is installed exactly as fixtures/tapioca_app/Gemfile.lock pins it (the gem from this checkout,
#      and the Rails, Sorbet and Tapioca of the lockfile; nothing is resolved, and the lockfile is never rewritten);
#   2. `tapioca gem` generates the RBIs of the gems and `tapioca dsl` the RBIs of the model: Tapioca finds the
#      compiler in the gem by itself and runs it next to its own ActiveRecord compilers;
#   3. `srb tc` checks app/usage/account_usage.rb, which calls every kind of generated method in every
#      documented form, against those RBIs (a signature that is too narrow, or a missing method, fails here);
#   4. `srb tc` checks rejected/account_misuse.rb too and must report an error for every call in it (a signature
#      that is too wide, or a method that should not be declared, fails here);
#   5. script/runtime_check.rb runs the calls of step 3 against a database (a declared method that does not
#      exist, or returns something else than its signature says, fails here).
#
# Usage: bundle exec rake tapioca_dsl (installing the bundle needs the network unless every gem is installed)

require 'bundler'
require 'fileutils'
require 'tmpdir'

root = File.expand_path('..', __dir__)
# The file of calls that Sorbet must refuse, relative to the application.
rejected = 'rejected/account_misuse.rb'

app = Dir.mktmpdir('activerecord-bitwise-tapioca')
at_exit { FileUtils.remove_entry(app) }
FileUtils.cp_r(File.join(root, 'fixtures', 'tapioca_app', '.'), app)

# Rails, Sorbet and Tapioca are third-party code: like the other tools of the Rakefile they run without Ruby's
# verbose warnings (Tapioca redefines exit and abort), with the deprecation warnings. The bundle is the committed
# one, in place (its lockfile names the gem by the relative path of this checkout), and frozen: a lockfile that
# no longer matches the Gemfile or the gemspec fails the check instead of being resolved again.
environment = [
  'env',
  "BUNDLE_GEMFILE=#{File.join(root, 'fixtures', 'tapioca_app', 'Gemfile')}",
  'BUNDLE_FROZEN=true',
  'RUBYOPT=-W:deprecated'
]
# Runs a command in the application; returns its output (both streams) and whether it succeeded.
capture =
  lambda do |command|
    Bundler.with_unbundled_env do
      output = IO.popen([*environment, *command], chdir: app, err: %i[child out], &:read)
      [output, Process.last_status&.success? == true]
    end
  end
# Runs a command in the application and prints its output; a failure ends the check.
run =
  lambda do |command|
    title = command.join(' ')
    puts("==> #{title}")
    output, succeeded = capture.call(command)
    puts(output)
    abort("Tapioca DSL check: `#{title}` failed") unless succeeded
  end

# The locked bundle: from the installed gems when they suffice, from rubygems.org otherwise.
_output, installed = capture.call(%w[bundle install --local])
run.call(%w[bundle install --quiet]) unless installed
[%w[tapioca gem], %w[tapioca dsl], %w[srb tc]].each { |command| run.call(['bundle', 'exec', *command]) }

# The refused calls: Sorbet must report the line after every "Rejected:" comment, and no other line.
puts("==> bundle exec srb tc #{rejected} (every call must be refused)")
lines = File.readlines(File.join(app, rejected))
expected = lines.each_index.filter_map { |index| index + 2 if lines.fetch(index).match?(/\A\s*# Rejected: /) }
report, accepted = capture.call(['bundle', 'exec', 'srb', 'tc', rejected])
puts(report)
abort("Tapioca DSL check: Sorbet accepts every call of #{rejected}") if accepted
reported = report.each_line.filter_map { |line| line[/^#{Regexp.escape(rejected)}:(\d+): /, 1] }
reported = reported.to_set { |number| Integer(number) }
unless reported == expected.to_set
  abort(
    "Tapioca DSL check: #{rejected}: accepted on lines #{expected - reported.to_a}, " \
      "unexpected errors on lines #{reported.to_a - expected}"
  )
end
puts("Sorbet refuses the #{expected.size} calls of #{rejected}.")

run.call(%w[bundle exec ruby script/runtime_check.rb])
