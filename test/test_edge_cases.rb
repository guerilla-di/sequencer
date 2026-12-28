require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "pathname"
require "set"
require "timeout"
require_relative "../lib/sequencer"

class EdgeCasesTest < Minitest::Test
  UUID = "e282bfb7-1432-45e3-8b26-317980c36297"

  def setup
    @dir = File.realpath(Dir.mktmpdir)
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  def test_empty_input
    assert_equal [], Sequencer.from_enumerable([])
    assert_equal [], Sequencer.entries(@dir)
    assert_equal [], Sequencer.recursive_entries(@dir)
    assert_equal [], Sequencer.from_glob("#{@dir}/*.tif")
    assert_raises(RuntimeError) { Sequencer::Sequence.new("/shots", []) }
  end

  def test_missing_directory
    assert_raises(Errno::ENOENT) { Sequencer.entries("#{@dir}/nope") }
    assert_raises(Errno::ENOENT) { Sequencer.recursive_entries("#{@dir}/nope") }
  end

  def test_from_enumerable_accepts_any_enumerable_of_paths
    names = %w[a.2.tif a.1.tif]
    [names, Set.new(names), names.each, names.lazy, names.map { |n| Pathname(n) }].each do |enum|
      assert_equal ["a.[1..2].tif"], Sequencer.from_enumerable(enum).map(&:to_s)
    end
  end

  def test_from_enumerable_counts_a_file_once_if_it_is_listed_twice
    seq = Sequencer.from_enumerable(%w[a.1.tif a.1.tif a.2.tif]).first
    assert_equal %w[a.1.tif a.2.tif], seq.to_a
  end

  def test_from_enumerable_does_not_change_its_input
    names = %w[a.2.tif a.1.tif]
    Sequencer.from_enumerable(names)
    assert_equal %w[a.2.tif a.1.tif], names
    refute names.any?(&:frozen?)
  end

  def test_filenames_in_another_encoding
    # Latin-1 bytes in a UTF-8 string
    latin1 = Sequencer.from_enumerable(["100% caf\xE9.01.cr2", "100% caf\xE9.02.cr2", "\xE9.tif"])
    assert_equal ["100% caf\xE9.[1..2].cr2", "\xE9.tif"], latin1.map(&:to_s)
    assert_equal "100% caf\xE9.02.cr2", latin1.first.pattern % 2

    # What we get from the OS with LANG=C
    ascii = %w[é.1.tif é.2.tif].map { |name| name.dup.force_encoding("US-ASCII") }
    seq = Sequencer.from_enumerable(ascii).first
    assert_equal ascii, seq.to_a
    assert_equal ["é.01.tif".b, "é.02.tif".b], Sequencer::Padder.new(seq, 2).get_renames.map { |_, to| to.b }
  end

  def test_files_in_another_encoding
    begin
      touch "caf\xE9.1.tif", "caf\xE9.2.tif"
    rescue Errno::EILSEQ
      skip "This file system only accepts UTF-8"
    end
    assert_equal 2, Sequencer.entries(@dir).first.length
    seq = Sequencer.from_single_file("#{@dir}/caf\xE9.1.tif")
    assert_equal 2, seq.length
    assert_equal %w[b.1.tif b.2.tif], seq.bulk_rename("b").to_a
  end

  def test_non_ascii_directories_and_files_are_told_apart
    touch "é.1/file", "é.2", "é.3"
    assert_equal ["é.2".b, "é.3".b], Sequencer.entries(@dir).flat_map(&:to_a).map(&:b)
  end

  def test_unicode_spaces_and_newlines
    assert_equal ["a\n[1..2].tif", "日本 [1..2].tif"], collapse("日本 1.tif", "日本 2.tif", "a\n1.tif", "a\n2.tif")
    # Only ASCII digits can be used with printf
    assert_equal ["a.１.tif", "a.２.tif"], collapse("a.１.tif", "a.２.tif")
  end

  def test_directories_are_not_frames
    touch "v_001", "v_002", "v_003/file"
    assert_equal %w[v_001 v_002], Sequencer.from_single_file("#{@dir}/v_001").to_a
    assert_equal ["v_[1..2]"], Sequencer.entries(@dir).map(&:to_s)
    assert_equal ["v_[1..2]", "file"], Sequencer.recursive_entries(@dir).map(&:to_s)
  end

  def test_from_single_file_with_a_directory
    touch "shots/file"
    assert_raises(RuntimeError) { Sequencer.from_single_file("#{@dir}/shots") }
  end

  def test_from_single_file_when_that_frame_is_missing
    touch "a.1.tif", "a.3.tif"
    assert_equal "a.[1..1, 3..3].tif", Sequencer.from_single_file("#{@dir}/a.2.tif").to_s
  end

  def test_symlinks
    touch "real/a.1.tif"
    File.symlink("#{@dir}/real", "#{@dir}/linked")
    2.times { |i| File.symlink("/nope", "#{@dir}/broken.#{i}.tif") }
    assert_equal ["broken.[0..1].tif"], Sequencer.entries(@dir).map(&:to_s)
    # The linked directory is the same as the real one
    assert_equal ["broken.[0..1].tif", "a.1.tif"], Sequencer.recursive_entries(@dir).map(&:to_s)
    assert_equal "#{@dir}/real", Sequencer.recursive_entries(@dir).last.directory
  end

  def test_directory_given_as_pathname_or_with_a_trailing_slash
    touch "a.1.tif"
    [Pathname(@dir), "#{@dir}/"].each do |dir|
      seq = Sequencer.entries(dir).first
      assert_equal ["#{@dir}/a.1.tif"], seq.to_paths
      assert_kind_of String, seq.directory
    end
    assert_equal 1, Sequencer.from_single_file(Pathname("#{@dir}/a.1.tif")).length
  end

  def test_bulk_rename_on_a_case_insensitive_file_system
    touch "a.1.tif", "a.2.tif", "B.1.tif"
    seq = Sequencer.from_single_file("#{@dir}/a.1.tif")
    if File.exist?("#{@dir}/b.1.tif")
      assert_raises(RuntimeError) { seq.bulk_rename("b") }
      # Only changing the case replaces nothing
      seq.bulk_rename("A")
      assert_equal %w[A.1.tif A.2.tif B.1.tif], Dir.children(@dir).sort
    else
      seq.bulk_rename("b")
      assert_equal %w[B.1.tif b.1.tif b.2.tif], Dir.children(@dir).sort
    end
  end

  def test_from_glob_only_returns_sequences_with_matching_files
    touch "shot.1.tif", "shot.2.tif", "other.1.dpx", "notes.txt", "sub/shot.7.tif", "sub/é.1.tif", "shot.dir/file"
    assert_equal ["shot.[1..2].tif"], Sequencer.from_glob("#{@dir}/shot*").map(&:to_s)
    assert_equal ["shot.[1..2].tif"], Sequencer.from_glob("#{@dir}/*.2.tif").map(&:to_s)
    assert_equal ["shot.7.tif", "shot.[1..2].tif"], Sequencer.from_glob("#{@dir}/**/shot*.tif").map(&:to_s).sort
    assert_equal 1, Sequencer.from_glob("#{@dir}/sub/é*").length
  end

  def test_extensions
    assert_equal ["a.1.TIF", "a.2.tif"], collapse("a.1.TIF", "a.2.tif")
    assert_equal ["a.[1..2].dpx.bz2"], collapse("a.1.dpx.bz2", "a.2.dpx.bz2")
    assert_equal ["a.[1..2].CR2"], collapse("a.1.CR2", "a.2.CR2")
    assert_equal ["shot.v[1..2]"], collapse("shot.v1", "shot.v2")
  end

  def test_numbers_which_do_not_fit_in_64_bits
    seq = sequence("a.170000000000000000001.tif", "a.170000000000000000003.tif")
    assert_equal 1, seq.missing_frames
    assert_equal 170000000000000000003, seq.last_frame_no
  end

  def test_minus_is_a_separator
    # There is no way to tell "a-1.tif" from frame minus one, so we do not try
    assert_equal ["a-[1..2].tif"], collapse("a-1.tif", "a-2.tif")
    assert_equal ["a.-[1..2].exr", "a.[0..1].exr"], collapse("a.-2.exr", "a.-1.exr", "a.0.exr", "a.1.exr")
  end

  def test_order_does_not_depend_on_the_order_of_the_input
    names = (1..9).flat_map { |i| ["a.0#{i}", "a.#{i}"] }
    10.times { assert_equal names, sequence(*names.shuffle).to_a }
    natural = (1..120).map { |i| "a.#{i}.tif" }
    assert_equal natural, sequence(*natural.shuffle).to_a
  end

  def test_subsequences_contain_every_file_exactly_once
    names = [1, 2, 3, 7, 8, 20].map { |i| "a.#{i}.tif" } + ["a.07.tif"]
    seq = sequence(*names)
    subsequences = seq.to_sequences
    assert_equal ["a.[1..3].tif", "a.[7..8].tif", "a.20.tif"], subsequences.map(&:to_s)
    assert_equal seq.to_a, subsequences.flat_map(&:to_a)
    assert_equal [1, 7, 20], subsequences.map(&:first_frame_no)
    assert(subsequences.none?(&:gaps?))
  end

  def test_iterating_without_a_block
    seq = sequence("a.1.tif", "a.2.tif")
    assert_equal ["a.1.tif", "a.2.tif"], seq.each.to_a
    assert_equal ["/shots/a.1.tif", "/shots/a.2.tif"], seq.each_path.to_a
    assert_equal 2, seq.each.size
  end

  def test_comparison
    # These have the same first file
    short, long = sequence("a.1.tif"), sequence("a.1.tif", "a.2.tif")
    assert_equal [short, long], [long, short].sort
    refute_equal short, long
    assert_equal 2, [short, long, sequence("a.2.tif", "a.1.tif")].uniq.length
  end

  def test_padder_with_percent_signs_and_bad_lengths
    seq = sequence("50% x.1.tif")
    assert_equal [["/shots/50% x.1.tif", "/shots/50% x.01.tif"]], Sequencer::Padder.new(seq, 2).get_renames
    assert_raises(ArgumentError) { Sequencer::Padder.new(seq, -2) }
  end

  def test_failed_bulk_rename_leaves_the_files_alone
    names = %w[a.1.tif a.2.tif]
    touch(*names)
    seq = Sequencer.from_single_file("#{@dir}/a.1.tif")
    assert_raises(RuntimeError) { seq.bulk_rename("b.%d.tif", "#{@dir}/nope") }
    assert_raises(RuntimeError) { seq.bulk_rename("b.%d.tif", "#{@dir}/a.1.tif") }
    # Ruby warns about the unused frame number
    capture_io { assert_raises(RuntimeError) { seq.bulk_rename("no number, 100%%") } }
    assert_raises(ArgumentError) { seq.bulk_rename("bad pattern, 100%") }
    assert_equal names, Dir.children(@dir).sort
  end

  # These were found by the fuzzer
  def test_filenames_which_made_regular_expressions_explode
    # A UUID without digits could be matched both as a UUID and as separate letters
    letters = "abcdefab-abcd-abcd-abcd-abcdefabcdef_"
    ["1" * 50_000 + "/", "1_#{letters * 1000}/", "1_#{letters * 1000}1/"].each do |name|
      Timeout.timeout(2) do
        assert_nil Sequencer::Filename.split(name)
        assert_nil Sequencer::NUMBERS_AT_END.match(name)
      end
    end
  end

  def test_recursive_entries_with_directories_which_all_link_to_each_other
    dirs = (1..12).map { |i| "#{@dir}/d#{i}" }
    dirs.each { |dir| touch "#{File.basename(dir)}/a.1.tif" }
    dirs.permutation(2) { |from, to| File.symlink(to, "#{from}/to_#{File.basename(to)}") }
    found = Timeout.timeout(5) { Sequencer.recursive_entries(@dir) }
    assert_equal dirs.sort, found.map(&:directory).sort
  end

  def test_random_filenames
    random = Random.new(42)
    parts = ["a", ".", "_", "-", "/", "%", " ", "\n", "é", "1", "02", "100", "v", "L", ".tif", ".cr2", ".mp4", ".3fr", UUID]
    names = Array.new(5000) { Array.new(random.rand(1..7)) { parts.sample(random: random) }.join }.uniq

    names.each do |name|
      match = Sequencer::NUMBERS_AT_END.match(name)
      expected = match && [match.pre_match, match[1], match[2].to_s]
      assert_equal [name, expected], [name, Sequencer::Filename.split(name)]
    end

    visible = names.reject { |name| File.basename(name).start_with?(".") }
    seqs = Sequencer.from_enumerable(names)
    assert_equal visible.sort, seqs.flat_map(&:to_a).sort
    seqs.select(&:numbered?).select(&:single_file?).each do |seq|
      assert_equal seq.first, seq.pattern % seq.first_frame_no
    end
  end

  private

  def collapse(*names) = Sequencer.from_enumerable(names).map(&:to_s)

  def sequence(*names) = Sequencer::Sequence.new("/shots", names)

  def touch(*names)
    names.each do |name|
      path = File.join(@dir, name)
      FileUtils.mkdir_p(File.dirname(path))
      FileUtils.touch(path)
    end
  end
end
