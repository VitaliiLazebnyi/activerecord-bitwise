# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## Unreleased

Release state: RubyGems serves only `0.10.0`. The sections "0.12.0" and "0.11.0" below describe versions that are
prepared in this repository but have no tag, no GitHub release and no gem yet; their dates are the dates the work
was finished, not release dates. Nothing listed in them, or here, is installable until a version is tagged.

### Fixed

- **`find_by` with a scalar value for a bitwise column** (`User.find_by(roles: 5)`, `find_by(roles: :admin)`,
  `find_by!`) raised `UnknownValueError` naming an internal ActiveRecord placeholder. Class-level `find_by` now
  resolves conditions on a bitwise column through the relation, like `where`.
- **Hash conditions that did not go through `where`** were not rewritten: `exists?(roles: %i[admin author])` and
  `where!` compared with `IN (1, 4)` instead of `= 5`, and an unknown flag matched the rows without flags
  (`= 0`) instead of raising. The same happened for nested hashes (`where(users: { roles: [...] })`), dotted keys
  (`where('users.roles' => [...])`), `having`, `alias_attribute` names and permitted strong parameters. All of
  them are now serialized in the one method ActiveRecord builds every hash condition with.
- A hash wrapped in an Array (`where([{ roles: %i[admin author] }])`), which ActiveRecord takes as a hash condition
  from 7.2, was not rewritten either (`IN (1, 4)`, and `= 0` for an unknown flag). It now is.
- `where(roles: 1..5)` and `where(roles: User.select(:roles))` raised `UnknownValueError` (the subquery was even
  executed first). Ranges and subqueries are now left to ActiveRecord.
- **Atomic methods on a model whose primary key is not `id`** (`add_flag!`, `Model.add_flags!`) raised
  `StatementInvalid` ("no such column: id"). They now use the primary key of the model, composite keys
  included, and raise `ActiveRecord::UnknownPrimaryKey` for a model without one.
- **Instance atomic methods on a row the query could not see** (hidden by the default scope of the model, or
  deleted meanwhile) updated nothing, emptied the flags of the record in memory and reported no error. They now
  ignore the default scope, and raise `ActiveRecord::RecordNotFound` when the row no longer exists, leaving the
  record as it was.
- **A numeric String assigned to a bitwise column was taken as a raw bitmask** (`roles: "255"` set every flag and
  the unmapped bits, and passed `validates :roles, bitwise: true`). See "Changed (breaking)".
- `record.roles = nil; record.save` raised `NotNullViolation` on a `NOT NULL` column (the schema the README
  recommends). `nil` is now saved as `0` there, and still as `NULL` on a column that allows it.
- Assigning the flags read from another record (`b.roles = a.roles`), or flags read before a `reload`, copied the
  unmapped bits of the source and dropped those of the record. An assigned flag array now always keeps the
  unmapped bits of the record it is assigned to.
- An `update_columns` that ActiveRecord refused (new or destroyed record, readonly record) left the record marked
  as changed with the refused raw bitmask cached, so the next save wrote bits that were never accepted.
- `update_all(roles: [...])` on a relation with joins raised "ambiguous column name"; the column is now
  qualified with its table, as in the scopes.
- The lazy column validation ran in full for every instantiated record (the class-level flag that was meant to
  skip it was written but never read). Once every column of a model is validated, the callback returns at once.
- A flag named like a database column was accepted when the table could not be read while the class was loaded
  (no database during boot); the check now also runs with the first instantiated record.
- Tapioca compiler: the column setter is declared to take what it accepts (flag names, one name, an Integer or
  `nil`), and the atomic methods of a column whose name is already singular are declared once.
