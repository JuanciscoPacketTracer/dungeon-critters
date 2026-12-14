# frozen_string_literal: true

require 'digest'
require 'fileutils'
require 'securerandom'
require 'uri'

begin
  require 'fiddle'
rescue LoadError
  # The game remains usable without persistent sessions.
end

module DungeonCritters
  module Online
    class ProtectedSessionStore
      class Error < IOError; end
      class InvalidToken < Error; end
      class Unavailable < Error; end

      MAGIC = 'DCTK'
      VERSION = 1
      MAX_CIPHERTEXT_BYTES = 65_536
      MAX_TOKEN_BYTES = 4096
      UI_FORBIDDEN = 1

      def initialize(base_url:, appdata: ENV['APPDATA'])
        uri = URI.parse(base_url.to_s)
        raise ArgumentError, 'HTTPS origin required' unless uri.scheme == 'https' && uri.host
        raise ArgumentError, 'APPDATA is required' if appdata.to_s.empty?
        raise Unavailable, 'DPAPI is only verified for 32-bit Windows Ruby' unless
          defined?(Fiddle::Function::STDCALL) && RUBY_PLATFORM.match?(/mingw|mswin/) && Fiddle::SIZEOF_VOIDP == 4

        origin = "https://#{uri.host.downcase}:#{uri.port}"
        @entropy = Digest::SHA256.digest("Dungeon Critters DPAPI session v1\0#{origin}")
        @path = File.join(appdata, 'Dungeon Critters', 'sessions', "#{Digest::SHA256.hexdigest(origin)}.dat")
        prepare_dpapi
      rescue URI::InvalidURIError
        raise ArgumentError, 'invalid HTTPS origin'
      end

      def load
        data = File.binread(@path, MAX_CIPHERTEXT_BYTES + 13)
        raise InvalidToken, 'invalid protected token header' if data.bytesize < 12

        magic, version, length = data.unpack('a4VV')
        unless magic == MAGIC && version == VERSION && length.positive? &&
               length <= MAX_CIPHERTEXT_BYTES && data.bytesize == length + 12
          raise InvalidToken, 'invalid protected token header'
        end
        token = crypt(@unprotect, data.byteslice(12, length))
        raise InvalidToken, 'invalid protected token' if token.empty? || token.bytesize > MAX_TOKEN_BYTES

        token
      rescue Errno::ENOENT
        nil
      rescue InvalidToken
        quarantine
        raise
      end

      def save(token)
        unless token.is_a?(String) && !token.empty? && token.bytesize <= MAX_TOKEN_BYTES
          raise Error, 'invalid refresh token'
        end

        encrypted = crypt(@protect, token)
        raise Error, 'protected token too large' if encrypted.bytesize > MAX_CIPHERTEXT_BYTES

        FileUtils.mkdir_p(File.dirname(@path))
        temporary = "#{@path}.#{SecureRandom.hex(16)}.tmp"
        begin
          File.open(temporary, File::WRONLY | File::CREAT | File::EXCL, 0o600) do |file|
            file.binmode
            file.write([MAGIC, VERSION, encrypted.bytesize].pack('a4VV'))
            file.write(encrypted)
            file.flush
            file.fsync
          end
          File.rename(temporary, @path)
        ensure
          File.delete(temporary) if temporary && File.exist?(temporary)
        end
        true
      end

      def clear
        File.delete(@path)
        true
      rescue Errno::ENOENT
        true
      end

      private

      def quarantine
        File.rename(@path, "#{@path}.invalid-#{SecureRandom.hex(16)}")
      rescue Errno::ENOENT
        nil
      end

      def prepare_dpapi
        unless Fiddle.respond_to?(:win32_last_socket_error=)
          def Fiddle.win32_last_socket_error=(_value)
            nil
          end
        end
        arguments = [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP,
                     Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_LONG, Fiddle::TYPE_VOIDP]
        crypt32 = Fiddle.dlopen('crypt32.dll')
        kernel32 = Fiddle.dlopen('kernel32.dll')
        @protect = Fiddle::Function.new(crypt32['CryptProtectData'], arguments, Fiddle::TYPE_INT, Fiddle::Function::STDCALL)
        @unprotect = Fiddle::Function.new(crypt32['CryptUnprotectData'], arguments, Fiddle::TYPE_INT, Fiddle::Function::STDCALL)
        @free = Fiddle::Function.new(kernel32['LocalFree'], [Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP, Fiddle::Function::STDCALL)
      rescue Fiddle::DLError => error
        raise Unavailable, "DPAPI unavailable: #{error.class}"
      end

      def blob(data)
        bytes = Fiddle::Pointer[data]
        structure = Fiddle::Pointer.malloc(8, Fiddle::RUBY_FREE)
        structure[0, 8] = [data.bytesize, bytes.to_i].pack('LL')
        [structure, bytes]
      end

      def crypt(function, data)
        input, input_bytes = blob(data)
        entropy, entropy_bytes = blob(@entropy)
        output = Fiddle::Pointer.malloc(8, Fiddle::RUBY_FREE)
        output[0, 8] = "\0" * 8
        result = function.call(input, 0, entropy, 0, 0, UI_FORBIDDEN, output)
        raise InvalidToken, 'DPAPI could not process the protected token' if result.zero?

        size, address = output[0, 8].unpack('LL')
        raise InvalidToken, 'DPAPI returned invalid data' if address.zero? || size > MAX_CIPHERTEXT_BYTES

        Fiddle::Pointer.new(address)[0, size]
      ensure
        address = output[4, 4].unpack1('L') if output
        @free.call(address) if address && !address.zero?
        # Keep the buffers alive until the native call finishes.
        input_bytes
        entropy_bytes
      end
    end
  end
end
