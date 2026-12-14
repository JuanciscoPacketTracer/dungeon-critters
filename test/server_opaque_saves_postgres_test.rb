# frozen_string_literal: true

require_relative 'test_helper'
require_relative '../server/lib/dungeon_critters_server'
require_relative '../server/opaque_save_api'
require 'open3'
require 'rbconfig'

if ENV.key?('TEST_DATABASE_URL')
  require 'pg'

  class ServerOpaqueSavesPostgresTest < Minitest::Test
    def setup
      database = URI.parse(ENV.fetch('TEST_DATABASE_URL'))
      unless %w[postgres postgresql].include?(database.scheme) &&
             %w[localhost 127.0.0.1 ::1].include?(database.host) &&
             database.path == '/dungeon_critters_test' && database.query.nil?
        raise ArgumentError, 'TEST_DATABASE_URL must target the local dungeon_critters_test database without query parameters'
      end

      @admin = PG.connect(database.to_s)
      schema = "opaque_save_test_#{SecureRandom.hex(12)}"
      @admin.exec("CREATE SCHEMA #{PG::Connection.quote_ident(schema)}")
      @schema = schema
      database.query = URI.encode_www_form(options: "-csearch_path=#{@schema}")
      @connection = PG.connect(database.to_s)
      %w[001_sessions.sql 002_opaque_saves_and_leaderboard.sql 003_access_token_expiry.sql
         004_verification_expiry.sql 005_alias_reservations.sql 006_password_attempts.sql
         007_ip_request_limits.sql 008_account_recovery.sql 010_leaderboard_party.sql].each do |migration|
        @connection.exec(File.read(File.expand_path("../server/db/#{migration}", __dir__)))
      end
      @users = {}
      %w[one two unverified].each do |name|
        id = SecureRandom.uuid
        @users[name] = id
        @connection.exec_params(
          'INSERT INTO users (id, email, password_digest, verified_at) VALUES ($1, $2, $3, $4)',
          [id, "#{name}@example.invalid", 'synthetic-test-digest', name == 'unverified' ? nil : Time.now.utc]
        )
        @connection.exec_params(
          'INSERT INTO sessions (id, user_id, access_token_digest, refresh_token_digest, expires_at)
           VALUES ($1, $2, $3, $4, now() + interval \'1 hour\')',
          [SecureRandom.uuid, id, Digest::SHA256.hexdigest(name), Digest::SHA256.hexdigest("refresh-#{name}")]
        )
      end
      @database_url = database.to_s
      @repository = DungeonCritters::OpaqueSaves::PostgresRepository.new(database.to_s)
      @app = DungeonCritters::OpaqueSaves::App.new(
        repository: @repository,
        compatible_build: { 'game_version' => 'test-build', 'psdk_version' => '3.0.6',
                            'compatibility_id' => 'postgres-test-build' }
      )
    end

    def teardown
      @connection&.finish
      if @admin
        @admin.exec("DROP SCHEMA #{PG::Connection.quote_ident(@schema)} CASCADE") if @schema
        @admin.finish
      end
    end

    def test_binary_round_trip_and_concurrent_idempotent_replay
      body = upload_body(payload: "\x00\xFF\x80binary save\x00".b)
      responses = concurrently { upload(body) }

      responses.each { |status, _response| assert_equal 201, status }
      assert_equal responses.first.last, responses.last.last
      accepted = responses.first.last
      status, downloaded = request('GET', "/v1/saves/1/versions/#{accepted.fetch('version_id')}")
      assert_equal 200, status
      assert_equal body.fetch('payload_base64'), downloaded.fetch('payload_base64')
      assert_equal body.fetch('payload_sha256'), downloaded.fetch('payload_sha256')
      assert_equal 1, count('save_versions')
      assert_equal 1, count('save_upload_idempotency')

      changed = body.merge('client_score' => body.fetch('client_score').merge('medals' => 9))
      status, rejected = upload(changed)
      assert_equal 409, status
      assert_equal 'idempotency_key_reused', rejected.fetch('code')
      assert_equal 1, count('save_versions')
    end

    def test_build_gate_rejects_new_incompatible_upload_but_allows_idempotent_replay
      body = upload_body
      status, original = upload(body)
      assert_equal 201, status
      @app = DungeonCritters::OpaqueSaves::App.new(
        repository: @repository,
        compatible_build: { 'game_version' => 'test-build', 'psdk_version' => '3.0.6',
                            'compatibility_id' => 'new-test-build' }
      )
      status, replay = upload(body)
      assert_equal 201, status
      assert_equal original, replay
      status, error = upload(body.merge('upload_id' => SecureRandom.hex(16)))
      assert_equal 422, status
      assert_equal 'incompatible_build', error.fetch('code')
      assert_equal 1, count('save_versions')
    end

    def test_expired_access_token_cannot_use_cloud_api
      @connection.exec_params(
        "UPDATE sessions SET access_expires_at = now() - interval '1 second' WHERE user_id = $1",
        [@users.fetch('one')]
      )
      status, = request('GET', '/v1/saves')
      assert_equal 401, status
    end

    def test_unverified_session_becomes_authorized_only_after_database_verification
      hasher = Object.new
      def hasher.verify(_password, _digest) = true
      store = DungeonCritters::Server::PostgresStore.new(@database_url)
      sessions = DungeonCritters::Server::SessionService.new(store: store, hasher: hasher)
      tokens = sessions.login(email: 'unverified@example.invalid', password: 'synthetic')
      assert_equal false, tokens.fetch('email_verified')
      assert_equal false, sessions.current(access_token: tokens.fetch('access_token')).fetch('email_verified')
      assert_equal 403, request('GET', '/v1/me/profile', token: tokens.fetch('access_token')).first
      assert_equal 403, request('GET', '/v1/saves', token: tokens.fetch('access_token')).first
      assert_equal 200, request('GET', '/v1/leaderboard', token: tokens.fetch('access_token')).first

      @connection.exec_params('UPDATE users SET verified_at = now() WHERE id = $1', [@users.fetch('unverified')])
      assert_equal true, sessions.current(access_token: tokens.fetch('access_token')).fetch('email_verified')
      renewed = sessions.renew(refresh_token: tokens.fetch('refresh_token'))
      assert_equal true, renewed.fetch('email_verified')
      assert_equal 200, request('GET', '/v1/me/profile', token: renewed.fetch('access_token')).first
      assert_equal 200, request('GET', '/v1/saves', token: renewed.fetch('access_token')).first
    end

    def test_expired_access_can_be_refreshed_through_postgres_account_store
      now = Time.now.utc - 901
      hasher = Object.new
      hasher.define_singleton_method(:verify) { |_password, _digest| true }
      store = DungeonCritters::Server::PostgresStore.new(@database_url)
      sessions = DungeonCritters::Server::SessionService.new(store: store, hasher: hasher, clock: -> { now })
      tokens = sessions.login(email: 'one@example.invalid', password: 'synthetic')
      status, = request('GET', '/v1/saves', token: tokens.fetch('access_token'))
      assert_equal 401, status
      now = Time.now.utc
      renewed = sessions.renew(refresh_token: tokens.fetch('refresh_token'))
      status, = request('GET', '/v1/saves', token: renewed.fetch('access_token'))
      assert_equal 200, status
      status, = request('GET', '/v1/saves', token: tokens.fetch('access_token'))
      assert_equal 401, status
    end

    def test_verification_resend_is_persisted_and_limited_across_account_stores
      now = Time.now.utc
      hasher = Object.new
      hasher.define_singleton_method(:digest) { |password| "digest:#{password}" }
      hasher.define_singleton_method(:verify) { |password, digest| digest == "digest:#{password}" }
      messages = []
      mailer = Object.new
      mailer.define_singleton_method(:send_verification) { |email:, token:| messages << { email: email, token: token } }
      first = DungeonCritters::Server::AccountService.new(
        store: DungeonCritters::Server::PostgresStore.new(@database_url),
        hasher: hasher, mailer: mailer, clock: -> { now }
      )
      second = DungeonCritters::Server::AccountService.new(
        store: DungeonCritters::Server::PostgresStore.new(@database_url),
        hasher: hasher, mailer: mailer, clock: -> { now }
      )
      first.register(email: 'resend@example.invalid', password: 'a secure password')
      assert_raises(DungeonCritters::Server::RateLimitError) do
        second.resend_verification(email: 'resend@example.invalid', password: 'a secure password')
      end
      now += 60
      second.resend_verification(email: 'resend@example.invalid', password: 'a secure password')
      assert_raises(DungeonCritters::Server::AuthenticationError) do
        first.verify_email(token: messages.first.fetch(:token))
      end
      assert_equal({ 'verified' => true }, first.verify_email(token: messages.last.fetch(:token)))
    end

    def test_recovery_is_persistent_and_only_one_concurrent_redemption_succeeds
      now = Time.now.utc
      messages = []
      delivery = Object.new
      delivery.define_singleton_method(:ensure_available!) { true }
      delivery.define_singleton_method(:enqueue) { |email:, token:| messages << { email: email, token: token } }
      stores = Array.new(2) { DungeonCritters::Server::PostgresStore.new(@database_url) }
      recoveries = stores.map do |store|
        DungeonCritters::Server::RecoveryService.new(store: store, delivery: delivery, clock: -> { now })
      end
      sessions = stores.map do |store|
        DungeonCritters::Server::SessionService.new(store: store, hasher: nil, clock: -> { now })
      end
      recoveries.first.request(email: 'one@example.invalid')
      token = messages.last.fetch(:token)
      recoveries.last.request(email: 'absent@example.invalid')
      assert_nil messages.last.fetch(:email)
      assert_raises(DungeonCritters::Server::RateLimitError) do
        recoveries.last.request(email: 'one@example.invalid')
      end
      now += 60
      recoveries.last.request(email: 'one@example.invalid')
      other_token = messages.last.fetch(:token)
      results = concurrently do |index|
        sessions[index].recover(token: token)
      rescue DungeonCritters::Server::AuthenticationError
        :invalid
      end
      assert_equal 1, results.count(:invalid)
      fresh = results.find { |result| result.is_a?(Hash) }
      refute_empty fresh.fetch('refresh_token')
      assert_raises(DungeonCritters::Server::AuthenticationError) { sessions.first.recover(token: other_token) }
      assert_raises(DungeonCritters::Server::AuthenticationError) { sessions.first.current(access_token: 'one') }
      assert_equal @users.fetch('one'), sessions.last.current(access_token: fresh.fetch('access_token')).fetch('user_id')
    end

    def test_password_attempt_limit_survives_another_account_store
      now = Time.now.utc
      hasher = Object.new
      hasher.define_singleton_method(:verify) { |_password, _digest| false }
      services = Array.new(2) do
        DungeonCritters::Server::SessionService.new(
          store: DungeonCritters::Server::PostgresStore.new(@database_url),
          hasher: hasher, clock: -> { now }
        )
      end
      3.times do |index|
        assert_raises(DungeonCritters::Server::AuthenticationError) do
          services[index % 2].login(email: 'absent@example.invalid', password: 'wrong')
        end
      end
      assert_raises(DungeonCritters::Server::RateLimitError) do
        services.last.login(email: 'absent@example.invalid', password: 'wrong')
      end
      now += 30
      assert_raises(DungeonCritters::Server::AuthenticationError) do
        services.first.login(email: 'absent@example.invalid', password: 'wrong')
      end
    end

    def test_successful_password_clears_persistent_backoff
      now = Time.now.utc
      @connection.exec_params('UPDATE users SET password_digest = $1 WHERE id = $2',
                              ['digest:correct-password', @users.fetch('one')])
      hasher = Object.new
      hasher.define_singleton_method(:verify) { |password, digest| digest == "digest:#{password}" }
      services = Array.new(2) do
        DungeonCritters::Server::SessionService.new(
          store: DungeonCritters::Server::PostgresStore.new(@database_url),
          hasher: hasher, clock: -> { now }
        )
      end
      3.times do
        assert_raises(DungeonCritters::Server::AuthenticationError) do
          services.first.login(email: 'one@example.invalid', password: 'wrong')
        end
      end
      now += 30
      refute_empty services.last.login(email: 'one@example.invalid', password: 'correct-password').fetch('access_token')
      3.times do
        assert_raises(DungeonCritters::Server::AuthenticationError) do
          services.last.login(email: 'one@example.invalid', password: 'wrong')
        end
      end
      assert_raises(DungeonCritters::Server::RateLimitError) do
        services.first.login(email: 'one@example.invalid', password: 'wrong')
      end
    end

    def test_ip_limit_is_persistent_across_account_stores
      now = Time.now.utc
      resolver = DungeonCritters::Server::ClientAddress.new(trusted_proxies: [], require_proxy: false)
      limiters = Array.new(2) do
        DungeonCritters::Server::IpRequestLimiter.new(
          store: DungeonCritters::Server::PostgresStore.new(@database_url), resolver: resolver, clock: -> { now }
        )
      end
      env = { 'REMOTE_ADDR' => '203.0.113.10' }
      30.times { |index| assert limiters[index % 2].check!(env) }
      assert_raises(DungeonCritters::Server::RateLimitError) { limiters.first.check!(env) }
      assert_raises(DungeonCritters::Server::RateLimitError) { limiters.last.check!(env) }
      now += 60
      assert limiters.last.check!(env)
    end

    def test_deployed_config_requires_a_configured_trusted_proxy
      require 'rack'
      previous_database = ENV['DATABASE_URL']
      previous_proxies = ENV['DUNGEON_CRITTERS_TRUSTED_PROXIES']
      ENV['DATABASE_URL'] = @database_url
      ENV.delete('DUNGEON_CRITTERS_TRUSTED_PROXIES')
      config = File.expand_path('../server/config.ru', __dir__)
      app, = Rack::Builder.parse_file(config)
      payload = JSON.generate('email' => 'unknown@example.invalid', 'password' => 'wrong')
      env = {
        'REQUEST_METHOD' => 'POST', 'PATH_INFO' => '/v1/sessions', 'CONTENT_LENGTH' => payload.bytesize.to_s,
        'REMOTE_ADDR' => '127.0.0.1', 'HTTP_X_FORWARDED_FOR' => '203.0.113.1'
      }
      assert_equal 503, app.call(env.merge('rack.input' => StringIO.new(payload))).first
      assert_equal 200, app.call(
        'REQUEST_METHOD' => 'GET', 'PATH_INFO' => '/health', 'rack.input' => StringIO.new
      ).first
      ENV['DUNGEON_CRITTERS_TRUSTED_PROXIES'] = '127.0.0.1/32'
      app, = Rack::Builder.parse_file(config)
      assert_equal 401, app.call(env.merge('rack.input' => StringIO.new(payload))).first
    ensure
      ENV['DATABASE_URL'] = previous_database
      ENV['DUNGEON_CRITTERS_TRUSTED_PROXIES'] = previous_proxies
    end

    def test_mail_provider_errors_are_redacted_and_roll_back_account_creation
      require 'resend'
      hasher = Object.new
      hasher.define_singleton_method(:digest) { |password| "digest:#{password}" }
      store = DungeonCritters::Server::PostgresStore.new(@database_url)
      accounts = DungeonCritters::Server::AccountService.new(
        store: store, hasher: hasher,
        mailer: DungeonCritters::Server::ResendMailer.new(api_key: 'synthetic', from: 'sender@example.invalid')
      )
      sessions = DungeonCritters::Server::SessionService.new(store: store, hasher: hasher)
      app = DungeonCritters::Server::App.new(account_service: accounts, session_service: sessions)
      payload = JSON.generate('email' => 'private@example.invalid', 'password' => 'a secure password')
      Resend::Emails.stub(:send, ->(*) { raise Resend::Error.new('private@example.invalid secret-token') }) do
        status, _, body = app.call(
          'REQUEST_METHOD' => 'POST', 'PATH_INFO' => '/v1/accounts',
          'CONTENT_LENGTH' => payload.bytesize.to_s, 'rack.input' => StringIO.new(payload)
        )
        assert_equal 503, status
        refute_includes body.join, 'private@example.invalid'
        refute_includes body.join, 'secret-token'
      end
      assert_equal '0', @connection.exec("SELECT count(*) FROM users WHERE email = 'private@example.invalid'").first.fetch('count')
    end

    def test_expiry_migration_preserves_refresh_and_bounds_existing_access
      schema = "access_migration_test_#{SecureRandom.hex(12)}"
      @admin.exec("CREATE SCHEMA #{PG::Connection.quote_ident(schema)}")
      created = true
      database = URI.parse(ENV.fetch('TEST_DATABASE_URL'))
      database.query = URI.encode_www_form(options: "-csearch_path=#{schema}")
      connection = PG.connect(database.to_s)
      connection.exec(File.read(File.expand_path('../server/db/001_sessions.sql', __dir__)))
      user_id = SecureRandom.uuid
      connection.exec_params(
        'INSERT INTO users (id, email, password_digest) VALUES ($1, $2, $3)',
        [user_id, 'migration@example.invalid', 'synthetic']
      )
      connection.exec_params(
        "INSERT INTO sessions (id, user_id, access_token_digest, refresh_token_digest, expires_at)
         VALUES ($1, $2, $3, $4, now() + interval '30 days')",
        [SecureRandom.uuid, user_id, 'synthetic-access', 'synthetic-refresh']
      )
      connection.exec(File.read(File.expand_path('../server/db/003_access_token_expiry.sql', __dir__)))
      result = connection.exec(
        "SELECT access_expires_at <= now() + interval '15 minutes' AS access_bounded,
                expires_at > now() + interval '29 days' AS refresh_preserved FROM sessions"
      ).first
      assert_equal 't', result.fetch('access_bounded')
      assert_equal 't', result.fetch('refresh_preserved')
    ensure
      connection&.finish
      @admin.exec("DROP SCHEMA #{PG::Connection.quote_ident(schema)} CASCADE") if created && @admin
    end

    def test_verification_expiry_migration_corrects_legacy_links_without_extending_them
      schema = "verification_migration_test_#{SecureRandom.hex(12)}"
      @admin.exec("CREATE SCHEMA #{PG::Connection.quote_ident(schema)}")
      created = true
      database = URI.parse(ENV.fetch('TEST_DATABASE_URL'))
      database.query = URI.encode_www_form(options: "-csearch_path=#{schema}")
      connection = PG.connect(database.to_s)
      connection.exec(File.read(File.expand_path('../server/db/001_sessions.sql', __dir__)))
      user_id = SecureRandom.uuid
      connection.exec_params(
        'INSERT INTO users (id, email, password_digest) VALUES ($1, $2, $3)',
        [user_id, 'verification-migration@example.invalid', 'synthetic']
      )
      connection.exec_params(
        "INSERT INTO email_verifications (token_digest, user_id, expires_at, used_at) VALUES
         ('recent', $1, now() + interval '23 hours 50 minutes', NULL),
         ('old', $1, now() + interval '23 hours 29 minutes', NULL),
         ('used', $1, now() + interval '24 hours', now())", [user_id]
      )
      connection.exec(File.read(File.expand_path('../server/db/004_verification_expiry.sql', __dir__)))
      result = connection.exec(
        "SELECT token_digest, expires_at > now() AS active,
                expires_at <= now() + interval '20 minutes' AS at_most_twenty_minutes
         FROM email_verifications ORDER BY token_digest"
      ).to_a.to_h { |row| [row.fetch('token_digest'), row] }
      assert_equal 'f', result.fetch('old').fetch('active')
      assert_equal 't', result.fetch('recent').fetch('active')
      assert_equal 't', result.fetch('recent').fetch('at_most_twenty_minutes')
      assert_equal 'f', result.fetch('used').fetch('at_most_twenty_minutes')
    ensure
      connection&.finish
      @admin.exec("DROP SCHEMA #{PG::Connection.quote_ident(schema)} CASCADE") if created && @admin
    end

    def test_isolated_staging_sql_creates_private_schema_and_refuses_existing_schema
      schema = "opaque_staging_test_#{SecureRandom.hex(12)}"
      sql, status = Open3.capture2(
        RbConfig.ruby, File.expand_path('../tools/prepare_isolated_staging_sql.rb', __dir__), schema
      )
      assert status.success?
      before = @admin.exec("SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public'").first.fetch('count')
      @admin.exec(sql)
      created = true
      tables = @admin.exec_params(
        'SELECT count(*) FROM information_schema.tables WHERE table_schema = $1', [schema]
      ).first.fetch('count')
      assert_equal '13', tables
      public_privileges = @admin.exec_params(
        'SELECT count(*) FROM pg_namespace n, aclexplode(n.nspacl) acl WHERE n.nspname = $1 AND acl.grantee = 0',
        [schema]
      ).first.fetch('count')
      assert_equal '0', public_privileges
      assert_equal before, @admin.exec("SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public'").first.fetch('count')
      assert_raises(PG::DuplicateSchema) { @admin.exec(sql) }
      @admin.exec('ROLLBACK')
      assert_equal '13', @admin.exec_params(
        'SELECT count(*) FROM information_schema.tables WHERE table_schema = $1', [schema]
      ).first.fetch('count')
    ensure
      if @admin && created
        @admin.exec('ROLLBACK') if @admin.transaction_status != PG::PQTRANS_IDLE
        @admin.exec("DROP SCHEMA #{PG::Connection.quote_ident(schema)} CASCADE")
      end
    end

    def test_isolated_backend_role_has_only_schema_access_and_rls_policies
      role = "opaque_role_test_#{SecureRandom.hex(12)}"
      sql, status = Open3.capture2(
        RbConfig.ruby, File.expand_path('../tools/prepare_isolated_role_sql.rb', __dir__), @schema, role
      )
      assert status.success?
      extra_table = "#{PG::Connection.quote_ident(@schema)}.unexpected_table"
      @admin.exec("CREATE TABLE #{extra_table} (id integer)")
      assert_raises(PG::RaiseException) { @admin.exec(sql) }
      @admin.exec('ROLLBACK')
      @admin.exec("DROP TABLE #{extra_table}")
      @admin.exec(sql)
      created = true
      table = "#{PG::Connection.quote_ident(@schema)}.users"
      assert_equal 't', @admin.exec_params('SELECT has_schema_privilege($1, $2, $3) AS allowed', [role, @schema, 'USAGE']).first.fetch('allowed')
      assert_equal 't', @admin.exec_params('SELECT has_table_privilege($1, $2, $3) AS allowed', [role, table, 'SELECT']).first.fetch('allowed')
      assert_equal 'f', @admin.exec_params('SELECT has_table_privilege($1, $2, $3) AS allowed', [role, table, 'TRUNCATE']).first.fetch('allowed')
      assert_equal '13', @admin.exec_params(
        'SELECT count(*) FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
         WHERE n.nspname=$1 AND c.relkind=$2 AND c.relrowsecurity', [@schema, 'r']
      ).first.fetch('count')
      @admin.exec("SET ROLE #{PG::Connection.quote_ident(role)}")
      assert_equal '3', @admin.exec("SELECT count(*) FROM #{table}").first.fetch('count')
      @admin.exec('RESET ROLE')
    ensure
      if @admin && created
        @admin.exec('RESET ROLE')
        @admin.exec("DROP OWNED BY #{PG::Connection.quote_ident(role)}")
        @admin.exec("DROP ROLE #{PG::Connection.quote_ident(role)}")
      end
    end

    def test_concurrent_divergent_uploads_preserve_one_head_and_one_conflict
      @repository.update_profile(@users.fetch('one'), 'PlayerOne', Time.now.utc)
      responses = concurrently { upload(upload_body) }
      assert_equal [201, 409], responses.map(&:first).sort
      accepted = responses.find { |status, _body| status == 201 }.last
      conflict = responses.find { |status, _body| status == 409 }.last
      assert_equal accepted.fetch('version_id'), conflict.fetch('current_version_id')
      assert_equal 'conflict', conflict.fetch('status')
      assert_equal accepted.fetch('version_id'), @repository.list_slots(@users.fetch('one')).first.fetch('current_version_id')
      assert_equal 2, count('save_versions')
      assert_equal accepted.fetch('version_id'), @connection.exec('SELECT best_version_id FROM leaderboard_entries').first.fetch('best_version_id')
      status, page = request('GET', '/v1/saves/1/versions', query: 'limit=1')
      assert_equal 200, status
      status, second = request(
        'GET', '/v1/saves/1/versions', query: URI.encode_www_form(limit: 1, before: page.fetch('next_cursor'))
      )
      assert_equal 200, status
      ids = (page.fetch('items') + second.fetch('items')).map { |version| version.fetch('version_id') }
      assert_equal [accepted.fetch('version_id'), conflict.fetch('version_id')].sort, ids.sort
      assert_nil second.fetch('next_cursor')
    end

    def test_history_and_download_are_account_scoped_and_require_verified_sessions
      _status, accepted = upload(upload_body)
      status, other_slots = request('GET', '/v1/saves', token: 'two')
      assert_equal 200, status
      assert_empty other_slots.fetch('items')
      status, other_history = request('GET', '/v1/saves/1/versions', token: 'two')
      assert_equal 200, status
      assert_empty other_history.fetch('items')
      status, _body = request('GET', "/v1/saves/1/versions/#{accepted.fetch('version_id')}", token: 'two')
      assert_equal 404, status
      status, _body = upload(upload_body, token: 'unverified')
      assert_equal 403, status
      assert_equal 1, count('save_versions')

      status, own = upload(upload_body, token: 'two')
      assert_equal 201, status
      refute_equal accepted.fetch('version_id'), own.fetch('version_id')
      assert_equal 2, count('cloud_save_slots')
    end

    def test_retention_preserves_conflicts_and_best_historical_score
      @repository.update_profile(@users.fetch('one'), 'PlayerOne', Time.now.utc)
      _status, first = upload(upload_body(medals: 9))
      status, conflict = upload(upload_body(medals: 100))
      assert_equal 409, status
      @connection.exec_params(
        'UPDATE save_versions SET accepted_at = now() - interval \'91 days\' WHERE id IN ($1, $2)',
        [first.fetch('version_id'), conflict.fetch('version_id')]
      )
      parent = first.fetch('version_id')
      11.times do
        status, accepted = upload(upload_body(parent: parent, medals: 1))
        assert_equal 201, status
        parent = accepted.fetch('version_id')
      end

      history = @repository.list_versions(@users.fetch('one'), 1, limit: 100, offset: 0)
      assert_equal 10, history.count { |version| version.fetch('status') == 'accepted' }
      assert_includes history.map { |version| version.fetch('version_id') }, conflict.fetch('version_id')
      refute_includes history.map { |version| version.fetch('version_id') }, first.fetch('version_id')
      assert_equal parent, @repository.list_slots(@users.fetch('one')).first.fetch('current_version_id')
      assert_equal 9, @repository.leaderboard(limit: 10, offset: 0).first.fetch('medals')
      assert_equal 11, count('save_upload_idempotency')
    end

    def test_leaderboard_pagination_and_own_row_do_not_expose_account_ids
      @repository.update_profile(@users.fetch('one'), 'PlayerOne', Time.now.utc)
      @repository.update_profile(@users.fetch('two'), 'PlayerTwo', Time.now.utc)
      upload(upload_body(medals: 3))
      upload(upload_body(medals: 5), token: 'two')

      status, page = request('GET', '/v1/leaderboard', query: 'limit=1')
      assert_equal 200, status
      assert_equal 'PlayerTwo', page.fetch('items').first.fetch('alias')
      refute page.fetch('items').first.fetch('is_self')
      status, second = request(
        'GET', '/v1/leaderboard', query: URI.encode_www_form(limit: 1, before: page.fetch('next_cursor'))
      )
      assert_equal 200, status
      entry = second.fetch('items').first
      assert_equal 'PlayerOne', entry.fetch('alias')
      assert_equal 2, entry.fetch('position')
      assert entry.fetch('is_self')
      refute_includes entry.keys, 'user_id'
      assert_nil second.fetch('next_cursor')
    end

    def test_leaderboard_orders_more_play_time_first_and_returns_party
      @repository.update_profile(@users.fetch('one'), 'PlayerOne', Time.now.utc)
      @repository.update_profile(@users.fetch('two'), 'PlayerTwo', Time.now.utc)
      party = [{ 'species_id' => 25, 'form' => 0, 'female' => false, 'shiny' => true, 'egg' => false }]
      upload(upload_body(medals: 5, play_time: 100, party: party))
      upload(upload_body(medals: 5, play_time: 200, party: party), token: 'two')

      status, page = request('GET', '/v1/leaderboard', query: 'include_party=1')
      assert_equal 200, status
      first = page.fetch('items').first
      assert_equal 'PlayerTwo', first.fetch('alias')
      assert_equal 200, first.fetch('play_time_seconds')
      assert_equal party, first.fetch('party')

      status, plain = request('GET', '/v1/leaderboard')
      assert_equal 200, status
      refute_includes plain.fetch('items').first.keys, 'party'
    end

    def test_equal_score_keeps_the_first_accepted_result
      @repository.update_profile(@users.fetch('one'), 'PlayerOne', Time.now.utc)
      _status, first = upload(upload_body)
      status, latest = upload(upload_body(parent: first.fetch('version_id')))
      assert_equal 201, status
      assert_equal latest.fetch('version_id'), @repository.list_slots(@users.fetch('one')).first.fetch('current_version_id')
      assert_equal first.fetch('version_id'), @connection.exec('SELECT best_version_id FROM leaderboard_entries').first.fetch('best_version_id')
    end

    def test_alias_uniqueness_and_cooldown_use_database_constraints
      @repository.update_profile(@users.fetch('one'), 'PlayerOne', Time.now.utc)
      assert_raises(DungeonCritters::OpaqueSaves::AliasUnavailableError) do
        @repository.update_profile(@users.fetch('two'), 'playerone', Time.now.utc)
      end
      assert_raises(DungeonCritters::OpaqueSaves::AliasCooldownError) do
        @repository.update_profile(@users.fetch('one'), 'NewAlias', Time.now.utc)
      end
      assert_equal 'PlayerOne', @repository.profile(@users.fetch('one')).fetch('public_alias')
    end

    def test_released_alias_reservation_survives_repository_restart
      start = Time.utc(2026, 1, 1)
      @repository.update_profile(@users.fetch('one'), 'OldAlias', start)
      @repository.update_profile(@users.fetch('one'), 'NewAlias', start + 30 * 86_400)
      other_repository = DungeonCritters::OpaqueSaves::PostgresRepository.new(@database_url)
      assert_raises(DungeonCritters::OpaqueSaves::AliasUnavailableError) do
        other_repository.update_profile(@users.fetch('two'), 'oldalias', start + 120 * 86_400 - 1)
      end
      assert_equal 'OldAlias', other_repository.update_profile(
        @users.fetch('one'), 'OldAlias', start + 60 * 86_400
      ).fetch('public_alias')
    end

    def test_released_alias_becomes_available_after_ninety_days
      start = Time.utc(2026, 1, 1)
      @repository.update_profile(@users.fetch('one'), 'OldAlias', start)
      @repository.update_profile(@users.fetch('one'), 'NewAlias', start + 30 * 86_400)
      assert_equal 'oldalias', @repository.update_profile(
        @users.fetch('two'), 'oldalias', start + 120 * 86_400
      ).fetch('public_alias')
    end

    def test_release_and_concurrent_claim_cannot_bypass_reservation
      start = Time.utc(2026, 1, 1)
      @repository.update_profile(@users.fetch('one'), 'OldAlias', start)
      second = DungeonCritters::OpaqueSaves::PostgresRepository.new(@database_url)
      results = concurrently do |index|
        if index.zero?
          @repository.update_profile(@users.fetch('one'), 'NewAlias', start + 30 * 86_400)
        else
          begin
            second.update_profile(@users.fetch('two'), 'oldalias', start + 30 * 86_400)
          rescue DungeonCritters::OpaqueSaves::AliasUnavailableError
            :unavailable
          end
        end
      end
      assert_equal 'NewAlias', results.first.fetch('public_alias')
      assert_equal :unavailable, results.last
      assert_nil second.profile(@users.fetch('two')).fetch('public_alias')
    end

    def test_late_database_failure_rolls_back_slot_version_and_ranking
      @repository.update_profile(@users.fetch('one'), 'PlayerOne', Time.now.utc)
      @connection.exec(
        "ALTER TABLE save_upload_idempotency ADD CONSTRAINT forced_test_failure
         CHECK (upload_id <> 'forced-failure-upload')"
      )
      assert_raises(PG::CheckViolation) do
        upload(upload_body.merge('upload_id' => 'forced-failure-upload'))
      end
      %w[cloud_save_slots save_versions save_upload_idempotency leaderboard_entries].each do |table|
        assert_equal 0, count(table), "#{table} must roll back with the failed upload"
      end
    end

    def test_default_account_app_starts_with_the_postgres_schema
      previous_url = ENV['DATABASE_URL']
      ENV['DATABASE_URL'] = @database_url
      app = DungeonCritters::Server::App.new
      status, _headers, response = app.call(
        'REQUEST_METHOD' => 'GET',
        'PATH_INFO' => '/v1/sessions/current',
        'CONTENT_LENGTH' => '0',
        'HTTP_AUTHORIZATION' => 'Bearer one',
        'rack.input' => StringIO.new
      )
      assert_equal 200, status
      assert_equal @users.fetch('one'), JSON.parse(response.join).fetch('user_id')
    ensure
      previous_url ? ENV['DATABASE_URL'] = previous_url : ENV.delete('DATABASE_URL')
    end

    def test_account_sessions_reload_and_rotate_across_postgres_store_instances
      first_store = DungeonCritters::Server::PostgresStore.new(@database_url)
      second_store = DungeonCritters::Server::PostgresStore.new(@database_url)
      messages = []
      mailer = Object.new
      mailer.define_singleton_method(:send_verification) { |**message| messages << message }
      hasher = DungeonCritters::Server::PasswordHasher.new
      accounts = DungeonCritters::Server::AccountService.new(store: first_store, hasher: hasher, mailer: mailer)
      first_sessions = DungeonCritters::Server::SessionService.new(store: first_store, hasher: hasher)
      second_sessions = DungeonCritters::Server::SessionService.new(store: second_store, hasher: hasher)
      account = accounts.register(email: 'new-player@example.invalid', password: 'synthetic test password')
      accounts.verify_email(token: messages.first.fetch(:token))

      tokens = second_sessions.login(email: 'new-player@example.invalid', password: 'synthetic test password')
      assert_equal account.fetch('id'), first_sessions.current(access_token: tokens.fetch('access_token')).fetch('user_id')
      services = [first_sessions, second_sessions]
      responses = concurrently do |index|
        services.fetch(index).renew(refresh_token: tokens.fetch('refresh_token'))
      rescue DungeonCritters::Server::AuthenticationError
        :rejected
      end
      assert_equal 1, responses.count { |response| response == :rejected }
      renewed = responses.find { |response| response.is_a?(Hash) }
      refute_nil renewed
      second_sessions.revoke(token: renewed.fetch('access_token'), kind: :access)
      assert_raises(DungeonCritters::Server::AuthenticationError) do
        first_sessions.current(access_token: renewed.fetch('access_token'))
      end
      6.times do |index|
        services.fetch(index % 2).login(email: 'new-player@example.invalid', password: 'synthetic test password')
      end
      active = @connection.exec_params(
        'SELECT count(*) FROM sessions WHERE user_id = $1 AND revoked_at IS NULL',
        [account.fetch('id')]
      ).first.fetch('count').to_i
      assert_equal 5, active
    end

    private

    def upload_body(payload: "\x00DUNCR\xFFopaque save".b, parent: nil, medals: 5, play_time: 3_600, party: nil)
      body = {
        'upload_id' => SecureRandom.hex(16),
        'parent_version_id' => parent,
        'game_version' => 'test-build',
        'psdk_version' => '3.0.6',
        'compatibility_id' => 'postgres-test-build',
        'payload_base64' => Base64.strict_encode64(payload),
        'payload_sha256' => Digest::SHA256.hexdigest(payload),
        'client_score' => { 'medals' => medals, 'species_caught' => 12, 'play_time_seconds' => play_time }
      }
      body['party'] = party unless party.nil?
      body
    end

    def upload(body, token: 'one')
      request('POST', '/v1/saves/1/versions', token: token, body: body)
    end

    def request(method, path, token: 'one', body: nil, query: '')
      payload = body ? JSON.generate(body) : ''
      status, _headers, response = @app.call(
        'REQUEST_METHOD' => method,
        'PATH_INFO' => path,
        'QUERY_STRING' => query,
        'CONTENT_LENGTH' => payload.bytesize.to_s,
        'HTTP_AUTHORIZATION' => token && "Bearer #{token}",
        'rack.input' => StringIO.new(payload)
      )
      [status, JSON.parse(response.join)]
    end

    def concurrently
      ready = Queue.new
      start = Queue.new
      workers = Array.new(2) do |index|
        Thread.new do
          ready << true
          start.pop
          yield index
        end
      end
      2.times { ready.pop }
      2.times { start << true }
      workers.map(&:value)
    ensure
      workers&.each(&:join)
    end

    def count(table)
      @connection.exec("SELECT count(*) FROM #{PG::Connection.quote_ident(table)}").first.fetch('count').to_i
    end
  end
end