- Tapioca compiler, found by running it through `tapioca dsl` in an application and type-checking calls of the
  generated methods (Sorbet refused all of these valid calls):
  - a scope called on the model returned a plain `ActiveRecord::Relation`, so a second generated scope could not
    be chained (`User.with_roles(:admin).with_any_status(:active)`) and the records were untyped. The scopes now
    return the relation class Tapioca declares for the model (`PrivateRelation`), where its ActiveRecordRelations
    compiler runs and the model is not abstract;
  - the scopes took flag names only; they now also take the documented `nil`, `0` and arrays
    (`with_roles(nil)`, `with_roles([])`, `with_roles(%i[admin author])`);
  - the class-level atomic methods were declared `void`; they are declared to return the number of updated rows
    (`T.nilable(Integer)`, `nil` when there is nothing to update);
  - the atomic methods, on the model and on a record, took flag names only; they now also take arrays of them
    (`add_roles!(%i[admin author], records: user)`);
  - the flag setters took `true` and `false` only; they now take what they cast (`user.admin = params[:admin]`
    with `"1"`, `"0"`, `""` or `nil`);
  - the setters were declared to return the flags, or a boolean. An assignment evaluates to the assigned value, so
    they are declared to return what they take.

### Changed (breaking)

- **Only an Integer is a raw bitmask on assignment.** `Type#cast("5")` used to equal `cast(5)`; a numeric String is
  now an unknown flag name (kept as a String, reported by the validator, stored as no bit), unless a flag is
  called that. `update_all(roles: "5")` raises `UnknownValueError`. In hash conditions (`where(roles: "5")`) a
  numeric String is still the bitmask to compare with. What the database returns is unaffected.
- **Generated methods no longer replace methods the model already has.** A flag accessor, atomic method or scope
  whose name is already a method of the model (written before the `bitwise` line in the model, a parent or a
  concern, or generated by `enum`) raises `ConfigurationError` at definition time; it used to be replaced or
  shadowed silently. Declaring the same column again still replaces its own earlier methods.
- Instance atomic methods raise `ActiveRecord::RecordNotFound` for a row that no longer exists (see "Fixed").
- **`with_<column>(:known, :unknown)` matches nothing.** It used to ignore the unknown name and match like
  `with_<column>(:known)`, which was the documented behavior. No record has a flag that does not exist, so the
  scope now answers like `with_exact_<column>` does; check the names before the call if they come from outside.
- **The gemspec admits ActiveRecord `>= 7.1, < 8.2`** (it was `< 9`): the minors the suite runs against. The gem
  overrides ActiveRecord methods that are not public API, and a minor release can change what they do under the
  same name (7.2 did, see the Array form under "Fixed"), so each new minor is admitted by a release of the gem
  after the suite has passed on it.
- **The gem refuses to load on an ActiveRecord without the internals it overrides.** If
  `ActiveRecord::Relation#build_where_clause`, `#build_having_clause`, `#sanitize_forbidden_attributes` or
  `#lookup_table_klass_from_join_dependencies` is missing or takes other parameters, requiring the gem raises
  `ActiveRecord::Bitwise::NotSupportedError` naming the ActiveRecord version (`ActiveRecord::Bitwise::Compatibility`).
  Without the check the override would simply never be called and flag names would be compared as they are.
- `ActiveRecord::Bitwise::WhereChainExtension` and the override of `Relation#where` are gone; one override of
  ActiveRecord's protected `build_where_clause` (and `build_having_clause`) replaces both.

### Changed

- Models without a bitwise column no longer pay for the conditions rewrite. `find_by` is overridden only on a
  model that declares a bitwise column (`ActiveRecord::Bitwise::Model::Finders`, extended by the first `bitwise`
  line); every other model, and `ActiveRecord::Base`, keep ActiveRecord's own method. A hash condition on a model
  without bitwise columns is handed to ActiveRecord as it is after one pass over its keys, unless an entry can lead
  to another model (a nested hash, a dotted key).
- README: an `alias_attribute` of a bitwise column needs its reader written in the model (ActiveRecord 7.1
  deprecates the alias otherwise, and from 7.2 the generated reader bypasses the reader of the gem); a table that
  is joined under an alias is not resolved; one composite primary key is passed to the class-level atomic methods
  as `[[a, b]]`.
- The bundle of the Tapioca fixture application is pinned by a committed `fixtures/tapioca_app/Gemfile.lock` and
  installed frozen, so `rake tapioca_dsl`, and with it the release gate, no longer depends on what was published
  that day. `rake outdated`, `rake audit` and Dependabot cover the lockfile.
