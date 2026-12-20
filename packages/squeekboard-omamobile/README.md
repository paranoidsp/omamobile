# squeekboard-omamobile

squeekboard 1.43.1 with autocorrect and a three-word suggestion strip above the
keys, keeping squeekboard's look. Replaces (`provides`/`conflicts`) the stock
`squeekboard`; the omamobile layouts (`omamobile-shell`) work unchanged.

- Space or `. , ! ? ; :` replaces an unknown word with the closest common one
  (QWERTY neighbours, doubled letters, swapped letters and missing apostrophes
  are cheap; frequency breaks ties). Backspace right after undoes it and adds
  the word to `~/.local/share/squeekboard/personal-words.txt`.
- Never corrected: known words, ALL CAPS, camelCase, tokens with digits or
  `. / @ _ : -`, a word already earlier in the text, and password, PIN, number,
  phone, URL, email and terminal fields (no strip there either).
- Strip: middle = what Space commits (bold when it is a correction), left = the
  word as typed in quotes (tap keeps it and learns it), right = a completion.
- Settings: `gsettings set sm.puri.Squeekboard autocorrect false`,
  `... suggestions false` (strip; takes effect on restart).
  `SQUEEKBOARD_NO_AUTOCORRECT=1` turns all of it off.

Patches are `git format-patch v1.43.1..omamobile-autocorrect` of the source
tree; regenerate them there, not by hand. Word list: `tools/gen-lexicon.py`
(in patch 0003).
