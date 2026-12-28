source "https://rubygems.org"

gemspec

gem "minitest", ">= 5.0"
gem "rake", "~> 13.0"
gem "standard", "~> 1.0"

# Duel needs a newer Ruby than we do
if RUBY_VERSION >= "3.3"
  gem "duel", "~> 0.5.0"
  gem "stackprof", platforms: :mri
end
