# frozen_string_literal: true

require 'minitest/autorun'
require 'stringio'
require_relative '../server/lib/dungeon_critters_server'

class ServerClientAddressTest < Minitest::Test
  def test_direct_mode_ignores_client_supplied_forwarded_header
    resolver = DungeonCritters::Server::ClientAddress.new(trusted_proxies: [], require_proxy: false)
    assert_equal '203.0.113.10', resolver.resolve(
      'REMOTE_ADDR' => '203.0.113.10', 'HTTP_X_FORWARDED_FOR' => '198.51.100.123'
    )
  end

  def test_uses_first_untrusted_address_from_right_and_ignores_spoofed_prefix
    resolver = DungeonCritters::Server::ClientAddress.new(trusted_proxies: ['10.0.0.0/8'])
    assert_equal '203.0.113.10', resolver.resolve(
      'REMOTE_ADDR' => '10.0.0.1',
      'HTTP_X_FORWARDED_FOR' => '198.51.100.123, 203.0.113.10, 10.0.0.2'
    )
  end

  def test_strict_mode_rejects_untrusted_peers_and_missing_forwarding
    resolver = DungeonCritters::Server::ClientAddress.new(trusted_proxies: ['10.0.0.0/8'])
    assert_raises(DungeonCritters::Server::ConfigurationError) do
      resolver.resolve('REMOTE_ADDR' => '203.0.113.10', 'HTTP_X_FORWARDED_FOR' => '192.0.2.1')
    end
    assert_raises(DungeonCritters::Server::ConfigurationError) { resolver.resolve('REMOTE_ADDR' => '10.0.0.1') }
  end

  def test_rejects_unusable_or_excessive_forwarded_chain
    resolver = DungeonCritters::Server::ClientAddress.new(trusted_proxies: ['10.0.0.0/8'])
    ['', '10.0.0.2', '203.0.113.1, invalid', Array.new(17, '203.0.113.1').join(',')].each do |header|
      assert_raises(DungeonCritters::Server::ConfigurationError) do
        resolver.resolve('REMOTE_ADDR' => '10.0.0.1', 'HTTP_X_FORWARDED_FOR' => header)
      end
    end
  end

  def test_normalizes_ipv4_mapped_ipv6_addresses
    resolver = DungeonCritters::Server::ClientAddress.new(trusted_proxies: ['10.0.0.0/8'])
    assert_equal '203.0.113.10', resolver.resolve(
      'REMOTE_ADDR' => '::ffff:10.0.0.1', 'HTTP_X_FORWARDED_FOR' => '::ffff:203.0.113.10'
    )
  end

  def test_http_limiter_counts_all_credentials_by_ip_across_endpoints
    now = Time.utc(2026, 1, 1)
    store = DungeonCritters::Server::InMemoryStore.new
    hasher = Object.new
    hasher.define_singleton_method(:verify) { |_password, _digest| false }
    accounts = DungeonCritters::Server::AccountService.new(store: store, hasher: hasher, mailer: nil, clock: -> { now })
    sessions = DungeonCritters::Server::SessionService.new(store: store, hasher: hasher, clock: -> { now })
    resolver = DungeonCritters::Server::ClientAddress.new(trusted_proxies: [], require_proxy: false)
    limiter = DungeonCritters::Server::IpRequestLimiter.new(store: store, resolver: resolver, clock: -> { now })
    app = DungeonCritters::Server::App.new(
      account_service: accounts, session_service: sessions, ip_limiter: limiter, require_ip_limit: true
    )
    request = lambda do |ip, index|
      body = JSON.generate('email' => "unknown#{index}@example.invalid", 'password' => 'wrong')
      path = index.even? ? '/v1/sessions' : '/v1/accounts/resend-verification'
      app.call('REQUEST_METHOD' => 'POST', 'PATH_INFO' => path, 'CONTENT_LENGTH' => body.bytesize.to_s,
               'REMOTE_ADDR' => ip, 'HTTP_X_FORWARDED_FOR' => "192.0.2.#{index % 200 + 1}",
               'rack.input' => StringIO.new(body)).first
    end
    30.times { |index| assert_equal 401, request.call('203.0.113.1', index) }
    assert_equal 429, request.call('203.0.113.1', 30)
    assert_equal 401, request.call('203.0.113.2', 31)
    now += 60
    30.times { |index| assert_equal 401, request.call('203.0.113.1', 100 + index) }
    assert_equal 429, request.call('203.0.113.1', 130)
    now += 60
    assert_equal 429, request.call('203.0.113.1', 131)
    now += 60
    assert_equal 401, request.call('203.0.113.1', 132)
  end

  def test_recovery_request_and_redemption_share_the_ip_limit
    store = DungeonCritters::Server::InMemoryStore.new
    accounts = DungeonCritters::Server::AccountService.new(store: store, hasher: nil, mailer: nil)
    sessions = DungeonCritters::Server::SessionService.new(store: store, hasher: nil)
    resolver = DungeonCritters::Server::ClientAddress.new(trusted_proxies: [], require_proxy: false)
    limiter = DungeonCritters::Server::IpRequestLimiter.new(store: store, resolver: resolver)
    recovery = Object.new
    recovery.define_singleton_method(:request) { |email:| { 'accepted' => true } }
    app = DungeonCritters::Server::App.new(
      account_service: accounts, session_service: sessions, recovery_service: recovery,
      ip_limiter: limiter, require_ip_limit: true
    )
    30.times do |index|
      path, body = if index.even?
                     ['/v1/accounts/recovery', { 'email' => "user#{index}@example.invalid" }]
                   else
                     ['/v1/sessions/recovery', { 'token' => 'invalid' }]
                   end
      payload = JSON.generate(body)
      status, = app.call(
        'REQUEST_METHOD' => 'POST', 'PATH_INFO' => path, 'REMOTE_ADDR' => '203.0.113.10',
        'CONTENT_LENGTH' => payload.bytesize.to_s, 'rack.input' => StringIO.new(payload)
      )
      assert_equal(index.even? ? 200 : 401, status)
    end
    payload = JSON.generate('email' => 'another@example.invalid')
    status, = app.call(
      'REQUEST_METHOD' => 'POST', 'PATH_INFO' => '/v1/accounts/recovery', 'REMOTE_ADDR' => '203.0.113.10',
      'CONTENT_LENGTH' => payload.bytesize.to_s, 'rack.input' => StringIO.new(payload)
    )
    assert_equal 429, status
  end

  def test_required_limiter_fails_closed_and_request_bodies_are_bounded
    store = DungeonCritters::Server::InMemoryStore.new
    hasher = Object.new
    hasher.define_singleton_method(:verify) { |_password, _digest| false }
    accounts = DungeonCritters::Server::AccountService.new(store: store, hasher: hasher, mailer: nil)
    sessions = DungeonCritters::Server::SessionService.new(store: store, hasher: hasher)
    app = DungeonCritters::Server::App.new(account_service: accounts, session_service: sessions, require_ip_limit: true)
    payload = JSON.generate('email' => 'unknown@example.invalid', 'password' => 'wrong')
    env = { 'REQUEST_METHOD' => 'POST', 'PATH_INFO' => '/v1/sessions', 'REMOTE_ADDR' => '203.0.113.1' }
    status, _, response = app.call(env.merge('CONTENT_LENGTH' => payload.bytesize.to_s, 'rack.input' => StringIO.new(payload)))
    assert_equal 503, status
    assert_equal 'service_unavailable', JSON.parse(response.join).fetch('code')
    status, _, response = app.call(env.merge('CONTENT_LENGTH' => '1', 'rack.input' => StringIO.new('x' * 16_385)))
    assert_equal 413, status
    assert_equal 'payload_too_large', JSON.parse(response.join).fetch('code')
  end

  def test_refuses_missing_invalid_or_universal_trusted_proxy_configuration
    [[], ['not-an-ip'], ['0.0.0.0/0'], ['::/0']].each do |proxies|
      assert_raises(ArgumentError) { DungeonCritters::Server::ClientAddress.new(trusted_proxies: proxies) }
    end
  end
end
