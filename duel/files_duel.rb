require_relative "duel_helper"

setup do
  @dir = Dir.mktmpdir("duel")
  frames("comp_%06d.dpx").each { |name| FileUtils.touch(File.join(@dir, name)) }
  10.times do |i|
    subdirectory = File.join(@dir, "sub#{i}")
    FileUtils.mkdir(subdirectory)
    frames("render.%04d.exr", 1..20).each { |name| FileUtils.touch(File.join(subdirectory, name)) }
  end
end

teardown { FileUtils.rm_rf(@dir) }

duel("entries: a directory") { Sequencer.entries(@dir) }
duel("recursive_entries: a directory with subdirectories") { Sequencer.recursive_entries(@dir) }
duel("from_single_file: a directory") { Sequencer.from_single_file(File.join(@dir, "comp_000001.dpx")) }
