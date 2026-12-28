require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "open3"
require "rbconfig"
require_relative "../lib/sequencer"

class PadderTest < Minitest::Test
  RSEQPAD = File.expand_path("../bin/rseqpad", __dir__)

  def setup
    @dir = Dir.mktmpdir
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  def test_pads_to_the_length_of_the_last_frame_number
    assert_equal %w[a.008.tif a.009.tif a.100.tif], padded_names(%w[a.8.tif a.9.tif a.100.tif])
  end

  def test_pads_to_the_given_length
    assert_equal %w[a.0001.tif a.0002.tif], padded_names(%w[a.1.tif a.2.tif], 4)
  end

  def test_returns_full_source_and_destination_paths
    seq = Sequencer::Sequence.new("/shots", %w[a.1.tif])
    assert_equal [["/shots/a.1.tif", "/shots/a.01.tif"]], Sequencer::Padder.new(seq, 2).get_renames
  end

  def test_normalizes_the_separator_before_the_number
    assert_equal %w[a.01.tif], padded_names(%w[a_1.tif], 2)
    assert_equal %w[a.01.tif], padded_names(%w[a-1.tif], 2)
    assert_equal %w[a.01.tif], padded_names(%w[a1.tif], 2)
  end

  def test_does_not_create_hidden_files_from_names_starting_with_the_number
    assert_equal %w[01.tif 02.tif], padded_names(%w[1.tif 2.tif], 2)
  end

  def test_pads_names_without_extension_and_with_digits_in_the_extension
    assert_equal %w[a.01 a.02], padded_names(%w[a.1 a.2], 2)
    assert_equal %w[a.01.cr2 a.02.cr2], padded_names(%w[a.1.cr2 a.2.cr2], 2)
  end

  def test_check_names_the_clashing_destinations
    renames = [["a.1.tif", "a.01.tif"], ["a_1.tif", "a.01.tif"], ["a.2.tif", "a.02.tif"]]
    error = assert_raises(RuntimeError) { Sequencer::Padder.check_renames_for_dupes(renames) }
    assert_includes error.message, "a.01.tif"
    refute_includes error.message, "a.02.tif"
  end

  def test_rseqpad_renames_files
    touch "a.8.tif", "a.9.tif", "a.10.tif"
    assert rseqpad
    assert_equal %w[a.08.tif a.09.tif a.10.tif], files
  end

  def test_rseqpad_accepts_the_short_option
    touch "a.1.tif", "a.2.tif"
    assert rseqpad("-z", "4")
    assert_equal %w[a.0001.tif a.0002.tif], files
  end

  def test_rseqpad_does_not_overwrite_a_single_file
    # a.1.tif is a single file, so it does not get padded itself
    touch "a.1.tif", "a_1.tif", "a_2.tif"
    refute rseqpad
    assert_equal %w[a.1.tif a_1.tif a_2.tif], files
  end

  def test_rseqpad_on_a_case_insensitive_file_system
    # These become a.01.tif and A.01.tif
    names = %w[A_1.tif A_2.tif a.1.tif a.2.tif]
    touch(*names)
    names.each { |name| File.write(File.join(@dir, name), name) }
    case_insensitive = File.exist?(File.join(@dir, "A.1.TIF"))

    assert_equal !case_insensitive, rseqpad("-z", "2")
    assert_equal names, files.map { |name| File.read(File.join(@dir, name)) }.sort
    # Do not stop halfway
    assert_equal names, files if case_insensitive
  end

  private

  def padded_names(filenames, length = nil)
    seq = Sequencer::Sequence.new(@dir, filenames)
    Sequencer::Padder.new(seq, length).get_renames.map { |_, to| File.basename(to) }
  end

  def rseqpad(*options)
    _, status = Open3.capture2e(RbConfig.ruby, RSEQPAD, *options, @dir)
    status.success?
  end

  def touch(*names)
    names.each { |name| FileUtils.touch(File.join(@dir, name)) }
  end

  def files
    Dir.children(@dir).sort
  end
end
