# frozen_string_literal: true

# Brings Formula/coral.rb up to Coral's latest stable release.
#
#   ruby scripts/sync.rb --check
#   ruby scripts/sync.rb --render TAG [SHA256]
#   ruby scripts/sync.rb --self-test
#
# --check writes nothing and reports absent, current or pending. --render writes
# the formula and raises the tap's PATCH, only for a newer release.

require "digest"
require "json"
require "net/http"
require "tmpdir"
require "uri"
require_relative "formula"

module CoralSync
  class Error < StandardError; end

  API = "https://api.github.com/repos/Aureuma/coral/releases"
  CHECKSUMS = "checksums.txt"

  module_function

  # [status, body] of an HTTPS GET. Redirects are followed, only to HTTPS.
  def get(url, redirects = 5)
    uri = URI(url)
    raise Error, "not an HTTPS URL: #{url}" unless uri.is_a?(URI::HTTPS)

    request = Net::HTTP::Get.new(uri)
    request["User-Agent"] = "homebrew-coral"
    token = ENV.fetch("GITHUB_TOKEN", "")
    request["Authorization"] = "Bearer #{token}" if uri.host == "api.github.com" && !token.empty?
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 30, read_timeout: 60) do |http|
      http.request(request)
    end
    return [response.code.to_i, response.body] unless response.is_a?(Net::HTTPRedirection)
    raise Error, "too many redirects: #{url}" if redirects.zero?

    get(URI.join(url, response["location"]).to_s, redirects - 1)
  rescue IOError, SystemCallError, SocketError, Timeout::Error, OpenSSL::SSL::SSLError => e
    raise Error, "#{url}: #{e.message}"
  end

  def body(fetch, url)
    status, content = fetch.call(url)
    raise Error, "#{url}: HTTP #{status}" unless status == 200

    content
  end

  def json(text)
    JSON.parse(text)
  rescue JSON::ParserError
    raise Error, "GitHub did not answer with JSON"
  end

  # The latest stable release, or nil when Coral has none yet.
  def latest(fetch)
    status, content = fetch.call("#{API}/latest")
    if status == 404
      listed = json(body(fetch, "#{API}?per_page=100"))
      return nil if listed.is_a?(Array) && listed.all? { |release| release["draft"] || release["prerelease"] }

      raise Error, "GitHub lists releases but names no latest one"
    end
    raise Error, "#{API}/latest: HTTP #{status}" unless status == 200

    release = json(content)
    raise Error, "the latest release is a draft or prerelease" if release["draft"] || release["prerelease"]

    release
  end

  # Version and archive digest of a release whose assets all agree.
  def inspect_release(release, fetch)
    tag = release["tag_name"].to_s
    version = tag.delete_prefix("v")
    unless tag == "v#{version}" && CoralFormula::VERSION_PATTERN.match?(version)
      raise Error, "not a release tag: #{tag.inspect}"
    end

    assets = release["assets"].to_a
    names = assets.map { |asset| asset["name"] }
    raise Error, "#{tag} has two assets of one name" unless names.uniq == names

    archive_name = CoralFormula.archive_name(version)
    archive, checksums = [archive_name, CHECKSUMS].map do |name|
      asset = assets.find { |candidate| candidate["name"] == name }
      raise Error, "#{tag} has no asset #{name}" unless asset

      expected = "https://github.com/Aureuma/coral/releases/download/#{tag}/#{name}"
      raise Error, "#{name} is not at #{expected}" unless asset["browser_download_url"] == expected

      asset
    end

    listed = listed_digest(body(fetch, checksums["browser_download_url"]), archive_name)
    computed = Digest::SHA256.hexdigest(body(fetch, archive["browser_download_url"]))
    raise Error, "#{archive_name} does not match #{CHECKSUMS}" unless computed == listed
    raise Error, "#{archive_name} does not match GitHub's digest" unless archive["digest"] == "sha256:#{computed}"

    [version, computed]
  end

  def listed_digest(text, archive_name)
    rows = text.each_line(chomp: true).map do |line|
      line.match(/\A([0-9a-f]{64}) [ *](\S+)\z/) || raise(Error, "#{CHECKSUMS} has a malformed line")
    end
    matching = rows.select { |row| row[2] == archive_name }
    raise Error, "#{CHECKSUMS} must list #{archive_name} exactly once" unless matching.size == 1

    matching.first[1]
  end

  # [version, sha256] of the tracked formula, or nil before the first one.
  def tracked(root)
    path = File.join(root, "Formula", "coral.rb")
    return nil unless File.exist?(path)

    text = File.read(path)
    found = text.match(%r{^  url "https://github\.com/Aureuma/coral/releases/download/v([0-9.]+)/[^"]+"\n  sha256 "([0-9a-f]{64})"$})
    raise Error, "Formula/coral.rb names no release" unless found && CoralFormula::VERSION_PATTERN.match?(found[1])

    [found[1], found[2]]
  end

  def numbers(version)
    version.split(".").map(&:to_i)
  end

  def check(root, fetch)
    release = latest(fetch)
    present = tracked(root)
    if release.nil?
      raise Error, "the formula is at #{present[0]} but Coral lists no release" if present

      return { state: "absent" }
    end

    version, sha256 = inspect_release(release, fetch)
    result = { state: "pending", version: version, tag: "v#{version}", sha256: sha256 }
    return result unless present

    order = numbers(version) <=> numbers(present[0])
    raise Error, "latest release #{version} is older than the formula's #{present[0]}" if order.negative?

    if order.zero?
      raise Error, "the archive of v#{version} changed under its tag" unless sha256 == present[1]

      result[:state] = "current"
    end
    result
  end

  def render(root, fetch, tag, sha256 = nil)
    result = check(root, fetch)
    raise Error, "#{tag} is not the latest release" unless result[:tag] == tag
    raise Error, "#{tag} no longer has digest #{sha256}" if sha256 && sha256 != result[:sha256]
    return result if result[:state] == "current"

    path = File.join(root, "VERSION")
    tap_version = File.read(path).chomp
    raise Error, "VERSION is not canonical" unless CoralFormula::VERSION_PATTERN.match?(tap_version)

    major, minor, patch = numbers(tap_version)
    CoralFormula.write(File.join(root, "Formula", "coral.rb"),
                       CoralFormula.render(version: result[:version], sha256: result[:sha256]))
    CoralFormula.write(path, "#{major}.#{minor}.#{patch + 1}\n")
    result
  end

  def report(result)
    lines = result.map { |key, value| "#{key}=#{value}" }
    puts lines
    output = ENV.fetch("GITHUB_OUTPUT", "")
    File.open(output, "a") { |file| file.puts(lines) } unless output.empty?
  end

  def main(arguments)
    fetch = method(:get)
    case [arguments[0], arguments.size]
    when ["--check", 1]
      report(check(CoralFormula::ROOT, fetch))
    when ["--render", 2], ["--render", 3]
      report(render(CoralFormula::ROOT, fetch, arguments[1], arguments[2]))
    when ["--self-test", 1]
      self_test
    else
      raise Error, "usage: sync.rb --check | --render TAG [SHA256] | --self-test"
    end
  end

  # An invented release, served from memory.
  def responses(version, content: "invented source #{version}", tag: "v#{version}")
    digest = Digest::SHA256.hexdigest(content)
    name = CoralFormula.archive_name(version)
    base = "https://github.com/Aureuma/coral/releases/download/#{tag}"
    release = {
      "tag_name" => tag, "draft" => false, "prerelease" => false,
      "assets" => [
        { "name" => name, "browser_download_url" => "#{base}/#{name}", "digest" => "sha256:#{digest}" },
        { "name" => CHECKSUMS, "browser_download_url" => "#{base}/#{CHECKSUMS}" },
      ]
    }
    { "#{API}/latest" => release, "#{base}/#{name}" => content, "#{base}/#{CHECKSUMS}" => "#{digest}  #{name}\n" }
  end

  def server(table)
    lambda do |url|
      next [404, ""] unless table.key?(url)

      value = table[url]
      [200, value.is_a?(String) ? value : JSON.generate(value)]
    end
  end

  def self_test
    Dir.mktmpdir do |root|
      version_file = File.join(root, "VERSION")
      File.write(version_file, "0.1.9\n")
      formula = File.join(root, "Formula", "coral.rb")

      none = server("#{API}?per_page=100" => [{ "draft" => true }])
      expect("no release is absent") { check(root, none)[:state] == "absent" }
      rejected("a 404 beside a listed release") { check(root, server("#{API}?per_page=100" => [{}])) }
      rejected("a 404 without a listing") { check(root, server({})) }
      rejected("a network error") { check(root, ->(_) { raise Error, "offline" }) }

      first = responses("1.2.0")
      expect("a first release is pending") { check(root, server(first))[:state] == "pending" }
      expect("check writes nothing") { !File.exist?(formula) && File.read(version_file) == "0.1.9\n" }
      render(root, server(first), "v1.2.0")
      expect("render writes the formula and raises PATCH") do
        tracked(root)[0] == "1.2.0" && File.read(version_file) == "0.1.10\n"
      end
      expect("the rendered release is current") { render(root, server(first), "v1.2.0")[:state] == "current" }
      expect("a current release raises nothing") { File.read(version_file) == "0.1.10\n" }

      newer = responses("1.10.0")
      expect("versions compare as numbers") { check(root, server(newer))[:state] == "pending" }
      rejected("another tag than the latest") { render(root, server(newer), "v1.2.0") }
      rejected("another digest than the validated one") { render(root, server(newer), "v1.10.0", "a" * 64) }
      rejected("a rollback") { check(root, server(responses("1.1.0"))) }
      rejected("changed bytes under a tag") { check(root, server(responses("1.2.0", content: "other"))) }
      rejected("a release that vanished") { check(root, none) }
      ["v1.3", "v01.3.0", "1.3.0"].each do |tag|
        rejected("the tag #{tag}") { check(root, server(responses("1.3.0", tag: tag))) }
      end

      tampered = lambda do |name, &change|
        table = responses("1.3.0")
        change.call(table, table["#{API}/latest"]["assets"])
        rejected(name) { check(root, server(table)) }
      end
      sums = "https://github.com/Aureuma/coral/releases/download/v1.3.0/#{CHECKSUMS}"
      tampered.call("a duplicate checksum row") { |table, _| table[sums] *= 2 }
      tampered.call("a checksum that does not match") { |table, _| table[sums] = table[sums].tr("0-9a-f", "1-9a-f0") }
      tampered.call("a digest that does not match") { |_, assets| assets[0]["digest"] = "sha256:#{"a" * 64}" }
      tampered.call("a missing asset") { |_, assets| assets.pop }
      tampered.call("a duplicate asset") { |_, assets| assets << assets[0] }
      tampered.call("a changed URL") { |_, assets| assets[0]["browser_download_url"] = "https://example.com/a.tar.gz" }
      expect("refusals write nothing") { tracked(root)[0] == "1.2.0" && File.read(version_file) == "0.1.10\n" }
    end
    puts "sync self-test passed"
  end

  def expect(name)
    raise Error, "self-test failed: #{name}" unless yield
  end

  def rejected(name)
    yield
  rescue Error => e
    raise if e.message.start_with?("self-test failed")
  else
    raise Error, "self-test failed: accepted #{name}"
  end
end

if $PROGRAM_NAME == __FILE__
  require "openssl"
  begin
    CoralSync.main(ARGV)
  rescue CoralSync::Error, CoralFormula::Error => e
    abort e.message
  end
end
