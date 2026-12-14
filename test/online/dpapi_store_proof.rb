# frozen_string_literal: true

require 'tmpdir'
require_relative '../../scripts/00001 Online/00000 0 ProtectedSessionStore'
ENV.delete('DUNGEON_CRITTERS_API_URL')
ENV.delete('DUNGEON_CRITTERS_CA_FILE')
require_relative '../../scripts/00001 Online/00000 AuthClient'

class ProofTransport
  Response = Struct.new(:status, :body)

  def initialize
    @responses = Queue.new
  end

  def enqueue(status, body)
    @responses << Response.new(status, JSON.generate(body))
  end

  def request(**)
    @responses.pop
  end
end

Dir.mktmpdir('dctk-store-test') do |dir|
  store = DungeonCritters::Online::ProtectedSessionStore.new(base_url: 'https://example.test', appdata: dir)
  raise 'missing token' unless store.load.nil?
  token = "synthetic-#{SecureRandom.hex(32)}"
  store.save(token)
  path = Dir.glob(File.join(dir, 'Dungeon Critters', 'sessions', '*.dat')).fetch(0)
  encrypted = File.binread(path)
  raise 'plaintext token saved' if encrypted.include?(token)
  raise 'round trip' unless store.load == token

  second = DungeonCritters::Online::ProtectedSessionStore.new(base_url: 'https://other.example.test', appdata: dir)
  second.save('synthetic-other')
  second_path = (Dir.glob(File.join(dir, 'Dungeon Critters', 'sessions', '*.dat')) - [path]).fetch(0)
  File.binwrite(second_path, encrypted)
  begin
    second.load
    raise 'incorrect entropy was accepted'
  rescue DungeonCritters::Online::ProtectedSessionStore::InvalidToken
    raise 'incorrect entropy was not quarantined' if File.exist?(second_path)
  end

  [->(bytes) { bytes[0, 4] = 'BAD!' },
   ->(bytes) { bytes[4, 4] = [2].pack('V') },
   ->(bytes) { bytes[8, 4] = [0].pack('V') },
   ->(bytes) { bytes.setbyte(-1, bytes.getbyte(-1) ^ 0xff) }].each do |mutate|
    data = encrypted.dup
    mutate.call(data)
    File.binwrite(path, data)
    begin
      store.load
      raise 'invalid token accepted'
    rescue DungeonCritters::Online::ProtectedSessionStore::InvalidToken
      raise 'invalid token was not quarantined' if File.exist?(path)
    end
  end

  store.save(token)
  store.save('synthetic-rotated')
  raise 'rotation' unless store.load == 'synthetic-rotated'
  store.clear
  raise 'logout' unless store.load.nil?

  transport = ProofTransport.new
  transport.enqueue(200, 'access_token' => 'fake-access-1', 'refresh_token' => 'fake-refresh-1',
                         'expires_at' => '2030-01-01T00:00:00Z')
  client = DungeonCritters::Online::AuthClient.new(transport, session_store: store)
  raise 'login' unless client.login(email: 'fake', password: 'fake').wait(2).success?
  raise 'login persistence' unless store.load == 'fake-refresh-1'
  transport.enqueue(200, 'access_token' => 'fake-access-2', 'refresh_token' => 'fake-refresh-2',
                         'expires_at' => '2030-01-01T00:00:00Z')
  auth = DungeonCritters::Online::GameAuth.new(transport: transport, session_store: store)
  Timeout.timeout(2) { sleep(0.001) until auth.authenticated? }
  raise 'restart rotation' unless store.load == 'fake-refresh-2'
  transport.enqueue(200, 'revoked' => true)
  raise 'session logout' unless auth.logout.wait(2).success? && store.load.nil?
end
puts 'DPAPI store and session: missing, round trip, origin binding, invalid headers, corruption, login, restart, rotation and logout PASS'
