# frozen_string_literal: true

require "test_helper"
require "active_record/database_configurations"
require "rails/generators/test_case"
require "webhukhs/install_generator"

class InstallGeneratorTest < Rails::Generators::TestCase
  cover "Webhukhs::InstallGenerator*"

  tests Webhukhs::InstallGenerator

  def before_setup
    self.destination_root = Dir.mktmpdir
    super
  end

  def after_teardown
    super
    FileUtils.rm_rf(destination_root)
  end

  test "generates migrations and initializer with json headers for non-postgresql adapters" do
    run_generator

    expected_version = "#{ActiveRecord::VERSION::MAJOR}.#{ActiveRecord::VERSION::MINOR}"

    assert_migration "db/migrate/create_webhukhs_tables.rb" do |migration|
      assert_includes migration, "class CreateWebhukhsTables < ActiveRecord::Migration[#{expected_version}]"
      assert_includes migration, "create_table :received_webhooks"
    end

    assert_migration "db/migrate/add_headers_to_webhukhs_webhooks.rb", <<~RUBY
      class AddHeadersToWebhukhsWebhooks < ActiveRecord::Migration[#{expected_version}]
        def change
          add_column :received_webhooks, :request_headers, :json, null: true
        end
      end
    RUBY

    assert_file "config/initializers/webhukhs.rb", File.read(File.expand_path("../lib/webhukhs/templates/webhukhs.rb", __dir__))
  end

  test "generates jsonb request_headers column for postgresql" do
    db_config = ActiveRecord::DatabaseConfigurations::HashConfig.new("test", "primary", adapter: "postgresql")

    with_overridden_singleton_method(ActiveRecord::Base, :connection_db_config, -> { db_config }) do
      run_generator
    end

    expected_version = "#{ActiveRecord::VERSION::MAJOR}.#{ActiveRecord::VERSION::MINOR}"

    assert_migration "db/migrate/add_headers_to_webhukhs_webhooks.rb", <<~RUBY
      class AddHeadersToWebhukhsWebhooks < ActiveRecord::Migration[#{expected_version}]
        def change
          add_column :received_webhooks, :request_headers, :jsonb, null: true
        end
      end
    RUBY
  end
end