- The suite raises on an ActiveRecord deprecation (`ActiveRecord.deprecator.behavior = :raise`), on every
  supported ActiveRecord, instead of leaving it to the warning gate of CI.
- Release workflow: the gem is pushed to RubyGems before the GitHub release is created, so a failed push no longer
  leaves a release without a gem, and the release gate no longer includes the outdated-dependency check (it still
  runs in CI).
- Development dependencies: `rubocop-md` 2.x to 3.0 and, for the PostgreSQL test run, pg 1.6 to 1.7; then every
  gem of `Gemfile.lock` to its newest release (RuboCop 1.93.0, Sorbet 0.6.13729, YARD 0.9.46, Flay 2.14.5,
  Flog 4.10.0, ...). diff-lcs stays on 1.x (rspec-expectations 3.13.6 and rspec-mocks 3.13.9 require it) and
  prism on 1.x (debride 1.15.2 and rbi 0.5.0 require it). Two predicates of the conditions rewrite spell their
  pattern match the way Sorbet 0.6.13729 can type; their behavior is unchanged.
- CI: `step-security/harden-runner` v2.23.0, ruby/setup-ruby v1.345.0, `github/codeql-action` v4.39.5,
  `rubygems/configure-rubygems-credentials` v2.2.0, `ossf/scorecard-action` v2.6.0,
  `actions/dependency-review-action` v5.0.1, the PostgreSQL service image 18 to 19, current digests of the MySQL
  LTS and MySQL latest service images, and the linters zizmor 1.33.1, rumdl 0.3.9 and typos 1.52.2.
- Dependency refresh (2026-12-12): the locked gems of `Gemfile.lock` and the Tapioca fixture application (Sorbet
  0.6.13755, YARD 0.9.47, `rubocop-yard` 1.5.0, RBS 4.3.0, erb 6.1.0, json 3.3.0, ...); `step-security/harden-runner`
  v2.24.0, ruby/setup-ruby v1.349.0, `github/codeql-action` v4.39.6, the current digests of the MySQL service
  images, and the linters rumdl 0.4.2, shfmt-py 4.3.0 and typos 1.53.0. diff-lcs stays on 1.x and prism on 1.x
  (their holds name the blocking constraints).
- The pinned Rubies (4.0.9, 3.4.12, 3.3.13) are on the hold list of the outdated check: the required status checks
  of `main` name the patch release ("RSpec (Ruby 4.0.9)"), so the Rubies and the ruleset have to move together.
  Mutation testing, whose check name carries no version, runs on Ruby 3.3.14, the release parser 3.3.14.0 expects.
- Quality gate `rake tapioca_dsl` (part of `rake`, a job of its own in CI): the Tapioca compiler runs inside Tapioca,
  in the Rails application of `fixtures/tapioca_app`, next to Tapioca's own ActiveRecord compilers. Sorbet then
  checks code that calls every generated method in every documented form, must refuse a file of wrong calls line
  by line, and the same calls run against a database. Until now the compiler only ran against a stand-in.
- Development: `Gemfile.lock` is committed; the ActiveRecord and database matrix bundles live in `gemfiles/`, and
  Tapioca moved to the optional `:typecheck` group of the Gemfile (`typecheck.gemfile` is gone).
- Quality gates: every RuboCop cop is enabled (with `rubocop-rails`, `rubocop-packaging` and `rubocop-yard`), Flog and
  Debride join Reek and Flay, YARD fails on warnings and on objects without a description, the gem build is
  strict and smoke-tested, mutation testing covers every subject on pull requests, and the alternate databases
  must reach 100% coverage too.
- Linters for every other file type (actionlint, zizmor, ShellCheck, shfmt, yamllint, rumdl, typos,
  editorconfig-checker), `script/check` to run every CI check locally, and egress-blocking
  `step-security/harden-runner`, timeouts and least-privilege permissions on every CI job.
