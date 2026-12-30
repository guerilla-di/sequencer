# Changelog

## Unreleased

## 2.2.0

* The gem includes RBS type signatures, for use with Steep and other type checkers

## 2.1.0

* Large sequences are up to 17 times faster to detect and split, and Sequence#include? no longer scans all files
* Sequencer.from_single_file, Sequencer::Padder and files without numbers need less time and memory
* Filenames with bytes that are invalid in the current encoding no longer raise, for example Latin-1 names or LANG=C
* Sequencer.from_enumerable accepts Pathnames, and counts a file once if it is listed more than once
* Sequencer.from_single_file does not mistake directories for frames
* Sequencer.recursive_entries visits every directory once. With directories that link to each other it could take forever
* Sequence#bulk_rename and rseqpad do not replace "B.1.tif" with "b.1.tif" on case-insensitive file systems
* rseqpad detects such clashes before it starts renaming
* Sequencer.from_glob only returns sequences with files that match the pattern, instead of everything in the directory
* Long numbers and UUIDs in filenames no longer make the regular expressions explode
* Sequence#each and Sequence#each_path return an Enumerator if there is no block
* Sequence#directory is always a String, before it would be a Pathname if one was given
* Files with the same frame number ("1.tif" and "01.tif") always have the same order
* Sequencer::Padder and rseqpad refuse a negative pad length, which would put spaces in filenames

## 2.0.0

* Require Ruby 3.0 or newer
* Format the code with standardrb
* Run all tests under Minitest, including two that were never picked up
* Fix rseqpad and Sequencer::Padder, which crashed on every sequence
* rseqpad pads to the length of the last frame number, accepts -z, refuses to overwrite existing files and does not
  turn "1.tif" into a hidden file
* Do not treat digits in extensions (.cr2, .j2c, .r3d, .mp4), UUIDs or directory names as frame numbers
* Sequencer.from_single_file only picks up files of the same sequence, supports directories with glob characters and
  sequences which outgrow their padding
* Sequencer.from_enumerable no longer drops paths starting with "./", and paths without a directory stay relative
* Sequencer.recursive_entries does not follow symlinks back into parent directories
* Sequence#pattern escapes percent signs, and keeps the padding of sequences which outgrow it
* Sequence#bulk_rename works for files without extension and can keep the filenames when moving to another directory
* Sequence works with Array#uniq, Set and Hash, and can be compared with other objects
* Sequence#missing_frames and Sequence#to_sequences are correct if a frame number occurs more than once

## 1.3.0

* Add Sequencer.from_enum() for parsing out passed path lists

## 1.2.0

* Adds Sequencer.recursive_entries() for recursive sequence scans

## 1.1.1

* Fix comparison bugs

## 1.1.0

* Make Sequence comparable to allow for sorted and unique sequences

## 1.0.5

* Dicking around with testing frameworks that become obsolete is the worst thing ever.

## 1.0.4

* Add rseqrename binary that batch-renames sequences

## 1.0.3

* Add rseqpad binary that zero-pads sequences

## 1.0.2

* Add Sequence#from_glob for scavenging all sequences from all subdirs
* Add Sequence#first_frame_no and Sequence#last_frame_no for first and last frame offset
* Add Sequence#to_sequences that returns the whole subsequences contained within a sequence

## 1.0.1

* Add Sequence#length, Sequence#to_a, Sequence#directory and Sequence#to_paths

## 1.0.0

* 1 major enhancement

  * Birthday!

