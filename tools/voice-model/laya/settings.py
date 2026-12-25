"""What training and the app have to agree on. `convert.py` writes these into the model folder."""

FORMAT = 2  # Raise this, and `LayaModel.supportedFormats`, when the files or the way of asking change.
# The extra choice for when none of the others fits. No command may use this name.
NO_MATCH = "no-match"
NO_MATCH_MEANING = "none of these, or the user does not say"
# Input lengths, from short to long. Questions are padded to the next one, and short ones are faster.
# Each length is its own function in the file. They share their weights there, but not in memory: each
# one takes 0.8 GB. Nearly all questions fit into 128, and `command.change` needs 384.
LENGTHS = [128, 384]
QUESTION_LIMIT = 344  # The rest is for the phrase: about 30 words.
ASK_BELOW = 0.8