- Stricter gates: the spec files are type-checked by Sorbet (`typed: true`, the spec helpers `typed: strict`),
  RSpec deprecations fail the suite, YARD requires private methods to be documented too, Reek, Flay (at its
  default mass) and Flog also check the scripts, the spec helpers and the build files, the `rubocop-ai` cops run,
  TOML files are linted with taplo and every Markdown link with lychee, and the outdated check also covers the
  GitHub Actions, the Docker images, the pinned Rubies, the Python linters and the release binaries. CI jobs run
  with sudo and containers disabled where nothing needs them.

## 0.12.0 - 2026-10-28 (not released)

### Changed (breaking)

- **The minimum supported Ruby is now 3.3** (`required_ruby_version >= 3.3.0`); Ruby 3.2 is no
  longer supported or tested. ActiveRecord 7.1 to 8.x remain supported.

### Fixed

- A 3-byte integer column (MySQL `MEDIUMINT`, 23 usable signed bits) was validated as if it held
  31 flags, so a mapping with a flag at position 23..30 was accepted and could overflow when
  written. The capacity of a 3-byte column is now 23 flags.
- A bitmask outside the signed 64-bit range (for example `record.roles = 2**70`) was stored by
  SQLite as a lossy floating-point number. `Type#serialize` now raises `ActiveModel::RangeError`,
  like ActiveModel's own Integer type; `where` with such a value matches nothing.
- Array mappings did not check their bit positions: an Array of more than 63 flags was accepted
  at definition time. Positions are now validated exactly like Hash mappings (0 to 62).
- **Behavior change:** `without_<column>`, `with_exact_<column>` with no flags and `with_<column>(0)`
  ignored rows whose column is NULL, although the getter reads NULL as "no flags". They now treat NULL
  as 0 (`(col = 0 OR col IS NULL)` for the equality cases, so an index on the column stays usable;
  `COALESCE(col, 0) & mask = 0` for `without_`).
- Declaring a column again on the same class (for example after reloading a model in development)
  made Ruby print a "method redefined" warning for every generated method and scope in verbose mode
  (`ruby -w`). The earlier generated methods are now replaced without a warning.

### Added

- Mutation testing (mutant), Reek, Flay, bundler-audit, CodeQL (security-extended and
  security-and-quality), dependency review, gitleaks, OpenSSF Scorecard, actionlint and
  zizmor; all CI actions are pinned to commit SHAs with least-privilege permissions.
- A much larger, behavior-oriented spec suite (100% line and branch coverage).

### Changed

- Development dependencies upgraded to their latest releases (SimpleCov 1.x, `rubocop-md` 2.x, ...)
  and declared as ordinary development dependencies in the gemspec; the repository develops on
  Ruby 4.0.9 (`.ruby-version`) and CI tests Ruby 3.3, 3.4 and 4.0.
- The internal code is split into small typed classes. Two duck-typing checks are now made on the
  class instead of with `respond_to?`: an object passed to `records:` counts as a record when its
  class has a public `id` method, and the bitwise validator looks for a public class method
  `bitwise_definitions`. Only objects that answer those methods through `method_missing` (or a
  singleton method) behave differently.
- The private record helpers behind the generated methods (`_bitwise_read`,
  `_bitwise_flag_enabled?`, `_bitwise_flag_assign`, `_bitwise_flag_save`, `_bitwise_atomic_update!`)
  are now private.

## 0.11.0 - 2026-07-20 (not released)

Version note: a tag typo previously published `0.10.0` to RubyGems from the
`0.1.0` tree, permanently shadowing the `0.1.x`/`0.2.x` range in the resolver.
This release therefore jumps to `0.11.0`, and the release workflow now refuses
to publish unless the tag matches `version.rb`.

### Fixed (data corruption / correctness)

- **Singular column names** (`:status`, `:fish`, ...) no longer generate a
  self-aliasing atomic method that recursed infinitely (`SystemStackError`).
- **Instance atomic methods** (`add_role!`/`remove_role!`) no longer poison the
  raw-value cache with a deserialized array, which destroyed unmapped
  ("forgotten") bits on the next save. They also now raise
  `ActiveRecord::ActiveRecordError` on new records instead of silently no-oping.
