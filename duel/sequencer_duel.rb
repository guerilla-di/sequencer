require_relative "duel_helper"

duel "from_enumerable: padded" do
  once { @names = frames("RidiculousShot_v01_comp_%07d.dpx") }
  Sequencer.from_enumerable(@names)
end

duel "from_enumerable: natural numbering" do
  once { @names = frames("RidiculousShot_v01_comp_%d.dpx") }
  Sequencer.from_enumerable(@names)
end

duel "from_enumerable: digit in the extension" do
  once { @names = frames("/raid/shot12/render_%04d.cr2") }
  Sequencer.from_enumerable(@names)
end

duel "from_enumerable: UUIDs" do
  once { @names = frames("%06d_#{UUID}_.j2c") }
  Sequencer.from_enumerable(@names)
end

duel "from_enumerable: many short sequences" do
  once { @names = (1..100).flat_map { |shot| frames("/raid/shot#{shot}/render_%04d.exr", 1..5) } }
  Sequencer.from_enumerable(@names)
end

duel "from_enumerable: files without numbers" do
  once { @names = ("aaa".."zzz").first(FRAMES).map { |name| "#{name}.txt" } }
  Sequencer.from_enumerable(@names)
end

duel "to_sequences: a gap after every third frame" do
  once { @sequence = Sequencer::Sequence.new("/raid", frames("a.%04d.tif", (1..FRAMES).reject { |i| i % 4 == 0 })) }
  @sequence.to_sequences
end

duel "sort: sequences from many directories" do
  once { @sequences = (1..200).map { |i| Sequencer::Sequence.new("/raid/shot#{i}", frames("a.%04d.tif", 1..20)) }.shuffle(random: Random.new(42)) }
  @sequences.sort
end

duel "padder: renames" do
  once { @sequence = Sequencer::Sequence.new("/raid", frames("some_shot_%d.tif")) }
  Sequencer::Padder.new(@sequence, 7).get_renames
end
