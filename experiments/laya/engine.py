"""Walks the command tree with Laya, one level at a time."""
import os
import time
import warnings
from dataclasses import dataclass, field

os.environ.setdefault("HF_HUB_OFFLINE", "1")  # Everything runs from local files.

from laya import Agent  # noqa: E402

from text import read_count, split_commands  # noqa: E402
from tree import ACTION, SLOTS, prune, render  # noqa: E402


@dataclass
class Result:
    text: str
    action: str
    slots: dict
    count: int
    steps: list = field(default_factory=list)  # (question, choice, probability, runner-up, its probability)
    ms: float = 0.0

    @property
    def command(self):
        return render(self.action, self.slots, self.count)

    @property
    def confidence(self):
        """The least certain step that affects the command."""
        kept = prune(self.action, self.slots)
        return min(step[2] for step in self.steps if step[0] == "action" or step[0] in kept)

    def verdict(self, threshold):
        """What the app would do with this command."""
        if self.action == "other":
            return "not a command"
        # Too destructive to trust to a model, however confident it is.
        if self.action == "delete" and self.slots["target"] == "document":
            return "would ask first: deletes everything"
        return "run" if self.confidence >= threshold else "not sure, would ask"


class LayaEngine:
    def __init__(self, model="models/base", device=None):
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            self.agent = Agent(model, device=device, vegaml=False)
        self.classify("select the last word")  # The first call is slow, so get it out of the way.

    def _ask(self, text, questions, steps):
        # Labeling the text as a voice command is far more accurate than passing it bare.
        answers = self.agent.predict({"voice_command": text}, questions)["answers"]
        choices = {}
        for name in questions:
            ranked = sorted(answers[name]["probabilities"].items(), key=lambda pair: -pair[1])
            steps.append((name, *ranked[0], *ranked[1]))
            choices[name] = ranked[0][0]
        return choices

    def classify(self, text):
        """Classifies one command."""
        start = time.perf_counter()
        steps = []
        action = self._ask(text, {"action": ACTION}, steps)["action"]
        slots = self._ask(text, SLOTS[action], steps) if SLOTS[action] else {}
        return Result(text, action, slots, read_count(text), steps, (time.perf_counter() - start) * 1000)

    def run(self, speech):
        """Splits speech into commands and classifies each one."""
        return [self.classify(part) for part in split_commands(speech)]