- **`write_attribute` / `record[:col] = ...`** now go through the same
  raw-bitmask stamping as the generated setter, so forgotten bits survive every
  ordinary write path.
- **`update_all`** now emits a ghost-bit-preserving SQL expression
  (`(COALESCE(col, 0) & ~known_mask) | mask`) per row, and raises
  `UnknownValueError` when given unmapped values instead of silently zeroing the
  column table-wide.
- **Boolean flag setters** use ActiveModel boolean semantics: `"0"`, `"false"`,
  `""`, `0` now disable the flag (previously any non-nil/false value enabled it,
  a privilege-escalation hazard with Rails checkbox conventions).
- **Method clobbering** across bitwise columns, against real database columns,
  or against the column itself now raises `ConfigurationError` at definition
  time instead of silently redefining accessors.
- **Mapping validation:** non-integer, negative, out-of-range (> 62), and
  duplicate bit positions, duplicate keys, and out-of-mapping defaults all raise
  `ConfigurationError` at definition time.
- **Integer assignment** (`roles = 33`) persists the integer verbatim, including
  its own unmapped bits; assigning `0` or `nil` now intentionally clears ghost
  bits.
- **`dup`** no longer copies the source record's unmapped bits.
- **`update_column`/`update_columns`** keep the raw cache in sync (no more stale
  forgotten-bit merges) and preserve ghost bits when given flag arrays.
- **NULL columns never resurrect defaults:** `deserialize(nil)` is always `[]`;
  defaults apply to new records only, so getters, scopes, and persistence agree.
- **Scopes are table-qualified**, fixing ambiguous-column SQL errors under joins.
- **`where`/`where.not`/`find_by` hash conditions** are now transparently
  serialized (exact-bitmask semantics, like Rails enum) instead of raising
  `NotSupportedError` — which also un-breaks uniqueness validators. Unknown flag
  values raise `UnknownValueError`.
- **Validator** no longer crashes on plain ActiveModel objects, honors the
  `:message` option, and truncates reflected invalid values (first 3, 64 chars
  each) to bound error/log output.
- **`Type#cast`** rejects `Hash`/`true`/`false` with `ArgumentError` and treats
  bare numeric strings as bitmasks, removing inconsistent garbage coercions.
- Subclassing deep-copies bitwise configuration (no shared mutable state between
  a parent and its subclasses), and re-extending `Model` on a subclass no longer
  wipes inherited definitions.

### Changed

- `activerecord` dependency corrected from `>= 5.0` to `>= 7.1, < 9` (the range
  the gem actually loads and is tested against).
- `BUGS.md`/`REQUIREMENTS.md` (internal development documents) are no longer
  shipped inside the packaged gem.
- Release workflow now gates on tests/lint/typecheck, validates the tag against
  `version.rb`, fails on a missing signing key, verifies the built gem is
  signed, and pins the credentials action to a commit SHA.
- CI now covers Ruby 3.2/3.3/3.4/4.0 plus an ActiveRecord 7.1/7.2/8.0 matrix.

### Documentation

- README rewritten for accuracy: correct atomic-removal SQL, documented hash
  condition serialization, corrected supported versions, documented boolean
  setter semantics, and removed incorrect claims (including the nonexistent
  `ActiveRecord::SerializationFailure`).

## 0.1.0 - 2026-05-21

### Added

- Initial release of the `activerecord-bitwise` gem.
- Bitmask arithmetic and operations for storing multiple boolean/enum values in a single integer column.
- Prefix and suffix options for generated helper methods.
- Database scopes: `with_`, `with_any_`, `with_exact_`, `without_`.
- High concurrency SQL atomic methods (`add_!`, `remove_!`) at class and instance levels.
- Graceful validation with `validates :attribute, bitwise: true`.
- A documented set of safety and architectural guarantees.
- Tapioca DSL compiler for Sorbet static analysis.
- SimpleCov AI integration for coverage reporting.
- Real-life usage simulation tests.
