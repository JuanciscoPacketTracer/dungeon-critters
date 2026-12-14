# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require_relative '../server/lib/dungeon_critters_server'

class ServerMailjetTest < Minitest::Test
  FakeResponse = Struct.new(:code)

  class FakeHttpClient
    attr_reader :requests

    def initialize(code = 200)
      @code = code
      @requests = []
    end

    def call(request)
      @requests << request
      FakeResponse.new(@code)
    end
  end

  class FakeProvider
    attr_reader :messages

    def initialize(configured, messages = [])
      @configured = configured
      @messages = messages
    end

    def configured?
      @configured
    end

    def send_verification(email:, token:)
      @messages << [:verification, email, token]
    end

    def send_recovery(email:, token:)
      @messages << [:recovery, email, token]
    end

    def ensure_recovery_configured!
      raise DungeonCritters::Server::ConfigurationError, 'not configured' unless @configured

      true
    end
  end

  def setup
    @previous_public_url = ENV['PUBLIC_API_URL']
    ENV['PUBLIC_API_URL'] = 'https://staging.dungeon-critters.test'
  end

  def teardown
    ENV['PUBLIC_API_URL'] = @previous_public_url
  end

  def mailer(client)
    DungeonCritters::Server::MailjetMailer.new(
      api_key: 'api-key',
      api_secret: 'api-secret',
      from_email: 'critter-cell@example.test',
      from_name: 'Dungeon Critters',
      http_client: client
    )
  end

  def test_verification_uses_basic_auth_and_public_link
    client = FakeHttpClient.new(200)
    result = mailer(client).send_verification(email: 'player@example.test', token: 'token-123')

    assert_equal({ 'provider' => 'mailjet', 'status' => 200 }, result)
    request = client.requests.first
    assert_equal 'Basic ' + Base64.strict_encode64('api-key:api-secret'), request['Authorization']
    body = JSON.parse(request.body)
    message = body.fetch('Messages').first
    assert_equal 'critter-cell@example.test', message.dig('From', 'Email')
    assert_equal 'player@example.test', message.dig('To', 0, 'Email')
    assert_includes message.fetch('HTMLPart'), 'https://staging.dungeon-critters.test/v1/accounts/verify-email#token=token-123'
    assert_includes message.fetch('TextPart'), 'token-123'
  end

  def test_mailjet_http_failure_is_a_configuration_error
    error = assert_raises(DungeonCritters::Server::ConfigurationError) do
      mailer(FakeHttpClient.new(403)).send_verification(email: 'player@example.test', token: 'token')
    end
    assert_includes error.message, 'HTTP 403'
  end

  def test_mailjet_requires_key_secret_and_from
    refute DungeonCritters::Server::MailjetMailer.new(api_key: '', api_secret: 'x', from_email: 'a@b.test').configured?
    refute DungeonCritters::Server::MailjetMailer.new(api_key: 'x', api_secret: '', from_email: 'a@b.test').configured?
    refute DungeonCritters::Server::MailjetMailer.new(api_key: 'x', api_secret: 'y', from_email: '').configured?
    assert DungeonCritters::Server::MailjetMailer.new(api_key: 'x', api_secret: 'y', from_email: 'a@b.test').configured?
  end

  def test_verification_mailer_prefers_mailjet_and_falls_back_to_resend
    mailjet = FakeProvider.new(true)
    resend = FakeProvider.new(true)
    DungeonCritters::Server::VerificationMailer.new(resend: resend, mailjet: mailjet)
                                                   .send_verification(email: 'player@example.test', token: 'token')
    assert_equal [[:verification, 'player@example.test', 'token']], mailjet.messages
    assert_empty resend.messages

    mailjet = FakeProvider.new(false)
    resend = FakeProvider.new(true)
    DungeonCritters::Server::VerificationMailer.new(resend: resend, mailjet: mailjet)
                                                   .send_verification(email: 'player@example.test', token: 'token')
    assert_equal [[:verification, 'player@example.test', 'token']], resend.messages
  end

  def test_verification_mailer_raises_without_a_configured_provider
    mailer = DungeonCritters::Server::VerificationMailer.new(
      resend: FakeProvider.new(false), mailjet: FakeProvider.new(false)
    )
    assert_raises(DungeonCritters::Server::ConfigurationError) do
      mailer.send_verification(email: 'player@example.test', token: 'token')
    end
  end
end
