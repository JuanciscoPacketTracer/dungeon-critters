# frozen_string_literal: true

require 'digest'
require 'base64'
require 'json'
require 'ipaddr'
require 'net/http'
require 'securerandom'
require 'time'
require 'uri'

module DungeonCritters
  module Server
    SESSION_TTL = 30 * 24 * 60 * 60
    ACCESS_TOKEN_TTL = 15 * 60
    VERIFICATION_TTL = 30 * 60
    VERIFICATION_RESEND_INTERVAL = 60
    MAX_SESSIONS = 5

    class ValidationError < StandardError; end
    class AuthenticationError < StandardError; end
    class ConflictError < StandardError; end
    class ConfigurationError < StandardError; end
    class RateLimitError < StandardError; end
    class PayloadTooLargeError < StandardError; end

    class ClientAddress
      MAX_FORWARDED_ADDRESSES = 16

      def initialize(trusted_proxies:, require_proxy: true)
        @trusted_proxies = trusted_proxies.map { |value| IPAddr.new(value) }
        raise ArgumentError, 'trusted proxies are required' if require_proxy && @trusted_proxies.empty?
        if @trusted_proxies.any? { |network| network.prefix.zero? }
          raise ArgumentError, 'trusting every address as a proxy is not allowed'
        end

        @require_proxy = require_proxy
      rescue IPAddr::InvalidAddressError
        raise ArgumentError, 'invalid trusted proxy network'
      end

      def resolve(env)
        peer = parse_address(env['REMOTE_ADDR'])
        unless trusted?(peer)
          raise ConfigurationError, 'request did not arrive through a trusted proxy' if @require_proxy

          return peer.to_s
        end

        forwarded = env['HTTP_X_FORWARDED_FOR']
        raise ConfigurationError, 'missing forwarded client address' unless forwarded.is_a?(String)
        raise ConfigurationError, 'forwarded address chain too long' if forwarded.bytesize > 1024

        addresses = forwarded.split(',', -1)
        raise ConfigurationError, 'invalid forwarded address chain' unless addresses.length.between?(1, MAX_FORWARDED_ADDRESSES)

        addresses.reverse_each do |value|
          address = parse_address(value.strip)
          return address.to_s unless trusted?(address)
        end
        raise ConfigurationError, 'forwarded address chain contains only trusted proxies'
      end

      private

      def parse_address(value)
        unless value.is_a?(String) && value.match?(/\A[0-9a-fA-F:.]+\z/) && !value.include?('/')
          raise ConfigurationError, 'invalid client address'
        end

        IPAddr.new(value).native
      rescue IPAddr::InvalidAddressError
        raise ConfigurationError, 'invalid client address'
      end

      def trusted?(address)
        @trusted_proxies.any? { |network| network.include?(address) }
      end
    end

    User = Struct.new(:id, :email, :password_digest, :verified_at, :created_at, keyword_init: true)
    Session = Struct.new(:id, :user_id, :access_token_digest, :refresh_token_digest,
                         :expires_at, :access_expires_at, :revoked_at, :created_at, keyword_init: true)
    Verification = Struct.new(:user_id, :token_digest, :expires_at, :used_at, keyword_init: true)
    PasswordAttempt = Struct.new(:failures, :blocked_until, :last_attempt_at, keyword_init: true)
    IpRequestLimit = Struct.new(:request_count, :violations, :window_started_at, :blocked_until,
                                :last_request_at, keyword_init: true)
    AccountRecovery = Struct.new(:user_id, :expires_at, keyword_init: true)
    RecoveryRequestLimit = Struct.new(:attempts, :blocked_until, :last_request_at, keyword_init: true)

    module TokenCodec
      module_function

      def issue
        SecureRandom.urlsafe_base64(32)
      end

      def digest(token)
        Digest::SHA256.hexdigest(token.to_s)
      end
    end

    class PasswordHasher
      PARAMETERS = { m_cost: 19_456, t_cost: 2, parallelism: 1 }.freeze

      def initialize(implementation = nil)
        @implementation = implementation || load_argon2id
      end

      def digest(password)
        raise ValidationError, 'invalid password' unless password.is_a?(String) && password.length >= 12

        @implementation::Password.create(password, **PARAMETERS).to_s
      end

      def verify(password, digest)
        @implementation::Password.new(digest).is_password?(password)
      rescue StandardError
        false
      end

      private

      def load_argon2id
        require 'argon2id'
        Argon2id
      rescue LoadError => e
        raise ConfigurationError, "argon2id is required: #{e.message}"
      end
    end

    class InMemoryStore
      attr_reader :users, :sessions, :verifications, :password_attempts, :ip_request_limits,
                  :account_recoveries, :recovery_request_limits

      def initialize
        @users = {}
        @sessions = {}
        @verifications = {}
        @password_attempts = {}
        @ip_request_limits = {}
        @account_recoveries = {}
        @recovery_request_limits = {}
      end

      def transaction
        snapshot = Marshal.dump([@users, @sessions, @verifications, @password_attempts, @ip_request_limits,
                                 @account_recoveries, @recovery_request_limits])
        yield self
      rescue StandardError
        @users, @sessions, @verifications, @password_attempts, @ip_request_limits,
          @account_recoveries, @recovery_request_limits = Marshal.load(snapshot)
        raise
      end
    end

    class PostgresStore < InMemoryStore
      def initialize(url)
        require 'pg'
        @database_url = url
        @mutex = Mutex.new
        super()
        PG.connect(@database_url) { |connection| load_rows(connection) }
      rescue LoadError => e
        raise ConfigurationError, "pg is required: #{e.message}"
      end

      def transaction
        @mutex.synchronize do
          PG.connect(@database_url) do |connection|
            connection.transaction do
              connection.exec("SELECT pg_advisory_xact_lock(hashtext('dungeon_critters_accounts'))")
              load_rows(connection)
              super() do
                result = yield self
                persist(connection)
                result
              end
            end
          end
        end
      end

      private

      def load_rows(connection)
        @users.clear
        @sessions.clear
        @verifications.clear
        @password_attempts.clear
        @ip_request_limits.clear
        @account_recoveries.clear
        @recovery_request_limits.clear
        connection.exec('SELECT id, email, password_digest, verified_at, created_at FROM users').each do |row|
          @users[row['id']] = User.new(id: row['id'], email: row['email'], password_digest: row['password_digest'],
                                      verified_at: time(row['verified_at']), created_at: time(row['created_at']))
        end
        connection.exec(
          'SELECT id, user_id, access_token_digest, refresh_token_digest, expires_at, access_expires_at,
                  revoked_at, created_at FROM sessions'
        ).each do |row|
          @sessions[row['id']] = Session.new(id: row['id'], user_id: row['user_id'],
            access_token_digest: row['access_token_digest'], refresh_token_digest: row['refresh_token_digest'],
            expires_at: time(row['expires_at']), access_expires_at: time(row['access_expires_at']),
            revoked_at: time(row['revoked_at']), created_at: time(row['created_at']))
        end
        connection.exec('SELECT user_id, token_digest, expires_at, used_at FROM email_verifications').each do |row|
          @verifications[row['token_digest']] = Verification.new(user_id: row['user_id'],
            token_digest: row['token_digest'], expires_at: time(row['expires_at']), used_at: time(row['used_at']))
        end
        connection.exec('SELECT account_key, failures, blocked_until, last_attempt_at FROM password_attempts').each do |row|
          @password_attempts[row['account_key']] = PasswordAttempt.new(
            failures: row['failures'].to_i, blocked_until: time(row['blocked_until']),
            last_attempt_at: time(row['last_attempt_at'])
          )
        end
        @loaded_password_attempt_keys = @password_attempts.keys
        connection.exec(
          'SELECT ip_key, request_count, violations, window_started_at, blocked_until, last_request_at FROM ip_request_limits'
        ).each do |row|
          @ip_request_limits[row['ip_key']] = IpRequestLimit.new(
            request_count: row['request_count'].to_i, violations: row['violations'].to_i,
            window_started_at: time(row['window_started_at']), blocked_until: time(row['blocked_until']),
            last_request_at: time(row['last_request_at'])
          )
        end
        @loaded_ip_request_keys = @ip_request_limits.keys
        connection.exec('SELECT token_digest, user_id, expires_at FROM account_recoveries').each do |row|
          @account_recoveries[row['token_digest']] = AccountRecovery.new(
            user_id: row['user_id'], expires_at: time(row['expires_at'])
          )
        end
        @loaded_account_recovery_keys = @account_recoveries.keys
        connection.exec('SELECT account_key, attempts, blocked_until, last_request_at FROM recovery_request_limits').each do |row|
          @recovery_request_limits[row['account_key']] = RecoveryRequestLimit.new(
            attempts: row['attempts'].to_i, blocked_until: time(row['blocked_until']),
            last_request_at: time(row['last_request_at'])
          )
        end
        @loaded_recovery_request_keys = @recovery_request_limits.keys
      end

      def persist(connection)
        @users.each_value do |user|
          connection.exec_params(
            'INSERT INTO users (id, email, password_digest, verified_at, created_at) VALUES ($1,$2,$3,$4,$5)
             ON CONFLICT (id) DO UPDATE SET email=$2, password_digest=$3, verified_at=$4',
            [user.id, user.email, user.password_digest, user.verified_at, user.created_at]
          )
        end
        @sessions.each_value do |session|
          connection.exec_params(
            'INSERT INTO sessions (id, user_id, access_token_digest, refresh_token_digest, expires_at, revoked_at,
                                   created_at, access_expires_at)
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
             ON CONFLICT (id) DO UPDATE SET revoked_at=$6, expires_at=$5, access_expires_at=$8',
            [session.id, session.user_id, session.access_token_digest, session.refresh_token_digest,
             session.expires_at, session.revoked_at, session.created_at, session.access_expires_at]
          )
        end
        @verifications.each_value do |verification|
          connection.exec_params(
            'INSERT INTO email_verifications (token_digest, user_id, expires_at, used_at) VALUES ($1,$2,$3,$4)
             ON CONFLICT (token_digest) DO UPDATE SET used_at=$4',
            [verification.token_digest, verification.user_id, verification.expires_at, verification.used_at]
          )
        end
        (@loaded_password_attempt_keys - @password_attempts.keys).each do |key|
          connection.exec_params('DELETE FROM password_attempts WHERE account_key = $1', [key])
        end
        @password_attempts.each do |key, attempt|
          connection.exec_params(
            'INSERT INTO password_attempts (account_key, failures, blocked_until, last_attempt_at)
             VALUES ($1, $2, $3, $4)
             ON CONFLICT (account_key) DO UPDATE SET failures=$2, blocked_until=$3, last_attempt_at=$4',
            [key, attempt.failures, attempt.blocked_until, attempt.last_attempt_at]
          )
        end
        (@loaded_ip_request_keys - @ip_request_limits.keys).each do |key|
          connection.exec_params('DELETE FROM ip_request_limits WHERE ip_key = $1', [key])
        end
        @ip_request_limits.each do |key, limit|
          connection.exec_params(
            'INSERT INTO ip_request_limits (ip_key, request_count, violations, window_started_at, blocked_until, last_request_at)
             VALUES ($1, $2, $3, $4, $5, $6)
             ON CONFLICT (ip_key) DO UPDATE SET request_count=$2, violations=$3, window_started_at=$4,
               blocked_until=$5, last_request_at=$6',
            [key, limit.request_count, limit.violations, limit.window_started_at, limit.blocked_until, limit.last_request_at]
          )
        end
        (@loaded_account_recovery_keys - @account_recoveries.keys).each do |key|
          connection.exec_params('DELETE FROM account_recoveries WHERE token_digest = $1', [key])
        end
        @account_recoveries.each do |key, recovery|
          connection.exec_params(
            'INSERT INTO account_recoveries (token_digest, user_id, expires_at) VALUES ($1, $2, $3)
             ON CONFLICT (token_digest) DO UPDATE SET user_id=$2, expires_at=$3',
            [key, recovery.user_id, recovery.expires_at]
          )
        end
        (@loaded_recovery_request_keys - @recovery_request_limits.keys).each do |key|
          connection.exec_params('DELETE FROM recovery_request_limits WHERE account_key = $1', [key])
        end
        @recovery_request_limits.each do |key, limit|
          connection.exec_params(
            'INSERT INTO recovery_request_limits (account_key, attempts, blocked_until, last_request_at)
             VALUES ($1, $2, $3, $4)
             ON CONFLICT (account_key) DO UPDATE SET attempts=$2, blocked_until=$3, last_request_at=$4',
            [key, limit.attempts, limit.blocked_until, limit.last_request_at]
          )
        end
      end

      def time(value)
        value && Time.parse(value.to_s)
      end
    end

    class ResendMailer
      def initialize(api_key: ENV['RESEND_API_KEY'], from: ENV['RESEND_FROM_EMAIL'], client: nil)
        @api_key = api_key
        @from = from
        @client = client
      end

      def configured?
        !@client.nil? || (!@api_key.to_s.strip.empty? && !@from.to_s.strip.empty?)
      end

      def send_verification(email:, token:)
        payload = {
          from: @from,
          to: [email],
          subject: 'Verify your Dungeon Critters account',
          html: "<p><a href=\"#{verification_url(token)}\">Verify email</a></p>"
        }
        deliver(payload)
      end

      def send_recovery(email:, token:)
        ensure_recovery_configured!
        payload = {
          from: @from,
          to: [email],
          subject: 'Dungeon Critters account recovery',
          html: "<p><a href=\"#{recovery_url(token)}\">Recover account / Recuperar cuenta</a></p>"
        }
        deliver(payload)
      end

      def ensure_recovery_configured!
        raise ConfigurationError, 'Resend is not configured' if @client.nil? && (@api_key.to_s.empty? || @from.to_s.empty?)

        recovery_base
        true
      end

      private

      def deliver(payload)
        raise ConfigurationError, 'Resend is not configured' if @client.nil? && (@api_key.to_s.empty? || @from.to_s.empty?)

        return @client.call(payload) if @client

        require 'resend'
        Resend.api_key = @api_key
        begin
          Resend::Emails.send(payload)
        rescue Resend::Error
          raise ConfigurationError, 'account email delivery failed'
        end
      end

      def verification_url(token)
        base = ENV.fetch('PUBLIC_API_URL', 'http://localhost:9292')
        "#{base}/v1/accounts/verify-email#token=#{URI.encode_www_form_component(token)}"
      end

      def recovery_url(token)
        "#{recovery_base}/v1/accounts/recover#token=#{URI.encode_www_form_component(token)}"
      end

      def recovery_base
        base = URI.parse(ENV.fetch('PUBLIC_API_URL'))
        local_http = base.scheme == 'http' && %w[localhost 127.0.0.1 ::1].include?(base.host)
        unless (base.scheme == 'https' || local_http) && base.host && !base.userinfo && !base.query && !base.fragment
          raise ConfigurationError, 'invalid public recovery URL'
        end

        base.to_s.sub(%r{/\z}, '')
      rescue URI::InvalidURIError, KeyError
        raise ConfigurationError, 'invalid public recovery URL'
      end
    end

    # Mailjet's HTTPS API needs no SMTP gems. It can deliver from a single
    # verified sender address, which is enough for staging.
    class MailjetMailer
      DEFAULT_API_URL = 'https://api.mailjet.com/v3.1/send'
      VERIFICATION_SUBJECT = 'Verify your Dungeon Critters account'
      RECOVERY_SUBJECT = 'Dungeon Critters account recovery'

      def initialize(api_key: ENV['MAILJET_API_KEY'], api_secret: ENV['MAILJET_API_SECRET'],
                     from_email: ENV['MAILJET_FROM_EMAIL'], from_name: ENV['MAILJET_FROM_NAME'],
                     api_url: DEFAULT_API_URL, http_client: nil)
        @api_key = api_key
        @api_secret = api_secret
        @from_email = from_email
        @from_name = from_name.to_s.strip.empty? ? 'Dungeon Critters' : from_name
        @api_url = api_url
        @http_client = http_client
      end

      def configured?
        [@api_key, @api_secret, @from_email].all? { |value| !value.to_s.strip.empty? }
      end

      def send_verification(email:, token:)
        deliver_message(VERIFICATION_SUBJECT, email, verification_url(token))
      end

      def send_recovery(email:, token:)
        ensure_recovery_configured!
        deliver_message(RECOVERY_SUBJECT, email, recovery_url(token))
      end

      def ensure_recovery_configured!
        raise ConfigurationError, 'Mailjet is not configured' unless configured?

        recovery_url('configuration-probe')
        true
      end

      private

      def deliver_message(subject, email, url)
        raise ConfigurationError, 'Mailjet is not configured' unless configured?

        response = deliver(build_request(subject, email, url))
        code = response.code.to_i
        raise ConfigurationError, "Mailjet rejected the message (HTTP #{code})" unless code.between?(200, 299)

        { 'provider' => 'mailjet', 'status' => code }
      rescue ConfigurationError
        raise
      rescue StandardError => error
        raise ConfigurationError, "Mailjet delivery failed (#{error.class})"
      end

      def build_request(subject, email, url)
        uri = URI.parse(@api_url)
        request = Net::HTTP::Post.new(uri.request_uri)
        request.basic_auth(@api_key, @api_secret)
        request['Accept'] = 'application/json'
        request['Content-Type'] = 'application/json'
        request.body = JSON.generate(
          'Messages' => [{
            'From' => { 'Email' => @from_email, 'Name' => @from_name },
            'To' => [{ 'Email' => email }],
            'Subject' => subject,
            'HTMLPart' => "<p><a href=\"#{url}\">Dungeon Critters</a></p>",
            'TextPart' => "Dungeon Critters: #{url}"
          }]
        )
        request
      end

      def deliver(request)
        return @http_client.call(request) if @http_client

        uri = URI.parse(@api_url)
        Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                        open_timeout: 10, read_timeout: 15) { |http| http.request(request) }
      end

      def verification_url(token)
        base = ENV.fetch('PUBLIC_API_URL', 'http://localhost:9292')
        "#{base}/v1/accounts/verify-email#token=#{URI.encode_www_form_component(token)}"
      end

      def recovery_url(token)
        "#{recovery_base}/v1/accounts/recover#token=#{URI.encode_www_form_component(token)}"
      end

      def recovery_base
        base = URI.parse(ENV.fetch('PUBLIC_API_URL'))
        local_http = base.scheme == 'http' && %w[localhost 127.0.0.1 ::1].include?(base.host)
        unless (base.scheme == 'https' || local_http) && base.host && !base.userinfo && !base.query && !base.fragment
          raise ConfigurationError, 'invalid public recovery URL'
        end

        base.to_s.sub(%r{/\z}, '')
      rescue URI::InvalidURIError, KeyError
        raise ConfigurationError, 'invalid public recovery URL'
      end
    end

    # Chooses Mailjet when configured, otherwise falls back to Resend.
    class VerificationMailer
      def initialize(provider: nil, resend: nil, mailjet: nil)
        @resend = resend || ResendMailer.new
        @mailjet = mailjet || MailjetMailer.new
        @provider = provider
      end

      def send_verification(email:, token:)
        mailer_for.send_verification(email: email, token: token)
      end

      def send_recovery(email:, token:)
        mailer_for.send_recovery(email: email, token: token)
      end

      def ensure_recovery_configured!
        mailer_for.ensure_recovery_configured!
      end

      private

      def mailer_for
        case @provider
        when :mailjet
          configured!(@mailjet, 'Mailjet')
        when :resend
          configured!(@resend, 'Resend')
        when nil
          return @mailjet if @mailjet.configured?
          return @resend if @resend.configured?

          raise ConfigurationError, 'no verification email provider configured'
        else
          raise ConfigurationError, 'unknown verification email provider'
        end
      end

      def configured!(mailer, name)
        raise ConfigurationError, "#{name} is not configured" unless mailer.configured?

        mailer
      end
    end

    class RecoveryDelivery
      MAX_ACTIVE = 16

      def initialize(mailer:)
        @mailer = mailer
        @mutex = Mutex.new
        @active = 0
      end

      def ensure_available!
        @mailer.ensure_recovery_configured!
        @mutex.synchronize do
          raise ConfigurationError, 'recovery delivery capacity reached' if @active >= MAX_ACTIVE
        end
        true
      end

      def enqueue(email:, token:)
        @mutex.synchronize do
          raise ConfigurationError, 'recovery delivery capacity reached' if @active >= MAX_ACTIVE

          @active += 1
        end
        begin
          Thread.new do
            Thread.current.report_on_exception = false
            begin
              @mailer.send_recovery(email: email, token: token) if email
            ensure
              warn("DungeonCritters recovery delivery failed: #{$!.class}") if $!
              @mutex.synchronize { @active -= 1 }
            end
          end
        rescue ThreadError
          @mutex.synchronize { @active -= 1 }
          raise ConfigurationError, 'recovery delivery unavailable'
        end
      end
    end

    class AccountService
      EMAIL = /\A[^@\s]+@[^@\s]+\.[^@\s]+\z/
      DUMMY_PASSWORD_DIGEST = '$argon2id$v=19$m=19456,t=2,p=1$rhYevhs94THz2A18rdA7Lw$WKKhnZTkKDR1xjBisI33aPJpqALri1+xt7wdOuysn5k'

      def initialize(store:, hasher:, mailer:, clock: -> { Time.now.utc })
        @store = store
        @hasher = hasher
        @mailer = mailer
        @clock = clock
      end

      def register(email:, password:)
        email = normalize_email(email)
        raise ValidationError, 'invalid email' unless email.match?(EMAIL)
        raise ValidationError, 'invalid password' unless password.is_a?(String) && password.length >= 12

        token = TokenCodec.issue
        result = @store.transaction do
          raise ConflictError, 'account unavailable' if @store.users.values.any? { |candidate| candidate.email == email }

          now = @clock.call
          user = User.new(id: SecureRandom.uuid, email: email, password_digest: @hasher.digest(password),
                          verified_at: nil, created_at: now)
          @store.users[user.id] = user
          digest = TokenCodec.digest(token)
          @store.verifications[digest] = Verification.new(
            user_id: user.id, token_digest: digest, expires_at: now + VERIFICATION_TTL, used_at: nil
          )
          @mailer.send_verification(email: user.email, token: token)
          user
        end
        { 'id' => result.id, 'email_verified' => false }
      end

      def verify_email(token:)
        raise ValidationError, 'invalid verification token' unless token.is_a?(String) && token.length >= 20

        @store.transaction do
          verification = @store.verifications[TokenCodec.digest(token)]
          raise AuthenticationError, 'invalid verification token' unless verification && verification.used_at.nil? &&
            verification.expires_at > @clock.call

          user = @store.users.fetch(verification.user_id)
          now = @clock.call
          verification.used_at = now
          user.verified_at = now
        end
        { 'verified' => true }
      end

      def resend_verification(email:, password:)
        email = normalize_email(email)
        result = @store.transaction do
          user = @store.users.values.find { |candidate| candidate.email == email }
          valid_password = PasswordAttempts.verify(
            store: @store, hasher: @hasher, email: email, password: password, user: user, now: @clock.call
          )
          next false unless valid_password && !user.verified_at

          now = @clock.call
          # New verification deadlines encode their issue time; legacy 24-hour links do not.
          recent = @store.verifications.values.any? do |verification|
            verification.user_id == user.id && verification.used_at.nil? &&
              verification.expires_at <= now + VERIFICATION_TTL &&
              verification.expires_at > now + VERIFICATION_TTL - VERIFICATION_RESEND_INTERVAL
          end
          raise RateLimitError, 'verification resend rate limited' if recent

          @store.verifications.each_value do |verification|
            verification.used_at = now if verification.user_id == user.id && verification.used_at.nil?
          end
          token = TokenCodec.issue
          digest = TokenCodec.digest(token)
          @store.verifications[digest] = Verification.new(
            user_id: user.id, token_digest: digest, expires_at: now + VERIFICATION_TTL, used_at: nil
          )
          @mailer.send_verification(email: user.email, token: token)
          true
        end
        raise AuthenticationError, 'invalid credentials' unless result

        { 'sent' => true }
      end

      private

      def normalize_email(email)
        raise ValidationError, 'invalid email' unless email.is_a?(String)

        email.strip.downcase
      end
    end

    class RecoveryService
      TTL = 30 * 60
      RESET_AFTER = 24 * 60 * 60
      MAX_TRACKED = 10_000

      def initialize(store:, delivery:, clock: -> { Time.now.utc })
        @store = store
        @delivery = delivery
        @clock = clock
      end

      def request(email:)
        raise ValidationError, 'invalid email' unless email.is_a?(String)

        email = email.strip.downcase
        raise ValidationError, 'invalid email' unless email.match?(AccountService::EMAIL)
        @delivery.ensure_available!

        token = TokenCodec.issue
        token_digest = TokenCodec.digest(token)
        recipient = @store.transaction do
          now = @clock.call
          limits = @store.recovery_request_limits
          limits.delete_if { |_key, entry| entry.last_request_at <= now - RESET_AFTER }
          @store.account_recoveries.delete_if { |_key, entry| entry.expires_at <= now }
          key = Digest::SHA256.hexdigest(email)
          limit = limits[key]
          raise RateLimitError, 'recovery request capacity reached' if !limit && limits.length >= MAX_TRACKED
          raise RateLimitError, 'recovery request rate limited' if limit && limit.blocked_until > now
          raise RateLimitError, 'recovery capacity reached' if @store.account_recoveries.length >= MAX_TRACKED

          attempts = limit ? limit.attempts + 1 : 1
          delay = [60 * (2**[attempts - 1, 5].min), 30 * 60].min
          limits[key] = RecoveryRequestLimit.new(attempts: attempts, blocked_until: now + delay, last_request_at: now)
          user = @store.users.values.find { |candidate| candidate.email == email }
          eligible = user && user.verified_at
          raise ConflictError, 'recovery token collision' if @store.account_recoveries.key?(token_digest)

          @store.account_recoveries[token_digest] = AccountRecovery.new(user_id: eligible ? user.id : nil, expires_at: now + TTL)
          eligible ? user.email : nil
        end
        @delivery.enqueue(email: recipient, token: recipient ? token : nil)
        { 'accepted' => true }
      end
    end

    module PasswordAttempts
      RESET_AFTER = 24 * 60 * 60
      MAX_TRACKED = 10_000

      module_function

      def verify(store:, hasher:, email:, password:, user:, now:)
        attempts = store.password_attempts
        attempts.delete_if { |_key, entry| entry.last_attempt_at <= now - RESET_AFTER }
        key = Digest::SHA256.hexdigest(email)
        attempt = attempts[key]
        raise RateLimitError, 'password attempt capacity reached' if !attempt && attempts.length >= MAX_TRACKED
        raise RateLimitError, 'password attempt rate limited' if attempt && attempt.blocked_until > now

        valid_password = hasher.verify(password, user ? user.password_digest : AccountService::DUMMY_PASSWORD_DIGEST)
        if user && valid_password
          attempts.delete(key)
          true
        else
          failures = attempt ? attempt.failures + 1 : 1
          delay = failures >= 3 ? [30 * (2**[failures - 3, 4].min), 300].min : 0
          attempts[key] = PasswordAttempt.new(failures: failures, blocked_until: now + delay, last_attempt_at: now)
          false
        end
      end
    end

    class IpRequestLimiter
      WINDOW = 60
      MAX_REQUESTS = 30
      RESET_AFTER = 24 * 60 * 60
      MAX_TRACKED = 10_000

      def initialize(store:, resolver:, clock: -> { Time.now.utc })
        @store = store
        @resolver = resolver
        @clock = clock
      end

      def check!(env)
        key = Digest::SHA256.hexdigest(@resolver.resolve(env))
        now = @clock.call
        allowed = @store.transaction do
          limits = @store.ip_request_limits
          limits.delete_if { |_key, entry| entry.last_request_at <= now - RESET_AFTER }
          limit = limits[key]
          next false if !limit && limits.length >= MAX_TRACKED
          next false if limit && limit.blocked_until > now

          limit ||= IpRequestLimit.new(
            request_count: 0, violations: 0, window_started_at: now, blocked_until: now, last_request_at: now
          )
          if limit.window_started_at <= now - WINDOW
            limit.request_count = 0
            limit.window_started_at = now
          end
          limit.last_request_at = now
          if limit.request_count >= MAX_REQUESTS
            limit.violations += 1
            delay = [60 * (2**[limit.violations - 1, 4].min), 600].min
            limit.blocked_until = now + delay
            limits[key] = limit
            next false
          end
          limit.request_count += 1
          limits[key] = limit
          true
        end
        raise RateLimitError, 'IP request rate limited' unless allowed

        true
      end
    end

    class SessionService
      def initialize(store:, hasher:, clock: -> { Time.now.utc })
        @store = store
        @hasher = hasher
        @clock = clock
      end

      def login(email:, password:)
        email = email.to_s.strip.downcase
        result = @store.transaction do
          user = @store.users.values.find { |candidate| candidate.email == email }
          valid_password = PasswordAttempts.verify(
            store: @store, hasher: @hasher, email: email, password: password, user: user, now: @clock.call
          )
          valid_password ? issue(user) : nil
        end
        raise AuthenticationError, 'invalid credentials' unless result

        result
      end

      def renew(refresh_token:)
        @store.transaction do
          session = find_active(refresh_token, :refresh)
          user = @store.users.fetch(session.user_id)
          session.revoked_at = @clock.call
          issue(user)
        end
      end

      def recover(token:)
        unless token.is_a?(String) && token.match?(/\A[A-Za-z0-9_-]{43}\z/)
          raise AuthenticationError, 'invalid recovery token'
        end

        @store.transaction do
          recovery = @store.account_recoveries[TokenCodec.digest(token)]
          now = @clock.call
          raise AuthenticationError, 'invalid recovery token' unless recovery && recovery.expires_at > now

          user = @store.users[recovery.user_id]
          raise AuthenticationError, 'invalid recovery token' unless user && user.verified_at

          @store.account_recoveries.delete_if { |_key, entry| entry.user_id == user.id || entry.expires_at <= now }
          @store.sessions.each_value { |session| session.revoked_at = now if session.user_id == user.id && !session.revoked_at }
          issue(user)
        end
      end

      def revoke(token:, kind: :refresh)
        @store.transaction do
          session = find_active(token, kind)
          session.revoked_at = @clock.call
          { 'revoked' => true }
        end
      end

      def current(access_token:)
        @store.transaction do
          session = find_active(access_token, :access)
          user = @store.users.fetch(session.user_id)
          { 'user_id' => session.user_id, 'expires_at' => session.access_expires_at.iso8601,
            'email_verified' => !user.verified_at.nil? }
        end
      end

      private

      def find_active(token, kind)
        session = @store.sessions.values.find do |candidate|
          candidate.public_send("#{kind}_token_digest") == TokenCodec.digest(token)
        end
        now = @clock.call
        raise AuthenticationError, 'invalid session' unless session && session.revoked_at.nil? && session.expires_at > now &&
          (kind != :access || session.access_expires_at > now)

        session
      end

      def issue(user)
        now = @clock.call
        active = @store.sessions.values.select do |session|
          session.user_id == user.id && session.revoked_at.nil? && session.expires_at > now
        end.sort_by(&:created_at)
        active.first.revoked_at = now if active.length >= MAX_SESSIONS

        access_token = TokenCodec.issue
        refresh_token = TokenCodec.issue
        session = Session.new(id: SecureRandom.uuid, user_id: user.id,
                              access_token_digest: TokenCodec.digest(access_token),
                              refresh_token_digest: TokenCodec.digest(refresh_token),
                              expires_at: now + SESSION_TTL, revoked_at: nil,
                              access_expires_at: now + ACCESS_TOKEN_TTL,
                              created_at: now + (@store.sessions.length / 1_000_000.0))
        @store.sessions[session.id] = session
        { 'access_token' => access_token, 'refresh_token' => refresh_token, 'email_verified' => !user.verified_at.nil?,
          'expires_at' => session.expires_at.iso8601,
          'access_expires_at' => session.access_expires_at.iso8601, 'refresh_expires_at' => session.expires_at.iso8601 }
      end
    end

    class App
      def initialize(account_service: nil, session_service: nil, client_address: nil, ip_limiter: nil,
                     require_ip_limit: false, recovery_service: nil, enable_recovery: false)
        @store = if account_service || session_service
                   InMemoryStore.new
                 elsif ENV['DATABASE_URL'].to_s.empty?
                   raise ConfigurationError, 'DATABASE_URL is required'
                 else
                   PostgresStore.new(ENV['DATABASE_URL'])
                 end
        hasher = PasswordHasher.new unless account_service && session_service
        mailer = VerificationMailer.new unless account_service && !enable_recovery
        @accounts = account_service || AccountService.new(store: @store, hasher: hasher, mailer: mailer)
        @sessions = session_service || SessionService.new(store: @store, hasher: hasher)
        @ip_limiter = ip_limiter || (client_address && IpRequestLimiter.new(store: @store, resolver: client_address))
        @require_ip_limit = require_ip_limit
        @recovery = recovery_service || (enable_recovery && RecoveryService.new(
          store: @store, delivery: RecoveryDelivery.new(mailer: mailer)
        ))
      end

      def call(env)
        request_id = SecureRandom.uuid
        if env['REQUEST_METHOD'] == 'GET' && env['PATH_INFO'] == '/v1/accounts/verify-email'
          return verification_page(request_id)
        end
        if env['REQUEST_METHOD'] == 'GET' && env['PATH_INFO'] == '/v1/accounts/recover'
          return recovery_page(request_id)
        end
        response = route(env['REQUEST_METHOD'], env['PATH_INFO'].to_s, parse_body(env), env)
        json(200, response, request_id)
      rescue ValidationError
        problem(400, 'invalid_request', request_id)
      rescue ConflictError
        problem(409, 'account_unavailable', request_id)
      rescue AuthenticationError
        problem(401, 'authentication_failed', request_id)
      rescue ConfigurationError
        problem(503, 'service_unavailable', request_id)
      rescue RateLimitError
        problem(429, 'rate_limited', request_id)
      rescue PayloadTooLargeError
        problem(413, 'payload_too_large', request_id)
      rescue JSON::ParserError
        problem(400, 'invalid_json', request_id)
      rescue KeyError
        problem(400, 'invalid_request', request_id)
      end

      private

      def verification_page(request_id)
        page = <<~HTML
          <!doctype html>
          <html lang="es"><meta charset="utf-8"><title>Verificar cuenta</title>
          <h1>Verificar cuenta</h1>
          <p>Confirma para verificar tu correo de Dungeon Critters.</p>
          <button id="verify" type="button">Verificar correo</button>
          <p id="status" role="status"></p>
          <script>
          const button = document.getElementById('verify');
          const status = document.getElementById('status');
          const token = new URLSearchParams(location.hash.slice(1)).get('token');
          history.replaceState(null, '', location.pathname);
          button.addEventListener('click', async () => {
            if (!token) { status.textContent = 'El enlace no contiene un código válido.'; return; }
            button.disabled = true;
            try {
              const response = await fetch('/v1/accounts/verify-email', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ token })
              });
              status.textContent = response.ok ? 'Correo verificado. Ya puedes iniciar sesión.' :
                'No se pudo verificar el correo. El enlace puede haber caducado o ya haberse usado.';
            } catch (_) {
              status.textContent = 'No se pudo conectar. Inténtalo de nuevo.';
              button.disabled = false;
            }
          });
          </script></html>
        HTML
        [200, {
          'Content-Type' => 'text/html; charset=utf-8',
          'Cache-Control' => 'no-store',
          'Referrer-Policy' => 'no-referrer',
          'Content-Security-Policy' => "default-src 'none'; script-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'",
          'X-Content-Type-Options' => 'nosniff',
          'X-Request-Id' => request_id
        }, [page]]
      end

      def recovery_page(request_id)
        page = <<~HTML
          <!doctype html>
          <html lang="es"><meta charset="utf-8"><title>Recuperar cuenta</title>
          <h1>Recuperar cuenta / Recover account</h1>
          <p>Copia el código en el juego. No lo compartas con nadie.
          Copy the code into the game. Do not share it.</p>
          <label for="code">Código / Code</label>
          <input id="code" type="text" readonly autocomplete="off">
          <p id="status" role="status"></p>
          <script>
          const token = new URLSearchParams(location.hash.slice(1)).get('token');
          history.replaceState(null, '', location.pathname);
          const code = document.getElementById('code');
          if (token && /^[A-Za-z0-9_-]{43}$/.test(token)) {
            code.value = token;
            code.select();
          } else {
            document.getElementById('status').textContent = 'Enlace inválido / Invalid link';
          }
          </script></html>
        HTML
        [200, {
          'Content-Type' => 'text/html; charset=utf-8',
          'Cache-Control' => 'no-store',
          'Referrer-Policy' => 'no-referrer',
          'Content-Security-Policy' => "default-src 'none'; script-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'",
          'X-Content-Type-Options' => 'nosniff',
          'X-Request-Id' => request_id
        }, [page]]
      end

      def route(method, path, body, env)
        case [method, path]
        when ['POST', '/v1/accounts']
          @accounts.register(email: body.fetch('email'), password: body.fetch('password'))
        when ['POST', '/v1/accounts/verify-email']
          @accounts.verify_email(token: body.fetch('token'))
        when ['POST', '/v1/accounts/resend-verification']
          enforce_ip_limit!(env)
          @accounts.resend_verification(email: body.fetch('email'), password: body.fetch('password'))
        when ['POST', '/v1/accounts/recovery']
          enforce_ip_limit!(env)
          raise ConfigurationError, 'recovery is not configured' unless @recovery

          @recovery.request(email: body.fetch('email'))
        when ['POST', '/v1/sessions/recovery']
          enforce_ip_limit!(env)
          raise ConfigurationError, 'recovery is not configured' unless @recovery

          @sessions.recover(token: body.fetch('token'))
        when ['POST', '/v1/sessions']
          enforce_ip_limit!(env)
          @sessions.login(email: body.fetch('email'), password: body.fetch('password'))
        when ['POST', '/v1/sessions/refresh']
          @sessions.renew(refresh_token: token(env, body, 'refresh_token'))
        when ['DELETE', '/v1/sessions/current']
          @sessions.revoke(token: token(env, body, 'refresh_token'), kind: token_kind(env))
        when ['GET', '/v1/sessions/current']
          @sessions.current(access_token: token(env, body, 'access_token'))
        else
          raise ValidationError, 'not found'
        end
      end

      def enforce_ip_limit!(env)
        raise ConfigurationError, 'IP rate limiter is not configured' if @require_ip_limit && !@ip_limiter

        @ip_limiter&.check!(env)
      end

      def token(env, body, key)
        authorization = env['HTTP_AUTHORIZATION'].to_s
        return authorization.delete_prefix('Bearer ').strip if authorization.start_with?('Bearer ')

        body.fetch(key)
      end

      def token_kind(env)
        env['HTTP_AUTHORIZATION'].to_s.start_with?('Bearer ') ? :access : :refresh
      end

      def parse_body(env)
        limit = 16 * 1024
        raise PayloadTooLargeError if env['CONTENT_LENGTH'].to_i > limit
        return {} unless env['CONTENT_LENGTH'].to_i.positive?

        body = env['rack.input'].read(limit + 1)
        raise JSON::ParserError, 'empty request body' unless body
        raise PayloadTooLargeError if body.bytesize > limit

        JSON.parse(body)
      end

      def json(status, data, request_id)
        [status, { 'Content-Type' => 'application/json', 'X-Request-Id' => request_id }, [JSON.generate(data)]]
      end

      def problem(status, code, request_id)
        [status, { 'Content-Type' => 'application/problem+json', 'X-Request-Id' => request_id },
         [JSON.generate('code' => code, 'request_id' => request_id)]]
      end
    end
  end
end
