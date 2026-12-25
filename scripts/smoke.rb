# frozen_string_literal: true

# Installs the formula for real and removes it again. An installed Coral.app must come out unchanged.
#
#   brew ruby -- scripts/smoke.rb --preview ARCHIVE VERSION
#   brew ruby -- scripts/smoke.rb --release TAG

require "digest"
require "English"
require_relative "formula"

module CoralSmoke
  class Error < StandardError; end

  TAP = "aureuma/coral"
  NAME = "#{TAP}/coral"
  # What `coral install` would create. The formula must create none of it.
  FOOTPRINT = [
    "Applications/Coral.app",
    ".local/bin/coral",
    ".config/coral",
    "Library/LaunchAgents/com.shi-on.coral.listener.plist",
    "Library/Application Support/Coral",
  ].freeze

  module_function

  def brew(*arguments)
    system(ENV.fetch("HOMEBREW_BREW_FILE", "brew"), *arguments) || raise(Error, "brew #{arguments.join(" ")} failed")
  end

  def capture(*command)
    output = IO.popen(command, &:read)
    raise Error, "#{command.join(" ")} failed" unless $CHILD_STATUS.success?

    output.strip
  end

  def brew_capture(*arguments)
    capture(ENV.fetch("HOMEBREW_BREW_FILE", "brew"), *arguments)
  end

  def installed?
    brew_capture("list", "--formula", "-1").split("\n").include?("coral")
  end

  # What is here of an installed Coral. A running listener keeps changing its files, so
  # only what appears counts.
  def footprint
    found = FOOTPRINT.map { |path| File.join(Dir.home, path) }
                     .select { |path| File.exist?(path) || File.symlink?(path) }
    job = "gui/#{Process.uid}/com.shi-on.coral.listener"
    found << job if system("launchctl", "print", job, out: File::NULL, err: File::NULL)
    found
  end

  # The formula a user would get, and the one that is installed here.
  def formulae(arguments)
    case [arguments[0], arguments.size]
    when ["--preview", 3]
      archive = File.realpath(arguments[1])
      version = arguments[2]
      production = CoralFormula.render(version: version, sha256: Digest::SHA256.file(archive).hexdigest)
      preview = CoralFormula.render(version: version, sha256: Digest::SHA256.file(archive).hexdigest,
                                    url: "file://#{archive}", preview: true)
      [version, production, preview]
    when ["--release", 2]
      version = arguments[1].delete_prefix("v")
      raise Error, "not a release tag: #{arguments[1].inspect}" if arguments[1] != "v#{version}"

      tracked = File.read(CoralFormula::TRACKED)
      sha256 = tracked[/^  sha256 "([0-9a-f]{64})"$/, 1].to_s
      unless tracked == CoralFormula.render(version: version, sha256: sha256)
        raise Error, "Formula/coral.rb is not what the template renders for #{arguments[1]}"
      end

      [version, tracked, tracked]
    else
      raise Error, "usage: smoke.rb --preview ARCHIVE VERSION | --release TAG"
    end
  end

  def main(arguments)
    version, production, candidate = formulae(arguments)
    ENV["HOMEBREW_NO_AUTO_UPDATE"] = "1"
    ENV["HOMEBREW_NO_INSTALL_CLEANUP"] = "1"
    raise Error, "#{TAP} is already tapped" if brew_capture("tap").split("\n").include?(TAP)
    raise Error, "coral is already installed" if installed?

    before = footprint

    begin
      brew("tap", TAP, CoralFormula::ROOT)
      formula = File.join(brew_capture("--repo", TAP), "Formula", "coral.rb")
      CoralFormula.write(formula, production)
      brew("trust", "--formula", NAME)
      brew("style", NAME)
      brew("audit", NAME)
      CoralFormula.write(formula, candidate)
      brew("install", "--verbose", "--build-from-source", NAME)
      brew("test", NAME)
      reported = capture(File.join(brew_capture("--prefix", NAME), "bin", "coral"), "--version")
      raise Error, "expected coral #{version}, got #{reported.inspect}" unless reported == "coral #{version}"

      created = footprint - before
      raise Error, "installing the formula created #{created.join(", ")}" unless created.empty?
    ensure
      clean_up
    end
    puts "smoke test passed: coral #{version}"
  end

  # Both refusals above make whatever is here now this run's own.
  def clean_up
    return unless brew_capture("tap").split("\n").include?(TAP)

    brew("uninstall", "--formula", NAME) if installed?
    brew("untrust", "--formula", NAME)
    brew("untap", TAP)
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    CoralSmoke.main(ARGV)
  rescue CoralSmoke::Error, CoralFormula::Error => e
    abort e.message
  end
end
