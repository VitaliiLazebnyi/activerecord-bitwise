# typed: strict
# frozen_string_literal: true

# Copyright (c) 2026 VitaliiLazebnyi

require 'fileutils'
require 'open3'
require 'sorbet-runtime'
require 'tmpdir'
require_relative 'error'
require_relative 'report'

module Outdated
  # Every gem of the committed lockfiles, every group included, at its newest release (`bundle outdated`).
  class Bundle
    extend T::Sig

    # The bundles whose lockfile is committed: the one of the gem, and the one of the Tapioca fixture application
    # that `rake tapioca_dsl` installs.
    GEMFILES = %w[Gemfile fixtures/tapioca_app/Gemfile].freeze
    public_constant :GEMFILES

    # The environment of `bundle outdated`. CI installs the bundle in deployment mode, in which `bundle outdated`
    # refuses to run. RUBYOPT is emptied because `bundle exec` puts -rbundler/setup there, which would require the
    # gems of the checked bundle to be installed; the check only reads its lockfile.
    ENVIRONMENT = %w[BUNDLE_DEPLOYMENT=false BUNDLE_FROZEN=false RUBYOPT=].freeze
    private_constant :ENVIRONMENT

    # A line of `bundle outdated --parseable`.
    OUTDATED = /^(?<name>\S+) \(newest (?<newest>[^,\s]+), installed (?<installed>[^,)\s]+)/
    private_constant :OUTDATED

    # The outdated gems of one bundle: name, locked version and newest release.
    # @param gemfile [String] The Gemfile of the bundle, relative to the repository.
    # @raise [Outdated::Error] When `bundle outdated` cannot check the gems.
    # @return [Array<Array(String, String, String)>]
    sig { params(gemfile: String).returns(T::Array[[String, String, String]]) }
    def self.outdated(gemfile)
      output, status = report(File.join(ROOT, gemfile))
      # `bundle outdated` exits with 1 when it finds outdated gems; any other failure means it could not check them.
      raise(Error, "bundle outdated failed (#{status}):\n#{output}") unless status.success? || status.exitstatus == 1

      output.scan(OUTDATED).map { |name, newest, installed| [name.to_s, installed.to_s, newest.to_s] }
    end

    # Creates the check, which records its verdicts in +report+.
    # @param report [Outdated::Report]
    sig { params(report: Report).void }
    def initialize(report)
      @report = report
    end

    # Compares every outdated gem of every bundle with its newest release. (A gem that two bundles lock at the
    # same version is reported once, and one hold covers both.)
    # @raise [Outdated::Error] When `bundle outdated` cannot check the gems.
    # @return [void]
    sig { void }
    def check
      GEMFILES.flat_map { |gemfile| Bundle.outdated(gemfile) }
        .to_set
        .each { |name, installed, newest| @report.compare("gem #{name}", installed, newest) }
    end

    # Runs `bundle outdated` for the bundle of +gemfile+ against a copy of its lockfile. Both are named
    # explicitly: `bundle exec` exports the Gemfile and the lockfile of the bundle it runs in (BUNDLE_GEMFILE,
    # BUNDLE_LOCKFILE), and outside frozen mode Bundler may write the lockfile back, so without the copy checking
    # one bundle could overwrite the committed lockfile of another.
    # @param gemfile [String] The path of the Gemfile.
    # @return [Array(String, Process::Status)] The report (both streams) and the exit status.
    sig { params(gemfile: String).returns([String, Process::Status]) }
    def self.report(gemfile)
      Dir.mktmpdir('outdated') do |directory|
        lockfile = File.join(directory, 'Gemfile.lock')
        FileUtils.cp("#{gemfile}.lock", lockfile)
        bundle = ["BUNDLE_GEMFILE=#{gemfile}", "BUNDLE_LOCKFILE=#{lockfile}", 'bundle', 'outdated', '--parseable']
        Open3.capture2e('env', *ENVIRONMENT, *bundle, chdir: ROOT)
      end
    end
    private_class_method :report
  end
end
