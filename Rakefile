require "bundler/gem_tasks"
require "rake/testtask"
require "standard/rake"

desc "Run all tests"
Rake::TestTask.new("test") do |t|
  t.libs << "test"
  t.pattern = "test/**/test_*.rb"
  t.verbose = true
end

task default: [:test, :standard]
