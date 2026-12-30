target :lib do
  # Not all of sig/, the generated signatures would duplicate the ones in the comments
  signature "sig/sequencer.rbs"
  check "lib", inline: true

  configure_code_diagnostics(Steep::Diagnostic::Ruby.strict)
end
