# frozen_string_literal: true

require 'base64'
require 'json'
require 'tmpdir'
require_relative '../../scripts/00001 Online/00000 0 ProtectedSessionStore'

origin = 'https://dpapi-cross-user.example.test'
sid = ENV.fetch('DCTK_TEST_SID')
raise 'Windows SID required' unless sid.match?(/\AS-1-[0-9-]+\z/)

Dir.mktmpdir('dctk-cross-user-') do |dir|
  store = DungeonCritters::Online::ProtectedSessionStore.new(base_url: origin, appdata: dir)
  case ARGV.fetch(0)
  when 'create'
    token = "synthetic-cross-user-#{SecureRandom.hex(32)}"
    store.save(token)
    raise 'owner round trip failed' unless store.load == token
    path = Dir.glob(File.join(dir, 'Dungeon Critters', 'sessions', '*.dat')).fetch(0)
    puts JSON.generate('owner_sid' => sid, 'ciphertext' => Base64.strict_encode64(File.binread(path)))
    warn 'Owner round trip: PASS. Synthetic proof copied to standard output.'
  when 'verify'
    proof = JSON.parse($stdin.read)
    raise 'proof must come from a different Windows user' if proof.fetch('owner_sid') == sid
    encrypted = Base64.strict_decode64(proof.fetch('ciphertext'))
    store.save('synthetic-second-user')
    raise 'second user round trip failed' unless store.load == 'synthetic-second-user'
    path = Dir.glob(File.join(dir, 'Dungeon Critters', 'sessions', '*.dat')).fetch(0)
    File.binwrite(path, encrypted)
    begin
      store.load
      raise 'different Windows user decrypted the protected token'
    rescue DungeonCritters::Online::ProtectedSessionStore::InvalidToken
      raise 'protected token was not quarantined' if File.exist?(path)
      raise 'quarantine file missing' unless Dir.glob("#{path}.invalid-*").one?
    end
    puts 'Different Windows user rejected; quarantine and own-user round trip: PASS'
  else
    raise ArgumentError, 'use create or verify'
  end
end
