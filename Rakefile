require "bundler/gem_tasks"
require "rake/testtask"
require "standard/rake"

# The executables have no .rb extension, so standardrb only checks them when they are named
ENV["STANDARDOPTS"] ||= ". .duel.rb #{Dir["bin/*"].join(" ")}"

desc "Run all tests"
Rake::TestTask.new("test") do |t|
  t.libs << "test"
  t.pattern = "test/**/test_*.rb"
end

desc "Check the types"
task :types do
  sh "steep", "check"
end

task default: [:test, :standard]
# Steep needs a newer Ruby than we do
task default: :types if RUBY_VERSION >= "3.3"

# "release" starts with "build", so nothing gets tagged or pushed if this fails
task build: :default
