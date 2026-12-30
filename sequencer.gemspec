require_relative "lib/sequencer/version"

Gem::Specification.new do |s|
  s.name = "sequencer"
  s.version = Sequencer::VERSION
  s.authors = ["Julik Tarkhanov"]
  s.email = "me@julik.nl"

  s.summary = "Image sequence sorting, scanning and manipulation"
  s.description = "Collapses directory listings into image sequences, finds missing frames and renames sequences in bulk"
  s.homepage = "https://github.com/guerilla-di/sequencer"
  s.license = "MIT"
  s.required_ruby_version = ">= 3.0"

  s.metadata = {
    "allowed_push_host" => "https://rubygems.org",
    "bug_tracker_uri" => "#{s.homepage}/issues",
    "changelog_uri" => "#{s.homepage}/blob/master/CHANGELOG.md",
    "source_code_uri" => s.homepage,
    "rubygems_mfa_required" => "true"
  }

  tracked_files = %w[git ls-files -z -- bin lib sig README.md CHANGELOG.md LICENSE.txt]
  s.files = IO.popen(tracked_files, chdir: __dir__) { |io| io.read.split("\x0") }
  # Not in git, "rake build" makes these
  s.files += Dir.glob("sig/generated/**/*.rbs", base: __dir__)
  s.bindir = "bin"
  s.executables = ["rseqls", "rseqpad", "rseqrename"]
  s.extra_rdoc_files = ["README.md", "CHANGELOG.md", "LICENSE.txt"]
end
