# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

# Must come first: it has to see warnings emitted while lib/ and spec/ are loaded.
require_relative 'support/warning_guard'

# Raised after the suite when it contains pending or skipped examples.
class UnfinishedExamplesError < StandardError; end

# Mutation runs execute the suite thousands of times against deliberately broken code; coverage is not
# measured there (the gate would be meaningless, and its report noise).
unless defined?(Mutant)
  require 'simplecov'
  require 'simplecov-ai'

  SimpleCov::Formatter::AIFormatter.configure do |config|
    config.report_path = 'coverage/ai_report.md'
    config.max_file_size_kb = 50
    config.max_snippet_lines = 5
    config.output_to_console = false
    config.granularity = :fine
    config.include_bypasses = true
  end

  # 100% line and branch coverage on every run, whichever database it uses.
  SimpleCov.enable_coverage(:branch)
  SimpleCov.minimum_coverage(line: 100, branch: 100)
  SimpleCov.skip(%r{/spec/})
  SimpleCov.skip(%r{/vendor/})
  SimpleCov.formatters = [SimpleCov::Formatter::HTMLFormatter, SimpleCov::Formatter::AIFormatter]
  SimpleCov.start
end

require 'active_record'
require 'fileutils'
require 'securerandom'
require 'sorbet-runtime'

# By default the suite runs on a shared file-based SQLite database (file-based to
# support multi-threaded test isolation). Set DATABASE_URL (e.g. to a PostgreSQL
# server, as CI does) to exercise the gem against a production-grade adapter where
# row locking (`FOR UPDATE`) is real rather than a SQLite no-op.
database_url = ENV.fetch('DATABASE_URL', nil)
if database_url
  ActiveRecord::Base.establish_connection(database_url)
else
  require 'sqlite3'

  db_dir = File.expand_path('../tmp', __dir__)
  FileUtils.mkdir_p(db_dir)
  db_file = File.join(db_dir, 'test.sqlite3')

  # A busy timeout lets the concurrency examples queue on SQLite's single writer lock.
  ActiveRecord::Base.establish_connection(adapter: 'sqlite3', database: db_file, timeout: 10_000)

  parent_pid = Process.pid
  at_exit do
    # Forked workers (mutant) inherit this hook; only the owning process may delete the file.
    # That includes the copies (and SQLite's -wal/-shm files) of workers that were killed on a timeout.
    FileUtils.rm_f(Dir[File.join(db_dir, 'test*')]) if Process.pid == parent_pid
  end

  # Mutant runs mutations in parallel forked workers that all inherit the connection
  # opened above. Give every worker its own copy of the freshly built database so
  # concurrent suites never contend for one SQLite file.
  RSpec.configure do |config|
    worker_file = T.let(nil, T.nilable(String))

    config.before(:suite) do
      next if Process.pid == parent_pid

      worker_file = File.join(db_dir, "test-#{Process.pid}.sqlite3")
      FileUtils.cp(db_file, worker_file)
      ActiveRecord::Base.establish_connection(adapter: 'sqlite3', database: worker_file, timeout: 10_000)
    end

    config.after(:suite) { FileUtils.rm_f(Dir["#{worker_file}*"]) if worker_file }
  end
end

# A deprecated ActiveRecord API fails the example that uses it, on every supported ActiveRecord, instead of
# printing a notice that only the warning gate of CI would see.
ActiveRecord.deprecator.behavior = :raise

require_relative 'support/schema'

# Flush the WAL into the main database file so per-worker copies (see above) are complete.
ActiveRecord::Base.connection.execute('PRAGMA wal_checkpoint(TRUNCATE)') unless database_url

require 'activerecord-bitwise'

Dir[File.join(__dir__, 'support', '**', '*.rb')].each { |support_file| require support_file }

RSpec.configure do |config|
  # Enable flags like --only-failures and --next-failure
  config.example_status_persistence_file_path = '.rspec_status'

  # Disable RSpec exposing methods globally on `Module` and `main`
  config.disable_monkey_patching!

  config.expect_with(:rspec) do |c|
    c.syntax = :expect
  end

  # A deprecated RSpec API fails the suite instead of printing a notice.
  config.raise_errors_for_deprecations!

  config.mock_with(:rspec) do |mocks|
    mocks.verify_partial_doubles = true
  end

  # Mutation testing maps examples to the code they verify by the constant a spec describes, and for each
  # subject only uses the examples of the most specific constant that has any. Behavior specified through
  # the public model API (macro, flags, scopes, atomic updates, dirty tracking, ...) exercises every
  # internal class, so a unit spec of one class must not hide those examples from that class's subjects:
  # every example of the gem is offered to every subject of the gem. The validator keeps its own, narrower
  # mapping.
  config.define_derived_metadata(file_path: %r{/spec/(active_record|features)/}) do |metadata|
    metadata[:mutant_expression] = 'ActiveRecord::Bitwise*'
  end

  config.include(DatabaseHelpers)
  config.include(ModelFactory)
  config.include(RawMarker)
  config.include(ErrorCapture)
  config.include(SqlCapture)
  config.include(RowLockSpy)
  config.include(ConcurrentRunner)

  # Every example starts from empty tables. Rows are deleted (not rolled back) because
  # the concurrency examples need data that is committed and visible to other threads.
  config.before { DatabaseHelpers.truncate_all }

  # Ruby warnings from lib/ or spec/ are failures, never noise.
  config.before(:suite) do
    load_time_warnings = WarningGuard.drain
    unless load_time_warnings.empty?
      raise(WarningGuard::Failure, "Ruby warnings while loading:\n#{load_time_warnings.join}")
    end
  end

  config.after do
    warnings = WarningGuard.drain
    raise(WarningGuard::Failure, "Ruby warnings emitted by this example:\n#{warnings.join}") unless warnings.empty?
  end

  # Pending and skipped examples hide missing behavior: the suite must not contain any.
  config.after(:suite) do
    unfinished =
      RSpec.world.all_examples.select do |example|
        example.execution_result.status == :pending || example.skipped? || example.pending?
      end
    unless unfinished.empty?
      raise(
        UnfinishedExamplesError,
        "Pending or skipped examples are not allowed:\n#{unfinished.map(&:full_description).join("\n")}"
      )
    end
  end
end
