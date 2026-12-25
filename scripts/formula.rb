# frozen_string_literal: true

# Renders Formula/coral.rb from packaging/coral.rb.in.
#
#   ruby scripts/formula.rb --render X.Y.Z SHA256
#   ruby scripts/formula.rb --preview X.Y.Z ARCHIVE OUTPUT
#   ruby scripts/formula.rb --self-test

require "digest"
require "fileutils"
require "tmpdir"

module CoralFormula
  class Error < StandardError; end

  ROOT = File.expand_path("..", __dir__)
  TEMPLATE = File.join(ROOT, "packaging", "coral.rb.in")
  TRACKED = File.join(ROOT, "Formula", "coral.rb")
  VERSION_PATTERN = /\A(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)\z/
  SHA256_PATTERN = /\A[0-9a-f]{64}\z/

  module_function

  def archive_name(version)
    "coral-#{version}-source.tar.gz"
  end

  def release_url(version)
    "https://github.com/Aureuma/coral/releases/download/v#{version}/#{archive_name(version)}"
  end

  # A local file URL is accepted only with `preview`, and such a formula is never the tracked one.
  def render(version:, sha256:, url: release_url(version), preview: false)
    raise Error, "not a canonical version: #{version.inspect}" unless VERSION_PATTERN.match?(version)
    raise Error, "not a lowercase SHA-256: #{sha256.inspect}" unless SHA256_PATTERN.match?(sha256)

    local = preview && url.match?(%r{\Afile:///[A-Za-z0-9._/+-]+\z}) && url.end_with?("/#{archive_name(version)}")
    raise Error, "not the release archive of #{version}: #{url.inspect}" unless local || url == release_url(version)

    File.read(TEMPLATE).sub("@URL@") { url }.sub("@SHA256@") { sha256 }
  end

  def write(path, content)
    FileUtils.mkdir_p(File.dirname(path))
    File.write("#{path}.new", content)
    File.rename("#{path}.new", path)
  end

  def write_preview(version:, archive:, output:)
    raise Error, "a preview never replaces #{TRACKED}" if File.expand_path(output) == TRACKED

    path = File.realpath(archive)
    write(output, render(version: version, sha256: Digest::SHA256.file(path).hexdigest,
                         url: "file://#{path}", preview: true))
  end

  def self_test
    sha = "a" * 64
    good = render(version: "1.2.3", sha256: sha)
    check("release URL and digest are in place") do
      good.include?("url \"#{release_url("1.2.3")}\"") && good.include?("sha256 \"#{sha}\"") && !good.match?(/@[A-Z0-9]+@/)
    end
    ["1.2", "v1.2.3", "01.2.3", "1.2.3-rc1", "1.2.3\n", "1.2.3\""].each do |version|
      rejected("version #{version.inspect}") { render(version: version, sha256: sha) }
    end
    ["a" * 63, "A" * 64, "g" * 64, "#{sha}\n"].each do |digest|
      rejected("digest #{digest.inspect}") { render(version: "1.2.3", sha256: digest) }
    end
    [release_url("1.2.4"), "http://example.com/coral-1.2.3-source.tar.gz",
     "file:///tmp/coral-1.2.3-source.tar.gz"].each do |url|
      rejected("URL #{url.inspect} for publication") { render(version: "1.2.3", sha256: sha, url: url) }
    end
    rejected("a preview URL that would end the Ruby string") do
      render(version: "1.2.3", sha256: sha, url: "file:///tmp/\"/coral-1.2.3-source.tar.gz", preview: true)
    end
    Dir.mktmpdir do |dir|
      archive = File.join(dir, archive_name("1.2.3"))
      File.write(archive, "invented")
      output = File.join(dir, "coral.rb")
      write_preview(version: "1.2.3", archive: archive, output: output)
      check("a scratch preview points at the local archive") do
        File.read(output).include?("url \"file://#{File.realpath(archive)}\"")
      end
      rejected("a preview over the tracked formula") do
        write_preview(version: "1.2.3", archive: archive, output: TRACKED)
      end
    end
    puts "formula self-test passed"
  end

  def check(name)
    raise Error, "self-test failed: #{name}" unless yield
  end

  def rejected(name)
    yield
  rescue Error => e
    raise if e.message.start_with?("self-test failed")
  else
    raise Error, "self-test failed: accepted #{name}"
  end

  def main(arguments)
    case [arguments[0], arguments.size]
    when ["--render", 3]
      write(TRACKED, render(version: arguments[1], sha256: arguments[2]))
    when ["--preview", 4]
      write_preview(version: arguments[1], archive: arguments[2], output: arguments[3])
    when ["--self-test", 1]
      self_test
    else
      raise Error, "usage: formula.rb --render VERSION SHA256 | --preview VERSION ARCHIVE OUTPUT | --self-test"
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    CoralFormula.main(ARGV)
  rescue CoralFormula::Error => e
    abort e.message
  end
end
