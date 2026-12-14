# frozen_string_literal: true

require 'minitest/autorun'
require 'stringio'
require_relative '../server/lib/dungeon_critters_server'

class ServerAuthTest < Minitest::Test
  FakeHasher = Struct.new(:digests) do
    def digest(password)
      "digest:#{password}"
    end

    def verify(password, digest)
      digest == "digest:#{password}"
    end
  end

  FakeMailer = Struct.new(:messages) do
    def send_verification(email:, token:)
      messages << { email: email, token: token }
    end
  end

  def setup
    @store = DungeonCritters::Server::InMemoryStore.new
    @hasher = FakeHasher.new([])
    @mailer = FakeMailer.new([])
    @clock = -> { Time.utc(2026, 1, 1) }
    @accounts = DungeonCritters::Server::AccountService.new(store: @store, hasher: @hasher, mailer: @mailer, clock: @clock)
    @sessions = DungeonCritters::Server::SessionService.new(store: @store, hasher: @hasher, clock: @clock)
  end

  def test_unverified_account_has_a_restricted_session_until_verification
    @accounts.register(email: 'Player@Example.com', password: 'a secure password')
    tokens = @sessions.login(email: 'player@example.com', password: 'a secure password')
    assert_equal false, tokens.fetch('email_verified')
    assert_equal false, @sessions.current(access_token: tokens.fetch('access_token')).fetch('email_verified')
    renewed = @sessions.renew(refresh_token: tokens.fetch('refresh_token'))
    assert_equal false, renewed.fetch('email_verified')

    @accounts.verify_email(token: @mailer.messages.first.fetch(:token))
    assert_equal true, @sessions.current(access_token: renewed.fetch('access_token')).fetch('email_verified')
    assert_equal true, @sessions.renew(refresh_token: renewed.fetch('refresh_token')).fetch('email_verified')
  end

  def test_login_verifies_password_for_unknown_and_unverified_accounts
    @accounts.register(email: 'player@example.com', password: 'a secure password')
    digests = []
    @hasher.define_singleton_method(:verify) do |password, digest|
      digests << digest
      digest == "digest:#{password}"
    end
    ['unknown@example.com', 'player@example.com'].each do |email|
      assert_raises(DungeonCritters::Server::AuthenticationError) do
        @sessions.login(email: email, password: 'wrong password')
      end
    end
    assert_equal DungeonCritters::Server::AccountService::DUMMY_PASSWORD_DIGEST, digests[0]
    assert_equal 'digest:a secure password', digests[1]
  end

  def test_password_failures_are_limited_across_login_and_resend
    now = Time.utc(2026, 1, 1)
    accounts = DungeonCritters::Server::AccountService.new(
      store: @store, hasher: @hasher, mailer: @mailer, clock: -> { now }
    )
    sessions = DungeonCritters::Server::SessionService.new(store: @store, hasher: @hasher, clock: -> { now })
    accounts.register(email: 'player@example.com', password: 'a secure password')
    assert_raises(DungeonCritters::Server::AuthenticationError) do
      sessions.login(email: 'player@example.com', password: 'wrong password')
    end
    assert_raises(DungeonCritters::Server::AuthenticationError) do
      accounts.resend_verification(email: 'PLAYER@example.com', password: 'wrong password')
    end
    assert_raises(DungeonCritters::Server::AuthenticationError) do
      sessions.login(email: 'player@example.com', password: 'wrong password')
    end
    assert_raises(DungeonCritters::Server::RateLimitError) do
      sessions.login(email: 'player@example.com', password: 'a secure password')
    end
    now += 60
    accounts.resend_verification(email: 'player@example.com', password: 'a secure password')
    accounts.verify_email(token: @mailer.messages.last.fetch(:token))
    refute_empty sessions.login(email: 'player@example.com', password: 'a secure password').fetch('access_token')
  end

  def test_password_backoff_is_progressive_for_unknown_accounts
    now = Time.utc(2026, 1, 1)
    sessions = DungeonCritters::Server::SessionService.new(store: @store, hasher: @hasher, clock: -> { now })
    3.times do
      assert_raises(DungeonCritters::Server::AuthenticationError) do
        sessions.login(email: 'absent@example.com', password: 'wrong password')
      end
    end
    assert_raises(DungeonCritters::Server::RateLimitError) do
      sessions.login(email: 'absent@example.com', password: 'wrong password')
    end
    now += 30
    assert_raises(DungeonCritters::Server::AuthenticationError) do
      sessions.login(email: 'absent@example.com', password: 'wrong password')
    end
    now += 59
    assert_raises(DungeonCritters::Server::RateLimitError) do
      sessions.login(email: 'absent@example.com', password: 'wrong password')
    end
    now += 1
    assert_raises(DungeonCritters::Server::AuthenticationError) do
      sessions.login(email: 'absent@example.com', password: 'wrong password')
    end
  end

  def test_password_limit_fails_closed_at_capacity_and_recovers_after_expiry
    now = Time.utc(2026, 1, 1)
    sessions = DungeonCritters::Server::SessionService.new(store: @store, hasher: @hasher, clock: -> { now })
    DungeonCritters::Server::PasswordAttempts::MAX_TRACKED.times do |index|
      @store.password_attempts[index.to_s] = DungeonCritters::Server::PasswordAttempt.new(
        failures: 1, blocked_until: now, last_attempt_at: now
      )
    end
    assert_raises(DungeonCritters::Server::RateLimitError) do
      sessions.login(email: 'new@example.invalid', password: 'wrong password')
    end
    now += 24 * 60 * 60
    assert_raises(DungeonCritters::Server::AuthenticationError) do
      sessions.login(email: 'new@example.invalid', password: 'wrong password')
    end
  end

  def test_password_limit_http_response_is_same_for_known_and_unknown_accounts
    @accounts.register(email: 'player@example.com', password: 'a secure password')
    app = DungeonCritters::Server::App.new(account_service: @accounts, session_service: @sessions)
    responses = %w[player@example.com absent@example.com].map do |email|
      payload = JSON.generate('email' => email, 'password' => 'wrong secret')
      statuses = 4.times.map do
        status, _headers, body = app.call(
          'REQUEST_METHOD' => 'POST', 'PATH_INFO' => '/v1/sessions',
          'CONTENT_LENGTH' => payload.bytesize.to_s, 'rack.input' => StringIO.new(payload)
        )
        [status, JSON.parse(body.join).fetch('code')]
      end
      statuses
    end
    assert_equal responses.first, responses.last
    assert_equal [[401, 'authentication_failed']] * 3 + [[429, 'rate_limited']], responses.first
  end

  def test_verification_enables_login
    @accounts.register(email: 'player@example.com', password: 'a secure password')
    @accounts.verify_email(token: @mailer.messages.first[:token])
    refute_empty @sessions.login(email: 'player@example.com', password: 'a secure password')['refresh_token']
  end

  def test_only_five_sessions_remain_and_oldest_is_revoked
    @accounts.register(email: 'player@example.com', password: 'a secure password')
    @accounts.verify_email(token: @mailer.messages.first[:token])
    tokens = 6.times.map { @sessions.login(email: 'player@example.com', password: 'a secure password') }
    assert_equal 5, @store.sessions.values.count { |session| session.revoked_at.nil? }
    assert_raises(DungeonCritters::Server::AuthenticationError) { @sessions.renew(refresh_token: tokens.first['refresh_token']) }
  end

  def test_refresh_rotates_and_revokes_old_token
    @accounts.register(email: 'player@example.com', password: 'a secure password')
    @accounts.verify_email(token: @mailer.messages.first[:token])
    old = @sessions.login(email: 'player@example.com', password: 'a secure password')
    renewed = @sessions.renew(refresh_token: old['refresh_token'])
    refute_equal old['refresh_token'], renewed['refresh_token']
    assert_raises(DungeonCritters::Server::AuthenticationError) { @sessions.renew(refresh_token: old['refresh_token']) }
  end

  def test_access_expires_after_fifteen_minutes_but_refresh_remains_valid
    now = Time.utc(2026, 1, 1)
    clock = -> { now }
    accounts = DungeonCritters::Server::AccountService.new(store: @store, hasher: @hasher, mailer: @mailer, clock: clock)
    sessions = DungeonCritters::Server::SessionService.new(store: @store, hasher: @hasher, clock: clock)
    accounts.register(email: 'player@example.com', password: 'a secure password')
    accounts.verify_email(token: @mailer.messages.first[:token])
    tokens = sessions.login(email: 'player@example.com', password: 'a secure password')
    assert_equal (now + 900).iso8601, tokens.fetch('access_expires_at')
    assert_equal (now + 30 * 24 * 60 * 60).iso8601, tokens.fetch('refresh_expires_at')
    now += 900
    assert_raises(DungeonCritters::Server::AuthenticationError) { sessions.current(access_token: tokens['access_token']) }
    renewed = sessions.renew(refresh_token: tokens['refresh_token'])
    assert_equal @store.users.keys.first, sessions.current(access_token: renewed['access_token'])['user_id']
    now += 30 * 24 * 60 * 60
    assert_raises(DungeonCritters::Server::AuthenticationError) { sessions.renew(refresh_token: renewed['refresh_token']) }
  end

  def test_verification_token_is_single_use
    @accounts.register(email: 'player@example.com', password: 'a secure password')
    token = @mailer.messages.first[:token]
    @accounts.verify_email(token: token)
    assert_raises(DungeonCritters::Server::AuthenticationError) { @accounts.verify_email(token: token) }
  end

  def test_verification_token_expires_after_thirty_minutes
    now = Time.utc(2026, 1, 1)
    accounts = DungeonCritters::Server::AccountService.new(
      store: @store, hasher: @hasher, mailer: @mailer, clock: -> { now }
    )
    accounts.register(email: 'player@example.com', password: 'a secure password')
    token = @mailer.messages.first[:token]
    now += 30 * 60
    assert_raises(DungeonCritters::Server::AuthenticationError) { accounts.verify_email(token: token) }
  end

  def test_expired_verification_can_be_resent_with_account_credentials
    now = Time.utc(2026, 1, 1)
    accounts = DungeonCritters::Server::AccountService.new(
      store: @store, hasher: @hasher, mailer: @mailer, clock: -> { now }
    )
    accounts.register(email: 'player@example.com', password: 'a secure password')
    expired_token = @mailer.messages.first.fetch(:token)
    now += 30 * 60
    app = DungeonCritters::Server::App.new(account_service: accounts, session_service: @sessions)
    payload = JSON.generate('email' => 'player@example.com', 'password' => 'a secure password')
    status, _, body = app.call(
      'REQUEST_METHOD' => 'POST', 'PATH_INFO' => '/v1/accounts/resend-verification',
      'CONTENT_LENGTH' => payload.bytesize.to_s, 'rack.input' => StringIO.new(payload)
    )

    assert_equal 200, status
    assert_equal true, JSON.parse(body.join).fetch('sent')
    assert_equal 2, @mailer.messages.length
    accounts.verify_email(token: @mailer.messages.last.fetch(:token))
    assert_raises(DungeonCritters::Server::AuthenticationError) { accounts.verify_email(token: expired_token) }
  end

  def test_resend_authenticates_and_limits_repeated_requests
    now = Time.utc(2026, 1, 1)
    accounts = DungeonCritters::Server::AccountService.new(
      store: @store, hasher: @hasher, mailer: @mailer, clock: -> { now }
    )
    accounts.register(email: 'player@example.com', password: 'a secure password')
    %w[player@example.com absent@example.com].each do |email|
      assert_raises(DungeonCritters::Server::AuthenticationError) do
        accounts.resend_verification(email: email, password: 'incorrect password')
      end
    end
    assert_raises(DungeonCritters::Server::RateLimitError) do
      accounts.resend_verification(email: 'player@example.com', password: 'a secure password')
    end
    assert_equal 1, @mailer.messages.length
    now += 60
    accounts.resend_verification(email: 'player@example.com', password: 'a secure password')
    assert_equal 2, @mailer.messages.length
    assert_raises(DungeonCritters::Server::AuthenticationError) do
      accounts.verify_email(token: @mailer.messages.first.fetch(:token))
    end
    accounts.verify_email(token: @mailer.messages.last.fetch(:token))
    assert_raises(DungeonCritters::Server::AuthenticationError) do
      accounts.resend_verification(email: 'player@example.com', password: 'a secure password')
    end
  end

  def test_resend_mail_failure_preserves_previous_link
    @accounts.register(email: 'player@example.com', password: 'a secure password')
    token = @mailer.messages.first.fetch(:token)
    failing_mailer = Class.new { def send_verification(**); raise 'transport failed'; end }.new
    accounts = DungeonCritters::Server::AccountService.new(
      store: @store, hasher: @hasher, mailer: failing_mailer, clock: -> { @clock.call + 60 }
    )
    assert_raises(RuntimeError) { accounts.resend_verification(email: 'player@example.com', password: 'a secure password') }
    assert_equal({ 'verified' => true }, @accounts.verify_email(token: token))
  end

  def test_resend_http_failures_do_not_reveal_account_or_credentials
    @accounts.register(email: 'player@example.com', password: 'a secure password')
    app = DungeonCritters::Server::App.new(account_service: @accounts, session_service: @sessions)
    responses = %w[player@example.com absent@example.com].map do |email|
      payload = JSON.generate('email' => email, 'password' => 'wrong secret')
      status, headers, body = app.call(
        'REQUEST_METHOD' => 'POST', 'PATH_INFO' => '/v1/accounts/resend-verification',
        'CONTENT_LENGTH' => payload.bytesize.to_s, 'rack.input' => StringIO.new(payload)
      )
      assert_equal 401, status
      assert_equal 'application/problem+json', headers.fetch('Content-Type')
      refute_includes body.join, email
      refute_includes body.join, 'wrong secret'
      JSON.parse(body.join).fetch('code')
    end
    assert_equal ['authentication_failed', 'authentication_failed'], responses
  end

  def test_resend_verifies_a_password_for_known_and_unknown_accounts
    @accounts.register(email: 'player@example.com', password: 'a secure password')
    calls = []
    @hasher.define_singleton_method(:verify) do |password, digest|
      calls << digest
      digest == "digest:#{password}"
    end
    %w[player@example.com absent@example.com].each do |email|
      assert_raises(DungeonCritters::Server::AuthenticationError) do
        @accounts.resend_verification(email: email, password: 'wrong password')
      end
    end
    assert_equal 2, calls.length
  end

  def test_access_token_can_read_and_revoke_current_session
    @accounts.register(email: 'player@example.com', password: 'a secure password')
    @accounts.verify_email(token: @mailer.messages.first[:token])
    tokens = @sessions.login(email: 'player@example.com', password: 'a secure password')
    assert_equal @store.users.keys.first, @sessions.current(access_token: tokens['access_token'])['user_id']
    @sessions.revoke(token: tokens['access_token'], kind: :access)
    assert_raises(DungeonCritters::Server::AuthenticationError) do
      @sessions.current(access_token: tokens['access_token'])
    end
  end

  def test_http_errors_are_versioned_and_do_not_echo_credentials
    app = DungeonCritters::Server::App.new(account_service: @accounts, session_service: @sessions)
    payload = JSON.generate('email' => 'player@example.com', 'password' => 'wrong secret')
    status, headers, body = app.call(
      'REQUEST_METHOD' => 'POST',
      'PATH_INFO' => '/v1/sessions',
      'CONTENT_LENGTH' => payload.bytesize.to_s,
      'rack.input' => StringIO.new(payload)
    )
    assert_equal 401, status
    assert_equal 'application/problem+json', headers['Content-Type']
    refute_includes body.join, 'wrong secret'
    refute_includes body.join, 'player@example.com'
    refute_empty headers['X-Request-Id']
  end

  def test_mailer_failure_rolls_back_account
    failing_mailer = Class.new { def send_verification(**); raise 'transport failed'; end }.new
    accounts = DungeonCritters::Server::AccountService.new(store: @store, hasher: @hasher, mailer: failing_mailer, clock: @clock)
    assert_raises(RuntimeError) { accounts.register(email: 'player@example.com', password: 'a secure password') }
    assert_empty @store.users
    assert_empty @store.verifications
  end

  def test_verification_link_opens_confirmation_then_post_verifies_once
    @accounts.register(email: 'player@example.com', password: 'a secure password')
    token = @mailer.messages.first.fetch(:token)
    app = DungeonCritters::Server::App.new(account_service: @accounts, session_service: @sessions)
    status, headers, body = app.call(
      'REQUEST_METHOD' => 'GET',
      'PATH_INFO' => '/v1/accounts/verify-email',
      'CONTENT_LENGTH' => '0',
      'rack.input' => StringIO.new
    )
    assert_equal 200, status
    assert_equal 'no-store', headers.fetch('Cache-Control')
    assert_includes body.join, "button.addEventListener('click'"
    assert_equal false, @sessions.login(email: 'player@example.com',
                                         password: 'a secure password').fetch('email_verified')

    payload = JSON.generate('token' => token)
    env = {
      'REQUEST_METHOD' => 'POST',
      'PATH_INFO' => '/v1/accounts/verify-email',
      'CONTENT_LENGTH' => payload.bytesize.to_s
    }
    status, _headers, response = app.call(env.merge('rack.input' => StringIO.new(payload)))
    assert_equal 200, status
    assert_equal true, JSON.parse(response.join).fetch('verified')
    status, = app.call(env.merge('rack.input' => StringIO.new(payload)))
    assert_equal 401, status
    refute_empty @sessions.login(email: 'player@example.com', password: 'a secure password').fetch('access_token')
  end

  def test_verification_mail_places_token_in_fragment_not_query
    messages = []
    mailer = DungeonCritters::Server::ResendMailer.new(
      from: 'sender@example.invalid', client: ->(payload) { messages << payload }
    )
    mailer.send_verification(email: 'player@example.invalid', token: 'test-verification-token')

    assert_includes messages.first.fetch(:html), '/v1/accounts/verify-email#token=test-verification-token'
    refute_includes messages.first.fetch(:html), '?token='
  end
end
