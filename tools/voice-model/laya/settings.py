"""What training and the app have to agree on. `convert.py` writes these into the model folder."""

FORMAT = 1  # Raise this, and `LayaModel.supportedFormat`, when the way of asking changes.
# The extra choice for when none of the others fits. No command may use this name.
NO_MATCH = "no-match"
NO_MATCH_MEANING = "none of these, or the user does not say"
# Input lengths. Shorter questions are padded to the next one. Core ML needs about a second to switch
# between lengths, and one command asks questions of many lengths, so a single one is much faster.
LENGTHS = [384]
QUESTION_LIMIT = 344  # The rest is for the phrase: about 30 words.
ASK_BELOW = 0.7
