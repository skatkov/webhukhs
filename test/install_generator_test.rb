# frozen_string_literal: true

require "test_helper"
require "rails/generators/test_case"

Webhukhs::Engine.load_generators

class InstallGeneratorTest < Rails::Generators::TestCase
  cover "Webhukhs::InstallGenerator*"
  tests Webhukhs::InstallGenerator
  destination Dir.tmpdir

  test "generates migrations and initializer for configured adapter" do
    version = Regexp.escape("[#{ActiveRecord::VERSION::MAJOR}.#{ActiveRecord::VERSION::MINOR}]")
    {"sqlite3" => ":json", "postgresql" => ":jsonb"}.each do |adapter, type|
      Dir.mktmpdir do |dir|
        self.destination_root = dir
        with_overridden_singleton_method(ActiveRecord::Base.connection_db_config, :adapter, -> { adapter }) { run_generator }
        assert_file "config/initializers/webhukhs.rb", File.read(File.expand_path("../lib/webhukhs/templates/webhukhs.rb", __dir__))
        assert_migration "db/migrate/create_webhukhs_tables.rb", /CreateWebhukhsTables < ActiveRecord::Migration#{version}/, /create_table :received_webhooks/
        assert_migration "db/migrate/add_headers_to_webhukhs_webhooks.rb", /AddHeadersToWebhukhsWebhooks < ActiveRecord::Migration#{version}/, /add_column :received_webhooks, :request_headers, #{type}, null: true/
      end
    end
  end
end
