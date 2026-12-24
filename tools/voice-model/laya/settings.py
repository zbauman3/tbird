"""What training and the app have to agree on. `convert.py` writes these into the model folder."""

FORMAT = 1  # Raise this, and `LayaModel.supportedFormat`, when the way of asking changes.
# The extra choice for when none of the others fits. No command may use this name.
NO_MATCH = "no-match"
NO_MATCH_MEANING = "none of these, or the user does not say"
LENGTHS = [64, 128, 192, 256, 384, 512]  # Shorter questions are padded to the next one.
QUESTION_LIMIT = 448  # The rest is for the phrase.
ASK_BELOW = 0.7
