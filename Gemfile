source "https://rubygems.org"

gemspec

gem "minitest", ">= 5.0"
gem "rake", "~> 13.0"
gem "standard", "~> 1.0"

# These need a newer Ruby than we do
if RUBY_VERSION >= "3.3"
  gem "duel", "~> 0.5.0"
  gem "rbs-inline", "~> 0.14.0"
  gem "steep", "~> 2.2"
  gem "stackprof", platforms: :mri
end
