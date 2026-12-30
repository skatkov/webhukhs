# Changelog
All notable changes to this project will be documented in this file.

This format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## Unreleased

## 0.9.0

### Changed
- **BREAKING:** Webhukhs now requires Rails 8.0 or newer and Ruby 3.2 or newer. Rails 7.2 is no longer supported.
- The admin gets loaded with Webhukhs, so `require "webhukhs/admin"` is no longer needed - just mount `Webhukhs::Admin::Engine`.
- The controller, job, model and handler base class get autoloaded on first use (and eager loaded when `config.eager_load` is on), instead of being required along with the gem.
- The default `processing_job_class` is now the `"Webhukhs::ProcessingJob"` string, so that configuring Webhukhs does not load the job.
- The status column of the listing is held open at the width of the longest status, so a row coming
  back from a retry with a shorter one does not shift the columns after it.
- `admin_table` also takes rows that are already rendered, as well as records and a block of cells.
- Listing rows are no longer covered by a stretched link. The row carries its `data-href` and
  admin.js navigates on a click that did not land on something clickable of its own, so buttons in
  a row can actually be pressed.

### Added
- A **Retry** button in the admin, on the listing and on the webhook page, for webhooks that did not
  get processed - and `Webhukhs::ReceivedWebhook#retry!` / `#retryable?` behind it. The button is
  disabled for a webhook that has been processed, or that is on its way already. In the listing it
  replaces the row it was pressed in, leaving the page where it is.
- `failed_validation` and `skipped` may now transition back to `received`, the way `error` already
  could, so that a webhook refused by a handler that was misconfigured at the time can be put back
  in line once the configuration is right.
- Run the test suite against PostgreSQL 18 in CI alongside SQLite.

### Fixed
- Generate `:jsonb` instead of `:json` for `request_headers` on PostgreSQL in `webhukhs:install`, so the migration passes `strong_migrations`.
- Encode incoming `ASCII-8BIT` request headers as valid `UTF-8` before JSON persistence and return
  them as `ASCII-8BIT` from `Webhukhs::ReceivedWebhook#request` to match the binary request body.

## 0.8.2

### Changed
- Admin URLs no longer include `/received`.
- Restrict admin sorting to ID, with an ascending/descending toggle, to avoid expensive column sorts.
- Abbreviate UUIDs to their first and last 4 characters in the admin listing, keeping the full ID on hover.
- Group the admin listing's Received and Updated timestamps in the rightmost columns.

## 0.8.1

### Fixed
- Sort the admin listing by ID by default to avoid a full-table sort.

## 0.8.0
## Added
- An optional, read-only admin engine (`require "webhukhs/admin"`, mount `Webhukhs::Admin::Engine`) to list,
  sort, filter and inspect received webhooks
- `bin/dev`, which runs the `example` app - now with the admin mounted, more handlers and seed data

## Fixed
- Form-encoded webhooks were stored with an empty body: Rails had already read the body stream to parse
  the params by the time Webhukhs got to it

## Changed
- Rails 7.2 or newer is now required (and with it Ruby 3.1), and the test matrix runs Rails 7.2 instead of 7.1

## 0.7.0
## Added
- Codebase is fully mutant tested now and test coverage increased

## Changed
- Codebase was simplified according to mutants

## 0.6.0

### Changed
- ProcessingJob to discard job and report an error on DeserializationError
- ProcessingJob to handle nil or wrong class argument gracefully
- Ensure that ID is always generated for ReceivedWebhook model

## 0.5.0

### Changed
- Forked from [munster](https://github.com/cheddar-me/munster) and renamed to webhukhs
- Changed GitHub repository to https://github.com/skatkov/webhukhs
- Testing against rails 7.1, rails 8.0 and rails 8.1
- Ruby 3.4 used as a default testing target
- Replaced deprecated `ActiveSupport::Configurable` with `class_attribute`

## 0.4.2

- When processing a webhook, print messages to the ActiveJob logger. This allows for quicker debugging if the app does not have an error tracking service set up

## 0.4.1

- Webhook processor now requires `active_job/railtie`, instead of `active_job`. It requires GlobalID to work and that get's required only with railtie.
- Adding a state transition from `error` to `received`. Proccessing job will be enqueued automatic after this transition was executed.

## 0.4.0

- Limit's size of request body, since otherwise there can be a large attack vector where random senders can spam the database with data and cause a denial of service. With background validation, this is one of few cases where we want to reject the payload without persisting it.
- Manage's `state` of `ReceivedWebhook` from background job itself. This frees up the handler to actually do the work associated with processing only. The job will manage the rest.
- Use's `valid?` in background job instead of the controller. Most common configuration issue is an incorrectly specified signing secret, or an incorrectly implemented input validation. When these happen, it is better to allow the webhook to be reprocessed
- Use's instance methods in handlers instead of class methods, as they are shorter to define. Assume a handler module supports `.new` - with a module using singleton methods it may return `self` from `new`.
- In config, allow handlers specified as strings. Module resolution in Rails happens after config gets loaded, because config may alter to Zeitwerk load paths. To allow config to get loaded and to allow handlers to be autoloaded using Zeitwerk, handler modules have to be resolved lazily. This also permits handlers to be reloadable, like any module under Rails' autoloading control.
- Simplify's the Rails app used in tests to be small and keep it in a single file
- If a handler is willing to expose errors to the caller, let Rails rescue the error and display an error page or do whatever else is configured for Rails globally.
- Store's request headers with received webhook to allow for async validation. Run `bin/rails g webhukhs:install` to add the required migration.

## 0.3.1

- BaseHandler#expose_errors_to_sender? defaults to true now.

## 0.3.0

- state_machine_enum library was moved into its own library/gem.
- Provide handled: true attribute for Rails.error.report method, because it is required in Rails 7.0.

## 0.2.0

- Handler methods are now defined as instance methods for simplicity.
- Define service_id in initializer with active_handlers, instead of handler class.
- Use Ruby 3.0 as a base for standard/rubocop, format all code according to it.
- Use Rails common error reporter ( https://guides.rubyonrails.org/error_reporting.html )

## 0.1.0

- Initial release
