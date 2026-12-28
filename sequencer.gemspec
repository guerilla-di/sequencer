require_relative "lib/sequencer/version"

Gem::Specification.new do |s|
  s.name = "sequencer"
  s.version = Sequencer::VERSION
  s.required_ruby_version = ">= 3.0"

  s.authors = ["Julik Tarkhanov"]
  s.email = "me@julik.nl"
  s.executables = ["rseqls", "rseqpad", "rseqrename"]
  s.extra_rdoc_files = ["README.md"]
  s.files = `git ls-files -z`.split("\x0")
  s.homepage = "http://guerilla-di.org/sequencer"
  s.licenses = ["MIT"]
  s.require_paths = ["lib"]
  s.summary = "Image sequence sorting, scanning and manipulation"
  s.add_development_dependency "rake"
  s.add_development_dependency "minitest"
  s.add_development_dependency "standard"
end
