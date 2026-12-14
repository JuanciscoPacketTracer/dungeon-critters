# frozen_string_literal: true

require 'minitest/autorun'
require 'stringio'
require_relative '../server/lib/dungeon_critters_server'

class ServerRecoveryTest < Minitest::Test
  def setup
    @now = Time.utc(2026, 1, 1)
    @store = DungeonCritters::Server::InMemoryStore.new
    @hasher = Object.new
    def @hasher.digest(password) = "digest:#{password}"
    def @hasher.verify(password, digest) = digest == "digest:#{password}"
    @mailer = Object.new
    messages = []
    @mailer.define_singleton_method(:send_verification) { |email:, token:| messages << { email: email, token: token } }
    @verification_messages = messages
    @delivery = Object.new
    @delivery.define_singleton_method(:ensure_available!) { true }
    @delivered = []
    delivered = @delivered
    @delivery.define_singleton_method(:enqueue) { |email:, token:| delivered << { email: email, token: token } }
    clock = -> { @now }
    @accounts = DungeonCritters::Server::AccountService.new(store: @store, hasher: @hasher, mailer: @mailer, clock: clock)
    @sessions = DungeonCritters::Server::SessionService.new(store: @store, hasher: @hasher, clock: clock)
    @recovery = DungeonCritters::Server::RecoveryService.new(store: @store, delivery: @delivery, clock: clock)
  end

  def test_request_response_is_identical_for_verified_unknown_and_unverified_accounts
    register('verified@example.invalid', verified: true)
    register('unverified@example.invalid', verified: false)
    results = %w[verified@example.invalid absent@example.invalid unverified@example.invalid].map do |email|
      @recovery.request(email: email)
    end
    assert_equal Array.new(3, { 'accepted' => true }), results
    assert_equal 'verified@example.invalid', @delivered[0].fetch(:email)
    refute_nil @delivered[0].fetch(:token)
    assert_nil @delivered[1].fetch(:email)
    assert_nil @delivered[2].fetch(:email)
  end

  def test_recovery_revokes_old_sessions_and_creates_one_single_use_session
    register('player@example.invalid', verified: true)
    old = @sessions.login(email: 'player@example.invalid', password: 'a secure password')
    @recovery.request(email: 'player@example.invalid')
    token = @delivered.last.fetch(:token)
    fresh = @sessions.recover(token: token)
    refute_empty fresh.fetch('refresh_token')
    assert_raises(DungeonCritters::Server::AuthenticationError) do
      @sessions.current(access_token: old.fetch('access_token'))
    end
    assert_raises(DungeonCritters::Server::AuthenticationError) { @sessions.recover(token: token) }
    refute_empty @sessions.current(access_token: fresh.fetch('access_token')).fetch('user_id')
  end

  def test_expired_recovery_does_not_revoke_existing_session
    register('player@example.invalid', verified: true)
    old = @sessions.login(email: 'player@example.invalid', password: 'a secure password')
    @recovery.request(email: 'player@example.invalid')
    token = @delivered.last.fetch(:token)
    @now += 30 * 60
    assert_raises(DungeonCritters::Server::AuthenticationError) { @sessions.recover(token: token) }
    refute_empty @sessions.renew(refresh_token: old.fetch('refresh_token')).fetch('access_token')
  end

  def test_recovery_requests_are_limited_for_known_and_unknown_accounts
    register('player@example.invalid', verified: true)
    %w[player@example.invalid absent@example.invalid].each do |email|
      assert_equal({ 'accepted' => true }, @recovery.request(email: email))
      assert_raises(DungeonCritters::Server::RateLimitError) { @recovery.request(email: email) }
    end
    @now += 60
    assert_equal({ 'accepted' => true }, @recovery.request(email: 'absent@example.invalid'))
    @now += 60
    assert_raises(DungeonCritters::Server::RateLimitError) { @recovery.request(email: 'absent@example.invalid') }
  end

  def test_http_request_and_redemption_keep_tokens_out_of_responses_until_session
    register('player@example.invalid', verified: true)
    app = DungeonCritters::Server::App.new(
      account_service: @accounts, session_service: @sessions, recovery_service: @recovery
    )
    responses = %w[player@example.invalid absent@example.invalid].map do |email|
      post(app, '/v1/accounts/recovery', 'email' => email)
    end
    assert_equal [200, 200], responses.map(&:first)
    assert_equal responses.first.last, responses.last.last
    assert_equal({ 'accepted' => true }, JSON.parse(responses.first.last))
    token = @delivered.first.fetch(:token)
    status, _, page = app.call(
      'REQUEST_METHOD' => 'GET', 'PATH_INFO' => '/v1/accounts/recover', 'rack.input' => StringIO.new
    )
    assert_equal 200, status
    assert_includes page.join, 'location.hash'
    refute_includes page.join, token
    status, response = post(app, '/v1/sessions/recovery', 'token' => token)
    assert_equal 200, status
    refute_empty JSON.parse(response).fetch('refresh_token')
    status, response = post(app, '/v1/sessions/recovery', 'token' => token)
    assert_equal 401, status
    refute_includes response, token
  end

  def test_recovery_endpoints_fail_closed_when_not_configured
    app = DungeonCritters::Server::App.new(account_service: @accounts, session_service: @sessions)
    status, response = post(app, '/v1/accounts/recovery', 'email' => 'player@example.invalid')
    assert_equal 503, status
    assert_equal 'service_unavailable', JSON.parse(response).fetch('code')
  end

  def test_recovery_mail_uses_a_fragment_and_rejects_nonlocal_http
    messages = []
    mailer = DungeonCritters::Server::ResendMailer.new(
      from: 'sender@example.invalid', client: ->(payload) { messages << payload }
    )
    previous_url = ENV['PUBLIC_API_URL']
    ENV['PUBLIC_API_URL'] = 'https://example.invalid'
    mailer.send_recovery(email: 'player@example.invalid', token: 'test-recovery-token')
    assert_includes messages.first.fetch(:html), '/v1/accounts/recover#token=test-recovery-token'
    ENV['PUBLIC_API_URL'] = 'http://example.invalid'
    assert_raises(DungeonCritters::Server::ConfigurationError) do
      mailer.send_recovery(email: 'player@example.invalid', token: 'test-recovery-token')
    end
    ENV.delete('PUBLIC_API_URL')
    assert_raises(DungeonCritters::Server::ConfigurationError) { mailer.ensure_recovery_configured! }
  ensure
    ENV['PUBLIC_API_URL'] = previous_url
  end

  def test_delivery_runs_mailer_asynchronously
    messages = Queue.new
    mailer = Object.new
    mailer.define_singleton_method(:send_recovery) { |email:, token:| messages << [email, token] }
    delivery = DungeonCritters::Server::RecoveryDelivery.new(mailer: mailer)
    thread = delivery.enqueue(email: 'player@example.invalid', token: 'synthetic-token')
    assert thread.join(2)
    assert_equal ['player@example.invalid', 'synthetic-token'], messages.pop
  end

  def test_failed_delivery_does_not_invalidate_an_existing_recovery
    register('player@example.invalid', verified: true)
    @recovery.request(email: 'player@example.invalid')
    first_token = @delivered.last.fetch(:token)
    @now += 60
    @delivery.define_singleton_method(:enqueue) do |email:, token:|
      raise DungeonCritters::Server::ConfigurationError, 'delivery unavailable'
    end
    assert_raises(DungeonCritters::Server::ConfigurationError) do
      @recovery.request(email: 'player@example.invalid')
    end
    refute_empty @sessions.recover(token: first_token).fetch('refresh_token')
  end

  def test_delivery_capacity_fails_closed
    started = Queue.new
    release = Queue.new
    mailer = Object.new
    mailer.define_singleton_method(:ensure_recovery_configured!) { true }
    mailer.define_singleton_method(:send_recovery) { |email:, token:| started << true; release.pop }
    delivery = DungeonCritters::Server::RecoveryDelivery.new(mailer: mailer)
    threads = Array.new(DungeonCritters::Server::RecoveryDelivery::MAX_ACTIVE) do
      delivery.enqueue(email: 'player@example.invalid', token: 'synthetic-token')
    end
    threads.length.times { started.pop }
    assert_raises(DungeonCritters::Server::ConfigurationError) { delivery.ensure_available! }
  ensure
    threads&.length&.times { release << true }
    threads&.each(&:join)
  end

  def test_worker_reports_failure_without_logging_token_or_email
    mailer = Object.new
    mailer.define_singleton_method(:send_recovery) do |email:, token:|
      raise IOError, "#{email} #{token}"
    end
    delivery = DungeonCritters::Server::RecoveryDelivery.new(mailer: mailer)
    _, stderr = capture_io do
      thread = delivery.enqueue(email: 'private@example.invalid', token: 'private-token')
      assert_raises(IOError) { thread.join }
    end
    assert_includes stderr, 'IOError'
    refute_includes stderr, 'private@example.invalid'
    refute_includes stderr, 'private-token'
  end

  private

  def post(app, path, body)
    payload = JSON.generate(body)
    status, _, response = app.call(
      'REQUEST_METHOD' => 'POST', 'PATH_INFO' => path, 'CONTENT_LENGTH' => payload.bytesize.to_s,
      'rack.input' => StringIO.new(payload)
    )
    [status, response.join]
  end

  def register(email, verified:)
    @accounts.register(email: email, password: 'a secure password')
    @accounts.verify_email(token: @verification_messages.last.fetch(:token)) if verified
  end
end
