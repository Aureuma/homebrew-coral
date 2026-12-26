# frozen_string_literal: true

# Installs the formula for real. An installed Coral.app must come out unchanged.
#
#   brew ruby -- scripts/smoke.rb --preview ARCHIVE VERSION
#   brew ruby -- scripts/smoke.rb --release TAG
#   brew ruby -- scripts/smoke.rb --local CHECKOUT [COMMIT]
#
# --preview and --release are tests: they remove what they installed. --local is for the
# maintainer: it leaves the build of a commit installed, through the public tap.

require "digest"
require "English"
require "fileutils"
require "tmpdir"
require_relative "formula"

module CoralSmoke
  class Error < StandardError; end

  TAP = "aureuma/coral"
  NAME = "#{TAP}/coral"
  # What `coral install` would create. The formula must create none of it.
  FOOTPRINT = [
    "/Applications/Coral.app",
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
    found = FOOTPRINT.map { |path| File.expand_path(path, Dir.home) }
                     .select { |path| File.exist?(path) || File.symlink?(path) }
    job = "gui/#{Process.uid}/com.shi-on.coral.listener"
    found << job if system("launchctl", "print", job, out: File::NULL, err: File::NULL)
    found
  end

  def tapped?
    brew_capture("tap").split("\n").include?(TAP)
  end

  # Runs the block and fails if it created any part of an installed Coral.
  def without_footprint
    before = footprint
    yield
    created = footprint - before
    raise Error, "installing the formula created #{created.join(", ")}" unless created.empty?
  end

  def build(version)
    brew("install", "--verbose", "--build-from-source", NAME)
    prefix = brew_capture("--prefix", NAME)
    reported = capture(File.join(prefix, "bin", "coral"), "--version")
    raise Error, "expected coral #{version}, got #{reported.inspect}" unless reported == "coral #{version}"

    prefix
  end

  # Replaces the installed formula with a build of a committed state of a Coral checkout. It goes
  # in as aureuma/coral/coral from the public tap, so `brew reinstall` replaces it at the same
  # version and `brew upgrade` once a newer version is released.
  def install_local(checkout, ref)
    git = ["git", "-C", checkout]
    unless capture(*git, "status", "--porcelain").empty?
      raise Error, "#{checkout} has uncommitted changes; commit them or use a clean checkout"
    end

    commit = capture(*git, "rev-parse", "--verify", "--end-of-options", "#{ref}^{commit}")
    version = capture(*git, "show", "#{commit}:Sources/CoralCore/Version.swift")[
      /static let current = "([0-9.]+)"/, 1]
    raise Error, "#{commit} names no Coral version" unless version

    Dir.mktmpdir("coral-local-") do |directory|
      archive = File.join(File.realpath(directory), CoralFormula.archive_name(version))
      capture(*git, "archive", "--format=tar.gz", "--prefix=coral-#{version}/", "--output=#{archive}", commit)
      rendered = CoralFormula.render(version: version, sha256: Digest::SHA256.file(archive).hexdigest,
                                     url: "file://#{archive}", preview: true)
      without_footprint { install_through_public_tap(rendered, version, commit) }
    end
  end

  # The formula file of the tap holds the preview only while it builds.
  def install_through_public_tap(rendered, version, commit)
    added = !tapped?
    brew("tap", TAP) if added
    repository = brew_capture("--repo", TAP)
    unless capture("git", "-C", repository, "status", "--porcelain", "--", "Formula").empty?
      raise Error, "#{repository}/Formula has local changes"
    end

    formula = File.join(repository, "Formula", "coral.rb")
    published = File.exist?(formula) ? File.read(formula) : nil
    begin
      CoralFormula.write(formula, rendered)
      # Homebrew does not install an older version over a newer one. Uninstalling also drops
      # the trust in the formula, so trust it afterwards.
      brew("uninstall", "--formula", "coral") if installed?
      brew("trust", "--formula", NAME)
      download = brew_capture("--cache", "--build-from-source", NAME)
      begin
        prefix = build(version)
      ensure
        FileUtils.rm_f([File.realpath(download), download]) if File.exist?(download)
        # Homebrew's named link to that download, which now points at nothing.
        link = File.join(brew_capture("--cache"), "coral--#{version}.tar.gz")
        FileUtils.rm_f(link) if File.symlink?(link) && !File.exist?(link)
      end
      File.write(File.join(prefix, "LOCAL_COMMIT"), "#{commit}\n")
      report_local(prefix, version, commit)
    ensure
      if published
        CoralFormula.write(formula, published)
      else
        FileUtils.rm_f(formula)
        if !installed? && added
          brew("untrust", "--formula", NAME)
          brew("untap", TAP)
        end
      end
    end
  end

  def report_local(prefix, version, commit)
    binary = File.join(prefix, "bin", "coral")
    puts <<~EOS

      Installed coral #{version}, a local build of commit #{commit} (not a release).
      Binary: #{binary}
      Commit of this install: cat #{prefix}/LOCAL_COMMIT

      Coral.app is unchanged; `#{binary} install` would update it.
      Published build again: brew update && brew reinstall #{NAME}
      Remove: brew uninstall coral && brew untrust --formula #{NAME} && brew untap #{TAP}
    EOS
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
      raise Error, "usage: smoke.rb --preview ARCHIVE VERSION | --release TAG | --local CHECKOUT [COMMIT]"
    end
  end

  def main(arguments)
    ENV["HOMEBREW_NO_AUTO_UPDATE"] = "1"
    ENV["HOMEBREW_NO_INSTALL_CLEANUP"] = "1"
    return install_local(arguments[1], arguments.fetch(2, "HEAD")) if arguments[0] == "--local" && (2..3).cover?(arguments.size)

    version, production, candidate = formulae(arguments)
    raise Error, "#{TAP} is already tapped" if tapped?
    raise Error, "coral is already installed" if installed?

    without_footprint do
      brew("tap", TAP, CoralFormula::ROOT)
      formula = File.join(brew_capture("--repo", TAP), "Formula", "coral.rb")
      CoralFormula.write(formula, production)
      brew("trust", "--formula", NAME)
      brew("style", NAME)
      brew("audit", NAME)
      CoralFormula.write(formula, candidate)
      build(version)
      brew("test", NAME)
    ensure
      clean_up
    end
    puts "smoke test passed: coral #{version}"
  end

  # Both refusals above make whatever is here now this run's own.
  def clean_up
    return unless tapped?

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
