# Verify generated assets in an isolated image against compiler evidence.
require 'json'
require 'digest'
public_root = '/app/public'
audit_root = ARGV.fetch(0, '/audit')
verified = 0
{ 'app' => 'vite', 'sdk' => 'packs' }.each do |name, directory|
  root = File.join(public_root, directory)
  chunks = JSON.parse(File.read(File.join(audit_root, "#{name}-modules.json"))).fetch('chunks')
  expected = chunks.map do |chunk|
    path = File.expand_path(chunk.fetch('file'), root)
    raise 'Inventory path escapes generated output' unless path.start_with?(root + '/')
    raise 'Generated asset hash mismatch' unless Digest::SHA256.file(path).hexdigest == chunk.fetch('sha256')
    verified += 1
    path
  end
  raise "Unexpected scripts in #{directory}" unless Dir.glob("#{root}/**/*.js").sort == expected.sort
end
root = File.join(public_root, 'assets')
manifests = Dir.glob("#{root}/.sprockets-manifest-*.json")
raise 'Expected one fresh Sprockets manifest' unless manifests.length == 1
files = JSON.parse(File.read(manifests.first)).fetch('files')
expected = files.keys.select { |file| file.end_with?('.js') }.map { |file| File.expand_path(file, root) }
raise 'Unexpected Sprockets scripts' unless Dir.glob("#{root}/**/*.js").sort == expected.sort
puts 'GV_STATIC_ARTIFACTS=' + { chunksVerified: verified, sprocketsScripts: expected.length,
  extraGeneratedScripts: 0, scope: 'Vite/SDK chunks and Sprockets output; excludes standalone public scripts and remote content' }.to_json
